use crate::http::server::TlsConfig;
use bytes::Bytes;
use http_body_util::combinators::BoxBody;
use http_body_util::{BodyExt, Empty};
use hyper::body::{Body, Incoming};
use hyper::header::{HeaderName, HeaderValue};
use hyper::server::conn::http1;
use hyper::{Request, Response, StatusCode};
use hyper_util::rt::{TokioExecutor, TokioIo, TokioTimer};
use hyper_util::server::conn::auto;
use socket2::{Domain, Protocol, Socket, Type};
use std::collections::VecDeque;
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr};
use std::pin::Pin;
use std::sync::Arc;
use std::task::{Context, Poll};
use std::time::{Duration, Instant};
use tokio::net::{TcpListener, TcpStream};
use tokio::sync::{watch, Mutex, OwnedSemaphorePermit, Semaphore};
use tokio_rustls::TlsAcceptor;

pub const HEADER_PROXY_SECRET: &str = "x-pulsedrop-proxy-secret";
pub const HEADER_CLIENT_IP: &str = "x-pulsedrop-client-ip";
pub const HEADER_CLIENT_PROTO: &str = "x-pulsedrop-client-proto";

const PEEK_TIMEOUT: Duration = Duration::from_secs(5);
const HEADER_READ_TIMEOUT: Duration = Duration::from_secs(15);
const UPSTREAM_CONNECT_TIMEOUT: Duration = Duration::from_secs(5);
const MAX_CONCURRENT_CONNECTIONS: usize = 512;
const MAX_IDLE_UPSTREAM: usize = 32;
const UPSTREAM_IDLE_TTL: Duration = Duration::from_secs(30);

struct PooledUpstream {
    sender: hyper::client::conn::http1::SendRequest<Incoming>,
    last_used: Instant,
}

struct UpstreamPool {
    idle: Mutex<VecDeque<PooledUpstream>>,
}

impl UpstreamPool {
    fn new() -> Self {
        Self {
            idle: Mutex::new(VecDeque::new()),
        }
    }

    async fn pop_fresh(&self) -> Option<hyper::client::conn::http1::SendRequest<Incoming>> {
        loop {
            let entry = { self.idle.lock().await.pop_front() };
            let Some(mut entry) = entry else {
                return None;
            };
            if entry.last_used.elapsed() >= UPSTREAM_IDLE_TTL || entry.sender.is_closed() {
                continue;
            }
            if entry.sender.ready().await.is_ok() {
                return Some(entry.sender);
            }
        }
    }

    fn put_if_space(&self, sender: hyper::client::conn::http1::SendRequest<Incoming>) {
        if sender.is_closed() {
            return;
        }
        if let Ok(mut guard) = self.idle.try_lock() {
            while guard.len() >= MAX_IDLE_UPSTREAM {
                guard.pop_back();
            }
            guard.push_front(PooledUpstream {
                sender,
                last_used: Instant::now(),
            });
        }
    }
}

struct PoolReturnBody {
    inner: Option<Incoming>,
    sender: Option<hyper::client::conn::http1::SendRequest<Incoming>>,
    pool: Arc<UpstreamPool>,
    saw_error: bool,
}

impl PoolReturnBody {
    fn return_sender(&mut self) {
        if let Some(sender) = self.sender.take() {
            self.pool.put_if_space(sender);
        }
    }
}

impl Drop for PoolReturnBody {
    fn drop(&mut self) {
        let done = match &self.inner {
            Some(b) => b.is_end_stream(),
            None => true,
        };
        self.inner = None;
        if !self.saw_error && done {
            self.return_sender();
        }
    }
}

impl hyper::body::Body for PoolReturnBody {
    type Data = Bytes;
    type Error = hyper::Error;

    fn poll_frame(
        mut self: Pin<&mut Self>,
        cx: &mut Context<'_>,
    ) -> Poll<Option<Result<hyper::body::Frame<Self::Data>, Self::Error>>> {
        let next = match self.inner.as_mut() {
            Some(inner) => Pin::new(inner).poll_frame(cx),
            None => return Poll::Ready(None),
        };
        match next {
            Poll::Ready(Some(Ok(frame))) => {
                if matches!(&self.inner, Some(b) if b.is_end_stream()) {
                    self.inner = None;
                    self.return_sender();
                }
                Poll::Ready(Some(Ok(frame)))
            }
            Poll::Ready(Some(Err(err))) => {
                self.saw_error = true;
                self.inner = None;
                self.sender = None;
                Poll::Ready(Some(Err(err)))
            }
            Poll::Ready(None) => {
                self.inner = None;
                if !self.saw_error {
                    self.return_sender();
                }
                Poll::Ready(None)
            }
            Poll::Pending => Poll::Pending,
        }
    }

    fn is_end_stream(&self) -> bool {
        match &self.inner {
            Some(b) => b.is_end_stream(),
            None => true,
        }
    }

    fn size_hint(&self) -> hyper::body::SizeHint {
        match &self.inner {
            Some(b) => b.size_hint(),
            None => hyper::body::SizeHint::with_exact(0),
        }
    }
}

#[derive(Clone, Debug)]
pub struct DualGatewayConfig {
    pub listen_port: u16,
    pub upstream_port: u16,
    pub tls_config: Option<TlsConfig>,
    pub proxy_secret: String,
}

pub struct DualGatewayHandle {
    bound_port: u16,
    ipv6_enabled: bool,
    watch_tx: Option<watch::Sender<bool>>,
    join_handles: Vec<tokio::task::JoinHandle<()>>,
}

