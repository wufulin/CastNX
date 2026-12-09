//! Cross-platform pure-Rust Save Vault & cross-engine migration engine (Phase W3).
//!
//! Produces and consumes portable `saves/<TID>/...` (and optional `saves/<TID>_device/...`) ZIP
//! archives byte-compatible with Android `GameAppSaves.java` and macOS `SaveVaultManager.swift`,
//! and bidirectionally converts between `droidplay-x64` (`DM_SAVE`), `Kirikae` (`KIRIKAE_SAVES`),
//! and custom raw Switch save folders (`totk-pc-recomp`, `mkw-recomp`).

pub use crate::save_types::{
    SaveArchivePreview, SaveMigrationReport, SaveRestoreReport, SaveSlotKind, SaveSlotStats,
    SaveSnapshotOrigin, SaveSnapshotRecord, SaveVaultError,
};

use crate::brand;
use crate::classifier::extract_title_id;
use crate::paths::CastNXPaths;
use crate::save_types::{
    classify_archive_entry, classify_snapshot_origin, is_metadata_entry, validate_zip_entry_path,
};
use chrono::Utc;
use std::fs::{self, File};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use zip::write::SimpleFileOptions;
use zip::{CompressionMethod, ZipArchive, ZipWriter};

/// Resolves `(account_dir, device_dir)` on disk for `slot`.
pub fn resolve_slot_dirs(
    paths: &CastNXPaths,
    title_id: &str,
    slot: SaveSlotKind,
) -> Result<(PathBuf, PathBuf), SaveVaultError> {
    let tid = brand::normalize_title_id(title_id)
        .map_err(|_| SaveVaultError::InvalidTitleId(title_id.into()))?;
    match slot {
        SaveSlotKind::DroidplayShared => Ok((
            paths.dm_host_save_dir(&tid).unwrap(),
            paths.dm_host_device_save_dir(&tid).unwrap(),
        )),
        SaveSlotKind::Kirikae => {
            let title_dir = paths.kirikae_title_save_dir(&tid).unwrap();
            let account = find_prefixed_subdir(&title_dir, "account-")
                .unwrap_or_else(|| paths.kirikae_default_account_save_dir(&tid).unwrap());
            let device = find_prefixed_subdir(&title_dir, "device-")
                .unwrap_or_else(|| paths.kirikae_default_device_save_dir(&tid).unwrap());
            Ok((account, device))
        }
    }
}

/// Scans an individual local engine save slot (`DroidplayShared` or `Kirikae`).
pub fn inspect_slot(
    paths: &CastNXPaths,
    title_id: &str,
    slot: SaveSlotKind,
) -> Result<SaveSlotStats, SaveVaultError> {
    let (account_dir, device_dir) = resolve_slot_dirs(paths, title_id, slot)?;
    let acct_files = collect_files(&account_dir)?;
    let dev_files = collect_files(&device_dir)?;

    let mut total_bytes = 0u64;
    let mut sample_files = Vec::new();
    for f in &acct_files {
        total_bytes = total_bytes.saturating_add(fs::metadata(f).map(|m| m.len()).unwrap_or(0));
        if sample_files.len() < 8 {
            if let Ok(rel) = f.strip_prefix(&account_dir) {
                sample_files.push(rel.to_string_lossy().replace('\\', "/"));
            }
        }
    }
    for f in &dev_files {
        total_bytes = total_bytes.saturating_add(fs::metadata(f).map(|m| m.len()).unwrap_or(0));
        if sample_files.len() < 8 {
            if let Ok(rel) = f.strip_prefix(&device_dir) {
                sample_files.push(format!("_device/{}", rel.to_string_lossy().replace('\\', "/")));
            }
        }
    }

    Ok(SaveSlotStats {
        slot,
        account_dir: account_dir.to_string_lossy().to_string(),
        device_dir: device_dir.to_string_lossy().to_string(),
        file_count: acct_files.len() + dev_files.len(),
        total_bytes,
        has_device_save: !dev_files.is_empty(),
        sample_files,
    })
}

