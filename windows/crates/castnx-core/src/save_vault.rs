//! Cross-platform pure-Rust ZIP Save Vault manager (`SaveCenterView` parity + W3 groundwork).
//!
//! Uses pure-Rust `zip` so archive preview, snapshot creation, and safe pre-restore rollback
//! work identically on Windows 11 x64 and macOS without external `zip`/`unzip` binaries.

use crate::brand;
use crate::classifier::extract_title_id;
use crate::paths::CastNXPaths;
use chrono::Utc;
use serde::{Deserialize, Serialize};
use std::fs::{self, File};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use thiserror::Error;
use zip::write::SimpleFileOptions;
use zip::{CompressionMethod, ZipArchive, ZipWriter};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SaveSnapshotOrigin {
    Windows,
    Phone,
    PreRestore,
    Manual,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SaveSnapshotRecord {
    pub file_path: String,
    pub file_name: String,
    pub origin: SaveSnapshotOrigin,
    pub size_bytes: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SaveArchivePreview {
    pub archive_path: String,
    pub file_name: String,
    pub archive_bytes: u64,
    pub detected_title_id: Option<String>,
    pub title_id_matches_target: bool,
    pub save_file_count: usize,
    pub uncompressed_bytes: u64,
    pub sample_entries: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SaveRestoreReport {
    pub restored_file_count: usize,
    pub pre_restore_backup_path: Option<String>,
    pub destination_dir: String,
    pub message: String,
}

#[derive(Debug, Error, Clone, PartialEq, Eq)]
pub enum SaveVaultError {
    #[error("无效的 TitleID：{0}")]
    InvalidTitleId(String),
    #[error("找不到存档包：{0}")]
    ArchiveNotFound(String),
    #[error("存档包无法读取或包含非法路径：{0}")]
    ArchiveInvalid(String),
    #[error("该存档包中未包含有效的游戏存档文件")]
    ArchiveEmpty,
    #[error("本地存档目录为空，请先运行游戏并存档")]
    SourceSaveEmpty,
    #[error("存档文件操作失败：{0}")]
    Io(String),
}

/// Inspects a ZIP save archive without extracting it, checking TitleID match and path safety.
pub fn preview_archive(
    archive_path: &Path,
    target_title_id: &str,
) -> Result<SaveArchivePreview, SaveVaultError> {
    let tid = brand::normalize_title_id(target_title_id)
        .map_err(|_| SaveVaultError::InvalidTitleId(target_title_id.into()))?;
    if !archive_path.is_file() {
        return Err(SaveVaultError::ArchiveNotFound(
            archive_path.to_string_lossy().to_string(),
        ));
    }
    let archive_bytes = fs::metadata(archive_path).map(|m| m.len()).unwrap_or(0);
    let file = File::open(archive_path)
        .map_err(|e| SaveVaultError::ArchiveInvalid(e.to_string()))?;
    let mut zip = ZipArchive::new(file)
        .map_err(|e| SaveVaultError::ArchiveInvalid(e.to_string()))?;

    let mut detected_tid: Option<String> = extract_title_id(
        archive_path
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or(""),
    );
    let mut save_file_count = 0usize;
    let mut uncompressed_bytes = 0u64;
    let mut sample_entries = Vec::new();

    for i in 0..zip.len() {
        let entry = zip
            .by_index(i)
            .map_err(|e| SaveVaultError::ArchiveInvalid(e.to_string()))?;
        let name = entry.name().to_string();
        if entry.is_dir() || name.ends_with('/') {
            continue;
        }
        validate_zip_entry_path(&name)?;
        if detected_tid.is_none() {
            detected_tid = extract_title_id(&name);
        }
        save_file_count += 1;
        uncompressed_bytes = uncompressed_bytes.saturating_add(entry.size());
        if sample_entries.len() < 12 {
            sample_entries.push(name);
        }
    }

    if save_file_count == 0 {
        return Err(SaveVaultError::ArchiveEmpty);
    }

    let matches = detected_tid.as_deref().is_none_or(|d| d == tid);
    Ok(SaveArchivePreview {
        archive_path: archive_path.to_string_lossy().to_string(),
        file_name: archive_path
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or("save.zip")
            .to_string(),
        archive_bytes,
        detected_title_id: detected_tid,
        title_id_matches_target: matches,
        save_file_count,
        uncompressed_bytes,
        sample_entries,
    })
}

/// Packs `source_save_dir` into a portable CastNX save ZIP with `saves/<TID>/...` entries.
pub fn pack_save_directory(
    source_save_dir: &Path,
    title_id: &str,
    dest_zip: &Path,
) -> Result<usize, SaveVaultError> {
    let tid = brand::normalize_title_id(title_id)
        .map_err(|_| SaveVaultError::InvalidTitleId(title_id.into()))?;
    let files = collect_files(source_save_dir)?;
    if files.is_empty() {
        return Err(SaveVaultError::SourceSaveEmpty);
    }
    if let Some(parent) = dest_zip.parent() {
        fs::create_dir_all(parent).map_err(|e| SaveVaultError::Io(e.to_string()))?;
    }

    let out_file = File::create(dest_zip).map_err(|e| SaveVaultError::Io(e.to_string()))?;
    let mut writer = ZipWriter::new(out_file);
    let opts = SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);

    for full in &files {
        let rel = full
            .strip_prefix(source_save_dir)
            .map_err(|e| SaveVaultError::Io(e.to_string()))?;
        let arc_name = format!(
            "saves/{tid}/{}",
            rel.to_string_lossy().replace('\\', "/")
        );
        writer
            .start_file(arc_name, opts)
            .map_err(|e| SaveVaultError::Io(e.to_string()))?;
        let mut f = File::open(full).map_err(|e| SaveVaultError::Io(e.to_string()))?;
        let mut buf = Vec::new();
        f.read_to_end(&mut buf)
            .map_err(|e| SaveVaultError::Io(e.to_string()))?;
        writer
            .write_all(&buf)
            .map_err(|e| SaveVaultError::Io(e.to_string()))?;
    }
    writer
        .finish()
        .map_err(|e| SaveVaultError::Io(e.to_string()))?;
    Ok(files.len())
}

/// Safely restores a ZIP archive into `destination_dir`, automatically writing a `pre-restore-*.zip`
/// rollback backup inside `paths.phone_backups_dir(title_id)` whenever existing saves exist.
pub fn restore_archive_with_rollback(
    paths: &CastNXPaths,
    title_id: &str,
    archive_path: &Path,
    destination_dir: &Path,
) -> Result<SaveRestoreReport, SaveVaultError> {
    let tid = brand::normalize_title_id(title_id)
        .map_err(|_| SaveVaultError::InvalidTitleId(title_id.into()))?;
    let _preview = preview_archive(archive_path, &tid)?;

    let mut pre_restore_backup_path = None;
    if destination_dir.is_dir() && !collect_files(destination_dir)?.is_empty() {
        let backups_dir = paths.phone_backups_dir(&tid).unwrap();
        let stamp = Utc::now().format("%Y%m%d-%H%M%S");
        let rollback_zip = backups_dir.join(format!("pre-restore-{tid}-{stamp}.zip"));
        pack_save_directory(destination_dir, &tid, &rollback_zip)?;
        pre_restore_backup_path = Some(rollback_zip.to_string_lossy().to_string());
    }

    fs::create_dir_all(destination_dir).map_err(|e| SaveVaultError::Io(e.to_string()))?;
    let file = File::open(archive_path)
        .map_err(|e| SaveVaultError::ArchiveInvalid(e.to_string()))?;
    let mut zip = ZipArchive::new(file)
        .map_err(|e| SaveVaultError::ArchiveInvalid(e.to_string()))?;

    let prefix_tid = format!("saves/{tid}/");
    let mut restored_count = 0usize;

    for i in 0..zip.len() {
        let mut entry = zip
            .by_index(i)
            .map_err(|e| SaveVaultError::ArchiveInvalid(e.to_string()))?;
        let raw_name = entry.name().replace('\\', "/");
        if entry.is_dir() || raw_name.ends_with('/') {
            continue;
        }
        validate_zip_entry_path(&raw_name)?;

        let rel = if let Some(stripped) = strip_prefix_case_insensitive(&raw_name, &prefix_tid) {
            stripped
        } else if let Some(stripped) = raw_name.strip_prefix("save/") {
            stripped
        } else {
            raw_name.as_str()
        };
        if rel.is_empty() {
            continue;
        }

        let target = destination_dir.join(rel);
        if let Some(parent) = target.parent() {
            fs::create_dir_all(parent).map_err(|e| SaveVaultError::Io(e.to_string()))?;
        }
        let mut buf = Vec::new();
        entry
            .read_to_end(&mut buf)
            .map_err(|e| SaveVaultError::Io(e.to_string()))?;
        fs::write(&target, &buf).map_err(|e| SaveVaultError::Io(e.to_string()))?;
        restored_count += 1;
    }

    Ok(SaveRestoreReport {
        restored_file_count: restored_count,
        pre_restore_backup_path,
        destination_dir: destination_dir.to_string_lossy().to_string(),
        message: format!("已安全恢复 {restored_count} 个存档文件"),
    })
}

pub fn list_snapshots(paths: &CastNXPaths, title_id: &str) -> Vec<SaveSnapshotRecord> {
    let Ok(dir) = paths.phone_backups_dir(title_id) else {
        return Vec::new();
    };
    let Ok(entries) = fs::read_dir(dir) else {
        return Vec::new();
    };
    let mut out: Vec<SaveSnapshotRecord> = entries
        .flatten()
        .map(|e| e.path())
        .filter(|p| p.extension().is_some_and(|e| e.eq_ignore_ascii_case("zip")))
        .map(|p| {
            let file_name = p
                .file_name()
                .and_then(|s| s.to_str())
                .unwrap_or("")
                .to_string();
            let lower = file_name.to_ascii_lowercase();
            let origin = if lower.starts_with("pre-restore") {
                SaveSnapshotOrigin::PreRestore
            } else if lower.starts_with("win-") {
                SaveSnapshotOrigin::Windows
            } else {
                SaveSnapshotOrigin::Phone
            };
            let size_bytes = fs::metadata(&p).map(|m| m.len()).unwrap_or(0);
            SaveSnapshotRecord {
                file_path: p.to_string_lossy().to_string(),
                file_name,
                origin,
                size_bytes,
            }
        })
        .collect();
    out.sort_by(|a, b| b.file_name.cmp(&a.file_name));
    out
}

fn validate_zip_entry_path(name: &str) -> Result<(), SaveVaultError> {
    let normalized = name.replace('\\', "/");
    if normalized.starts_with('/')
        || normalized.contains(':')
        || normalized.split('/').any(|seg| seg == "..")
    {
        return Err(SaveVaultError::ArchiveInvalid(format!(
            "检测到越界路径条目：{name}"
        )));
    }
    Ok(())
}

fn strip_prefix_case_insensitive<'a>(text: &'a str, prefix: &str) -> Option<&'a str> {
    if text.len() >= prefix.len() && text[..prefix.len()].eq_ignore_ascii_case(prefix) {
        Some(&text[prefix.len()..])
    } else {
        None
    }
}