impl DualGatewayHandle {
    pub fn bound_port(&self) -> u16 {
        self.bound_port
    }

    pub fn ipv6_enabled(&self) -> bool {
        self.ipv6_enabled
    }

    pub async fn shutdown_and_wait(mut self) {
        if let Some(tx) = self.watch_tx.take() {
            let _ = tx.send(true);
        }
        let handles = std::mem::take(&mut self.join_handles);
        let _ = tokio::time::timeout(Duration::from_secs(2), async {
            for handle in handles {
                let _ = handle.await;
            }
        })
        .await;
    }
}

impl Drop for DualGatewayHandle {
    fn drop(&mut self) {
        if let Some(tx) = self.watch_tx.take() {
            let _ = tx.send(true);
        }
    }
}

fn normalize_remote_ip(ip: IpAddr) -> String {
    match ip {
        IpAddr::V4(v4) => v4.to_string(),
        IpAddr::V6(v6) => match v6.to_ipv4_mapped() {
            Some(v4) => v4.to_string(),
            None => v6.to_string(),
        },
    }
}

#[derive(Clone)]
struct GatewayRuntimeContext {
    upstream_addr: SocketAddr,
    tls_acceptor: Option<TlsAcceptor>,
    proxy_secret: Arc<String>,
    conn_semaphore: Arc<Semaphore>,
    upstream_pool: Arc<UpstreamPool>,
}

fn bind_ipv6_only_listener(port: u16) -> std::io::Result<TcpListener> {
    let addr = SocketAddr::new(Ipv6Addr::UNSPECIFIED.into(), port);
    let socket = Socket::new(Domain::IPV6, Type::STREAM, Some(Protocol::TCP))?;
    socket.set_only_v6(true)?;
    #[cfg(not(windows))]
    socket.set_reuse_address(true)?;
    socket.set_nonblocking(true)?;
    socket.bind(&addr.into())?;
    socket.listen(1024)?;
    let std_listener: std::net::TcpListener = socket.into();
    TcpListener::from_std(std_listener)
}

/// Starts the Rust dual-protocol (first-byte TLS/HTTP sniff) streaming gateway.
///
/// Binds IPv4 (`0.0.0.0:<port>`) first to reserve `bound_port`, then attempts IPv6-only
/// (`[::]:<port>`) on the same port when supported by the OS.
pub async fn start_dual_gateway(config: DualGatewayConfig) -> anyhow::Result<DualGatewayHandle> {
    let _ = rustls::crypto::ring::default_provider().install_default();

    let tls_acceptor = match config.tls_config.as_ref() {
        Some(tls) => Some(create_tls_config_no_client_auth(tls)?),
        None => None,
    };

    let v4_addr = SocketAddr::new(Ipv4Addr::UNSPECIFIED.into(), config.listen_port);
    let v4_listener = TcpListener::bind(v4_addr).await?;
    let bound_port = v4_listener.local_addr()?.port();

    let v6_listener = match bind_ipv6_only_listener(bound_port) {
        Ok(l) => Some(l),
        Err(err) => {
            tracing::warn!("DualGateway IPv6 listener unavailable on [::]:{}: {}", bound_port, err);
            None
        }
    };
    let ipv6_enabled = v6_listener.is_some();

    let ctx = GatewayRuntimeContext {
        upstream_addr: SocketAddr::new(Ipv4Addr::LOCALHOST.into(), config.upstream_port),
        tls_acceptor,
        proxy_secret: Arc::new(config.proxy_secret),
        conn_semaphore: Arc::new(Semaphore::new(MAX_CONCURRENT_CONNECTIONS)),
        upstream_pool: Arc::new(UpstreamPool::new()),
    };

    let (watch_tx, watch_rx) = watch::channel(false);

    let mut join_handles = Vec::with_capacity(2);
    join_handles.push(spawn_accept_loop(v4_listener, ctx.clone(), watch_rx.clone()));
    if let Some(v6) = v6_listener {
        join_handles.push(spawn_accept_loop(v6, ctx, watch_rx));
    }

    Ok(DualGatewayHandle {
        bound_port,
        ipv6_enabled,
        watch_tx: Some(watch_tx),
        join_handles,
    })
}

fn create_tls_config_no_client_auth(tls_config: &TlsConfig) -> anyhow::Result<TlsAcceptor> {
    use rustls::pki_types::pem::PemObject;
    use rustls::pki_types::{CertificateDer, PrivateKeyDer};

    let certs = CertificateDer::pem_slice_iter(tls_config.cert.as_bytes())
        .collect::<Result<Vec<_>, _>>()?;
    if certs.is_empty() {
        anyhow::bail!("No certificates found in TLS PEM chain");
    }
    let key = PrivateKeyDer::from_pem_slice(tls_config.private_key.as_bytes())?;
    let mut server_config = rustls::ServerConfig::builder()
        .with_no_client_auth()
        .with_single_cert(certs, key)?;
    server_config.alpn_protocols = vec![b"h2".to_vec(), b"http/1.1".to_vec()];
    Ok(TlsAcceptor::from(Arc::new(server_config)))
}

