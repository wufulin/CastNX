//! Typed Tauri 2 IPC commands bridging `windows/ui/` to `castnx-core`.

use crate::runner::ActiveBuildController;
use castnx_core::adb::{self, AdbConnectionState, UsbDebuggingBrandGuide};
use castnx_core::brand::{self, BrandSummary, PlatformTarget};
use castnx_core::catalog::{self, GameCatalogEntry};
use castnx_core::classifier::{self, SwitchGeneration};
use castnx_core::engine_layout::{self, EngineSyncState};
use castnx_core::keystore::{self, CastNXPreferences, KeystoreBackupStatus};
use castnx_core::paths::CastNXPaths;
use castnx_core::prod_keys::{self, ProdKeysValidationResult};
use castnx_core::save_adb::{self, GameSaveOverview, PhonePullReport, SaveTransferReport};
use castnx_core::save_vault::{
    self, SaveArchivePreview, SaveMigrationReport, SaveRestoreReport, SaveSlotKind,
    SaveSnapshotRecord,
};
use castnx_core::storage::{
    self, GameStorageSurvey, StorageDeletablePartId, StorageFreeResult,
};
use castnx_core::toolchain::{self, HostArchAssessment, ToolchainReport};
use castnx_core::windows_engines::{
    self, PlannedCommand, WindowsEngineDescriptor, WindowsEngineOption, WindowsExportRequest,
};
use serde::Serialize;
use std::collections::BTreeSet;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use tauri::{AppHandle, State};

pub struct AppState {
    pub paths: CastNXPaths,
    pub repo_root: Option<PathBuf>,
    pub runner: ActiveBuildController,
}

impl AppState {
    pub fn discover() -> Self {
        let paths = CastNXPaths::resolved();
        let _ = paths.ensure_base_dirs();
        let repo_root = find_repo_root();
        Self {
            paths,
            repo_root,
            runner: ActiveBuildController::default(),
        }
    }
}