/// Inspects a ZIP save archive without extracting it, validating path safety and detecting layout.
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
    let file =
        File::open(archive_path).map_err(|e| SaveVaultError::ArchiveInvalid(e.to_string()))?;
    let mut zip =
        ZipArchive::new(file).map_err(|e| SaveVaultError::ArchiveInvalid(e.to_string()))?;

    let mut detected_tid: Option<String> = extract_title_id(
        archive_path
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or(""),
    );
    let mut save_file_count = 0usize;
    let mut uncompressed_bytes = 0u64;
    let mut has_device_save = false;
    let mut sample_entries = Vec::new();
    let mut layout_kind = "通用平铺格式";

    for i in 0..zip.len() {
        let entry = zip
            .by_index(i)
            .map_err(|e| SaveVaultError::ArchiveInvalid(e.to_string()))?;
        let name = entry.name().replace('\\', "/");
        if entry.is_dir() || name.ends_with('/') {
            continue;
        }
        validate_zip_entry_path(&name)?;
        if is_metadata_entry(&name) {
            continue;
        }
        if detected_tid.is_none() {
            detected_tid = extract_title_id(&name);
        }
        let classified = classify_archive_entry(&name, &tid);
        if classified.is_device {
            has_device_save = true;
        }
        if classified.layout_label != "通用平铺格式" {
            layout_kind = classified.layout_label;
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
        detected_layout: layout_kind.to_string(),
        save_file_count,
        uncompressed_bytes,
        has_device_save,
        sample_entries,
    })
}

/// Packs a single raw save directory (`account` only) into a portable CastNX save ZIP.
pub fn pack_save_directory(
    source_save_dir: &Path,
    title_id: &str,
    dest_zip: &Path,
) -> Result<usize, SaveVaultError> {
    pack_account_and_device_dirs(source_save_dir, None, title_id, title_id, dest_zip)
}

/// Packs an engine slot (`DroidplayShared` or `Kirikae`, including optional device save)
/// into a portable `saves/<TID>/...` ZIP compatible with Android, macOS, iOS, and Windows.
pub fn pack_slot_to_archive(
    paths: &CastNXPaths,
    title_id: &str,
    game_title: &str,
    slot: SaveSlotKind,
    dest_zip: &Path,
) -> Result<usize, SaveVaultError> {
    let (account_dir, device_dir) = resolve_slot_dirs(paths, title_id, slot)?;
    pack_account_and_device_dirs(&account_dir, Some(&device_dir), title_id, game_title, dest_zip)
}

/// Packs `(account_dir, optional device_dir)` into `dest_zip` atomically via `.part` temp file.
pub fn pack_account_and_device_dirs(
    account_dir: &Path,
    device_dir: Option<&Path>,
    title_id: &str,
    game_title: &str,
    dest_zip: &Path,
) -> Result<usize, SaveVaultError> {
    let tid = brand::normalize_title_id(title_id)
        .map_err(|_| SaveVaultError::InvalidTitleId(title_id.into()))?;
    let acct_files = collect_files(account_dir)?;
    let dev_files = match device_dir {
        Some(d) => collect_files(d)?,
        None => Vec::new(),
    };
    if acct_files.is_empty() && dev_files.is_empty() {
        return Err(SaveVaultError::SourceSaveEmpty);
    }
    if let Some(parent) = dest_zip.parent() {
        fs::create_dir_all(parent).map_err(|e| SaveVaultError::Io(e.to_string()))?;
    }

    let tmp_zip = dest_zip.with_extension(format!("zip.{}.part", Utc::now().timestamp_millis()));
    let write_res = (|| -> Result<usize, SaveVaultError> {
        let out_file = File::create(&tmp_zip).map_err(|e| SaveVaultError::Io(e.to_string()))?;
        let mut writer = ZipWriter::new(out_file);
        let opts = SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);

        for full in &acct_files {
            let rel = full
                .strip_prefix(account_dir)
                .map_err(|e| SaveVaultError::Io(e.to_string()))?;
            let arc_name = format!("saves/{tid}/{}", rel.to_string_lossy().replace('\\', "/"));
            write_zip_file(&mut writer, full, &arc_name, opts)?;
        }
        if let Some(dev_root) = device_dir {
            for full in &dev_files {
                let rel = full
                    .strip_prefix(dev_root)
                    .map_err(|e| SaveVaultError::Io(e.to_string()))?;
                let arc_name = format!(
                    "saves/{tid}_device/{}",
                    rel.to_string_lossy().replace('\\', "/")
                );
                write_zip_file(&mut writer, full, &arc_name, opts)?;
            }
        }

        let readme = format!(
            "CastNX portable save archive: {game_title} ({tid}), exported {}.\n\
             saves/{tid}/ holds the standard Switch account save files shared across Windows (droidplay-x64 / Kirikae), macOS, iOS, and Android.\n",
            Utc::now().format("%Y-%m-%d %H:%M:%S UTC")
        );
        writer
            .start_file("README.txt", opts)
            .map_err(|e| SaveVaultError::Io(e.to_string()))?;
        writer
            .write_all(readme.as_bytes())
            .map_err(|e| SaveVaultError::Io(e.to_string()))?;
        writer
            .finish()
            .map_err(|e| SaveVaultError::Io(e.to_string()))?;
        Ok(acct_files.len() + dev_files.len())
    })();

    match write_res {
        Ok(count) => {
            if dest_zip.exists() {
                let _ = fs::remove_file(dest_zip);
            }
            fs::rename(&tmp_zip, dest_zip).map_err(|e| SaveVaultError::Io(e.to_string()))?;
            Ok(count)
        }
        Err(err) => {
            let _ = fs::remove_file(&tmp_zip);
            Err(err)
        }
    }
}