fn spawn_accept_loop(
    listener: TcpListener,
    ctx: GatewayRuntimeContext,
    mut shutdown_rx: watch::Receiver<bool>,
) -> tokio::task::JoinHandle<()> {
    tokio::spawn(async move {
        loop {
            tokio::select! {
                _ = shutdown_rx.changed() => {
                    if *shutdown_rx.borrow() {
                        break;
                    }
                }
                accept_res = listener.accept() => {
                    match accept_res {
                        Ok((stream, remote_addr)) => {
                            let Ok(permit) = ctx.conn_semaphore.clone().try_acquire_owned() else {
                                tracing::warn!("DualGateway max concurrent connections ({}) reached; dropping {}", MAX_CONCURRENT_CONNECTIONS, remote_addr);
                                drop(stream);
                                continue;
                            };
                            let conn_ctx = ctx.clone();
                            let conn_shutdown = shutdown_rx.clone();
                            tokio::spawn(async move {
                                handle_connection(stream, remote_addr, conn_ctx, conn_shutdown, permit).await;
                            });
                        }
                        Err(err) => {
                            tracing::warn!("DualGateway accept error: {}", err);
                            tokio::time::sleep(Duration::from_millis(20)).await;
                        }
                    }
                }
            }
        }
    })
}

async fn handle_connection(
    tcp_stream: TcpStream,
    remote_addr: SocketAddr,
    ctx: GatewayRuntimeContext,
    mut shutdown_rx: watch::Receiver<bool>,
    _permit: OwnedSemaphorePermit,
) {
    let _ = tcp_stream.set_nodelay(true);
    let mut first = [0u8; 1];
    let peek_res = tokio::time::timeout(PEEK_TIMEOUT, tcp_stream.peek(&mut first)).await;
    let is_tls_handshake = match peek_res {
        Ok(Ok(n)) if n >= 1 => first[0] == 0x16,
        _ => return,
    };

    let client_ip = normalize_remote_ip(remote_addr.ip());

    if is_tls_handshake {
        let Some(acceptor) = ctx.tls_acceptor.as_ref() else {
            return;
        };
        let tls_stream = tokio::select! {
            res = tokio::time::timeout(Duration::from_secs(10), acceptor.accept(tcp_stream)) => {
                match res {
                    Ok(Ok(s)) => s,
                    Ok(Err(err)) => {
                        tracing::debug!("DualGateway TLS handshake failed from {}: {}", client_ip, err);
                        return;
                    }
                    Err(_) => {
                        tracing::debug!("DualGateway TLS handshake timed out from {}", client_ip);
                        return;
                    }
                }
            }
            _ = shutdown_rx.changed() => {
                return;
            }
        };

        let service = hyper::service::service_fn(move |req| {
            proxy_request(
                req,
                ctx.upstream_addr,
                client_ip.clone(),
                "https",
                ctx.proxy_secret.clone(),
                ctx.upstream_pool.clone(),
            )
        });
        let mut builder = auto::Builder::new(TokioExecutor::new());
        builder
            .http1()
            .timer(TokioTimer::new())
            .header_read_timeout(HEADER_READ_TIMEOUT)
            .keep_alive(true);
        builder
            .http2()
            .timer(TokioTimer::new())
            .initial_stream_window_size(2 * 1024 * 1024)
            .initial_connection_window_size(8 * 1024 * 1024)
            .max_concurrent_streams(128);
        let conn = builder.serve_connection(TokioIo::new(tls_stream), service);
        tokio::select! {
            res = conn => {
                if let Err(err) = res {
                    tracing::debug!("DualGateway HTTPS conn ended: {}", err);
                }
            }
            _ = shutdown_rx.changed() => {}
        }
    } else {
        let service = hyper::service::service_fn(move |req| {
            proxy_request(
                req,
                ctx.upstream_addr,
                client_ip.clone(),
                "http",
                ctx.proxy_secret.clone(),
                ctx.upstream_pool.clone(),
            )
        });
        let conn = http1::Builder::new()
            .timer(TokioTimer::new())
            .header_read_timeout(HEADER_READ_TIMEOUT)
            .keep_alive(true)
            .serve_connection(TokioIo::new(tcp_stream), service);
        tokio::select! {
            res = conn => {
                if let Err(err) = res {
                    tracing::debug!("DualGateway HTTP conn ended: {}", err);
                }
            }
            _ = shutdown_rx.changed() => {}
        }
    }
}

fn header_has_token(headers: &hyper::HeaderMap, name: &HeaderName, token: &str) -> bool {
    headers
        .get_all(name)
        .iter()
        .filter_map(|v| v.to_str().ok())
        .flat_map(|s| s.split(','))
        .any(|part| part.trim().eq_ignore_ascii_case(token))
}

fn strip_hop_by_hop_headers(headers: &mut hyper::HeaderMap) {
    headers.remove(hyper::header::CONNECTION);
    headers.remove(HeaderName::from_static("keep-alive"));
    headers.remove(HeaderName::from_static("proxy-connection"));
    headers.remove(hyper::header::TRANSFER_ENCODING);
    headers.remove(hyper::header::UPGRADE);
}

