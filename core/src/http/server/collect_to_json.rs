use crate::http::server::error::AppError;
use http_body_util::{BodyExt, Limited};
use hyper::body::Incoming;
use serde::de::DeserializeOwned;

const MAX_JSON_BODY_BYTES: usize = 16 * 1024 * 1024; // 16 MiB ceiling

pub(crate) trait CollectToJson {
    async fn collect_to_json<T: DeserializeOwned>(self) -> Result<T, AppError>;
}

impl CollectToJson for Incoming {
    async fn collect_to_json<T: DeserializeOwned>(self) -> Result<T, AppError> {
        let collected = Limited::new(self, MAX_JSON_BODY_BYTES)
            .collect()
            .await
            .map_err(|err| AppError::BadRequest(format!("Failed to read request body: {err}")))?;
        let bytes = collected.to_bytes();
        serde_json::from_slice::<T>(&bytes).map_err(|err| {
            tracing::warn!("Failed to parse JSON body: {err:#}");
            AppError::BadRequest("Invalid JSON body".to_string())
        })
    }
}