/// Creates a timestamped snapshot of `slot` inside `saves/<TID>/win-snapshots/`.
pub fn create_slot_snapshot(
    paths: &CastNXPaths,
    title_id: &str,
    game_title: &str,
    slot: SaveSlotKind,
    prefix: &str,
) -> Result<SaveSnapshotRecord, SaveVaultError> {
    let tid = brand::normalize_title_id(title_id)
        .map_err(|_| SaveVaultError::InvalidTitleId(title_id.into()))?;
    let snap_dir = paths.win_snapshots_dir(&tid).unwrap();
    fs::create_dir_all(&snap_dir).map_err(|e| SaveVaultError::Io(e.to_string()))?;
    let stamp = Utc::now().format("%Y%m%d-%H%M%S");
    let file_name = format!("{prefix}{tid}-{stamp}.zip");
    let dest = snap_dir.join(&file_name);
    pack_slot_to_archive(paths, &tid, game_title, slot, &dest)?;
    let size_bytes = fs::metadata(&dest).map(|m| m.len()).unwrap_or(0);
    let origin = classify_snapshot_origin(&file_name, SaveSnapshotOrigin::Windows);
    Ok(SaveSnapshotRecord {
        file_path: dest.to_string_lossy().to_string(),
        file_name,
        origin,
        size_bytes,
    })
}

/// Safely restores a portable/Kirikae/flat ZIP archive into `target_slot`.
/// Writes an automatic `pre-restore-*.zip` rollback backup first when target has files,
/// clears stale files, and cleans stale `save.work/` for `DroidplayShared`.
pub fn restore_archive_to_slot(
    paths: &CastNXPaths,
    title_id: &str,
    game_title: &str,
    archive_path: &Path,
    target_slot: SaveSlotKind,
) -> Result<SaveRestoreReport, SaveVaultError> {
    let tid = brand::normalize_title_id(title_id)
        .map_err(|_| SaveVaultError::InvalidTitleId(title_id.into()))?;
    let (account_dir, device_dir) = resolve_slot_dirs(paths, &tid, target_slot)?;
    let mut report = restore_archive_to_dirs(
        paths,
        &tid,
        game_title,
        archive_path,
        &account_dir,
        Some(&device_dir),
    )?;
    if target_slot == SaveSlotKind::DroidplayShared {
        if let Ok(work_dir) = paths.dm_host_work_save_dir(&tid) {
            if work_dir.exists() {
                let _ = fs::remove_dir_all(&work_dir);
            }
        }
    }
    report.target_slot = Some(target_slot);
    let backup_note = if report.pre_restore_backup_path.is_some() {
        "（恢复前已自动写入 pre-restore 回滚备份）"
    } else {
        ""
    };
    report.message = format!(
        "已恢复 {} 个存档文件至 {}{}",
        report.restored_file_count,
        target_slot.display_label(),
        backup_note
    );
    Ok(report)
}

/// Safely restores a ZIP archive into an explicit directory with automatic `pre-restore-*.zip`.
pub fn restore_archive_with_rollback(
    paths: &CastNXPaths,
    title_id: &str,
    archive_path: &Path,
    destination_dir: &Path,
) -> Result<SaveRestoreReport, SaveVaultError> {
    restore_archive_to_dirs(paths, title_id, title_id, archive_path, destination_dir, None)
}