async fn proxy_request(
    mut req: Request<Incoming>,
    upstream_addr: SocketAddr,
    client_ip: String,
    client_proto: &'static str,
    proxy_secret: Arc<String>,
    upstream_pool: Arc<UpstreamPool>,
) -> Result<Response<BoxBody<Bytes, hyper::Error>>, hyper::Error> {
    let bad_gateway = || {
        Response::builder()
            .status(StatusCode::BAD_GATEWAY)
            .body(
                Empty::<Bytes>::new()
                    .map_err(|never| match never {})
                    .boxed(),
            )
            .unwrap()
    };

    let req_close = header_has_token(req.headers(), &hyper::header::CONNECTION, "close");

    let mut sender = match upstream_pool.pop_fresh().await {
        Some(pooled) => pooled,
        None => {
            let upstream_stream = match tokio::time::timeout(
                UPSTREAM_CONNECT_TIMEOUT,
                TcpStream::connect(upstream_addr),
            )
            .await
            {
                Ok(Ok(s)) => s,
                Ok(Err(err)) => {
                    tracing::warn!("DualGateway upstream connect failed ({}): {}", upstream_addr, err);
                    return Ok(bad_gateway());
                }
                Err(_) => {
                    tracing::warn!("DualGateway upstream connect timed out ({})", upstream_addr);
                    return Ok(bad_gateway());
                }
            };
            let _ = upstream_stream.set_nodelay(true);

            let (sender, conn) =
                match hyper::client::conn::http1::handshake(TokioIo::new(upstream_stream)).await {
                    Ok(pair) => pair,
                    Err(err) => {
                        tracing::warn!("DualGateway upstream handshake failed: {}", err);
                        return Ok(bad_gateway());
                    }
                };
            tokio::spawn(async move {
                if let Err(err) = conn.await {
                    tracing::debug!("DualGateway upstream conn closed: {}", err);
                }
            });
            sender
        }
    };

    // Normalize HTTP/2 downstream request (which may carry :authority / absolute-form URI
    // without a Host header) to HTTP/1.1 origin-form for the loopback upstream pool.
    if !req.headers().contains_key(hyper::header::HOST) {
        if let Some(authority) = req.uri().authority().cloned() {
            if let Ok(host_val) = HeaderValue::from_str(authority.as_str()) {
                req.headers_mut().insert(hyper::header::HOST, host_val);
            }
        }
    }
    if req.uri().scheme().is_some() || req.uri().authority().is_some() {
        let path_and_query = req
            .uri()
            .path_and_query()
            .map(|pq| pq.as_str())
            .unwrap_or("/");
        if let Ok(origin_uri) = path_and_query.parse::<hyper::Uri>() {
            *req.uri_mut() = origin_uri;
        }
    }
    *req.version_mut() = hyper::Version::HTTP_11;

    // Strip any untrusted spoofing headers from remote client before injecting verified headers.
    let headers = req.headers_mut();
    headers.remove(HEADER_PROXY_SECRET);
    headers.remove(HEADER_CLIENT_IP);
    headers.remove(HEADER_CLIENT_PROTO);

    if let Ok(val) = HeaderValue::from_str(&proxy_secret) {
        headers.insert(HeaderName::from_static(HEADER_PROXY_SECRET), val);
    }
    if let Ok(val) = HeaderValue::from_str(&client_ip) {
        headers.insert(HeaderName::from_static(HEADER_CLIENT_IP), val);
    }
    headers.insert(
        HeaderName::from_static(HEADER_CLIENT_PROTO),
        HeaderValue::from_static(client_proto),
    );

    match sender.send_request(req).await {
        Ok(mut resp) => {
            let resp_close = header_has_token(resp.headers(), &hyper::header::CONNECTION, "close");
            let is_sse = resp
                .headers()
                .get(hyper::header::CONTENT_TYPE)
                .and_then(|v| v.to_str().ok())
                .map(|v| v.to_ascii_lowercase().contains("text/event-stream"))
                .unwrap_or(false);
            let is_switching = resp.status() == StatusCode::SWITCHING_PROTOCOLS;
            let can_reuse = !req_close && !resp_close && !is_sse && !is_switching;

            if !is_switching {
                strip_hop_by_hop_headers(resp.headers_mut());
            }

            if can_reuse {
                let (parts, body) = resp.into_parts();
                let pooled_body = PoolReturnBody {
                    inner: Some(body),
                    sender: Some(sender),
                    pool: upstream_pool,
                    saw_error: false,
                };
                Ok(Response::from_parts(parts, pooled_body.boxed()))
            } else {
                Ok(resp.map(|b| b.boxed()))
            }
        }
        Err(err) => {
            tracing::warn!("DualGateway upstream request failed: {}", err);
            Ok(bad_gateway())
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use http_body_util::Full;
    use std::convert::Infallible;
    use std::error::Error as StdError;
    use std::pin::Pin;
    use std::task::{Context, Poll};
    use std::time::Instant;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::sync::{mpsc, oneshot, Notify};

    struct ChannelBody {
        rx: mpsc::Receiver<Bytes>,
    }

    impl hyper::body::Body for ChannelBody {
        type Data = Bytes;
        type Error = Infallible;

        fn poll_frame(
            mut self: Pin<&mut Self>,
            cx: &mut Context<'_>,
        ) -> Poll<Option<Result<hyper::body::Frame<Self::Data>, Self::Error>>> {
            match self.rx.poll_recv(cx) {
                Poll::Ready(Some(bytes)) => Poll::Ready(Some(Ok(hyper::body::Frame::data(bytes)))),
                Poll::Ready(None) => Poll::Ready(None),
                Poll::Pending => Poll::Pending,
            }
        }
    }

    fn is_permission_denied(err: &(dyn StdError + 'static)) -> bool {
        let mut cur: Option<&(dyn StdError + 'static)> = Some(err);
        while let Some(e) = cur {
            if let Some(io_err) = e.downcast_ref::<std::io::Error>() {
                if io_err.kind() == std::io::ErrorKind::PermissionDenied {
                    return true;
                }
            }
            cur = e.source();
        }
        false
    }

    const TEST_PRIVATE_KEY: &str = "-----BEGIN RSA PRIVATE KEY-----
MIIEogIBAAKCAQEAqeusikjBGJ/mqG+RYPyNaP2M6/YafR5bVcEr0NirDntRaSI8
SBVy6ezqGnpJJpez2rVcLfqPOZNW+yhiWmX/DFGAbKWNUjpAfEgQ0ySS3EKEfTGa
kpbBgVmSgnJKu0cuFHk3LRQXZc9USWRtfZu/HLwrxeTy0ynKBjqctkcJmyEOleSE
tWwx/sFUszI4j3QH7iAg+jJu07qCaBv1iOVoFLwtvtkHP4pIflPi4FR0nUn8VpTR
8j3h1Z/Ea6j2nW/CfatfhOiwrlOgjpd1CFtU5OoUk0OiHYgUTLRvOR0ebmKLJZp9
2x85h3ucuwzcNHXds6IrBsV7dcMeN9+nI2yYHwIDAQABAoIBAAYVzZEKN/gUyeLg
U/mAMeQ/qEtO/fXbH3Q7vcD18XJMUkcMldITCpF8DYozNOlv513+vrVa0sRCFYxb
DuKj4nVjedDqQNxf/60zu36EQconi60cGKgFRBrIxWlshGaejvTmvmYb4RahTShv
s0gbSsXRq1Oj9lo/ld+RO8l/U8W9Y2KlHc14VbAHCxlBd70Ngpw/hKzt7jVwUt2O
QMAgek5Ffbjoqk/GvwdYFtgLHLYKWNdaqt/dGCZcDWPNOv93Lb+XuI3orAcSr5T7
V2fseLMrrQfKr4dK+DSxvB/McAahSY+6sxpm972D1MYBoDM/yCK/jcdV4T83ofIl
tnavOyECgYEA077OpgXt798miVtybRgPv2cEZHnMZStHhNOO/3A2J0mnT5lCGT8M
FnB45LE7NxP5yXLi1/cBSazwF/W2TKu4g42y9X0lPzik6uM4F7AZLCwO6zd4etwa
NwKjCiPBGJkWBODQ2IeK6Gy9gnTAnGhzuPoTYEl2AH5REbM8btsRve8CgYEAzW8U
8sztt1cLWKwAsf66KZOjU03UoAhgofhXeyCDW4tLZ/l7F2cEfRaRkIx40TU1tNSy
R130DsiRmJ/7vSy00qaC7IZgFRnDXM8oWSvE31p3AiZEvMzh3cMl67u/TPFn/Zhr
iDE2fxTmNf9a860IbYeGqbOj11fFsSMNZIYf+NECgYACR/Ht8+5mQR8nJ6cJ6dJx
m2h+tJkxFdBFbAoEUm8i6TY2M050+yrkKv4CaK5cn4h3VReAgBaxdn13pJv8I3Vv
ZV1iK6D1F2Ufaqc2Ch2bTjYy7nwLxsc5hHvBJjV0UGHeV5WoX31tl45LE3rntHBa
s8b1qJTu2G2DJU0nXJDKXQKBgEhxvrpsp/u6d2baqRgb0vxscvEihjO1IJadpAPo
kEoNEhdldBHpozyVY9nMn6JvGDRfuUrPiAxakHV5HWY1yMJsM8lDDckDH9CvwPPJ
KpD1LviUFDNcMN5qPgomWCzDCL/2Kx2I9UXVUeWC2kkKIOm3HDbmAYYkDrQLv2JO
piGxAoGAfbhVHgMhroI64t64NaVpXiHy2bd36q7hLVm2+bTDpPphHwn4kIsFvVr3
uGPVsyoOa68s1eXnOnh5TzhTltsjyAYfiKo/7ZX6mHMctFlgt4njailDWOqHwj0c
Uy/QlsvXsOcN/Y99HULigND8C49F5Sz9Ih9G1DGLvd0BUUI/+qg=
-----END RSA PRIVATE KEY-----";

    const TEST_CERT: &str = "-----BEGIN CERTIFICATE-----
MIIDGTCCAgGgAwIBAgIBATANBgkqhkiG9w0BAQsFADBQMRcwFQYDVQQDEw5Mb2Nh
bFNlbmQgVXNlcjEJMAcGA1UEChMAMQkwBwYDVQQLEwAxCTAHBgNVBAcTADEJMAcG
A1UECBMAMQkwBwYDVQQGEwAwHhcNMjUwMjEwMDE1ODM3WhcNMzUwMjA4MDE1ODM3
WjBQMRcwFQYDVQQDEw5Mb2NhbFNlbmQgVXNlcjEJMAcGA1UEChMAMQkwBwYDVQQL
EwAxCTAHBgNVBAcTADEJMAcGA1UECBMAMQkwBwYDVQQGEwAwggEiMA0GCSqGSIb3
DQEBAQUAA4IBDwAwggEKAoIBAQCp66yKSMEYn+aob5Fg/I1o/Yzr9hp9HltVwSvQ
2KsOe1FpIjxIFXLp7Ooaekkml7PatVwt+o85k1b7KGJaZf8MUYBspY1SOkB8SBDT
JJLcQoR9MZqSlsGBWZKCckq7Ry4UeTctFBdlz1RJZG19m78cvCvF5PLTKcoGOpy2
RwmbIQ6V5IS1bDH+wVSzMjiPdAfuICD6Mm7TuoJoG/WI5WgUvC2+2Qc/ikh+U+Lg
VHSdSfxWlNHyPeHVn8RrqPadb8J9q1+E6LCuU6COl3UIW1Tk6hSTQ6IdiBRMtG85
HR5uYoslmn3bHzmHe5y7DNw0dd2zoisGxXt1wx4336cjbJgfAgMBAAEwDQYJKoZI
hvcNAQELBQADggEBAJ/bopM5NjK/Roi1bS+qAQ7EHeVNfLyPgAReyJESHsg3mBEE
FhP729KlHcNCvaAnmxEaUH2XZTmP3s0m9IVabHhdFEyIibMQ/Qpid/JIDsG2IRw7
oNJj8z0C7eDjC9eWR+wZ2d0nnyNpWghcqAqqZSBuNpJ9jDqmg4LzdNXZUvh9e1Cq
qizxa3CQEHRYqdL/hA1N6eq7GkeiIeP+cbvWGmcSf8SS/ORMKvvDGzkGs2mFZnY/
DZmiOOqkzvgZOgOVQ2vFuJIXyZ/tY0ez35dtQYLhKRljlXjckA/PFuTJDa2kq1Rv
qqsPsY3pRq93zkKNx1xRtURBiJEvA/Js2+hHWrU=
-----END CERTIFICATE-----";

    async fn start_mock_upstream(
        sse_gate: Arc<Notify>,
    ) -> (u16, oneshot::Sender<()>) {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let port = listener.local_addr().unwrap().port();
        let (tx, mut rx) = oneshot::channel::<()>();

        tokio::spawn(async move {
            loop {
                tokio::select! {
                    _ = &mut rx => break,
                    res = listener.accept() => {
                        let Ok((stream, _)) = res else { break };
                        let sse_gate = sse_gate.clone();
                        tokio::spawn(async move {
                            let svc = hyper::service::service_fn(move |req: Request<Incoming>| {
                                let sse_gate = sse_gate.clone();
                                async move {
                                    let path = req.uri().path().to_string();
                                    let secret = req.headers().get(HEADER_PROXY_SECRET).and_then(|v| v.to_str().ok()).unwrap_or("").to_string();
                                    let ip = req.headers().get(HEADER_CLIENT_IP).and_then(|v| v.to_str().ok()).unwrap_or("").to_string();
                                    let proto = req.headers().get(HEADER_CLIENT_PROTO).and_then(|v| v.to_str().ok()).unwrap_or("").to_string();

                                    if path == "/echo-headers" {
                                        let host = req.headers().get(hyper::header::HOST).and_then(|v| v.to_str().ok()).unwrap_or("").to_string();
                                        let has_authority = req.uri().authority().is_some();
                                        let is_http11 = req.version() == hyper::Version::HTTP_11;
                                        let body = serde_json::json!({
                                            "secret": secret,
                                            "ip": ip,
                                            "proto": proto,
                                            "host": host,
                                            "has_authority": has_authority,
                                            "is_http11": is_http11,
                                        }).to_string();
                                        let resp = Response::builder()
                                            .status(StatusCode::OK)
                                            .header("connection", "keep-alive")
                                            .header("keep-alive", "timeout=5")
                                            .header("proxy-connection", "keep-alive")
                                            .header("upgrade", "h2c")
                                            .body(
                                                Full::new(Bytes::from(body))
                                                    .map_err(|never| -> hyper::Error { match never {} })
                                                    .boxed(),
                                            )
                                            .unwrap();
                                        return Ok::<_, hyper::Error>(resp);
                                    }

                                    if path == "/sse" {
                                        let (tx, rx) = mpsc::channel::<Bytes>(4);
                                        tokio::spawn(async move {
                                            let _ = tx.send(Bytes::from_static(b"data: chunk1\n\n")).await;
                                            sse_gate.notified().await;
                                            let _ = tx.send(Bytes::from_static(b"data: chunk2\n\n")).await;
                                        });
                                        let resp = Response::builder()
                                            .status(StatusCode::OK)
                                            .header("content-type", "text/event-stream")
                                            .body(
                                                ChannelBody { rx }
                                                    .map_err(|never| -> hyper::Error { match never {} })
                                                    .boxed(),
                                            )
                                            .unwrap();
                                        return Ok(resp);
                                    }

                                    if path == "/upload-stream" {
                                        let mut body = req.into_body();
                                        let mut total = 0usize;
                                        while let Some(frame) = body.frame().await {
                                            if let Ok(frame) = frame {
                                                if let Some(data) = frame.data_ref() {
                                                    total += data.len();
                                                }
                                            }
                                        }
                                        let resp = Response::new(
                                            Full::new(Bytes::from(total.to_string()))
                                                .map_err(|never| -> hyper::Error { match never {} })
                                                .boxed(),
                                        );
                                        return Ok(resp);
                                    }

                                    Ok(Response::builder()
                                        .status(StatusCode::NOT_FOUND)
                                        .body(Empty::<Bytes>::new().map_err(|never| -> hyper::Error { match never {} }).boxed())
                                        .unwrap())
                                }
                            });
                            let _ = http1::Builder::new().serve_connection(TokioIo::new(stream), svc).await;
                        });
                    }
                }
            }
        });

        (port, tx)
    }

    #[tokio::test]
    async fn same_port_sniffs_https_and_http_strips_spoof_headers_and_streams_64mib_https() {
        let sse_gate = Arc::new(Notify::new());
        let (upstream_port, upstream_stop) = start_mock_upstream(sse_gate.clone()).await;
        let handle = start_dual_gateway(DualGatewayConfig {
            listen_port: 0,
            upstream_port,
            tls_config: Some(TlsConfig {
                cert: TEST_CERT.to_string(),
                private_key: TEST_PRIVATE_KEY.to_string(),
            }),
            proxy_secret: "secret-abc".to_string(),
        })
        .await
        .unwrap();
        let port = handle.bound_port();

        let http_client = reqwest::Client::builder()
            .no_proxy()
            .danger_accept_invalid_certs(true)
            .build()
            .unwrap();

        // 1. Plain HTTP on same port with spoofed headers -> stripped and replaced
        let plain_res: serde_json::Value = http_client
            .get(format!("http://127.0.0.1:{}/echo-headers", port))
            .header(HEADER_PROXY_SECRET, "evil")
            .header(HEADER_CLIENT_IP, "8.8.8.8")
            .header(HEADER_CLIENT_PROTO, "https")
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(plain_res["secret"], "secret-abc");
        assert_eq!(plain_res["ip"], "127.0.0.1");
        assert_eq!(plain_res["proto"], "http");

        // 1b. HTTP/1.1 keep-alive multi-request reuse over a single TCP connection
        {
            let mut stream = TcpStream::connect(format!("127.0.0.1:{}", port)).await.unwrap();
            let req_bytes = b"GET /echo-headers HTTP/1.1\r\nHost: localhost\r\nConnection: keep-alive\r\n\r\n";
            stream.write_all(req_bytes).await.unwrap();
            stream.write_all(req_bytes).await.unwrap();
            stream.write_all(b"GET /echo-headers HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n").await.unwrap();
            let mut raw_resp = Vec::new();
            stream.read_to_end(&mut raw_resp).await.unwrap();
            let text = String::from_utf8_lossy(&raw_resp);
            let ok_count = text.matches("200 OK").count();
            assert_eq!(ok_count, 3, "expected 3 keep-alive responses on one connection, got:\n{}", text);
        }

        // 1c. SSE incremental streaming check (chunk1 arrives before chunk2 is emitted)
        {
            let mut resp = http_client
                .get(format!("https://127.0.0.1:{}/sse", port))
                .send()
                .await
                .unwrap();
            assert_eq!(resp.status(), 200);
            let first = tokio::time::timeout(Duration::from_secs(2), resp.chunk())
                .await
                .expect("chunk1 timed out")
                .unwrap()
                .expect("missing chunk1");
            assert_eq!(std::str::from_utf8(&first).unwrap(), "data: chunk1\n\n");
            sse_gate.notify_one();
            let second = tokio::time::timeout(Duration::from_secs(2), resp.chunk())
                .await
                .expect("chunk2 timed out")
                .unwrap()
                .expect("missing chunk2");
            assert_eq!(std::str::from_utf8(&second).unwrap(), "data: chunk2\n\n");
        }

        // 2. HTTPS on the exact same port
        let tls_res: serde_json::Value = http_client
            .get(format!("https://127.0.0.1:{}/echo-headers", port))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(tls_res["secret"], "secret-abc");
        assert_eq!(tls_res["ip"], "127.0.0.1");
        assert_eq!(tls_res["proto"], "https");

        // 3. IPv6 loopback dual-stack check (skip only when Windows/OS policy returns PermissionDenied)
        if handle.ipv6_enabled() {
            match http_client
                .get(format!("https://[::1]:{}/echo-headers", port))
                .send()
                .await
            {
                Ok(resp) => {
                    let v6_res: serde_json::Value = resp.json().await.unwrap();
                    assert_eq!(v6_res["ip"], "::1");
                    assert_eq!(v6_res["proto"], "https");
                }
                Err(err) if is_permission_denied(&err) => {
                    println!("[WARN] IPv6 loopback skipped by OS PermissionDenied policy: {}", err);
                }
                Err(err) => {
                    panic!("IPv6 loopback request failed unexpectedly: {:?}", err);
                }
            }
        }

        // 4. 64 MiB HTTPS streaming throughput benchmark through tokio-rustls gateway
        const TOTAL_BYTES: usize = 64 * 1024 * 1024;
        let payload = Bytes::from(vec![0x5Au8; TOTAL_BYTES]);
        let start = Instant::now();
        let upload_res = http_client
            .post(format!("https://127.0.0.1:{}/upload-stream", port))
            .body(payload)
            .send()
            .await
            .unwrap()
            .text()
            .await
            .unwrap();
        let elapsed_ms = start.elapsed().as_millis().max(1);
        let mib_s = (TOTAL_BYTES as f64 / (1024.0 * 1024.0)) / (elapsed_ms as f64 / 1000.0);
        println!(
            "[RUST GATEWAY PERF] 64 MiB HTTPS upload via tokio-rustls proxy: {} ms => {:.1} MiB/s",
            elapsed_ms, mib_s
        );
        assert_eq!(upload_res, TOTAL_BYTES.to_string());

        // 5. Shutdown drains listeners and allows immediate zero-delay rebind on exact same port
        handle.shutdown_and_wait().await;
        let post_res = http_client
            .get(format!("http://127.0.0.1:{}/echo-headers", port))
            .send()
            .await;
        assert!(post_res.is_err());

        let rebound_handle = start_dual_gateway(DualGatewayConfig {
            listen_port: port,
            upstream_port,
            tls_config: None,
            proxy_secret: "secret-rebind".to_string(),
        })
        .await
        .expect("immediate zero-delay rebind on same port should succeed");
        assert_eq!(rebound_handle.bound_port(), port);
        rebound_handle.shutdown_and_wait().await;

        let _ = upstream_stop.send(());
    }

    #[tokio::test]
    async fn upstream_keepalive_pool_reuses_loopback_connection() {
        use std::sync::atomic::{AtomicUsize, Ordering};

        let accept_count = Arc::new(AtomicUsize::new(0));
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let upstream_port = listener.local_addr().unwrap().port();
        let (stop_tx, mut stop_rx) = oneshot::channel::<()>();

        let counter_clone = accept_count.clone();
        tokio::spawn(async move {
            loop {
                tokio::select! {
                    _ = &mut stop_rx => break,
                    res = listener.accept() => {
                        let Ok((stream, _)) = res else { break };
                        counter_clone.fetch_add(1, Ordering::SeqCst);
                        tokio::spawn(async move {
                            let svc = hyper::service::service_fn(|_req: Request<Incoming>| async move {
                                Ok::<_, hyper::Error>(Response::new(
                                    Full::new(Bytes::from_static(b"ok"))
                                        .map_err(|never| -> hyper::Error { match never {} })
                                        .boxed(),
                                ))
                            });
                            let _ = http1::Builder::new()
                                .keep_alive(true)
                                .serve_connection(TokioIo::new(stream), svc)
                                .await;
                        });
                    }
                }
            }
        });

        let handle = start_dual_gateway(DualGatewayConfig {
            listen_port: 0,
            upstream_port,
            tls_config: None,
            proxy_secret: "pool-secret".to_string(),
        })
        .await
        .unwrap();
        let port = handle.bound_port();

        let client = reqwest::Client::builder().no_proxy().build().unwrap();
        for _ in 0..5 {
            let text = client
                .get(format!("http://127.0.0.1:{}/ping", port))
                .send()
                .await
                .unwrap()
                .text()
                .await
                .unwrap();
            assert_eq!(text, "ok");
        }

        assert_eq!(
            accept_count.load(Ordering::SeqCst),
            1,
            "expected all 5 sequential proxied requests to reuse a single pooled upstream connection"
        );

        handle.shutdown_and_wait().await;
        let _ = stop_tx.send(());
    }

    #[tokio::test]
    async fn tls_negotiates_alpn_h2_strips_hop_by_hop_and_multiplexes_alongside_http1() {
        let sse_gate = Arc::new(Notify::new());
        let (upstream_port, upstream_stop) = start_mock_upstream(sse_gate).await;
        let handle = start_dual_gateway(DualGatewayConfig {
            listen_port: 0,
            upstream_port,
            tls_config: Some(TlsConfig {
                cert: TEST_CERT.to_string(),
                private_key: TEST_PRIVATE_KEY.to_string(),
            }),
            proxy_secret: "h2-secret".to_string(),
        })
        .await
        .unwrap();
        let port = handle.bound_port();

        let client = reqwest::Client::builder()
            .no_proxy()
            .danger_accept_invalid_certs(true)
            .build()
            .unwrap();

        // 1. Concurrent multiplexed HTTP/2 requests over TLS (GET + streaming POST)
        let mut tasks = Vec::new();
        for i in 0..6 {
            let cli = client.clone();
            tasks.push(tokio::spawn(async move {
                if i % 2 == 0 {
                    let resp = cli
                        .get(format!("https://127.0.0.1:{}/echo-headers", port))
                        .send()
                        .await
                        .unwrap();
                    assert_eq!(resp.version(), reqwest::Version::HTTP_2);
                    for forbidden in ["connection", "keep-alive", "proxy-connection", "transfer-encoding", "upgrade"] {
                        assert!(
                            resp.headers().get(forbidden).is_none(),
                            "HTTP/2 response must not contain forbidden header '{}'",
                            forbidden
                        );
                    }
                    let json: serde_json::Value = resp.json().await.unwrap();
                    assert_eq!(json["secret"], "h2-secret");
                    assert_eq!(json["proto"], "https");
                    assert_eq!(json["is_http11"], true);
                    assert_eq!(json["has_authority"], false);
                    assert!(!json["host"].as_str().unwrap_or("").is_empty());
                } else {
                    let payload = Bytes::from(vec![0x42u8; 256 * 1024]);
                    let expected_len = payload.len().to_string();
                    let resp = cli
                        .post(format!("https://127.0.0.1:{}/upload-stream", port))
                        .body(payload)
                        .send()
                        .await
                        .unwrap();
                    assert_eq!(resp.version(), reqwest::Version::HTTP_2);
                    assert_eq!(resp.text().await.unwrap(), expected_len);
                }
            }));
        }
        for t in tasks {
            t.await.unwrap();
        }

        // 2. Plain HTTP/1.1 still works on the exact same port
        let plain_resp = client
            .get(format!("http://127.0.0.1:{}/echo-headers", port))
            .send()
            .await
            .unwrap();
        assert_eq!(plain_resp.version(), reqwest::Version::HTTP_11);
        let plain_json: serde_json::Value = plain_resp.json().await.unwrap();
        assert_eq!(plain_json["proto"], "http");
        assert_eq!(plain_json["secret"], "h2-secret");

        handle.shutdown_and_wait().await;
        let _ = upstream_stop.send(());
    }
}
