//! Thin cross-platform CLI exposing `castnx-core` for CI parity verification and Windows W0/W1 checks.

use castnx_core::brand::PlatformTarget;
use castnx_core::catalog;
use castnx_core::classifier::{group_dropped_paths, SwitchGeneration};
use castnx_core::engine_layout;
use castnx_core::keystore;
use castnx_core::paths::CastNXPaths;
use castnx_core::prod_keys;
use castnx_core::toolchain;
use castnx_core::windows_engines::{self, WindowsEngineOption, WindowsExportRequest};
use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::ExitCode;

fn main() -> ExitCode {
    let args: Vec<String> = env::args().skip(1).collect();
    let Some(cmd) = args.first().map(String::as_str) else {
        eprintln!("Usage: castnx-core-cli <stamp-key|probe|classify|validate-keys|plan-export> [args...]");
        return ExitCode::from(2);
    };

    match cmd {
        "stamp-key" => {
            let repo = args.get(1).map(PathBuf::from).unwrap_or_else(|| PathBuf::from("."));
            match engine_layout::stamp_key(&repo) {
                Ok(key) => {
                    println!("{key}");
                    ExitCode::SUCCESS
                }
                Err(err) => {
                    eprintln!("stamp-key failed: {err}");
                    ExitCode::FAILURE
                }
            }
        }
        "probe" => {
            let repo = args.get(1).map(PathBuf::from);
            let eng = match args.get(2).map(String::as_str) {
                Some("kirikae") => WindowsEngineOption::Kirikae,
                Some("totk") | Some("totk-pc-recomp") => WindowsEngineOption::TotkPcRecomp,
                Some("mkw") | Some("mkw-recomp") => WindowsEngineOption::MkwRecomp,
                _ => WindowsEngineOption::DroidplayX64,
            };
            let paths = CastNXPaths::resolved();
            let report = toolchain::probe_toolchains(
                &paths,
                repo.as_deref(),
                true,
                true,
                Some(eng),
            );
            println!("{}", serde_json::to_string_pretty(&report).unwrap());
            ExitCode::SUCCESS
        }
        "classify" => {
            let inputs: Vec<PathBuf> = args[1..].iter().map(PathBuf::from).collect();
            let groups = group_dropped_paths(&inputs);
            println!("{}", serde_json::to_string_pretty(&groups).unwrap());
            ExitCode::SUCCESS
        }
        "validate-keys" => {
            let Some(path) = args.get(1) else {
                eprintln!("Usage: castnx-core-cli validate-keys <path/to/prod.keys>");
                return ExitCode::from(2);
            };
            let res = prod_keys::validate_file(Path::new(path));
            println!("{}", serde_json::to_string_pretty(&res).unwrap());
            if res.is_valid {
                ExitCode::SUCCESS
            } else {
                ExitCode::FAILURE
            }
        }
        "plan-export" => {
            let title_id = args.get(1).cloned().unwrap_or_else(|| "0100A3501946E000".into());
            let source = args.get(2).cloned().unwrap_or_else(|| "D:\\Dumps\\Game".into());
            let repo = args.get(3).map(PathBuf::from).unwrap_or_else(|| PathBuf::from("."));
            let gen = if title_id.starts_with("0400") {
                SwitchGeneration::Switch2
            } else {
                SwitchGeneration::Switch1
            };
            let paths = CastNXPaths::resolved();
            let report = toolchain::probe_toolchains(&paths, Some(&repo), true, true, None);
            let req = WindowsExportRequest {
                title_id: title_id.clone(),
                display_name: format!("Game-{title_id}"),
                source_path: source,
                switch_generation: gen,
                requires_prod_keys: gen == SwitchGeneration::Switch1,
                platforms: vec![PlatformTarget::WindowsX64, PlatformTarget::Android],
                windows_engine: windows_engines::default_windows_engine(&title_id, gen),
                kirikae_profile_path: None,
                android_export_only: true,
                android_external_romfs: true,
                target_device_serial: None,
                target_device_name: None,
                export_root_dir: None,
                experimental_build: false,
            };
            let win_plan = windows_engines::build_command_plan(
                PlatformTarget::WindowsX64,
                &req,
                &paths,
                &repo,
                &report.resolved,
            )
            .ok();
            let android_plan = windows_engines::build_command_plan(
                PlatformTarget::Android,
                &req,
                &paths,
                &repo,
                &report.resolved,
            )
            .ok();
            let payload = serde_json::json!({
                "titleId": title_id,
                "windowsPlan": win_plan,
                "androidPlan": android_plan,
            });
            println!("{}", serde_json::to_string_pretty(&payload).unwrap());
            ExitCode::SUCCESS
        }
        "import" => {
            let paths = CastNXPaths::resolved();
            let _ = paths.ensure_base_dirs();
            let mut game_inputs = Vec::new();
            for raw in &args[1..] {
                let p = PathBuf::from(raw);
                let is_keys = p
                    .file_name()
                    .and_then(|s| s.to_str())
                    .is_some_and(|n| n.eq_ignore_ascii_case("prod.keys"));
                if is_keys && p.is_file() {
                    let res = prod_keys::validate_file(&p);
                    if !res.is_valid {
                        eprintln!("Invalid prod.keys: {:?}", res.failure_reason);
                        return ExitCode::FAILURE;
                    }
                    let _ = fs::create_dir_all(paths.keys_dir());
                    if let Err(e) = fs::copy(&p, paths.prod_keys_file()) {
                        eprintln!("Failed copying prod.keys: {e}");
                        return ExitCode::FAILURE;
                    }
                } else {
                    game_inputs.push(p);
                }
            }
            let groups = group_dropped_paths(&game_inputs);
            match catalog::upsert_grouped_games(&paths, &groups) {
                Ok(entries) => {
                    println!("{}", serde_json::to_string_pretty(&entries).unwrap());
                    ExitCode::SUCCESS
                }
                Err(e) => {
                    eprintln!("import failed: {e}");
                    ExitCode::FAILURE
                }
            }
        }
        "keystore-setup" => {
            let Some(backup_dir) = args.get(1) else {
                eprintln!("Usage: castnx-core-cli keystore-setup <backup-dir>");
                return ExitCode::from(2);
            };
            let paths = CastNXPaths::resolved();
            match keystore::generate_and_backup(&paths, Path::new(backup_dir), Some("W1 实机验收备份")) {
                Ok(st) => {
                    println!("{}", serde_json::to_string_pretty(&st).unwrap());
                    ExitCode::SUCCESS
                }
                Err(e) => {
                    eprintln!("keystore-setup failed: {e}");
                    ExitCode::FAILURE
                }
            }
        }
        "record-export" => {
            if args.len() < 4 {
                eprintln!("Usage: castnx-core-cli record-export <title-id> <windows|android> <output-dir>");
                return ExitCode::from(2);
            }
            let tid = &args[1];
            let plat = match args[2].as_str() {
                "windows" | "windowsX64" => PlatformTarget::WindowsX64,
                "android" => PlatformTarget::Android,
                other => {
                    eprintln!("Unsupported platform: {other}");
                    return ExitCode::from(2);
                }
            };
            let paths = CastNXPaths::resolved();
            match catalog::record_export_artifact(&paths, tid, plat, Path::new(&args[3])) {
                Ok(entries) => {
                    println!("{}", serde_json::to_string_pretty(&entries).unwrap());
                    ExitCode::SUCCESS
                }
                Err(e) => {
                    eprintln!("record-export failed: {e}");
                    ExitCode::FAILURE
                }
            }
        }
        other => {
            eprintln!("Unknown subcommand: {other}");
            ExitCode::from(2)
        }
    }
}