fn restore_archive_to_dirs(
    paths: &CastNXPaths,
    title_id: &str,
    game_title: &str,
    archive_path: &Path,
    account_dest: &Path,
    device_dest: Option<&Path>,
) -> Result<SaveRestoreReport, SaveVaultError> {
    let tid = brand::normalize_title_id(title_id)
        .map_err(|_| SaveVaultError::InvalidTitleId(title_id.into()))?;
    let _preview = preview_archive(archive_path, &tid)?;

    let existing_acct = collect_files(account_dest)?;
    let existing_dev = match device_dest {
        Some(d) => collect_files(d)?,
        None => Vec::new(),
    };
    let mut pre_restore_backup_path = None;
    if !existing_acct.is_empty() || !existing_dev.is_empty() {
        let backups_dir = paths.win_snapshots_dir(&tid).unwrap();
        let stamp = Utc::now().format("%Y%m%d-%H%M%S");
        let rollback_zip = backups_dir.join(format!("pre-restore-{tid}-{stamp}.zip"));
        pack_account_and_device_dirs(account_dest, device_dest, &tid, game_title, &rollback_zip)?;
        pre_restore_backup_path = Some(rollback_zip.to_string_lossy().to_string());
    }

    let file =
        File::open(archive_path).map_err(|e| SaveVaultError::ArchiveInvalid(e.to_string()))?;
    let mut zip =
        ZipArchive::new(file).map_err(|e| SaveVaultError::ArchiveInvalid(e.to_string()))?;

    let mut incoming_acct: Vec<(String, Vec<u8>)> = Vec::new();
    let mut incoming_dev: Vec<(String, Vec<u8>)> = Vec::new();
    for i in 0..zip.len() {
        let mut entry = zip
            .by_index(i)
            .map_err(|e| SaveVaultError::ArchiveInvalid(e.to_string()))?;
        let raw_name = entry.name().replace('\\', "/");
        if entry.is_dir() || raw_name.ends_with('/') {
            continue;
        }
        validate_zip_entry_path(&raw_name)?;
        if is_metadata_entry(&raw_name) {
            continue;
        }
        let classified = classify_archive_entry(&raw_name, &tid);
        if classified.rel_path.is_empty() {
            continue;
        }
        let mut buf = Vec::new();
        entry
            .read_to_end(&mut buf)
            .map_err(|e| SaveVaultError::Io(e.to_string()))?;
        if classified.is_device {
            incoming_dev.push((classified.rel_path.to_string(), buf));
        } else {
            incoming_acct.push((classified.rel_path.to_string(), buf));
        }
    }

    if incoming_acct.is_empty() && incoming_dev.is_empty() {
        return Err(SaveVaultError::ArchiveEmpty);
    }
    if !incoming_acct.is_empty() {
        clear_directory_contents(account_dest)?;
        write_payload_files(account_dest, &incoming_acct)?;
    }
    if let Some(dev_dir) = device_dest {
        if !incoming_dev.is_empty() {
            clear_directory_contents(dev_dir)?;
            write_payload_files(dev_dir, &incoming_dev)?;
        }
    }

    let restored_count = incoming_acct.len()
        + if device_dest.is_some() {
            incoming_dev.len()
        } else {
            0
        };
    Ok(SaveRestoreReport {
        target_slot: None,
        restored_file_count: restored_count,
        pre_restore_backup_path,
        destination_dir: account_dest.to_string_lossy().to_string(),
        message: format!("已安全恢复 {restored_count} 个存档文件"),
    })
}

/// Directly migrates saves between Windows `droidplay-x64` (`DM_SAVE`) and `Kirikae` (`KIRIKAE_SAVES`).
pub fn migrate_between_slots(
    paths: &CastNXPaths,
    title_id: &str,
    game_title: &str,
    from_slot: SaveSlotKind,
    to_slot: SaveSlotKind,
) -> Result<SaveMigrationReport, SaveVaultError> {
    if from_slot == to_slot {
        return Err(SaveVaultError::SameSlotMigration);
    }
    let tid = brand::normalize_title_id(title_id)
        .map_err(|_| SaveVaultError::InvalidTitleId(title_id.into()))?;
    let prefix = format!("migrate-{}-to-{}-", from_slot.short_slug(), to_slot.short_slug());
    let snap = create_slot_snapshot(paths, &tid, game_title, from_slot, &prefix)?;
    let restore =
        restore_archive_to_slot(paths, &tid, game_title, Path::new(&snap.file_path), to_slot)?;
    Ok(SaveMigrationReport {
        from_slot,
        to_slot,
        migrated_file_count: restore.restored_file_count,
        transfer_archive_path: snap.file_path,
        pre_restore_backup_path: restore.pre_restore_backup_path,
        destination_dir: restore.destination_dir,
        message: format!(
            "已将 {} 个存档文件从 {} 迁移至 {}",
            restore.restored_file_count,
            from_slot.display_label(),
            to_slot.display_label()
        ),
    })
}

