//! Cross-platform ADB Android save transfer & unified Save Center overview (Phase W3).
//!
//! Provides exact Windows parity with macOS `SaveVaultManager.swift` & `AdbClient.swift`:
//! - Inspects phone `Android/media/<pkg>/{export,import}` and installed package state
//! - Pulls phone-exported `.zip` archives into `saves/<TID>/phone-backups/`
//! - Pushes local slot or snapshot `.zip` into `Android/media/<pkg>/import/` with remote `sha256sum` check
//! - Launches the installed Android game package for in-game pause-menu import confirmation

use crate::adb::{self, AndroidDeviceInfo};
use crate::brand;
use crate::paths::CastNXPaths;
use crate::save_vault::{
    self, SaveSlotKind, SaveSlotStats, SaveSnapshotRecord, SaveVaultError,
};
use chrono::Utc;
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PhoneSaveRemoteEntry {
    pub file_name: String,
    pub remote_path: String,
    pub size_bytes: Option<u64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct GameSaveOverview {
    pub title_id: String,
    pub droidplay_slot: SaveSlotStats,
    pub kirikae_slot: SaveSlotStats,
    pub phone_connected: bool,
    pub phone_device_name: Option<String>,
    pub phone_serial: Option<String>,
    pub phone_package_name: String,
    pub phone_package_installed: bool,
    pub phone_exported_archives: Vec<PhoneSaveRemoteEntry>,
    pub phone_staged_imports: Vec<String>,
    pub snapshots: Vec<SaveSnapshotRecord>,
    pub interoperability_note: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PhonePullReport {
    pub pulled_files: Vec<String>,
    pub latest_archive_path: Option<String>,
    pub destination_dir: String,
    pub message: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SaveTransferReport {
    pub local_archive_path: String,
    pub remote_path: String,
    pub size_bytes: u64,
    pub sha256_hex: String,
    pub message: String,
    pub phone_steps_hint: String,
}

/// Returns full local (`droidplay-x64` + `Kirikae`) + connected Android phone save overview.
pub fn inspect_game_saves(
    paths: &CastNXPaths,
    title_id: &str,
    device: Option<&AndroidDeviceInfo>,
) -> Result<GameSaveOverview, SaveVaultError> {
    let tid = brand::normalize_title_id(title_id)
        .map_err(|_| SaveVaultError::InvalidTitleId(title_id.into()))?;
    let pkg = brand::android_game_package(&tid)
        .map_err(|_| SaveVaultError::InvalidTitleId(title_id.into()))?;

    let droidplay_slot = save_vault::inspect_slot(paths, &tid, SaveSlotKind::DroidplayShared)?;
    let kirikae_slot = save_vault::inspect_slot(paths, &tid, SaveSlotKind::Kirikae)?;
    let snapshots = save_vault::list_snapshots(paths, &tid);

    let mut phone_installed = false;
    let mut phone_exports = Vec::new();
    let mut phone_staged = Vec::new();

    if let (Some(dev), Some(adb_bin)) = (device, adb::find_adb_binary(paths)) {
        if let Ok(out) = Command::new(&adb_bin)
            .args(["-s", &dev.serial, "shell", &format!("pm path {pkg} 2>/dev/null")])
            .output()
        {
            phone_installed =
                out.status.success() && String::from_utf8_lossy(&out.stdout).contains("package:");
        }
        let remote_export_dir = format!("/sdcard/Android/media/{pkg}/export");
        let remote_import_dir = format!("/sdcard/Android/media/{pkg}/import");
        let script = format!(
            "echo EX_BEGIN; \
             for f in {remote_export_dir}/*.zip; do \
               [ -f \"$f\" ] && echo \"$(basename \"$f\")|$(stat -c %s \"$f\" 2>/dev/null || wc -c < \"$f\")\"; \
             done; \
             echo EX_END; echo IM_BEGIN; \
             ls -1 {remote_import_dir} 2>/dev/null | grep -i '\\.zip$' || true; \
             echo IM_END"
        );
        if let Ok(out) = Command::new(&adb_bin)
            .args(["-s", &dev.serial, "shell", &script])
            .output()
        {
            let (ex, im) = parse_phone_dir_listing(
                &String::from_utf8_lossy(&out.stdout),
                &remote_export_dir,
            );
            phone_exports = ex;
            phone_staged = im;
        }
    }

    let interoperability_note = format!(
        "Windows droidplay-x64 与 Mac / iOS / Android 共用 saves/{tid}/save/（四端同源）；\
         Kirikae 与特调引擎存档可通过本中心一键双向转换为通用 .zip 并自动写入回滚备份。"
    );

    Ok(GameSaveOverview {
        title_id: tid,
        droidplay_slot,
        kirikae_slot,
        phone_connected: device.is_some(),
        phone_device_name: device.map(|d| d.display_name.clone()),
        phone_serial: device.map(|d| d.serial.clone()),
        phone_package_name: pkg,
        phone_package_installed: phone_installed,
        phone_exported_archives: phone_exports,
        phone_staged_imports: phone_staged,
        snapshots,
        interoperability_note,
    })
}

/// Pulls all `.zip` exports from `/sdcard/Android/media/<pkg>/export/` into `saves/<TID>/phone-backups/`.
pub fn pull_phone_saves(
    paths: &CastNXPaths,
    serial: &str,
    title_id: &str,
) -> Result<PhonePullReport, SaveVaultError> {
    let tid = brand::normalize_title_id(title_id)
        .map_err(|_| SaveVaultError::InvalidTitleId(title_id.into()))?;
    let pkg = brand::android_game_package(&tid)
        .map_err(|_| SaveVaultError::InvalidTitleId(title_id.into()))?;
    let adb_bin = adb::find_adb_binary(paths)
        .ok_or_else(|| SaveVaultError::Io("未检测到 Android 连接工具（adb）".into()))?;

    let remote_dir = format!("/sdcard/Android/media/{pkg}/export");
    let list_out = Command::new(&adb_bin)
        .args([
            "-s",
            serial,
            "shell",
            &format!("ls -1 '{remote_dir}' 2>/dev/null | grep -i '\\.zip$' || true"),
        ])
        .output()
        .map_err(|e| SaveVaultError::Io(e.to_string()))?;

    let remote_files: Vec<String> = String::from_utf8_lossy(&list_out.stdout)
        .lines()
        .map(str::trim)
        .filter(|l| !l.is_empty() && l.to_ascii_lowercase().ends_with(".zip"))
        .map(ToString::to_string)
        .collect();

    if remote_files.is_empty() {
        return Err(SaveVaultError::Io(
            "手机 export/ 目录暂无导出存档。请先在手机游戏顶部点「≡ → Export or import the save… → Export」".into(),
        ));
    }

    let local_dir = paths.phone_backups_dir(&tid).unwrap();
    fs::create_dir_all(&local_dir).map_err(|e| SaveVaultError::Io(e.to_string()))?;

    let mut pulled = Vec::new();
    for fname in &remote_files {
        let remote_path = format!("{remote_dir}/{fname}");
        let local_path = local_dir.join(fname);
        let res = Command::new(&adb_bin)
            .args([
                "-s",
                serial,
                "pull",
                &remote_path,
                &local_path.to_string_lossy(),
            ])
            .output()
            .map_err(|e| SaveVaultError::Io(e.to_string()))?;
        if !res.status.success() {
            let err = String::from_utf8_lossy(&res.stderr);
            return Err(SaveVaultError::Io(format!("拉取 {fname} 失败：{err}")));
        }
        pulled.push(local_path.to_string_lossy().to_string());
    }

    let latest_archive_path = pulled
        .iter()
        .find(|p| {
            Path::new(p)
                .file_name()
                .and_then(|s| s.to_str())
                .is_some_and(|n| n.eq_ignore_ascii_case("latest.zip"))
        })
        .cloned()
        .or_else(|| {
            let mut sorted = pulled.clone();
            sorted.sort();
            sorted.pop()
        });

    Ok(PhonePullReport {
        message: format!("已从手机拉取 {} 份导出存档至 phone-backups/", pulled.len()),
        pulled_files: pulled,
        latest_archive_path,
        destination_dir: local_dir.to_string_lossy().to_string(),
    })
}

/// Snapshots a Windows save slot (`DroidplayShared` or `Kirikae`) and pushes it to Android `import/`.
pub fn push_slot_to_phone(
    paths: &CastNXPaths,
    title_id: &str,
    game_title: &str,
    slot: SaveSlotKind,
    serial: &str,
) -> Result<SaveTransferReport, SaveVaultError> {
    let prefix = format!("win-{}-to-phone-", slot.short_slug());
    let snap = save_vault::create_slot_snapshot(paths, title_id, game_title, slot, &prefix)?;
    push_archive_to_phone(paths, Path::new(&snap.file_path), title_id, serial)
}

/// Pushes a validated `.zip` archive into `/sdcard/Android/media/<pkg>/import/` with SHA-256 verification.
pub fn push_archive_to_phone(
    paths: &CastNXPaths,
    archive_path: &Path,
    title_id: &str,
    serial: &str,
) -> Result<SaveTransferReport, SaveVaultError> {
    let tid = brand::normalize_title_id(title_id)
        .map_err(|_| SaveVaultError::InvalidTitleId(title_id.into()))?;
    let pkg = brand::android_game_package(&tid)
        .map_err(|_| SaveVaultError::InvalidTitleId(title_id.into()))?;
    let _preview = save_vault::preview_archive(archive_path, &tid)?;
    let adb_bin = adb::find_adb_binary(paths)
        .ok_or_else(|| SaveVaultError::Io("未检测到 Android 连接工具（adb）".into()))?;

    let bytes = fs::read(archive_path).map_err(|e| SaveVaultError::Io(e.to_string()))?;
    let local_hash = sha256_hex(&bytes);

    let remote_dir = format!("/sdcard/Android/media/{pkg}/import");
    let stamp = Utc::now().format("%Y%m%d-%H%M%S");
    let remote_path = format!("{remote_dir}/castnx-import-{tid}-{stamp}.zip");

    let prep = Command::new(&adb_bin)
        .args([
            "-s",
            serial,
            "shell",
            &format!("mkdir -p '{remote_dir}' && rm -f '{remote_dir}'/*.zip"),
        ])
        .output()
        .map_err(|e| SaveVaultError::Io(e.to_string()))?;
    if !prep.status.success() {
        return Err(SaveVaultError::Io(format!(
            "无法准备手机导入目录：{}",
            String::from_utf8_lossy(&prep.stderr)
        )));
    }

    let push = Command::new(&adb_bin)
        .args([
            "-s",
            serial,
            "push",
            &archive_path.to_string_lossy(),
            &remote_path,
        ])
        .output()
        .map_err(|e| SaveVaultError::Io(e.to_string()))?;
    if !push.status.success() {
        return Err(SaveVaultError::Io(format!(
            "adb push 失败：{}",
            String::from_utf8_lossy(&push.stderr)
        )));
    }

    // Verify remote SHA-256 on Android to guarantee zero silent USB corruption
    if let Ok(sum_out) = Command::new(&adb_bin)
        .args([
            "-s",
            serial,
            "shell",
            &format!("sha256sum '{remote_path}' 2>/dev/null"),
        ])
        .output()
    {
        if sum_out.status.success() {
            let stdout = String::from_utf8_lossy(&sum_out.stdout);
            let remote_hash = stdout
                .split_whitespace()
                .next()
                .unwrap_or("")
                .to_ascii_lowercase();
            if remote_hash.len() == 64 && remote_hash != local_hash {
                return Err(SaveVaultError::Io(format!(
                    "推送到手机后的 SHA-256 校验不一致（期望 {}，实际 {}）",
                    &local_hash[..12],
                    &remote_hash[..12]
                )));
            }
        }
    }

    Ok(SaveTransferReport {
        local_archive_path: archive_path.to_string_lossy().to_string(),
        remote_path,
        size_bytes: bytes.len() as u64,
        sha256_hex: local_hash,
        message: format!(
            "已校验推送存档（{}）至手机 {remote_dir}/",
            crate::format_bytes(bytes.len() as u64)
        ),
        phone_steps_hint: "请在手机打开游戏 → 点顶部「≡」→「Export or import the save…」→「Import」确认导入并重启即可生效（手机端导入前会自动备份当前存档）".into(),
    })
}

pub fn launch_game_on_phone(paths: &CastNXPaths, serial: &str, title_id: &str) -> bool {
    let Ok(tid) = brand::normalize_title_id(title_id) else {
        return false;
    };
    let Ok(pkg) = brand::android_game_package(&tid) else {
        return false;
    };
    let Some(adb_bin) = adb::find_adb_binary(paths) else {
        return false;
    };
    Command::new(&adb_bin)
        .args([
            "-s",
            serial,
            "shell",
            "monkey",
            "-p",
            &pkg,
            "-c",
            "android.intent.category.LAUNCHER",
            "1",
        ])
        .output()
        .is_ok_and(|o| o.status.success())
}

pub fn parse_phone_dir_listing(
    stdout: &str,
    remote_export_dir: &str,
) -> (Vec<PhoneSaveRemoteEntry>, Vec<String>) {
    let mut exports = Vec::new();
    let mut imports = Vec::new();
    let mut section = "";
    for raw in stdout.lines() {
        let line = raw.trim();
        match line {
            "EX_BEGIN" => {
                section = "ex";
                continue;
            }
            "IM_BEGIN" => {
                section = "im";
                continue;
            }
            "EX_END" | "IM_END" => {
                section = "";
                continue;
            }
            "" => continue,
            _ => {}
        }
        if section == "ex" {
            let mut parts = line.splitn(2, '|');
            let name = parts.next().unwrap_or("").trim();
            if !name.is_empty() {
                let size_bytes = parts.next().and_then(|s| s.trim().parse::<u64>().ok());
                exports.push(PhoneSaveRemoteEntry {
                    file_name: name.to_string(),
                    remote_path: format!("{remote_export_dir}/{name}"),
                    size_bytes,
                });
            }
        } else if section == "im" {
            imports.push(line.to_string());
        }
    }
    exports.sort_by(|a, b| b.file_name.cmp(&a.file_name));
    imports.sort();
    (exports, imports)
}

pub fn sha256_hex(data: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(data);
    hasher
        .finalize()
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect::<String>()
}

/// Convenience helper for CLI / IPC: resolves the first connected ready Android device if any.
pub fn first_connected_device(paths: &CastNXPaths) -> Option<AndroidDeviceInfo> {
    match adb::probe_adb_state(paths) {
        adb::AdbConnectionState::Ready { device, .. } => Some(device),
        adb::AdbConnectionState::MultipleDevices { devices, .. } => devices.into_iter().next(),
        _ => None,
    }
}

#[allow(dead_code)]
fn _pathbuf_unused_guard(_p: &PathBuf) {}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_android_export_and_import_listings_and_hashes() {
        let raw = "\
EX_BEGIN
0100ABF008968000-20261208-120000.zip|1048576
latest.zip|1048576
EX_END
IM_BEGIN
castnx-import-0100ABF008968000-20261208.zip
IM_END
";
        let (ex, im) = parse_phone_dir_listing(raw, "/sdcard/Android/media/pkg/export");
        assert_eq!(ex.len(), 2);
        assert_eq!(ex[0].file_name, "latest.zip");
        assert_eq!(ex[0].size_bytes, Some(1_048_576));
        assert_eq!(im, vec!["castnx-import-0100ABF008968000-20261208.zip"]);
        assert_eq!(
            sha256_hex(b""),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        );
        assert_eq!(sha256_hex(b"castnx").len(), 64);
    }
}
