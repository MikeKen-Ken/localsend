use localsend::http::server::dual_gateway::{
    start_dual_gateway, DualGatewayConfig, DualGatewayHandle,
};
use localsend::http::server::TlsConfig;
use std::collections::HashMap;
use std::ffi::{c_char, CStr};
use std::sync::atomic::{AtomicI64, Ordering};
use std::sync::{LazyLock, Mutex};
use tokio::runtime::Runtime;

static GATEWAY_RUNTIME: LazyLock<Option<Runtime>> = LazyLock::new(|| {
    tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .thread_name("pulsedrop-gw")
        .build()
        .ok()
});

static GATEWAY_HANDLES: LazyLock<Mutex<HashMap<i64, DualGatewayHandle>>> =
    LazyLock::new(|| Mutex::new(HashMap::new()));

static NEXT_HANDLE_ID: AtomicI64 = AtomicI64::new(1);

unsafe fn cstr_to_string(ptr: *const c_char) -> Option<String> {
    if ptr.is_null() {
        return None;
    }
    unsafe { CStr::from_ptr(ptr) }.to_str().ok().map(|s| s.to_owned())
}

/// Starts the Rust dual-protocol gateway on `listen_port` forwarding to `127.0.0.1:upstream_port`.
///
/// Returns positive handle ID (> 0) on success, or negative error code on failure.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pulsedrop_gateway_start(
    listen_port: u16,
    upstream_port: u16,
    cert_pem: *const c_char,
    key_pem: *const c_char,
    proxy_secret: *const c_char,
    enable_tls: u8,
    out_bound_port: *mut u16,
) -> i64 {
    let Some(rt) = GATEWAY_RUNTIME.as_ref() else {
        return -1;
    };
    let Some(secret) = (unsafe { cstr_to_string(proxy_secret) }) else {
        return -2;
    };

    let tls_config = if enable_tls != 0 {
        let Some(cert) = (unsafe { cstr_to_string(cert_pem) }) else {
            return -3;
        };
        let Some(private_key) = (unsafe { cstr_to_string(key_pem) }) else {
            return -4;
        };
        Some(TlsConfig { cert, private_key })
    } else {
        None
    };

    let config = DualGatewayConfig {
        listen_port,
        upstream_port,
        tls_config,
        proxy_secret: secret,
    };

    let handle = match rt.block_on(start_dual_gateway(config)) {
        Ok(h) => h,
        Err(err) => {
            tracing::warn!("pulsedrop_gateway_start failed: {err:#}");
            return -5;
        }
    };

    if !out_bound_port.is_null() {
        unsafe {
            *out_bound_port = handle.bound_port();
        }
    }

    let id = NEXT_HANDLE_ID.fetch_add(1, Ordering::Relaxed);
    if let Ok(mut guard) = GATEWAY_HANDLES.lock() {
        guard.insert(id, handle);
        id
    } else {
        rt.block_on(handle.shutdown_and_wait());
        -6
    }
}

/// Stops and releases a running Rust dual-protocol gateway by handle ID.
#[unsafe(no_mangle)]
pub extern "C" fn pulsedrop_gateway_stop(handle_id: i64) -> i32 {
    if handle_id <= 0 {
        return -1;
    }
    let handle = GATEWAY_HANDLES
        .lock()
        .ok()
        .and_then(|mut guard| guard.remove(&handle_id));
    match handle {
        Some(h) => {
            if let Some(rt) = GATEWAY_RUNTIME.as_ref() {
                rt.block_on(h.shutdown_and_wait());
            } else {
                drop(h);
            }
            0
        }
        None => -2,
    }
}

/// Returns `1` if the gateway handle bound an IPv6 listener, `0` if IPv4-only,
/// or a negative code if the handle is invalid / not found.
#[unsafe(no_mangle)]
pub extern "C" fn pulsedrop_gateway_ipv6_enabled(handle_id: i64) -> i32 {
    if handle_id <= 0 {
        return -1;
    }
    GATEWAY_HANDLES
        .lock()
        .ok()
        .and_then(|guard| guard.get(&handle_id).map(|h| if h.ipv6_enabled() { 1 } else { 0 }))
        .unwrap_or(-2)
}
