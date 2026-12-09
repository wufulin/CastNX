//! Windows 11 x64 engine catalog, license compliance guard, and dual-platform command planner.
//!
//! Strictly permits MIT / Apache-2.0 / 0BSD engines only (per `AGENTS.md` & `docs/04-windows-spec.md`).
//! GPL / AGPL / unlicensed recompiler repositories are NEVER integrated.

use crate::brand::{self, PlatformTarget};
use crate::classifier::SwitchGeneration;
use crate::paths::CastNXPaths;
use crate::toolchain::ResolvedWindowsToolchains;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use thiserror::Error;

pub const TOTK_TITLE_ID: &str = "0100F2C0115B6000";
pub const MKW_SWITCH2_TITLE_ID: &str = "0400C3F00006E000";

/// Permissive Windows x64 engines modeled in CastNX (`docs/04-windows-spec.md` §2 & D-011).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum WindowsEngineOption {
    /// valentderah/totk-pc-recomp — Tuned TotK 1.1.0 / 1.2.1 / 1.4.3 (MIT).
    TotkPcRecomp,
    /// adriadam10/mkw-recomp — Tuned Mario Kart World Switch 2 1.0.0 / 1.8.0 / 1.9.0 (MIT).
    MkwRecomp,
    /// enjoyerofslop/droidplay-core x64 host (dynarmic 0BSD + MIT) — four-platform unified default.
    DroidplayX64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum EngineAvailability {
    ReadyForW0W1,
    ReadyForW2,
    PlannedW2,
}

