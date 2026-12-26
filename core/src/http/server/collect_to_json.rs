use crate::http::server::error::AppError;
use bytes::Bytes;
use http_body_util::{BodyExt, LengthLimitError, Limited};
use hyper::body::{Body, Incoming};
use serde::de::DeserializeOwned;

const MAX_JSON_BODY_BYTES: usize = 16 * 1024 * 1024; // 16 MiB ceiling
pub(crate) const MAX_SMALL_JSON_BODY_BYTES: usize = 64 * 1024; // 64 KiB for control/register endpoints

pub(crate) trait CollectToJson {
    async fn collect_to_json<T: DeserializeOwned>(self) -> Result<T, AppError>;
    async fn collect_to_json_with_limit<T: DeserializeOwned>(
        self,
        max_bytes: usize,
    ) -> Result<T, AppError>;
}

async fn collect_body_to_json<B, T>(body: B, max_bytes: usize) -> Result<T, AppError>
where
    B: Body<Data = Bytes>,
    B::Error: std::error::Error + Send + Sync + 'static,
    T: DeserializeOwned,
{
    let collected = Limited::new(body, max_bytes)
        .collect()
        .await
        .map_err(|err| {
            if err.downcast_ref::<LengthLimitError>().is_some() {
                AppError::PayloadTooLarge(format!(
                    "Request body exceeds maximum size of {max_bytes} bytes"
                ))
            } else {
                AppError::BadRequest(format!("Failed to read request body: {err}"))
            }
        })?;
    let bytes = collected.to_bytes();
    serde_json::from_slice::<T>(&bytes).map_err(|err| {
        tracing::warn!("Failed to parse JSON body: {err:#}");
        AppError::BadRequest("Invalid JSON body".to_string())
    })
}

impl CollectToJson for Incoming {
    async fn collect_to_json<T: DeserializeOwned>(self) -> Result<T, AppError> {
        self.collect_to_json_with_limit(MAX_JSON_BODY_BYTES).await
    }

    async fn collect_to_json_with_limit<T: DeserializeOwned>(
        self,
        max_bytes: usize,
    ) -> Result<T, AppError> {
        collect_body_to_json(self, max_bytes).await
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use http_body_util::Full;
    use hyper::StatusCode;

    #[tokio::test]
    async fn oversized_json_body_returns_413_payload_too_large() {
        let body = Full::new(Bytes::from(vec![b'x'; 128]));
        let err = collect_body_to_json::<_, serde_json::Value>(body, 32)
            .await
            .unwrap_err();
        assert!(matches!(err, AppError::PayloadTooLarge(_)));
        assert_eq!(err.to_response().status(), StatusCode::PAYLOAD_TOO_LARGE);
    }
}
