//! Safe storage survey and cleanup (`FreeSpaceView` parity with macOS `StorageManager.swift`).
//!
//! Compile-time + runtime double lock: Save data, signing keys, `prod.keys`, and external user
//! source ROMs are strictly absent from `StorageDeletablePartId` and rejected by path checks.

use crate::brand;
use crate::classifier::directory_size;
use crate::paths::CastNXPaths;
use serde::{Deserialize, Serialize};
use std::collections::BTreeSet;
use std::fs;
use std::path::{Path, PathBuf};
use thiserror::Error;

/// Strictly typed deletable storage categories.
/// Notice: Saves, signing keys, and user source files are intentionally ABSENT at compile time.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum StorageDeletablePartId {
    BuildWork,
    BuildSeed,
    WindowsExport,
    AndroidExport,
    CoverCache,
}

impl StorageDeletablePartId {
    pub fn title(self) -> &'static str {
        match self {
            Self::BuildWork => "构建中间产物与编译缓存",
            Self::BuildSeed => "共享解包种子 (build-seeds)",
            Self::WindowsExport => "Windows 运行程序 (.exe 目录)",
            Self::AndroidExport => "Android 导出文件 (APK / .romfs)",
            Self::CoverCache => "封面与背景图缓存",
        }
    }

    pub fn rebuild_note(self) -> &'static str {
        match self {
            Self::BuildWork => "下次重新出包时会重新编译中间文件，不影响已生成的程序和存档",
            Self::BuildSeed => "若仍保留原始游戏文件，下次出包会重新解包；若已删除原文件，则需重新拖入",
            Self::WindowsExport => "删除本机已生成的 Windows .exe 目录，游戏存档不受影响，可随时重新出包",
            Self::AndroidExport => "删除电脑上保存的 APK 与 .romfs 导出副本，不影响手机上已安装的游戏与存档",
            Self::CoverCache => "下次打开启动器时将自动重新拉取封面与背景图",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum StorageProtectedKind {
    Saves,
    Keys,
    Sources,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct StorageDeletablePart {
    pub id: StorageDeletablePartId,
    pub title: String,
    pub rebuild_note: String,
    pub bytes: u64,
    pub target_paths: Vec<String>,
}

/// Protected (locked) row displayed read-only with NO checkbox in FreeSpaceView.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct StorageProtectedItem {
    pub kind: StorageProtectedKind,
    pub title: String,
    pub detail: String,
    pub bytes: u64,
    pub is_locked: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct GameStorageSurvey {
    pub title_id: String,
    pub game_title: String,
    pub deletable_parts: Vec<StorageDeletablePart>,
    pub protected_items: Vec<StorageProtectedItem>,
    pub total_deletable_bytes: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct StorageFreeResult {
    pub title_id: String,
    pub freed_bytes: u64,
    pub removed_parts: Vec<StorageDeletablePartId>,
}

#[derive(Debug, Error, Clone, PartialEq, Eq)]
pub enum StorageError {
    #[error("无效的 TitleID：{0}")]
    InvalidTitleId(String),
    #[error("安全保护拒绝删除受保护目录：{0}")]
    ProtectedPathRefused(String),
    #[error("清理文件失败：{0}")]
    Io(String),
}

pub fn survey_game_storage(
    paths: &CastNXPaths,
    title_id: &str,
    game_title: &str,
    windows_export_path: Option<&Path>,
    source_paths: &[String],
) -> Result<GameStorageSurvey, StorageError> {
    let tid = brand::normalize_title_id(title_id)
        .map_err(|_| StorageError::InvalidTitleId(title_id.into()))?;

    let mut deletable_parts = Vec::new();

    let work_dir = paths.game_build_work_dir(&tid).unwrap();
    if work_dir.exists() {
        deletable_parts.push(make_part(StorageDeletablePartId::BuildWork, vec![work_dir]));
    }

    let seed_dir = paths.build_seed_dir(&tid).unwrap();
    if seed_dir.exists() {
        deletable_parts.push(make_part(StorageDeletablePartId::BuildSeed, vec![seed_dir]));
    }

    let win_dir = windows_export_path
        .map(Path::to_path_buf)
        .unwrap_or_else(|| paths.windows_export_dir(game_title));
    if win_dir.exists() {
        deletable_parts.push(make_part(StorageDeletablePartId::WindowsExport, vec![win_dir]));
    }

    let and_dir = paths.android_export_dir(&tid).unwrap();
    if and_dir.exists() {
        deletable_parts.push(make_part(StorageDeletablePartId::AndroidExport, vec![and_dir]));
    }

    let cover_targets = find_cover_cache_files(&paths.covers_dir(), &tid);
    if !cover_targets.is_empty() {
        deletable_parts.push(make_part(StorageDeletablePartId::CoverCache, cover_targets));
    }

    let saves_dir = paths.save_dir(&tid).unwrap();
    let saves_bytes = if saves_dir.exists() {
        directory_size(&saves_dir)
    } else {
        0
    };
    let source_bytes = source_paths.iter().fold(0u64, |acc, raw| {
        let p = Path::new(raw);
        let sz = if p.is_dir() {
            directory_size(p)
        } else {
            fs::metadata(p).map(|m| m.len()).unwrap_or(0)
        };
        acc.saturating_add(sz)
    });

    let protected_items = vec![
        StorageProtectedItem {
            kind: StorageProtectedKind::Saves,
            title: "游戏存档与备份快照（始终保留）".into(),
            detail: "清理空间绝不会触碰 Windows / Android 存档与回滚快照".into(),
            bytes: saves_bytes,
            is_locked: true,
        },
        StorageProtectedItem {
            kind: StorageProtectedKind::Sources,
            title: "外部原始游戏文件（不在清理范围内）".into(),
            detail: "位于 CastNX 外部的原始 NSP / XCI / 解密目录始终保持只读".into(),
            bytes: source_bytes,
            is_locked: true,
        },
    ];

    let total_deletable_bytes = deletable_parts
        .iter()
        .fold(0u64, |acc, p| acc.saturating_add(p.bytes));

    Ok(GameStorageSurvey {
        title_id: tid,
        game_title: game_title.to_string(),
        deletable_parts,
        protected_items,
        total_deletable_bytes,
    })
}

/// Safely deletes ONLY explicitly selected rebuildable parts, enforcing runtime path locks.
pub fn free_selected_parts(
    paths: &CastNXPaths,
    survey: &GameStorageSurvey,
    selected: &BTreeSet<StorageDeletablePartId>,
) -> Result<StorageFreeResult, StorageError> {
    let protected_roots = [
        paths.saves_dir(),
        paths.keys_dir(),
        paths.keystore_dir(),
        paths.config_dir(),
    ];
    let allowed_roots = [
        paths.build_work_dir(),
        paths.build_seeds_dir(),
        paths.windows_exports_dir(),
        paths.android_exports_dir(),
        paths.covers_dir(),
    ];

    let mut freed_bytes = 0u64;
    let mut removed_parts = Vec::new();

    for part in &survey.deletable_parts {
        if !selected.contains(&part.id) {
            continue;
        }
        for raw_target in &part.target_paths {
            let target = PathBuf::from(raw_target);
            if !target.exists() {
                continue;
            }
            for prot in &protected_roots {
                if target.starts_with(prot) {
                    return Err(StorageError::ProtectedPathRefused(raw_target.clone()));
                }
            }
            if !allowed_roots.iter().any(|root| target.starts_with(root)) {
                return Err(StorageError::ProtectedPathRefused(raw_target.clone()));
            }
            let sz = path_size(&target);
            if target.is_dir() {
                fs::remove_dir_all(&target).map_err(|e| StorageError::Io(e.to_string()))?;
            } else {
                fs::remove_file(&target).map_err(|e| StorageError::Io(e.to_string()))?;
            }
            freed_bytes = freed_bytes.saturating_add(sz);
        }
        removed_parts.push(part.id);
    }

    Ok(StorageFreeResult {
        title_id: survey.title_id.clone(),
        freed_bytes,
        removed_parts,
    })
}

fn make_part(id: StorageDeletablePartId, targets: Vec<PathBuf>) -> StorageDeletablePart {
    let bytes = targets.iter().fold(0u64, |acc, p| acc.saturating_add(path_size(p)));
    StorageDeletablePart {
        id,
        title: id.title().into(),
        rebuild_note: id.rebuild_note().into(),
        bytes,
        target_paths: targets
            .into_iter()
            .map(|p| p.to_string_lossy().to_string())
            .collect(),
    }
}

fn path_size(p: &Path) -> u64 {
    if p.is_dir() {
        directory_size(p)
    } else {
        fs::metadata(p).map(|m| m.len()).unwrap_or(0)
    }
}

fn find_cover_cache_files(covers_dir: &Path, tid: &str) -> Vec<PathBuf> {
    let Ok(entries) = fs::read_dir(covers_dir) else {
        return Vec::new();
    };
    entries
        .flatten()
        .map(|e| e.path())
        .filter(|p| {
            p.file_name()
                .and_then(|s| s.to_str())
                .is_some_and(|n| n.to_ascii_uppercase().contains(tid))
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::tempdir;

    #[test]
    fn frees_rebuildable_cache_while_preserving_locked_saves() {
        let dir = tempdir().unwrap();
        let paths = CastNXPaths::new(dir.path().join("CastNX"));
        paths.ensure_base_dirs().unwrap();

        let tid = "0100A3501946E000";
        let work = paths.game_build_work_dir(tid).unwrap();
        fs::create_dir_all(&work).unwrap();
        fs::write(work.join("shader.tmp"), vec![1u8; 4096]).unwrap();

        let save = paths.dm_host_save_dir(tid).unwrap();
        fs::create_dir_all(&save).unwrap();
        fs::write(save.join("slot0.sav"), b"important-save").unwrap();

        let survey = survey_game_storage(&paths, tid, "OCTOPATH TRAVELER II", None, &[]).unwrap();
        assert_eq!(survey.deletable_parts.len(), 1);
        assert!(survey.protected_items.iter().all(|i| i.is_locked));

        let mut sel = BTreeSet::new();
        sel.insert(StorageDeletablePartId::BuildWork);
        let res = free_selected_parts(&paths, &survey, &sel).unwrap();
        assert_eq!(res.freed_bytes, 4096);
        assert!(!work.exists());
        assert!(save.join("slot0.sav").is_file());
    }

    #[test]
    fn refuses_tampered_save_path_at_runtime() {
        let dir = tempdir().unwrap();
        let paths = CastNXPaths::new(dir.path().join("CastNX"));
        paths.ensure_base_dirs().unwrap();
        let save_file = paths.saves_dir().join("0100A3501946E000").join("save.dat");
        fs::create_dir_all(save_file.parent().unwrap()).unwrap();
        fs::write(&save_file, b"precious").unwrap();

        let tampered = GameStorageSurvey {
            title_id: "0100A3501946E000".into(),
            game_title: "Test".into(),
            deletable_parts: vec![StorageDeletablePart {
                id: StorageDeletablePartId::BuildWork,
                title: "Tampered".into(),
                rebuild_note: String::new(),
                bytes: 8,
                target_paths: vec![save_file.to_string_lossy().to_string()],
            }],
            protected_items: Vec::new(),
            total_deletable_bytes: 8,
        };
        let mut sel = BTreeSet::new();
        sel.insert(StorageDeletablePartId::BuildWork);
        assert!(matches!(
            free_selected_parts(&paths, &tampered, &sel),
            Err(StorageError::ProtectedPathRefused(_))
        ));
        assert!(save_file.is_file());
    }
}
