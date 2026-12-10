//! Reads `.upstream-ref`, `patches/series`, and `engine/.git/karto-stamp` directly from Rust,
//! computing the exact same SHA-256 stamp key as `tools/engine.py stamp-key` and Swift `EngineLayout`.

use crate::brand::{ENGINE_DIR_NAME, ENGINE_STAMP_FILENAME, UPSTREAM_PIN_FILENAME};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;
use std::fs;
use std::path::Path;
use thiserror::Error;

#[derive(Debug, Error, Clone, PartialEq, Eq)]
pub enum EngineLayoutError {
    #[error("Invalid .upstream-ref commit SHA: '{0}'.")]
    InvalidPin(String),
    #[error("Patch listed in patches/series is missing: 'patches/{0}'.")]
    MissingPatch(String),
    #[error("I/O error reading engine metadata: {0}")]
    Io(String),
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(tag = "kind", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum EngineSyncState {
    UpToDate {
        pin: String,
        key: String,
        patch_count: usize,
        summary: String,
    },
    MissingEngine {
        pin: String,
        expected_key: String,
        patch_count: usize,
        summary: String,
    },
    MissingStamp {
        pin: String,
        expected_key: String,
        summary: String,
    },
    PinMoved {
        expected: String,
        actual: String,
        summary: String,
    },
    PatchesChanged {
        pin: String,
        expected_key: String,
        actual_key: String,
        summary: String,
    },
    InvalidRepository {
        reason: String,
        summary: String,
    },
}

impl EngineSyncState {
    pub fn is_ready(&self) -> bool {
        matches!(self, Self::UpToDate { .. })
    }

    pub fn summary(&self) -> &str {
        match self {
            Self::UpToDate { summary, .. }
            | Self::MissingEngine { summary, .. }
            | Self::MissingStamp { summary, .. }
            | Self::PinMoved { summary, .. }
            | Self::PatchesChanged { summary, .. }
            | Self::InvalidRepository { summary, .. } => summary,
        }
    }
}

pub fn read_pin(repo_root: &Path) -> Result<String, EngineLayoutError> {
    let raw = fs::read_to_string(repo_root.join(UPSTREAM_PIN_FILENAME))
        .map_err(|e| EngineLayoutError::Io(e.to_string()))?;
    let trimmed = raw.trim();
    if trimmed.len() == 40
        && trimmed
            .bytes()
            .all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'))
    {
        Ok(trimmed.to_string())
    } else {
        Err(EngineLayoutError::InvalidPin(trimmed.to_string()))
    }
}

pub fn read_series(repo_root: &Path) -> Result<Vec<String>, EngineLayoutError> {
    let path = repo_root.join("patches").join("series");
    if !path.is_file() {
        return Ok(Vec::new());
    }
    let text = fs::read_to_string(path).map_err(|e| EngineLayoutError::Io(e.to_string()))?;
    Ok(text
        .lines()
        .filter_map(|raw| {
            let stripped = raw.split('#').next().unwrap_or("").trim();
            if stripped.is_empty() {
                None
            } else {
                Some(stripped.to_string())
            }
        })
        .collect())
}

/// Computes the exact SHA-256 stamp key mirrored by `tools/engine.py stamp-key` and Swift `EngineLayout`.
pub fn stamp_key(repo_root: &Path) -> Result<String, EngineLayoutError> {
    let pin = read_pin(repo_root)?;
    let series = read_series(repo_root)?;
    let mut hasher = Sha256::new();
    hasher.update(format!("pin {pin}\n").as_bytes());

    let patches_dir = repo_root.join("patches");
    for rel in &series {
        let patch_path = patches_dir.join(rel);
        if !patch_path.is_file() {
            return Err(EngineLayoutError::MissingPatch(rel.clone()));
        }
        let raw = fs::read(&patch_path).map_err(|e| EngineLayoutError::Io(e.to_string()))?;
        let normalized = normalize_lf(&raw);
        let patch_digest = sha256_hex(&normalized);
        hasher.update(format!("patch {rel}\n{patch_digest}\n").as_bytes());
    }
    Ok(hex_lower(&hasher.finalize()))
}

pub fn read_stamp(repo_root: &Path) -> Option<BTreeMap<String, String>> {
    let stamp_path = repo_root
        .join(ENGINE_DIR_NAME)
        .join(".git")
        .join(ENGINE_STAMP_FILENAME);
    let text = fs::read_to_string(stamp_path).ok()?;
    let mut out = BTreeMap::new();
    for line in text.lines() {
        if let Some((k, v)) = line.split_once(' ') {
            out.insert(k.to_string(), v.to_string());
        }
    }
    Some(out)
}

pub fn inspect(repo_root: &Path) -> EngineSyncState {
    let pin = match read_pin(repo_root) {
        Ok(p) => p,
        Err(err) => {
            let reason = err.to_string();
            return EngineSyncState::InvalidRepository {
                summary: format!("仓库状态异常：{reason}"),
                reason,
            };
        }
    };
    let series = match read_series(repo_root) {
        Ok(s) => s,
        Err(err) => {
            let reason = err.to_string();
            return EngineSyncState::InvalidRepository {
                summary: format!("仓库状态异常：{reason}"),
                reason,
            };
        }
    };
    let expected_key = match stamp_key(repo_root) {
        Ok(k) => k,
        Err(err) => {
            let reason = err.to_string();
            return EngineSyncState::InvalidRepository {
                summary: format!("仓库状态异常：{reason}"),
                reason,
            };
        }
    };

    let engine_git = repo_root.join(ENGINE_DIR_NAME).join(".git");
    if !engine_git.exists() {
        return EngineSyncState::MissingEngine {
            summary: format!("尚未拉取引擎（目标提交 {}）", &pin[..12]),
            pin,
            expected_key,
            patch_count: series.len(),
        };
    }

    let Some(stamp) = read_stamp(repo_root).filter(|m| !m.is_empty()) else {
        return EngineSyncState::MissingStamp {
            summary: "引擎目录缺少 Karto 同步标记，请执行 python tools/engine.py sync".into(),
            pin,
            expected_key,
        };
    };

    let actual_pin = stamp.get("pin").cloned().unwrap_or_default();
    let actual_key = stamp.get("key").cloned().unwrap_or_default();
    if actual_pin != pin {
        let actual_short = &actual_pin[..actual_pin.len().min(12)];
        return EngineSyncState::PinMoved {
            summary: format!("上游锁版本已变更（{actual_short} → {}）", &pin[..12]),
            expected: pin,
            actual: actual_pin,
        };
    }
    if actual_key != expected_key {
        let actual_short = &actual_key[..actual_key.len().min(12)];
        return EngineSyncState::PatchesChanged {
            summary: format!("补丁队列已变更（{actual_short} → {}）", &expected_key[..12]),
            pin,
            expected_key,
            actual_key,
        };
    }
    let summary = if series.is_empty() {
        format!("引擎已同步（{}）", &pin[..12])
    } else {
        format!("引擎已同步（{} + {} 个补丁）", &pin[..12], series.len())
    };
    EngineSyncState::UpToDate {
        summary,
        pin,
        key: expected_key,
        patch_count: series.len(),
    }
}

fn normalize_lf(bytes: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'\r' && i + 1 < bytes.len() && bytes[i + 1] == b'\n' {
            out.push(b'\n');
            i += 2;
        } else {
            out.push(bytes[i]);
            i += 1;
        }
    }
    out
}

pub fn sha256_hex(bytes: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(bytes);
    hex_lower(&hasher.finalize())
}

fn hex_lower(digest: &[u8]) -> String {
    let mut out = String::with_capacity(digest.len() * 2);
    for b in digest {
        use std::fmt::Write;
        let _ = write!(&mut out, "{b:02x}");
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

    #[test]
    fn computes_exact_repo_stamp_key() {
        let repo_root = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
            .join("..");
        let key = stamp_key(&repo_root).expect("repo stamp key");
        assert_eq!(key.len(), 64);
        assert!(key.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f')));
        assert_eq!(key, stamp_key(&repo_root).expect("deterministic key"));
        let stamp_file = repo_root
            .join(ENGINE_DIR_NAME)
            .join(".git")
            .join(ENGINE_STAMP_FILENAME);
        if let Ok(raw) = fs::read_to_string(&stamp_file) {
            if let Some(stamped) = raw.lines().find_map(|l| l.strip_prefix("key=")) {
                assert_eq!(key, stamped.trim());
            }
        }
    }

    #[test]
    fn normalizes_crlf_before_hashing() {
        assert_eq!(normalize_lf(b"a\r\nb\r\nc"), b"a\nb\nc");
    }
}
