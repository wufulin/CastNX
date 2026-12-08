//! Shared Save Vault data types, archive layout classification, and path safety guards (Phase W3).

use serde::{Deserialize, Serialize};
use thiserror::Error;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SaveSlotKind {
    /// Four-platform shared `DM_SAVE` (`saves/<TID>/save/` + optional `save_device/`).
    DroidplayShared,
    /// `Cor3Duo/kirikae` isolated `KIRIKAE_SAVES` (`saves/<TID>/kirikae/<tid_lower>/account-*/`).
    Kirikae,
}

impl SaveSlotKind {
    pub fn display_label(self) -> &'static str {
        match self {
            Self::DroidplayShared => "droidplay-x64（四端同源 DM_SAVE）",
            Self::Kirikae => "Kirikae 通用 AOT（KIRIKAE_SAVES）",
        }
    }

    pub fn short_slug(self) -> &'static str {
        match self {
            Self::DroidplayShared => "droidplay",
            Self::Kirikae => "kirikae",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SaveSnapshotOrigin {
    Windows,
    Phone,
    Mac,
    PreRestore,
    Migration,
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
pub struct SaveSlotStats {
    pub slot: SaveSlotKind,
    pub account_dir: String,
    pub device_dir: String,
    pub file_count: usize,
    pub total_bytes: u64,
    pub has_device_save: bool,
    pub sample_files: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SaveArchivePreview {
    pub archive_path: String,
    pub file_name: String,
    pub archive_bytes: u64,
    pub detected_title_id: Option<String>,
    pub title_id_matches_target: bool,
    pub detected_layout: String,
    pub save_file_count: usize,
    pub uncompressed_bytes: u64,
    pub has_device_save: bool,
    pub sample_entries: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SaveRestoreReport {
    pub target_slot: Option<SaveSlotKind>,
    pub restored_file_count: usize,
    pub pre_restore_backup_path: Option<String>,
    pub destination_dir: String,
    pub message: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SaveMigrationReport {
    pub from_slot: SaveSlotKind,
    pub to_slot: SaveSlotKind,
    pub migrated_file_count: usize,
    pub transfer_archive_path: String,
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
    #[error("源引擎与目标引擎相同，无需迁移")]
    SameSlotMigration,
    #[error("存档文件操作失败：{0}")]
    Io(String),
}

pub(crate) struct ClassifiedEntry<'a> {
    pub rel_path: &'a str,
    pub is_device: bool,
    pub layout_label: &'static str,
}

pub(crate) fn classify_snapshot_origin(
    file_name: &str,
    default_origin: SaveSnapshotOrigin,
) -> SaveSnapshotOrigin {
    let lower = file_name.to_ascii_lowercase();
    if lower.starts_with("pre-restore") || lower.starts_with("pre-import") {
        SaveSnapshotOrigin::PreRestore
    } else if lower.starts_with("migrate-") {
        SaveSnapshotOrigin::Migration
    } else if lower.starts_with("mac-") {
        SaveSnapshotOrigin::Mac
    } else if lower.starts_with("win-") {
        SaveSnapshotOrigin::Windows
    } else {
        default_origin
    }
}

pub(crate) fn classify_archive_entry<'a>(raw_name: &'a str, tid: &str) -> ClassifiedEntry<'a> {
    let trimmed = raw_name.trim_start_matches('/');
    let prefix_saves_dev = format!("saves/{tid}_device/");
    if let Some(rest) = strip_prefix_case_insensitive(trimmed, &prefix_saves_dev) {
        return ClassifiedEntry {
            rel_path: rest,
            is_device: true,
            layout_label: "CastNX / Android / Mac 标准存档包",
        };
    }
    let prefix_saves = format!("saves/{tid}/");
    if let Some(rest) = strip_prefix_case_insensitive(trimmed, &prefix_saves) {
        return ClassifiedEntry {
            rel_path: rest,
            is_device: false,
            layout_label: "CastNX / Android / Mac 标准存档包",
        };
    }
    if let Some(after_saves) = strip_prefix_case_insensitive(trimmed, "saves/") {
        if let Some((first, rest)) = after_saves.split_once('/') {
            let clean = first.trim_end_matches("_device").trim_end_matches("_DEVICE");
            if clean.len() == 16 && clean.chars().all(|c| c.is_ascii_hexdigit()) {
                return ClassifiedEntry {
                    rel_path: rest,
                    is_device: first.to_ascii_lowercase().ends_with("_device"),
                    layout_label: "CastNX / Android / Mac 标准存档包",
                };
            }
        }
    }
    // Kirikae layout: `<tid_lower>/account-<hex>/...` or `kirikae/<tid_lower>/account-<hex>/...`
    let kirikae_trimmed = strip_prefix_case_insensitive(trimmed, "kirikae/").unwrap_or(trimmed);
    let prefix_tid = format!("{tid}/");
    let after_tid = strip_prefix_case_insensitive(kirikae_trimmed, &prefix_tid)
        .unwrap_or(kirikae_trimmed);
    if let Some((seg, rest)) = after_tid.split_once('/') {
        let seg_low = seg.to_ascii_lowercase();
        if seg_low.starts_with("account-") {
            return ClassifiedEntry {
                rel_path: rest,
                is_device: false,
                layout_label: "Kirikae 引擎布局 (account-*)",
            };
        }
        if seg_low.starts_with("device-") {
            return ClassifiedEntry {
                rel_path: rest,
                is_device: true,
                layout_label: "Kirikae 引擎布局 (device-*)",
            };
        }
    }
    if let Some(rest) = strip_prefix_case_insensitive(trimmed, "save_device/") {
        return ClassifiedEntry {
            rel_path: rest,
            is_device: true,
            layout_label: "DM_SAVE 目录格式",
        };
    }
    if let Some(rest) = strip_prefix_case_insensitive(trimmed, "save/") {
        return ClassifiedEntry {
            rel_path: rest,
            is_device: false,
            layout_label: "DM_SAVE 目录格式",
        };
    }
    if let Some(rest) = strip_prefix_case_insensitive(trimmed, &prefix_tid) {
        return ClassifiedEntry {
            rel_path: rest,
            is_device: false,
            layout_label: "TitleID 目录格式",
        };
    }
    ClassifiedEntry {
        rel_path: trimmed,
        is_device: false,
        layout_label: "通用平铺格式",
    }
}

pub(crate) fn is_metadata_entry(name: &str) -> bool {
    let lower = name.to_ascii_lowercase();
    if lower.contains("__macosx/") {
        return true;
    }
    let base = lower.rsplit('/').next().unwrap_or(&lower);
    matches!(base, "readme.txt" | "xattrs.tsv" | ".ds_store" | "thumbs.db")
}

pub(crate) fn validate_zip_entry_path(name: &str) -> Result<(), SaveVaultError> {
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

pub(crate) fn strip_prefix_case_insensitive<'a>(text: &'a str, prefix: &str) -> Option<&'a str> {
    if text.len() >= prefix.len() && text[..prefix.len()].eq_ignore_ascii_case(prefix) {
        Some(&text[prefix.len()..])
    } else {
        None
    }
}