fn collect_files(dir: &Path) -> Result<Vec<PathBuf>, SaveVaultError> {
    if !dir.is_dir() {
        return Ok(Vec::new());
    }
    let mut out = Vec::new();
    for entry in fs::read_dir(dir).map_err(|e| SaveVaultError::Io(e.to_string()))? {
        let entry = entry.map_err(|e| SaveVaultError::Io(e.to_string()))?;
        let p = entry.path();
        if p.is_dir() {
            out.extend(collect_files(&p)?);
        } else if p.is_file() {
            out.push(p);
        }
    }
    out.sort();
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::tempdir;

    #[test]
    fn packs_previews_and_restores_with_automatic_pre_restore_rollback() {
        let dir = tempdir().unwrap();
        let paths = CastNXPaths::new(dir.path().join("CastNX"));
        paths.ensure_base_dirs().unwrap();

        let tid = "0100A3501946E000";
        let src_save = dir.path().join("incoming");
        fs::create_dir_all(&src_save).unwrap();
        fs::write(src_save.join("MJSystemData"), b"new-save-v2").unwrap();

        let archive = dir.path().join(format!("{tid}-20261207.zip"));
        assert_eq!(pack_save_directory(&src_save, tid, &archive).unwrap(), 1);

        let preview = preview_archive(&archive, tid).unwrap();
        assert!(preview.title_id_matches_target);
        assert_eq!(preview.save_file_count, 1);

        // Pre-existing save should be backed up automatically before overwrite
        let dest = paths.kirikae_save_dir(tid).unwrap();
        fs::create_dir_all(&dest).unwrap();
        fs::write(dest.join("MJSystemData"), b"old-save-v1").unwrap();

        let report = restore_archive_with_rollback(&paths, tid, &archive, &dest).unwrap();
        assert_eq!(report.restored_file_count, 1);
        assert!(report.pre_restore_backup_path.is_some());
        assert_eq!(fs::read(dest.join("MJSystemData")).unwrap(), b"new-save-v2");
        assert_eq!(list_snapshots(&paths, tid).len(), 1);
    }
}
