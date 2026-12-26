use bytes::Bytes;
use tokio::sync::mpsc;

/// Converts a stream of Bytes into a stream of Vec<u8> without extra copy on flush.
/// Also buffers incoming data to reduce the number of messages sent to the receiver.
pub(crate) async fn buffer_receiver(
    mut rx_input: mpsc::Receiver<Bytes>,
) -> mpsc::Receiver<Vec<u8>> {
    const BUFFER_SIZE: usize = 1024 * 1024; // 1 MB
    let mut buffer = Vec::with_capacity(BUFFER_SIZE);

    let (tx, rx) = mpsc::channel(1);

    tokio::spawn(async move {
        while let Some(data) = rx_input.recv().await {
            buffer.extend_from_slice(&data);

            if buffer.len() >= BUFFER_SIZE {
                let out = std::mem::replace(&mut buffer, Vec::with_capacity(BUFFER_SIZE));
                tx.send(out).await?;
            }
        }

        if !buffer.is_empty() {
            tx.send(buffer).await?;
        }

        Ok::<(), anyhow::Error>(())
    });

    rx
}