fn find_repo_root() -> Option<PathBuf> {
    if let Ok(env_root) = std::env::var("CASTNX_REPO_ROOT") {
        let p = PathBuf::from(env_root);
        if p.join(".upstream-ref").is_file() {
            return Some(p);
        }
    }
    let mut cur = std::env::current_dir().ok()?;
    for _ in 0..5 {
        if cur.join(".upstream-ref").is_file() {
            return Some(cur);
        }
        if !cur.pop() {
            break;
        }
    }
    None
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AppSnapshot {
    pub brand: BrandSummary,
    pub data_root: String,
    pub exports_root: String,
    pub repo_root: Option<String>,
    pub host: HostArchAssessment,
    pub preferences: CastNXPreferences,
    pub keystore_status: KeystoreBackupStatus,
    pub prod_keys_exists: bool,
    pub prod_keys: Option<ProdKeysValidationResult>,
    pub engine_sync: Option<EngineSyncState>,
    pub catalog: Vec<GameCatalogEntry>,
    pub usb_guides: Vec<UsbDebuggingBrandGuide>,
    pub suggested_backups: Vec<(String, String)>,
}

#[tauri::command]
pub fn get_app_snapshot(state: State<'_, AppState>) -> AppSnapshot {
    let prod_keys_file = state.paths.prod_keys_file();
    let prod_keys_exists = prod_keys_file.is_file();
    let prod_keys = if prod_keys_exists {
        Some(prod_keys::validate_file(&prod_keys_file))
    } else {
        None
    };
    let engine_sync = state
        .repo_root
        .as_deref()
        .map(engine_layout::inspect);

    AppSnapshot {
        brand: brand::summary(),
        data_root: state.paths.root.to_string_lossy().to_string(),
        exports_root: state.paths.exports_dir().to_string_lossy().to_string(),
        repo_root: state
            .repo_root
            .as_ref()
            .map(|p| p.to_string_lossy().to_string()),
        host: toolchain::current_host_architecture(),
        preferences: keystore::load_preferences(&state.paths),
        keystore_status: keystore::current_status(&state.paths),
        prod_keys_exists,
        prod_keys,
        engine_sync,
        catalog: catalog::load_catalog(&state.paths),
        usb_guides: adb::usb_debugging_guides(),
        suggested_backups: keystore::suggested_backup_locations()
            .into_iter()
            .map(|(l, p)| (l, p.to_string_lossy().to_string()))
            .collect(),
    }
}

#[tauri::command]
pub fn probe_host_and_toolchains(
    state: State<'_, AppState>,
    for_windows: bool,
    for_android: bool,
    windows_engine: Option<WindowsEngineOption>,
) -> ToolchainReport {
    toolchain::probe_toolchains(
        &state.paths,
        state.repo_root.as_deref(),
        for_windows,
        for_android,
        windows_engine,
    )
}

#[tauri::command]
pub fn probe_adb_devices(state: State<'_, AppState>) -> AdbConnectionState {
    adb::probe_adb_state(&state.paths)
}

#[tauri::command]
pub fn available_engines_for_game(
    title_id: String,
    generation: SwitchGeneration,
) -> Vec<WindowsEngineDescriptor> {
    windows_engines::available_windows_engines(&title_id, generation)
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ImportOutcome {
    pub catalog: Vec<GameCatalogEntry>,
    pub imported_count: usize,
    pub prod_keys_result: Option<ProdKeysValidationResult>,
}

#[tauri::command]
pub fn import_dropped_paths(
    state: State<'_, AppState>,
    paths: Vec<String>,
) -> Result<ImportOutcome, String> {
    let mut game_paths = Vec::new();
    let mut prod_keys_result = None;

    for raw in paths {
        let p = PathBuf::from(&raw);
        let is_keys = p
            .file_name()
            .and_then(|s| s.to_str())
            .is_some_and(|n| n.eq_ignore_ascii_case("prod.keys"));
        if is_keys && p.is_file() {
            prod_keys_result = Some(import_prod_keys_internal(&state.paths, &p)?);
        } else {
            game_paths.push(p);
        }
    }

    let groups = classifier::group_dropped_paths(&game_paths);
    let imported_count = groups.len();
    let catalog = catalog::upsert_grouped_games(&state.paths, &groups)
        .map_err(|e| format!("保存游戏库失败：{e}"))?;

    Ok(ImportOutcome {
        catalog,
        imported_count,
        prod_keys_result,
    })
}

#[tauri::command]
pub fn import_prod_keys(
    state: State<'_, AppState>,
    path: String,
) -> Result<ProdKeysValidationResult, String> {
    import_prod_keys_internal(&state.paths, Path::new(&path))
}

fn import_prod_keys_internal(
    paths: &CastNXPaths,
    src: &Path,
) -> Result<ProdKeysValidationResult, String> {
    let res = prod_keys::validate_file(src);
    if !res.is_valid {
        return Err(res
            .failure_reason
            .unwrap_or_else(|| "prod.keys 校验失败".into()));
    }
    fs::create_dir_all(paths.keys_dir()).map_err(|e| format!("创建 keys 目录失败：{e}"))?;
    fs::copy(src, paths.prod_keys_file()).map_err(|e| format!("复制 prod.keys 失败：{e}"))?;
    Ok(res)
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ExportPlanSummary {
    pub plans: Vec<PlannedCommand>,
    pub requires_keystore_gate: bool,
    pub show_cross_arch_save_warning: bool,
    pub estimated_disk_bytes: u64,
}

#[tauri::command]
pub fn plan_export(
    state: State<'_, AppState>,
    request: WindowsExportRequest,
    source_bytes: u64,
    has_compressed_container: bool,
    game_has_android_build: bool,
) -> Result<ExportPlanSummary, String> {
    let repo = state
        .repo_root
        .as_deref()
        .unwrap_or_else(|| Path::new("."));
    let for_win = request.platforms.contains(&PlatformTarget::WindowsX64);
    let for_and = request.platforms.contains(&PlatformTarget::Android);
    let tc = toolchain::probe_toolchains(
        &state.paths,
        state.repo_root.as_deref(),
        for_win,
        for_and,
        request.windows_engine,
    );

    let mut plans = Vec::new();
    for plat in &request.platforms {
        let planned =
            windows_engines::build_command_plan(*plat, &request, &state.paths, repo, &tc.resolved)
                .map_err(|e| e.to_string())?;
        plans.push(planned);
    }

    let ks_status = keystore::current_status(&state.paths);
    let requires_keystore_gate = for_and && !ks_status.can_proceed_with_android_export;
    let win_eng = request
        .windows_engine
        .or_else(|| windows_engines::default_windows_engine(&request.title_id, request.switch_generation));
    let show_cross_arch_save_warning = win_eng.is_some_and(|e| {
        windows_engines::should_show_cross_arch_save_warning(
            e,
            for_win,
            for_and,
            game_has_android_build,
        )
    });
    let has_seed = state
        .paths
        .build_seed_dir(&request.title_id)
        .is_ok_and(|d| d.join("seed.json").is_file());
    let estimated_disk_bytes = toolchain::estimated_required_disk_bytes(
        source_bytes,
        has_compressed_container,
        has_seed,
        if for_win { win_eng } else { None },
        for_and,
    );

    Ok(ExportPlanSummary {
        plans,
        requires_keystore_gate,
        show_cross_arch_save_warning,
        estimated_disk_bytes,
    })
}

#[tauri::command]
pub fn generate_and_backup_keystore(
    state: State<'_, AppState>,
    backup_dir: String,
    location_label: Option<String>,
) -> Result<KeystoreBackupStatus, String> {
    keystore::generate_and_backup(
        &state.paths,
        Path::new(&backup_dir),
        location_label.as_deref(),
    )
    .map_err(|e| e.to_string())
}

#[tauri::command]
pub fn import_keystore(
    state: State<'_, AppState>,
    source_file: String,
    acknowledged_backup: bool,
) -> Result<KeystoreBackupStatus, String> {
    keystore::import_existing(&state.paths, Path::new(&source_file), acknowledged_backup)
        .map_err(|e| e.to_string())
}

#[tauri::command]
pub fn start_export_session(
    app: AppHandle,
    state: State<'_, AppState>,
    request: WindowsExportRequest,
) -> Result<Vec<PlannedCommand>, String> {
    if request.platforms.contains(&PlatformTarget::Android)
        && !keystore::current_status(&state.paths).can_proceed_with_android_export
    {
        return Err("首次出 Android 包前必须完成签名密钥生成/导入并确认备份（D-004）".into());
    }
    let repo = state
        .repo_root
        .as_deref()
        .unwrap_or_else(|| Path::new("."));
    let for_win = request.platforms.contains(&PlatformTarget::WindowsX64);
    let for_and = request.platforms.contains(&PlatformTarget::Android);
    let tc = toolchain::probe_toolchains(
        &state.paths,
        state.repo_root.as_deref(),
        for_win,
        for_and,
        request.windows_engine,
    );

    let mut plans = Vec::new();
    for plat in &request.platforms {
        plans.push(
            windows_engines::build_command_plan(*plat, &request, &state.paths, repo, &tc.resolved)
                .map_err(|e| e.to_string())?,
        );
    }
    state.runner.spawn_planned_queue(app, plans.clone())?;
    Ok(plans)
}

#[tauri::command]
pub fn cancel_export_session(state: State<'_, AppState>) -> bool {
    state.runner.cancel()
}

#[tauri::command]
pub fn record_export_completion(
    state: State<'_, AppState>,
    title_id: String,
    platform: PlatformTarget,
    output_dir: String,
) -> Result<Vec<GameCatalogEntry>, String> {
    catalog::record_export_artifact(&state.paths, &title_id, platform, Path::new(&output_dir))
        .map_err(|e| format!("更新游戏库导出状态失败：{e}"))
}

#[tauri::command]
pub fn survey_game_storage(
    state: State<'_, AppState>,
    title_id: String,
    game_title: String,
    windows_export_path: Option<String>,
    source_paths: Vec<String>,
) -> Result<GameStorageSurvey, String> {
    let win_path = windows_export_path.as_deref().map(Path::new);
    storage::survey_game_storage(&state.paths, &title_id, &game_title, win_path, &source_paths)
        .map_err(|e| e.to_string())
}

#[tauri::command]
pub fn free_storage_parts(
    state: State<'_, AppState>,
    title_id: String,
    game_title: String,
    windows_export_path: Option<String>,
    source_paths: Vec<String>,
    part_ids: Vec<StorageDeletablePartId>,
) -> Result<StorageFreeResult, String> {
    let win_path = windows_export_path.as_deref().map(Path::new);
    let survey =
        storage::survey_game_storage(&state.paths, &title_id, &game_title, win_path, &source_paths)
            .map_err(|e| e.to_string())?;
    let selected: BTreeSet<StorageDeletablePartId> = part_ids.into_iter().collect();
    storage::free_selected_parts(&state.paths, &survey, &selected).map_err(|e| e.to_string())
}

#[tauri::command]
pub fn inspect_game_saves(
    state: State<'_, AppState>,
    title_id: String,
) -> Result<GameSaveOverview, String> {
    let dev = save_adb::first_connected_device(&state.paths);
    save_adb::inspect_game_saves(&state.paths, &title_id, dev.as_ref()).map_err(|e| e.to_string())
}

#[tauri::command]
pub fn list_save_snapshots(
    state: State<'_, AppState>,
    title_id: String,
) -> Vec<SaveSnapshotRecord> {
    save_vault::list_snapshots(&state.paths, &title_id)
}

#[tauri::command]
pub fn create_save_snapshot(
    state: State<'_, AppState>,
    title_id: String,
    game_title: String,
    slot: SaveSlotKind,
) -> Result<SaveSnapshotRecord, String> {
    let prefix = format!("win-{}-", slot.short_slug());
    save_vault::create_slot_snapshot(&state.paths, &title_id, &game_title, slot, &prefix)
        .map_err(|e| e.to_string())
}

#[tauri::command]
pub fn export_save_archive(
    state: State<'_, AppState>,
    title_id: String,
    game_title: String,
    slot: SaveSlotKind,
    dest_path: String,
) -> Result<usize, String> {
    save_vault::pack_slot_to_archive(&state.paths, &title_id, &game_title, slot, Path::new(&dest_path))
        .map_err(|e| e.to_string())
}

#[tauri::command]
pub fn preview_save_archive(
    archive_path: String,
    title_id: String,
) -> Result<SaveArchivePreview, String> {
    save_vault::preview_archive(Path::new(&archive_path), &title_id).map_err(|e| e.to_string())
}

#[tauri::command]
pub fn restore_save_archive(
    state: State<'_, AppState>,
    title_id: String,
    game_title: String,
    archive_path: String,
    target_slot: Option<SaveSlotKind>,
) -> Result<SaveRestoreReport, String> {
    let slot = target_slot.unwrap_or(SaveSlotKind::DroidplayShared);
    save_vault::restore_archive_to_slot(
        &state.paths,
        &title_id,
        &game_title,
        Path::new(&archive_path),
        slot,
    )
    .map_err(|e| e.to_string())
}

#[tauri::command]
pub fn migrate_save_between_engines(
    state: State<'_, AppState>,
    title_id: String,
    game_title: String,
    from_slot: SaveSlotKind,
    to_slot: SaveSlotKind,
) -> Result<SaveMigrationReport, String> {
    save_vault::migrate_between_slots(&state.paths, &title_id, &game_title, from_slot, to_slot)
        .map_err(|e| e.to_string())
}

#[tauri::command]
pub fn pull_phone_saves(
    state: State<'_, AppState>,
    title_id: String,
    serial: String,
) -> Result<PhonePullReport, String> {
    save_adb::pull_phone_saves(&state.paths, &serial, &title_id).map_err(|e| e.to_string())
}

#[tauri::command]
pub fn push_save_to_phone(
    state: State<'_, AppState>,
    title_id: String,
    game_title: String,
    serial: String,
    slot: Option<SaveSlotKind>,
    archive_path: Option<String>,
) -> Result<SaveTransferReport, String> {
    if let Some(arch) = archive_path.as_deref().filter(|s| !s.trim().is_empty()) {
        save_adb::push_archive_to_phone(&state.paths, Path::new(arch), &title_id, &serial)
            .map_err(|e| e.to_string())
    } else {
        let s = slot.unwrap_or(SaveSlotKind::DroidplayShared);
        save_adb::push_slot_to_phone(&state.paths, &title_id, &game_title, s, &serial)
            .map_err(|e| e.to_string())
    }
}

#[tauri::command]
pub fn launch_game_on_phone(
    state: State<'_, AppState>,
    title_id: String,
    serial: String,
) -> bool {
    save_adb::launch_game_on_phone(&state.paths, &serial, &title_id)
}

#[tauri::command]
pub fn launch_windows_game(
    state: State<'_, AppState>,
    exe_path: String,
    title_id: String,
) -> Result<(), String> {
    let exe = Path::new(&exe_path);
    if !exe.is_file() {
        return Err(format!("找不到游戏可执行文件：{exe_path}"));
    }
    let mut cmd = Command::new(exe);
    let dir = exe.parent();
    if let Some(d) = dir {
        cmd.current_dir(d);
    }
    let is_droidplay_x64 = dir.is_some_and(|d| d.join("castnx-win.json").is_file() && d.join("code").is_dir())
        || exe.file_name().and_then(|n| n.to_str()).is_some_and(|n| n.starts_with("dmhost_x64_"));
    if is_droidplay_x64 {
        if let Some(d) = dir {
            cmd.arg(d.join("code"));
            let romfs_img = d.join("RomFS.img");
            let romfs_dir = d.join("RomFS");
            if romfs_img.is_file() {
                cmd.env("DM_ROMFS", romfs_img);
            } else if romfs_dir.is_dir() {
                cmd.env("DM_ROMFS", romfs_dir);
            }
            let spv = d.join("spv");
            if spv.is_dir() { cmd.env("DM_SPV_DIR", spv); }
            let font = d.join("font");
            if font.is_dir() { cmd.env("DM_FONT_DIR", font); }
            let aoc = d.join("aoc");
            if aoc.is_dir() { cmd.env("DM_AOC_DIR", aoc); }
        }
        if let Ok(save_dir) = state.paths.dm_host_save_dir(&title_id) {
            let _ = fs::create_dir_all(&save_dir);
            cmd.env("DM_SAVE", save_dir);
        }
        if let Ok(tid) = brand::normalize_title_id(&title_id) {
            let cache_dir = state.paths.root.join("cache").join(&tid);
            let _ = fs::create_dir_all(&cache_dir);
            cmd.env("DM_PIPELINE_CACHE", cache_dir.join("pipeline.cache"));
        }
        cmd.env("DM_AUDIO", "1").env("DM_OPMODE", "1");
        if std::env::var_os("DM_LANG").is_none() {
            let manifest_lang = dir
                .and_then(|d| fs::read_to_string(d.join("castnx-win.json")).ok())
                .and_then(|raw| serde_json::from_str::<serde_json::Value>(&raw).ok())
                .and_then(|val| {
                    val.get("defaultLang")
                        .and_then(|v| v.as_str())
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                        .map(ToString::to_string)
                });
            cmd.env(
                "DM_LANG",
                manifest_lang.unwrap_or_else(brand::detect_default_dm_lang),
            );
        }
    } else if let Ok(save_dir) = state.paths.kirikae_save_dir(&title_id) {
        let _ = fs::create_dir_all(&save_dir);
        cmd.env("KIRIKAE_SAVES", save_dir);
    }
    cmd.spawn()
        .map(|_| ())
        .map_err(|e| format!("启动游戏失败：{e}"))
}

#[tauri::command]
pub fn reveal_in_explorer(path: String) -> Result<(), String> {
    let target = Path::new(&path);
    if !target.exists() {
        return Err(format!("路径不存在：{path}"));
    }
    #[cfg(target_os = "windows")]
    {
        let mut cmd = Command::new("explorer.exe");
        if target.is_dir() {
            cmd.arg(&path);
        } else {
            cmd.args(["/select,", &path]);
        }
        cmd.spawn().map_err(|e| e.to_string())?;
    }
    #[cfg(target_os = "macos")]
    {
        Command::new("open")
            .args(if target.is_dir() { vec![path] } else { vec!["-R".into(), path] })
            .spawn()
            .map_err(|e| e.to_string())?;
    }
    #[cfg(all(not(target_os = "windows"), not(target_os = "macos")))]
    {
        let dir = if target.is_dir() {
            target.to_path_buf()
        } else {
            target.parent().unwrap_or(target).to_path_buf()
        };
        Command::new("xdg-open")
            .arg(dir)
            .spawn()
            .map_err(|e| e.to_string())?;
    }
    Ok(())
}
