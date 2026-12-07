//! Thin cross-platform CLI exposing `castnx-core` for CI parity verification and Windows W0/W1 checks.

use castnx_core::brand::PlatformTarget;
use castnx_core::classifier::{group_dropped_paths, SwitchGeneration};
use castnx_core::engine_layout;
use castnx_core::paths::CastNXPaths;
use castnx_core::prod_keys;
use castnx_core::toolchain;
use castnx_core::windows_engines::{self, WindowsEngineOption, WindowsExportRequest};
use std::env;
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
            let paths = CastNXPaths::resolved();
            let report = toolchain::probe_toolchains(
                &paths,
                repo.as_deref(),
                true,
                true,
                Some(WindowsEngineOption::Kirikae),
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
        other => {
            eprintln!("Unknown subcommand: {other}");
            ExitCode::from(2)
        }
    }
}