/// Lists all saved `.zip` snapshots across `win-snapshots/`, `phone-backups/`, and `mac-snapshots/`.
pub fn list_snapshots(paths: &CastNXPaths, title_id: &str) -> Vec<SaveSnapshotRecord> {
    let Ok(save_root) = paths.save_dir(title_id) else {
        return Vec::new();
    };
    let sources = [
        ("win-snapshots", SaveSnapshotOrigin::Windows),
        ("phone-backups", SaveSnapshotOrigin::Phone),
        ("mac-snapshots", SaveSnapshotOrigin::Mac),
    ];
    let mut out = Vec::new();
    for (sub, default_origin) in sources {
        let dir = save_root.join(sub);
        let Ok(entries) = fs::read_dir(dir) else {
            continue;
        };
        for entry in entries.flatten() {
            let p = entry.path();
            if !p.extension().is_some_and(|e| e.eq_ignore_ascii_case("zip")) {
                continue;
            }
            let file_name = p
                .file_name()
                .and_then(|s| s.to_str())
                .unwrap_or("")
                .to_string();
            let origin = classify_snapshot_origin(&file_name, default_origin);
            let size_bytes = fs::metadata(&p).map(|m| m.len()).unwrap_or(0);
            out.push(SaveSnapshotRecord {
                file_path: p.to_string_lossy().to_string(),
                file_name,
                origin,
                size_bytes,
            });
        }
    }
    out.sort_by(|a, b| b.file_name.cmp(&a.file_name));
    out
}

fn find_prefixed_subdir(dir: &Path, prefix: &str) -> Option<PathBuf> {
    let Ok(entries) = fs::read_dir(dir) else {
        return None;
    };
    let mut matches: Vec<PathBuf> = entries
        .flatten()
        .map(|e| e.path())
        .filter(|p| {
            p.is_dir()
                && p.file_name()
                    .and_then(|n| n.to_str())
                    .is_some_and(|n| n.to_ascii_lowercase().starts_with(prefix))
        })
        .collect();
    matches.sort();
    matches
        .iter()
        .find(|p| collect_files(p).is_ok_and(|f| !f.is_empty()))
        .cloned()
        .or_else(|| matches.into_iter().next())
}

fn write_zip_file(
    writer: &mut ZipWriter<File>,
    src: &Path,
    arc_name: &str,
    opts: SimpleFileOptions,
) -> Result<(), SaveVaultError> {
    writer
        .start_file(arc_name, opts)
        .map_err(|e| SaveVaultError::Io(e.to_string()))?;
    let mut f = File::open(src).map_err(|e| SaveVaultError::Io(e.to_string()))?;
    let mut buf = Vec::new();
    f.read_to_end(&mut buf)
        .map_err(|e| SaveVaultError::Io(e.to_string()))?;
    writer
        .write_all(&buf)
        .map_err(|e| SaveVaultError::Io(e.to_string()))?;
    Ok(())
}

fn clear_directory_contents(dir: &Path) -> Result<(), SaveVaultError> {
    fs::create_dir_all(dir).map_err(|e| SaveVaultError::Io(e.to_string()))?;
    for entry in fs::read_dir(dir).map_err(|e| SaveVaultError::Io(e.to_string()))? {
        let entry = entry.map_err(|e| SaveVaultError::Io(e.to_string()))?;
        let p = entry.path();
        if p.is_dir() {
            fs::remove_dir_all(&p).map_err(|e| SaveVaultError::Io(e.to_string()))?;
        } else {
            fs::remove_file(&p).map_err(|e| SaveVaultError::Io(e.to_string()))?;
        }
    }
    Ok(())
}

fn write_payload_files(dest: &Path, files: &[(String, Vec<u8>)]) -> Result<(), SaveVaultError> {
    fs::create_dir_all(dest).map_err(|e| SaveVaultError::Io(e.to_string()))?;
    for (rel, data) in files {
        let target = dest.join(rel);
        if let Some(parent) = target.parent() {
            fs::create_dir_all(parent).map_err(|e| SaveVaultError::Io(e.to_string()))?;
        }
        fs::write(&target, data).map_err(|e| SaveVaultError::Io(e.to_string()))?;
    }
    Ok(())
}

