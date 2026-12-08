// Prevents an extra console window on Windows release builds.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod commands;
mod runner;

use commands::AppState;

fn main() {
    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .manage(AppState::discover())
        .invoke_handler(tauri::generate_handler![
            commands::get_app_snapshot,
            commands::probe_host_and_toolchains,
            commands::probe_adb_devices,
            commands::available_engines_for_game,
            commands::import_dropped_paths,
            commands::import_prod_keys,
            commands::plan_export,
            commands::generate_and_backup_keystore,
            commands::import_keystore,
            commands::start_export_session,
            commands::cancel_export_session,
            commands::record_export_completion,
            commands::survey_game_storage,
            commands::free_storage_parts,
            commands::inspect_game_saves,
            commands::list_save_snapshots,
            commands::create_save_snapshot,
            commands::export_save_archive,
            commands::preview_save_archive,
            commands::restore_save_archive,
            commands::migrate_save_between_engines,
            commands::pull_phone_saves,
            commands::push_save_to_phone,
            commands::launch_game_on_phone,
            commands::launch_windows_game,
            commands::reveal_in_explorer,
        ])
        .run(tauri::generate_context!())
        .expect("error while running CastNX Windows launcher");
}