impl EngineAvailability {
    pub fn is_ready(self) -> bool {
        matches!(self, Self::ReadyForW0W1 | Self::ReadyForW2)
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct WindowsEngineDescriptor {
    pub id: WindowsEngineOption,
    pub display_name: String,
    pub short_name: String,
    pub repository_slug: String,
    pub spdx_license: String,
    pub is_tuned: bool,
    pub availability: EngineAvailability,
    pub supported_generation: Option<SwitchGeneration>,
    pub accepted_inputs: String,
    pub save_badge: String,
    pub shares_save_with_android: bool,
    pub peak_disk_gib: u32,
    pub notes: String,
}

impl WindowsEngineOption {
    pub fn descriptor(self) -> WindowsEngineDescriptor {
        match self {
            Self::TotkPcRecomp => WindowsEngineDescriptor {
                id: self,
                display_name: "TotK Recomp 单作特调（王国之泪）".into(),
                short_name: "TotK 特调".into(),
                repository_slug: "valentderah/totk-pc-recomp".into(),
                spdx_license: "MIT".into(),
                is_tuned: true,
                availability: EngineAvailability::ReadyForW0W1,
                supported_generation: Some(SwitchGeneration::Switch1),
                accepted_inputs: "本体 + 1.1.0 / 1.2.1 / 1.4.3 更新（NSP/XCI/NSZ/XCZ）+ prod.keys".into(),
                save_badge: "独立存档 · 存档中心支持双向迁移".into(),
                shares_save_with_android: false,
                peak_disk_gib: 36,
                notes: "支持 60–144 fps、超宽屏、HDR 与按需下载 DLSS/FSR 4（NSP 构建峰值约 36 GiB，NSZ 实测峰值约 49.5 GiB，完成后约 19–20 GiB）".into(),
            },
            Self::MkwRecomp => WindowsEngineDescriptor {
                id: self,
                display_name: "MKW Recomp 单作特调（马力欧卡丁车：世界）".into(),
                short_name: "MKW 特调".into(),
                repository_slug: "adriadam10/mkw-recomp".into(),
                spdx_license: "MIT".into(),
                is_tuned: true,
                availability: EngineAvailability::ReadyForW0W1,
                supported_generation: Some(SwitchGeneration::Switch2),
                accepted_inputs: "Switch 2 1.0.0 / 1.8.0 / 1.9.0 已解密目录、.nup 或 .nx（免密钥）".into(),
                save_badge: "独立存档 · 存档中心支持双向迁移".into(),
                shares_save_with_android: false,
                peak_disk_gib: 30,
                notes: "首次构建将按 NVIDIA 许可在用户机下载 nvdisasm/ptxas（约 126 MB），需约 30 GiB 空间".into(),
            },
            Self::DroidplayX64 => WindowsEngineDescriptor {
                id: self,
                display_name: "droidplay-core x64 宿主（dynarmic JIT · 四端同源）".into(),
                short_name: "droidplay x64（四端同源）".into(),
                repository_slug: "enjoyerofslop/droidplay-core".into(),
                spdx_license: "MIT + 0BSD".into(),
                is_tuned: false,
                availability: EngineAvailability::ReadyForW2,
                supported_generation: None,
                accepted_inputs: "NSP / XCI / NSZ / XCZ / .nup 或共享 build-seeds（支持本体 + 更新 + DLC）".into(),
                save_badge: "四端同源 · 与 Mac / iOS / Android 存档互通".into(),
                shares_save_with_android: true,
                peak_disk_gib: 16,
                notes: "复用 dm/host HLE、167+ 游戏 Profile、Vulkan 渲染、WASAPI 音频与 XInput 手柄；DM_SAVE 四端互通".into(),
            },
        }
    }

    pub fn dir_slug(self) -> &'static str {
        match self {
            Self::TotkPcRecomp => "totk-pc-recomp",
            Self::MkwRecomp => "mkw-recomp",
            Self::DroidplayX64 => "droidplay-x64",
        }
    }
}

/// Returns tuned Windows x64 engines strictly matching `title_id` (empty if no tuned port exists).
pub fn tuned_windows_engines(title_id: &str) -> Vec<WindowsEngineOption> {
    let Ok(tid) = brand::normalize_title_id(title_id) else {
        return Vec::new();
    };
    let mut out = Vec::new();
    if tid == TOTK_TITLE_ID {
        out.push(WindowsEngineOption::TotkPcRecomp);
    }
    if tid == MKW_SWITCH2_TITLE_ID {
        out.push(WindowsEngineOption::MkwRecomp);
    }
    out
}

/// Returns all Windows engine descriptors to display in the Export Page engine drawer for `title_id`.
pub fn available_windows_engines(
    title_id: &str,
    _generation: SwitchGeneration,
) -> Vec<WindowsEngineDescriptor> {
    let mut options = Vec::new();
    for tuned in tuned_windows_engines(title_id) {
        options.push(tuned.descriptor());
    }
    options.push(WindowsEngineOption::DroidplayX64.descriptor());
    options
}

/// Selects the default Windows engine for a given game:
/// - Tuned engine when TitleID matches TotK or MKW Switch 2;
/// - droidplay-core x64 (Phase W2) for all other Switch 1 / Switch 2 games (four-platform unified).
pub fn default_windows_engine(
    title_id: &str,
    _generation: SwitchGeneration,
) -> Option<WindowsEngineOption> {
    if let Some(first_tuned) = tuned_windows_engines(title_id).into_iter().next() {
        return Some(first_tuned);
    }
    Some(WindowsEngineOption::DroidplayX64)
}

/// Cross-architecture save incompatibility notice when Windows + Android are co-selected (or Android exists).
pub fn should_show_cross_arch_save_warning(
    windows_engine: WindowsEngineOption,
    windows_selected: bool,
    android_selected: bool,
    game_has_android_build: bool,
) -> bool {
    if !windows_selected {
        return false;
    }
    if windows_engine.descriptor().shares_save_with_android {
        return false;
    }
    android_selected || game_has_android_build
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WindowsExportRequest {
    pub title_id: String,
    pub display_name: String,
    pub source_path: String,
    pub switch_generation: SwitchGeneration,
    pub requires_prod_keys: bool,
    pub platforms: Vec<PlatformTarget>,
    pub windows_engine: Option<WindowsEngineOption>,
    pub android_export_only: bool,
    pub android_external_romfs: bool,
    pub target_device_serial: Option<String>,
    pub target_device_name: Option<String>,
    pub export_root_dir: Option<String>,
    pub experimental_build: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PlannedCommand {
    pub platform: PlatformTarget,
    pub executable: String,
    pub arguments: Vec<String>,
    pub env_overrides: BTreeMap<String, String>,
    pub output_dir: String,
    pub working_dir: String,
    pub reused_seed: bool,
    pub summary: String,
}

#[derive(Debug, Error, Clone, PartialEq, Eq)]
pub enum PlanError {
    #[error("无效的 TitleID：{0}")]
    InvalidTitleId(String),
    #[error("当前 Windows 启动器不支持直接构建平台：{0}")]
    UnsupportedPlatform(String),
    #[error("该引擎尚未开放（{0}），当前无法用于构建")]
    EngineNotAvailable(String),
    #[error("未找到所需构建工具：{0}")]
    MissingTool(String),
}

/// Builds the exact executable invocation and isolated environment for a target platform on Windows.
pub fn build_command_plan(
    platform: PlatformTarget,
    request: &WindowsExportRequest,
    paths: &CastNXPaths,
    repo_root: &Path,
    tools: &ResolvedWindowsToolchains,
) -> Result<PlannedCommand, PlanError> {
    let tid = brand::normalize_title_id(&request.title_id)
        .map_err(|_| PlanError::InvalidTitleId(request.title_id.clone()))?;
    let export_root = request
        .export_root_dir
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| paths.exports_dir());

    match platform {
        PlatformTarget::WindowsX64 => {
            let engine = request
                .windows_engine
                .or_else(|| default_windows_engine(&tid, request.switch_generation))
                .ok_or_else(|| {
                    PlanError::EngineNotAvailable(
                        "Switch 2 通用 x64 引擎尚未就绪（仅支持马力欧卡丁车：世界单作特调或出 Android APK）"
                            .into(),
                    )
                })?;
            if !engine.descriptor().availability.is_ready() {
                return Err(PlanError::EngineNotAvailable(engine.descriptor().display_name));
            }
            let safe_name = crate::sanitize_filename(&request.display_name);
            let out_dir = export_root.join("windows").join(&safe_name);
            let mut env_overrides = BTreeMap::new();
            env_overrides.insert(
                "CASTNX_DATA_DIR".into(),
                paths.root.to_string_lossy().to_string(),
            );
            env_overrides.insert("PYTHONUTF8".into(), "1".into());
            env_overrides.insert("PYTHONIOENCODING".into(), "utf-8".into());

            match engine {
                WindowsEngineOption::TotkPcRecomp => {
                    let setup_bin = tools.totk_setup_path.clone().unwrap_or_else(|| {
                        paths
                            .x64_engine_dir("totk-pc-recomp")
                            .join("TotK-Setup.exe")
                            .to_string_lossy()
                            .to_string()
                    });
                    Ok(PlannedCommand {
                        platform,
                        executable: setup_bin,
                        arguments: Vec::new(),
                        env_overrides,
                        output_dir: out_dir.to_string_lossy().to_string(),
                        working_dir: paths
                            .x64_engine_dir("totk-pc-recomp")
                            .to_string_lossy()
                            .to_string(),
                        reused_seed: false,
                        summary: format!("启动 TotK Recomp 安装器（目标目录 {}）", out_dir.display()),
                    })
                }
                WindowsEngineOption::MkwRecomp => {
                    let mkw_bin = tools.mkw_launcher_path.clone().unwrap_or_else(|| {
                        paths
                            .x64_engine_dir("mkw-recomp")
                            .join("mkw-recomp.exe")
                            .to_string_lossy()
                            .to_string()
                    });
                    Ok(PlannedCommand {
                        platform,
                        executable: mkw_bin,
                        arguments: Vec::new(),
                        env_overrides,
                        output_dir: out_dir.to_string_lossy().to_string(),
                        working_dir: paths
                            .x64_engine_dir("mkw-recomp")
                            .to_string_lossy()
                            .to_string(),
                        reused_seed: false,
                        summary: format!("启动 MKW Recomp 构建器（目标目录 {}）", out_dir.display()),
                    })
                }
                WindowsEngineOption::DroidplayX64 => {
                    let python = tools
                        .python_path
                        .clone()
                        .ok_or_else(|| PlanError::MissingTool("Python 3.12+ 隔离环境".into()))?;
                    let script = repo_root
                        .join(brand::ENGINE_DIR_NAME)
                        .join("scripts")
                        .join("build_windows_x64_from_nsp.py");
                    let seed_dir = paths.build_seed_dir(&tid).ok();
                    let reused_seed = seed_dir.as_ref().is_some_and(|d| d.join("seed.json").is_file());
                    let input_arg = if reused_seed {
                        seed_dir.unwrap().to_string_lossy().to_string()
                    } else {
                        request.source_path.clone()
                    };
                    let save_dir = paths.dm_host_save_dir(&tid).map_err(|_| PlanError::InvalidTitleId(tid.clone()))?;
                    let mut args = vec![
                        "-B".into(),
                        script.to_string_lossy().to_string(),
                        input_arg,
                        "--title-id".into(),
                        tid.clone(),
                        "--out".into(),
                        out_dir.to_string_lossy().to_string(),
                        "--save-dir".into(),
                        save_dir.to_string_lossy().to_string(),
                        "--save-seed".into(),
                        paths.build_seeds_dir().to_string_lossy().to_string(),
                        "--progress".into(),
                        "json".into(),
                    ];
                    if request.requires_prod_keys && !reused_seed && paths.prod_keys_file().is_file() {
                        args.push("-k".into());
                        args.push(paths.prod_keys_file().to_string_lossy().to_string());
                    }
                    if let Some(v) = tools.llvm_mingw_dir.as_deref() { args.extend(["--llvm-mingw".into(), v.to_string()]); }
                    if let Some(v) = tools.dynarmic_dir.as_deref() { args.extend(["--dynarmic".into(), v.to_string()]); }
                    if let Some(v) = tools.dynarmic_build_dir.as_deref() { args.extend(["--dynarmic-build".into(), v.to_string()]); }
                    if let Some(v) = tools.cmake_path.as_deref() { args.extend(["--cmake".into(), v.to_string()]); }
                    if let Some(v) = tools.ninja_path.as_deref() { args.extend(["--ninja".into(), v.to_string()]); }
                    if let Some(v) = tools.glslc_path.as_deref() { args.extend(["--glslc".into(), v.to_string()]); }
                    if request.experimental_build { args.push("--experimental".into()); }
                    env_overrides.insert("DM_SAVE".into(), save_dir.to_string_lossy().to_string());
                    env_overrides.insert("PYTHONUNBUFFERED".into(), "1".into());
                    inject_dotnet_env(tools, paths, &mut env_overrides);
                    Ok(PlannedCommand {
                        platform,
                        executable: python,
                        arguments: args,
                        env_overrides,
                        output_dir: out_dir.to_string_lossy().to_string(),
                        working_dir: repo_root.to_string_lossy().to_string(),
                        reused_seed,
                        summary: format!("droidplay-x64 原生宿主打包（四端同源）→ {}", out_dir.display()),
                    })
                }
            }
        }
        PlatformTarget::Android => {
            let python = tools
                .python_path
                .clone()
                .ok_or_else(|| PlanError::MissingTool("Python 3.12+ 隔离环境".into()))?;
            let script = repo_root
                .join(brand::ENGINE_DIR_NAME)
                .join("scripts")
                .join("build_android_from_nsp.py");
            let android_dir = export_root.join("android").join(&tid);
            let seed_dir = paths.build_seed_dir(&tid).ok();
            let reused_seed = seed_dir
                .as_ref()
                .is_some_and(|d| d.join("seed.json").is_file());
            let input_arg = if reused_seed {
                seed_dir
                    .unwrap()
                    .to_string_lossy()
                    .to_string()
            } else {
                request.source_path.clone()
            };

            let mut args = vec![
                script.to_string_lossy().to_string(),
                input_arg,
                "--game-apk".into(),
                "--out".into(),
                android_dir.to_string_lossy().to_string(),
                "--save-seed".into(),
                paths.build_seeds_dir().to_string_lossy().to_string(),
                "--progress".into(),
                "json".into(),
            ];
            if request.requires_prod_keys && !reused_seed {
                args.push("-k".into());
                args.push(paths.prod_keys_file().to_string_lossy().to_string());
            }
            if let Some(sdk) = tools.android_home.as_deref() {
                args.push("--sdk".into());
                args.push(sdk.to_string());
            }
            if request.android_external_romfs {
                args.push("--romfs-beside".into());
            }
            if !request.android_export_only {
                args.push("--install-game-apk".into());
                if let Some(serial) = request
                    .target_device_serial
                    .as_deref()
                    .filter(|s| !s.trim().is_empty())
                {
                    args.push("--serial".into());
                    args.push(serial.to_string());
                }
            }
            let mut env_overrides = BTreeMap::new();
            env_overrides.insert(
                "CASTNX_DATA_DIR".into(),
                paths.root.to_string_lossy().to_string(),
            );
            env_overrides.insert("PYTHONUTF8".into(), "1".into());
            env_overrides.insert("PYTHONIOENCODING".into(), "utf-8".into());
            env_overrides.insert(
                "CASTNX_KEYSTORE".into(),
                paths.default_keystore_file().to_string_lossy().to_string(),
            );
            env_overrides.insert(
                "CASTNX_BUILD_SEEDS_DIR".into(),
                paths.build_seeds_dir().to_string_lossy().to_string(),
            );
            env_overrides.insert("PYTHONUNBUFFERED".into(), "1".into());
            env_overrides.insert("PYTHONDONTWRITEBYTECODE".into(), "1".into());
            env_overrides.insert("PYTHONUTF8".into(), "1".into());
            env_overrides.insert("PYTHONIOENCODING".into(), "utf-8".into());
            if let Some(dex) = tools.dex_template_path.as_deref() {
                env_overrides.insert("CASTNX_DEX_TEMPLATE".into(), dex.to_string());
            }
            if let Some(sdk) = tools.android_home.as_deref() {
                env_overrides.insert("ANDROID_HOME".into(), sdk.to_string());
            }
            inject_dotnet_env(tools, paths, &mut env_overrides);

            Ok(PlannedCommand {
                platform,
                executable: python,
                arguments: args,
                env_overrides,
                output_dir: android_dir.to_string_lossy().to_string(),
                working_dir: repo_root.to_string_lossy().to_string(),
                reused_seed,
                summary: format!(
                    "droidplay-core 免 JDK 打包 → {}",
                    brand::android_game_package(&tid).unwrap_or(tid)
                ),
            })
        }
        PlatformTarget::MacOS | PlatformTarget::IOS => Err(PlanError::UnsupportedPlatform(
            platform.display_name().to_string(),
        )),
    }
}

fn inject_dotnet_env(
    tools: &ResolvedWindowsToolchains,
    paths: &CastNXPaths,
    env_overrides: &mut BTreeMap<String, String>,
) {
    let mut prepend: Vec<PathBuf> = Vec::new();
    if let Some(dn) = tools.dotnet_path.as_deref() {
        if let Some(dir) = Path::new(dn).parent() {
            env_overrides.insert("DOTNET_ROOT".into(), dir.to_string_lossy().to_string());
            prepend.push(dir.to_path_buf());
        }
    } else {
        let local_dn = paths.toolchains_dir().join("dotnet");
        if local_dn.is_dir() {
            env_overrides.insert("DOTNET_ROOT".into(), local_dn.to_string_lossy().to_string());
            prepend.push(local_dn);
        }
    }
    if let Some(sdk) = tools.android_home.as_deref() {
        let pt = Path::new(sdk).join("platform-tools");
        if pt.is_dir() {
            prepend.push(pt);
        }
    }
    if !prepend.is_empty() {
        let mut all = prepend;
        if let Some(cur) = std::env::var_os("PATH") {
            all.extend(std::env::split_paths(&cur));
        }
        if let Ok(joined) = std::env::join_paths(all) {
            env_overrides.insert("PATH".into(), joined.to_string_lossy().to_string());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tuned_windows_engines_match_only_allowlisted_titles() {
        assert_eq!(
            tuned_windows_engines(TOTK_TITLE_ID),
            vec![WindowsEngineOption::TotkPcRecomp]
        );
        assert_eq!(
            tuned_windows_engines(MKW_SWITCH2_TITLE_ID),
            vec![WindowsEngineOption::MkwRecomp]
        );
        assert!(tuned_windows_engines("0100A3501946E000").is_empty());

        assert_eq!(
            default_windows_engine(TOTK_TITLE_ID, SwitchGeneration::Switch1),
            Some(WindowsEngineOption::TotkPcRecomp)
        );
        assert_eq!(
            default_windows_engine("0100A3501946E000", SwitchGeneration::Switch1),
            Some(WindowsEngineOption::DroidplayX64)
        );
        assert_eq!(
            default_windows_engine("0400486024DEC000", SwitchGeneration::Switch2),
            Some(WindowsEngineOption::DroidplayX64)
        );
    }

    #[test]
    fn droidplay_x64_plan_uses_dm_host_save_and_w2_packer() {
        let paths = CastNXPaths::new("/tmp/castnx-w2-test");
        let tools = ResolvedWindowsToolchains {
            python_path: Some("/usr/bin/python3".into()),
            llvm_mingw_dir: Some("D:\\CastNX-Data\\toolchains\\llvm-mingw".into()),
            dynarmic_dir: Some("D:\\CastNX-Data\\toolchains\\dynarmic-install".into()),
            glslc_path: Some("D:\\CastNX-Data\\toolchains\\glslc.exe".into()),
            ..Default::default()
        };
        let req = WindowsExportRequest {
            title_id: "0100ABF008968000".into(),
            display_name: "Pokemon Sword".into(),
            source_path: "D:\\Games\\PokemonSword".into(),
            switch_generation: SwitchGeneration::Switch1,
            requires_prod_keys: true,
            platforms: vec![PlatformTarget::WindowsX64],
            windows_engine: Some(WindowsEngineOption::DroidplayX64),
            android_export_only: true,
            android_external_romfs: false,
            target_device_serial: None,
            target_device_name: None,
            export_root_dir: None,
            experimental_build: false,
        };
        let plan = build_command_plan(PlatformTarget::WindowsX64, &req, &paths, Path::new("/repo"), &tools).unwrap();
        assert_eq!(plan.executable, "/usr/bin/python3");
        assert!(plan.arguments.iter().any(|a| a.ends_with("build_windows_x64_from_nsp.py")));
        assert!(plan.arguments.contains(&"--llvm-mingw".to_string()));
        assert!(plan.arguments.contains(&"--dynarmic".to_string()));
        assert!(plan.env_overrides["DM_SAVE"].contains("0100ABF008968000"));
        assert!(plan.env_overrides["DM_SAVE"].ends_with("save"));
    }

    #[test]
    fn android_and_tuned_command_plans_preserve_isolation() {
        let paths = CastNXPaths::new("/tmp/castnx-win-test");
        let tools = ResolvedWindowsToolchains {
            python_path: Some("/usr/bin/python3".into()),
            totk_setup_path: Some("C:\\CastNX\\TotK-Setup.exe".into()),
            dex_template_path: Some("/repo/tools/dex_template/classes.dex".into()),
            ..Default::default()
        };
        let req = WindowsExportRequest {
            title_id: TOTK_TITLE_ID.into(),
            display_name: "Tears of the Kingdom".into(),
            source_path: "D:\\Dumps\\TotK".into(),
            switch_generation: SwitchGeneration::Switch1,
            requires_prod_keys: true,
            platforms: vec![PlatformTarget::WindowsX64, PlatformTarget::Android],
            windows_engine: Some(WindowsEngineOption::TotkPcRecomp),
            android_export_only: false,
            android_external_romfs: true,
            target_device_serial: Some("FINDX10".into()),
            target_device_name: Some("OPPO Find X10".into()),
            export_root_dir: None,
            experimental_build: false,
        };

        let win_plan =
            build_command_plan(PlatformTarget::WindowsX64, &req, &paths, Path::new("/repo"), &tools)
                .unwrap();
        assert!(win_plan.executable.ends_with("TotK-Setup.exe"));

        let and_plan =
            build_command_plan(PlatformTarget::Android, &req, &paths, Path::new("/repo"), &tools)
                .unwrap();
        assert!(and_plan.arguments.contains(&"--game-apk".to_string()));
        assert!(and_plan.arguments.contains(&"--romfs-beside".to_string()));
        assert!(and_plan.arguments.contains(&"--install-game-apk".to_string()));
        assert_eq!(
            and_plan.env_overrides.get("CASTNX_DEX_TEMPLATE").map(String::as_str),
            Some("/repo/tools/dex_template/classes.dex")
        );
    }

    #[test]
    fn cross_arch_save_warning_triggers_accurately() {
        assert!(should_show_cross_arch_save_warning(
            WindowsEngineOption::TotkPcRecomp,
            true,
            true,
            false
        ));
        assert!(!should_show_cross_arch_save_warning(
            WindowsEngineOption::TotkPcRecomp,
            true,
            false,
            false
        ));
        assert!(!should_show_cross_arch_save_warning(
            WindowsEngineOption::DroidplayX64,
            true,
            true,
            true
        ));
    }
}
