use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct FileDto {
    pub id: String,
    pub file_name: String,
    pub size: u64,
    pub file_type: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub sha256: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub preview: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub metadata: Option<FileMetadata>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct FileDtoWire {
    id: String,
    file_name: String,
    size: u64,
    file_type: String,
    sha256: Option<String>,
    hash: Option<String>,
    preview: Option<String>,
    metadata: Option<FileMetadata>,
}

impl<'de> Deserialize<'de> for FileDto {
    fn deserialize<D>(deserializer: D) -> Result<Self, D::Error>
    where
        D: serde::Deserializer<'de>,
    {
        let wire = FileDtoWire::deserialize(deserializer)?;
        let sha256 = match (wire.sha256, wire.hash) {
            (Some(a), Some(b)) if a != b => {
                return Err(serde::de::Error::custom(
                    "conflicting 'sha256' and 'hash' fields",
                ));
            }
            (sha, hash) => sha.or(hash),
        };
        Ok(Self {
            id: wire.id,
            file_name: wire.file_name,
            size: wire.size,
            file_type: wire.file_type,
            sha256,
            preview: wire.preview,
            metadata: wire.metadata,
        })
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FileMetadata {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub modified: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub accessed: Option<String>,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_file_dto_deserialize_sha256() {
        let json = r#"{
            "id": "1",
            "fileName": "a.bin",
            "size": 10,
            "fileType": "application/octet-stream",
            "sha256": "abc123"
        }"#;
        let dto: FileDto = serde_json::from_str(json).unwrap();
        assert_eq!(dto.sha256.as_deref(), Some("abc123"));
    }

    #[test]
    fn test_file_dto_deserialize_hash_alias() {
        let json = r#"{
            "id": "1",
            "fileName": "a.bin",
            "size": 10,
            "fileType": "application/octet-stream",
            "hash": "legacy456"
        }"#;
        let dto: FileDto = serde_json::from_str(json).unwrap();
        assert_eq!(dto.sha256.as_deref(), Some("legacy456"));
    }

    #[test]
    fn test_file_dto_deserialize_both_hash_and_sha256_equal() {
        let json = r#"{
            "id": "1",
            "fileName": "a.bin",
            "size": 10,
            "fileType": "application/octet-stream",
            "hash": "same789",
            "sha256": "same789"
        }"#;
        let dto: FileDto = serde_json::from_str(json).unwrap();
        assert_eq!(dto.sha256.as_deref(), Some("same789"));
    }

    #[test]
    fn test_file_dto_deserialize_both_hash_and_sha256_conflict() {
        let json = r#"{
            "id": "1",
            "fileName": "a.bin",
            "size": 10,
            "fileType": "application/octet-stream",
            "hash": "legacy456",
            "sha256": "different789"
        }"#;
        let err = serde_json::from_str::<FileDto>(json).unwrap_err();
        assert!(err.to_string().contains("conflicting 'sha256' and 'hash' fields"));
    }

    #[test]
    fn test_file_dto_serialize_sha256_key() {
        let with_hash = FileDto {
            id: "1".to_string(),
            file_name: "a.bin".to_string(),
            size: 10,
            file_type: "application/octet-stream".to_string(),
            sha256: Some("abc123".to_string()),
            preview: None,
            metadata: None,
        };
        let value = serde_json::to_value(&with_hash).unwrap();
        assert_eq!(value.get("sha256").and_then(|v| v.as_str()), Some("abc123"));
        assert!(value.get("hash").is_none());

        let without_hash = FileDto {
            sha256: None,
            ..with_hash
        };
        let value_none = serde_json::to_value(&without_hash).unwrap();
        assert!(value_none.get("sha256").is_none());
        assert!(value_none.get("hash").is_none());
    }
}