pub(crate) fn collect_files(dir: &Path) -> Result<Vec<PathBuf>, SaveVaultError> {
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
    fn migrates_bidirectionally_between_droidplay_and_kirikae_with_rollback_and_cleanup() {
        let dir = tempdir().unwrap();
        let paths = CastNXPaths::new(dir.path().join("CastNX"));
        paths.ensure_base_dirs().unwrap();

        let tid = "0100ABF008968000";
        let dm_acct = paths.dm_host_save_dir(tid).unwrap();
        let dm_dev = paths.dm_host_device_save_dir(tid).unwrap();
        let dm_work = paths.dm_host_work_save_dir(tid).unwrap();
        fs::create_dir_all(&dm_acct).unwrap();
        fs::create_dir_all(&dm_dev).unwrap();
        fs::create_dir_all(&dm_work).unwrap();
        fs::write(dm_acct.join("main"), b"pokemon-sword-save-v1").unwrap();
        fs::write(dm_dev.join("device.dat"), b"dev-v1").unwrap();
        fs::write(dm_work.join("stale"), b"uncommitted").unwrap();

        let m1 = migrate_between_slots(
            &paths,
            tid,
            "Pokemon Sword",
            SaveSlotKind::DroidplayShared,
            SaveSlotKind::Kirikae,
        )
        .unwrap();
        assert_eq!(m1.migrated_file_count, 2);
        let k_acct = paths.kirikae_default_account_save_dir(tid).unwrap();
        let k_dev = paths.kirikae_default_device_save_dir(tid).unwrap();
        assert_eq!(fs::read(k_acct.join("main")).unwrap(), b"pokemon-sword-save-v1");
        assert_eq!(fs::read(k_dev.join("device.dat")).unwrap(), b"dev-v1");

        fs::write(k_acct.join("main"), b"pokemon-sword-save-v2-kirikae").unwrap();
        fs::write(dm_acct.join("old_stale_file"), b"must-be-cleared").unwrap();
        let m2 = migrate_between_slots(
            &paths,
            tid,
            "Pokemon Sword",
            SaveSlotKind::Kirikae,
            SaveSlotKind::DroidplayShared,
        )
        .unwrap();
        assert_eq!(m2.migrated_file_count, 2);
        assert!(m2.pre_restore_backup_path.is_some());
        assert_eq!(
            fs::read(dm_acct.join("main")).unwrap(),
            b"pokemon-sword-save-v2-kirikae"
        );
        assert!(!dm_acct.join("old_stale_file").exists());
        assert!(!dm_work.exists());
        assert!(list_snapshots(&paths, tid).len() >= 3);
    }

    #[test]
    fn parses_kirikae_and_android_zip_layouts_and_rejects_zip_slip() {
        let dir = tempdir().unwrap();
        let tid = "0100A3501946E000";

        let k_zip = dir.path().join("kirikae-export.zip");
        {
            let f = File::create(&k_zip).unwrap();
            let mut w = ZipWriter::new(f);
            let opts = SimpleFileOptions::default();
            w.start_file("0100a3501946e000/account-0000000070736e65/MJSystemData", opts)
                .unwrap();
            w.write_all(b"octopath-k").unwrap();
            w.start_file("README.txt", opts).unwrap();
            w.write_all(b"ignore-me").unwrap();
            w.finish().unwrap();
        }
        let prev = preview_archive(&k_zip, tid).unwrap();
        assert_eq!(prev.save_file_count, 1);
        assert_eq!(prev.detected_title_id.as_deref(), Some(tid));
        assert!(prev.detected_layout.contains("Kirikae"));

        let paths = CastNXPaths::new(dir.path().join("CastNX"));
        paths.ensure_base_dirs().unwrap();
        let rep = restore_archive_to_slot(
            &paths,
            tid,
            "OCTOPATH TRAVELER II",
            &k_zip,
            SaveSlotKind::DroidplayShared,
        )
        .unwrap();
        assert_eq!(rep.restored_file_count, 1);
        assert_eq!(
            fs::read(paths.dm_host_save_dir(tid).unwrap().join("MJSystemData")).unwrap(),
            b"octopath-k"
        );

        let bad_zip = dir.path().join("evil.zip");
        {
            let f = File::create(&bad_zip).unwrap();
            let mut w = ZipWriter::new(f);
            w.start_file("../escape.bin", SimpleFileOptions::default())
                .unwrap();
            w.write_all(b"boom").unwrap();
            w.finish().unwrap();
        }
        assert!(matches!(
            preview_archive(&bad_zip, tid),
            Err(SaveVaultError::ArchiveInvalid(_))
        ));
    }
}
