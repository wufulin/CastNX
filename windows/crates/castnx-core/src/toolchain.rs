//! Cross-platform host, architecture (D-008), Vulkan 1.3, Rust/MSVC, and JDK-free Android toolchain probe.

use crate::engine_layout;
use crate::paths::CastNXPaths;
use crate::windows_engines::WindowsEngineOption;
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};
use std::process::Command;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HostArchAssessment {
    pub os: String,
    pub arch: String,
    pub is_windows_on_arm: bool,
    pub is_supported_windows_x64: bool,
    pub message: String,
}

/// Enforces Decision D-008: Windows supports x86_64 ONLY (rejects Windows on Arm cleanly).
pub fn assess_host_architecture(os: &str, arch: &str) -> HostArchAssessment {
    let os_l = os.to_ascii_lowercase();
    let arch_l = arch.to_ascii_lowercase();
    let is_win = os_l.contains("win");
    let is_arm = matches!(arch_l.as_str(), "aarch64" | "arm64" | "arm");
    let is_x64 = matches!(arch_l.as_str(), "x86_64" | "amd64" | "x64");

    if is_win && is_arm {
        HostArchAssessment {
            os: os.to_string(),
            arch: arch.to_string(),
            is_windows_on_arm: true,
            is_supported_windows_x64: false,
            message: "检测到 Windows on Arm（ARM64）。依据决策 D-008，CastNX Windows 启动器仅支持 Windows 11 x64（x86-64），不支持 Windows on Arm。".into(),
        }
    } else if is_win && is_x64 {
        HostArchAssessment {
            os: os.to_string(),
            arch: arch.to_string(),
            is_windows_on_arm: false,
            is_supported_windows_x64: true,
            message: "Windows x64 宿主架构已验证".into(),
        }
    } else {
        HostArchAssessment {
            os: os.to_string(),
            arch: arch.to_string(),
            is_windows_on_arm: false,
            is_supported_windows_x64: false,
            message: format!(
                "当前运行于非 Windows x64 宿主（{os}/{arch}）：仅可用于跨平台核心验证与 UI 预览，Windows .exe 重编译需在 Windows 11 x64 机器执行"
            ),
        }
    }
}

pub fn current_host_architecture() -> HostArchAssessment {
    assess_host_architecture(std::env::consts::OS, std::env::consts::ARCH)
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VulkanDeviceSummary {
    pub device_name: String,
    pub api_version: String,
    pub meets_vulkan_1_3: bool,
    pub driver_info: Option<String>,
}

/// Parses `vulkaninfo --summary` stdout, preferring discrete GPUs on Optimus/hybrid laptops.
pub fn parse_vulkaninfo_summary(stdout: &str) -> Option<VulkanDeviceSummary> {
    #[derive(Default)]
    struct GpuBlock {
        device_name: Option<String>,
        api_version: Option<String>,
        driver_info: Option<String>,
        device_type: Option<String>,
    }

    let mut blocks: Vec<GpuBlock> = Vec::new();
    let mut cur: Option<GpuBlock> = None;

    for raw in stdout.lines() {
        let line = raw.trim();
        if line.starts_with("GPU") && line.ends_with(':') && line[3..line.len() - 1].bytes().all(|b| b.is_ascii_digit()) {
            if let Some(prev) = cur.take() {
                if prev.api_version.is_some() {
                    blocks.push(prev);
                }
            }
            cur = Some(GpuBlock::default());
            continue;
        }
        if let Some((k, v)) = line.split_once('=') {
            let block = cur.get_or_insert_with(GpuBlock::default);
            let key = k.trim();
            let val = v.trim();
            if key == "apiVersion" && block.api_version.is_none() {
                block.api_version = Some(val.split_whitespace().next().unwrap_or(val).to_string());
            } else if key == "deviceName" && block.device_name.is_none() {
                block.device_name = Some(val.to_string());
            } else if key == "driverInfo" && block.driver_info.is_none() {
                block.driver_info = Some(val.to_string());
            } else if key == "deviceType" && block.device_type.is_none() {
                block.device_type = Some(val.to_string());
            }
        }
    }
    if let Some(last) = cur {
        if last.api_version.is_some() {
            blocks.push(last);
        }
    }
    if blocks.is_empty() {
        return None;
    }

    let chosen = blocks
        .into_iter()
        .max_by_key(|b| {
            let discrete = b
                .device_type
                .as_deref()
                .is_some_and(|t| t.contains("DISCRETE_GPU"));
            let meets = b
                .api_version
                .as_deref()
                .is_some_and(|v| version_at_least(v, 1, 3));
            (discrete, meets)
        })?;

    let api = chosen.api_version?;
    let name = chosen.device_name.unwrap_or_else(|| "Vulkan GPU".into());
    let meets = version_at_least(&api, 1, 3);
    Some(VulkanDeviceSummary {
        device_name: name,
        api_version: api,
        meets_vulkan_1_3: meets,
        driver_info: chosen.driver_info,
    })
}

pub fn version_at_least(ver: &str, req_major: u32, req_minor: u32) -> bool {
    let mut parts = ver.trim().trim_start_matches('v').split('.');
    let major = parts.next().and_then(|s| s.parse::<u32>().ok()).unwrap_or(0);
    let minor = parts.next().and_then(|s| s.parse::<u32>().ok()).unwrap_or(0);
    (major, minor) >= (req_major, req_minor)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum WindowsToolchainFixKind {
    UnsupportedWindowsOnArm,
    InstallVulkanDriver,
    InstallRustup,
    InstallMsvcBuildTools,
    FetchWindowsEngine,
    SyncDroidplayEngine,
    SetupPythonVenv,
    InstallDotnet10,
    InstallAndroidComponents,
    InstallOpenSslOrGit,
    InstallDroidplayX64Toolchain,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ToolchainComponentStatus {
    pub id: String,
    pub name: String,
    pub is_ready: bool,
    pub resolved_path: Option<String>,
    pub detail: String,
    pub fix_kind: Option<WindowsToolchainFixKind>,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ResolvedWindowsToolchains {
    pub vulkan_summary: Option<VulkanDeviceSummary>,
    pub cargo_path: Option<String>,
    pub msvc_linker_path: Option<String>,
    pub kirikae_path: Option<String>,
    pub totk_setup_path: Option<String>,
    pub mkw_launcher_path: Option<String>,
    pub python_path: Option<String>,
    pub dotnet_path: Option<String>,
    pub openssl_path: Option<String>,
    pub android_home: Option<String>,
    pub adb_path: Option<String>,
    pub dex_template_path: Option<String>,
    #[serde(default)]
    pub llvm_mingw_dir: Option<String>,
    #[serde(default)]
    pub dynarmic_dir: Option<String>,
    #[serde(default)]
    pub dynarmic_build_dir: Option<String>,
    #[serde(default)]
    pub cmake_path: Option<String>,
    #[serde(default)]
    pub ninja_path: Option<String>,
    #[serde(default)]
    pub glslc_path: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ToolchainReport {
    pub host: HostArchAssessment,
    pub components: Vec<ToolchainComponentStatus>,
    pub resolved: ResolvedWindowsToolchains,
    pub all_ready: bool,
    pub ready_summary: String,
}

/// Estimates required local disk space on Windows based on real source size & engine requirements.
pub fn estimated_required_disk_bytes(
    source_bytes: u64,
    has_compressed_nsz_or_xcz: bool,
    has_existing_seed: bool,
    windows_engine: Option<WindowsEngineOption>,
    building_android: bool,
) -> u64 {
    const GIB: u64 = 1024 * 1024 * 1024;
    let base = source_bytes.max(512 * 1024 * 1024);
    let mut needed = 0u64;

    if let Some(eng) = windows_engine {
        let engine_floor = u64::from(eng.descriptor().peak_disk_gib) * GIB;
        let scaled = base.saturating_mul(2) + 4 * GIB;
        needed = needed.saturating_add(engine_floor.max(scaled));
    }

    if building_android {
        if !has_existing_seed {
            let extract_factor = if has_compressed_nsz_or_xcz {
                base.saturating_mul(5) / 2
            } else {
                base.saturating_mul(3) / 2
            };
            needed = needed.saturating_add(extract_factor);
        }
        needed = needed.saturating_add(base + 2 * GIB);
    }

    needed.max(2 * GIB)
}

/// Discovers `openssl` across macOS, Linux, and Windows (including Git for Windows `usr\bin\openssl.exe`).
pub fn find_openssl_binary() -> Option<PathBuf> {
    let mut candidates: Vec<PathBuf> = Vec::new();
    if cfg!(target_os = "windows") {
        candidates.push(PathBuf::from(r"C:\Program Files\Git\usr\bin\openssl.exe"));
        candidates.push(PathBuf::from(r"C:\Program Files (x86)\Git\usr\bin\openssl.exe"));
        if let Ok(local) = std::env::var("LOCALAPPDATA") {
            candidates.push(PathBuf::from(local).join(r"Programs\Git\usr\bin\openssl.exe"));
        }
    } else {
        candidates.push(PathBuf::from("/usr/bin/openssl"));
        candidates.push(PathBuf::from("/opt/homebrew/bin/openssl"));
    }
    if let Some(in_path) = which_binary(if cfg!(target_os = "windows") {
        "openssl.exe"
    } else {
        "openssl"
    }) {
        candidates.push(in_path);
    }
    candidates.into_iter().find(|p| p.is_file())
}

pub fn which_binary(name: &str) -> Option<PathBuf> {
    let path_var = std::env::var_os("PATH")?;
    for dir in std::env::split_paths(&path_var) {
        let cand = dir.join(name);
        if cand.is_file() {
            return Some(cand);
        }
    }
    None
}

/// Runs a live probe of the current host's toolchains for Windows and/or Android targets.
pub fn probe_toolchains(
    paths: &CastNXPaths,
    repo_root: Option<&Path>,
    for_windows: bool,
    for_android: bool,
    windows_engine: Option<WindowsEngineOption>,
) -> ToolchainReport {
    let host = current_host_architecture();
    let mut components = Vec::new();
    let mut resolved = ResolvedWindowsToolchains::default();

    if for_windows {
        components.push(ToolchainComponentStatus {
            id: "host-arch".into(),
            name: "宿主架构（仅 Windows 11 x64）".into(),
            is_ready: host.is_supported_windows_x64,
            resolved_path: None,
            detail: host.message.clone(),
            fix_kind: if host.is_windows_on_arm {
                Some(WindowsToolchainFixKind::UnsupportedWindowsOnArm)
            } else {
                None
            },
        });

        let vk = probe_vulkan_summary();
        let vk_ok = vk.as_ref().is_some_and(|v| v.meets_vulkan_1_3);
        let vk_detail = match &vk {
            Some(v) if v.meets_vulkan_1_3 => {
                format!("{} · Vulkan {}", v.device_name, v.api_version)
            }
            Some(v) => format!(
                "{} 仅支持 Vulkan {}（需要 Vulkan 1.3+，请更新显卡驱动）",
                v.device_name, v.api_version
            ),
            None => "未检测到 vulkaninfo 或 Vulkan 1.3 运行时（请安装最新 NVIDIA/AMD 驱动）".into(),
        };
        resolved.vulkan_summary = vk;
        components.push(ToolchainComponentStatus {
            id: "vulkan-1-3".into(),
            name: "Vulkan 1.3 显卡驱动".into(),
            is_ready: vk_ok,
            resolved_path: which_binary(if cfg!(target_os = "windows") {
                "vulkaninfo.exe"
            } else {
                "vulkaninfo"
            })
            .map(|p| p.to_string_lossy().to_string()),
            detail: vk_detail,
            fix_kind: if vk_ok {
                None
            } else {
                Some(WindowsToolchainFixKind::InstallVulkanDriver)
            },
        });

        let selected_engine = windows_engine.unwrap_or(WindowsEngineOption::DroidplayX64);
        if selected_engine == WindowsEngineOption::DroidplayX64 {
            crate::x64_toolchain::append_droidplay_x64_components(
                paths,
                repo_root,
                &mut components,
                &mut resolved,
            );
            if !for_android {
                let py = find_python_binary(paths);
                let py_ver = py.as_deref().and_then(probe_python_version);
                let py_ok = py_ver.as_deref().is_some_and(|v| version_at_least(v, 3, 12));
                if py_ok {
                    resolved.python_path = py.as_ref().map(|p| p.to_string_lossy().to_string());
                }
                components.push(ToolchainComponentStatus {
                    id: "python".into(),
                    name: "Python 3.12+ 隔离环境".into(),
                    is_ready: py_ok,
                    resolved_path: py.as_ref().map(|p| p.to_string_lossy().to_string()),
                    detail: match py_ver.as_deref() {
                        Some(v) if py_ok => format!("Python {v} 已就绪（运行 NSO 重写与打包脚本）"),
                        Some(v) => format!("当前为 Python {v}，需要 Python 3.12+"),
                        None => "需要 Python 3.12+（运行 droidplay-x64 构建脚本）".into(),
                    },
                    fix_kind: if py_ok { None } else { Some(WindowsToolchainFixKind::SetupPythonVenv) },
                });
                let dotnet = find_dotnet_binary(paths);
                resolved.dotnet_path = dotnet.as_ref().map(|p| p.to_string_lossy().to_string());
            }
        } else {
            if selected_engine == WindowsEngineOption::Kirikae {
                let cargo = which_binary(if cfg!(target_os = "windows") { "cargo.exe" } else { "cargo" });
                resolved.cargo_path = cargo.as_ref().map(|p| p.to_string_lossy().to_string());
                components.push(ToolchainComponentStatus {
                    id: "rust-cargo".into(),
                    name: "Rust 工具链 (cargo)".into(),
                    is_ready: cargo.is_some(),
                    resolved_path: resolved.cargo_path.clone(),
                    detail: if cargo.is_some() { "已就绪（供 Kirikae 编译与链接）".into() } else { "需要安装 Rust（rustup）".into() },
                    fix_kind: if cargo.is_some() { None } else { Some(WindowsToolchainFixKind::InstallRustup) },
                });
                let msvc = probe_msvc_linker();
                resolved.msvc_linker_path = msvc.as_ref().map(|p| p.to_string_lossy().to_string());
                components.push(ToolchainComponentStatus {
                    id: "msvc-linker".into(),
                    name: "Visual Studio Build Tools (MSVC link.exe)".into(),
                    is_ready: msvc.is_some(),
                    resolved_path: resolved.msvc_linker_path.clone(),
                    detail: if msvc.is_some() { "MSVC 链接器已就绪".into() } else { "Kirikae 在 Windows 上链接 .exe 需要 Visual Studio Build Tools（C++ 桌面开发）".into() },
                    fix_kind: if msvc.is_some() { None } else { Some(WindowsToolchainFixKind::InstallMsvcBuildTools) },
                });
            }
            let eng_dir = paths.x64_engine_dir(selected_engine.dir_slug());
            let eng_bin_name = match selected_engine {
                WindowsEngineOption::Kirikae => if cfg!(target_os = "windows") { "kirikae.exe" } else { "kirikae" },
                WindowsEngineOption::TotkPcRecomp => "TotK-Setup.exe",
                WindowsEngineOption::MkwRecomp => "mkw-recomp.exe",
                WindowsEngineOption::DroidplayX64 => unreachable!(),
            };
            let eng_bin = find_binary_in_dir_or_subdir(&eng_dir, eng_bin_name).unwrap_or_else(|| eng_dir.join(eng_bin_name));
            let eng_ready = eng_bin.is_file();
            if eng_ready {
                let s = eng_bin.to_string_lossy().to_string();
                match selected_engine {
                    WindowsEngineOption::Kirikae => resolved.kirikae_path = Some(s),
                    WindowsEngineOption::TotkPcRecomp => resolved.totk_setup_path = Some(s),
                    WindowsEngineOption::MkwRecomp => resolved.mkw_launcher_path = Some(s),
                    WindowsEngineOption::DroidplayX64 => {}
                }
            }
            components.push(ToolchainComponentStatus {
                id: format!("win-engine-{}", selected_engine.dir_slug()),
                name: format!("Windows 引擎：{}", selected_engine.descriptor().short_name),
                is_ready: eng_ready,
                resolved_path: if eng_ready { Some(eng_bin.to_string_lossy().to_string()) } else { None },
                detail: if eng_ready { "已就绪".into() } else { format!("请下载官方 Release 解压到 {}", eng_dir.to_string_lossy()) },
                fix_kind: if eng_ready { None } else { Some(WindowsToolchainFixKind::FetchWindowsEngine) },
            });
        }
    }

    if for_android {
        if let Some(root) = repo_root {
            let state = engine_layout::inspect(root);
            components.push(ToolchainComponentStatus {
                id: "droidplay-engine".into(),
                name: "droidplay-core 引擎（Android）".into(),
                is_ready: state.is_ready(),
                resolved_path: Some(root.join("engine").to_string_lossy().to_string()),
                detail: state.summary().to_string(),
                fix_kind: if state.is_ready() {
                    None
                } else {
                    Some(WindowsToolchainFixKind::SyncDroidplayEngine)
                },
            });

            let dex = root.join("tools").join("dex_template").join("classes.dex");
            let dex_ready = dex.is_file();
            if dex_ready {
                resolved.dex_template_path = Some(dex.to_string_lossy().to_string());
            }
            components.push(ToolchainComponentStatus {
                id: "jdk-free-dex".into(),
                name: "免 JDK 精简打包（DEX 模板 + mkapk）".into(),
                is_ready: dex_ready,
                resolved_path: resolved.dex_template_path.clone(),
                detail: if dex_ready {
                    "预编译 DEX 模板已就绪（无需安装 JDK 与 Android build-tools）".into()
                } else {
                    "缺少 tools/dex_template/classes.dex".into()
                },
                fix_kind: None,
            });
        }

        let py = find_python_binary(paths);
        let py_ver = py.as_deref().and_then(probe_python_version);
        let py_ok = py_ver.as_deref().is_some_and(|v| version_at_least(v, 3, 12));
        resolved.python_path = if py_ok {
            py.as_ref().map(|p| p.to_string_lossy().to_string())
        } else {
            None
        };
        components.push(ToolchainComponentStatus {
            id: "python".into(),
            name: "Python 3.12+ 隔离环境".into(),
            is_ready: py_ok,
            resolved_path: py.as_ref().map(|p| p.to_string_lossy().to_string()),
            detail: match py_ver.as_deref() {
                Some(v) if py_ok => format!("Python {v} 已就绪"),
                Some(v) => format!("当前为 Python {v}，droidplay-core 需要 Python 3.12+"),
                None => "需要 Python 3.12+（运行 droidplay-core 与免 JDK mkapk）".into(),
            },
            fix_kind: if py_ok {
                None
            } else {
                Some(WindowsToolchainFixKind::SetupPythonVenv)
            },
        });

        let dotnet = find_dotnet_binary(paths);
        resolved.dotnet_path = dotnet.as_ref().map(|p| p.to_string_lossy().to_string());
        components.push(ToolchainComponentStatus {
            id: "dotnet-10".into(),
            name: ".NET SDK 10".into(),
            is_ready: dotnet.is_some(),
            resolved_path: resolved.dotnet_path.clone(),
            detail: if dotnet.is_some() {
                "已就绪（运行 nx_extract 与着色器翻译）".into()
            } else {
                "需要 .NET SDK 10".into()
            },
            fix_kind: if dotnet.is_some() {
                None
            } else {
                Some(WindowsToolchainFixKind::InstallDotnet10)
            },
        });

        let openssl = find_openssl_binary();
        resolved.openssl_path = openssl.as_ref().map(|p| p.to_string_lossy().to_string());
        components.push(ToolchainComponentStatus {
            id: "openssl".into(),
            name: "OpenSSL（免 JDK PKCS#12 签名）".into(),
            is_ready: openssl.is_some(),
            resolved_path: resolved.openssl_path.clone(),
            detail: if openssl.is_some() {
                "已就绪（支持免 JDK 生成与读取 castnx-user.p12）".into()
            } else {
                "未找到 openssl（安装 Git for Windows 即可自带，无需安装 JDK）".into()
            },
            fix_kind: if openssl.is_some() {
                None
            } else {
                Some(WindowsToolchainFixKind::InstallOpenSslOrGit)
            },
        });

        let adb = crate::adb::find_adb_binary(paths);
        resolved.adb_path = adb.as_ref().map(|p| p.to_string_lossy().to_string());
        resolved.android_home = find_android_sdk_dir(paths)
            .map(|p| p.to_string_lossy().to_string());
        let sdk_has_ndk_cmake = resolved.android_home.as_deref().is_some_and(|sdk| {
            let p = Path::new(sdk);
            p.join("ndk").is_dir() && p.join("cmake").is_dir()
        });
        let sdk_ready = sdk_has_ndk_cmake && resolved.adb_path.is_some();
        components.push(ToolchainComponentStatus {
            id: "android-sdk".into(),
            name: "Android NDK / CMake / adb".into(),
            is_ready: sdk_ready,
            resolved_path: resolved.android_home.clone().or_else(|| resolved.adb_path.clone()),
            detail: if sdk_ready {
                "Android NDK + CMake + adb 已就绪（无需 JDK 与 build-tools）".into()
            } else {
                "需要 Android NDK + CMake + platform-tools (adb)".into()
            },
            fix_kind: if sdk_ready {
                None
            } else {
                Some(WindowsToolchainFixKind::InstallAndroidComponents)
            },
        });
    }

    let all_ready = components.iter().all(|c| c.is_ready);
    let ready_summary = if all_ready {
        "构建组件已全部就绪".into()
    } else {
        let missing: Vec<&str> = components
            .iter()
            .filter(|c| !c.is_ready)
            .map(|c| c.name.as_str())
            .collect();
        format!("缺少组件：{}", missing.join("、"))
    };

    ToolchainReport {
        host,
        components,
        resolved,
        all_ready,
        ready_summary,
    }
}

fn probe_vulkan_summary() -> Option<VulkanDeviceSummary> {
    let bin = if cfg!(target_os = "windows") {
        "vulkaninfo.exe"
    } else {
        "vulkaninfo"
    };
    let out = Command::new(bin).arg("--summary").output().ok()?;
    if !out.status.success() {
        return None;
    }
    let text = String::from_utf8_lossy(&out.stdout);
    parse_vulkaninfo_summary(&text)
}

pub fn is_gnu_coreutils_link_path(path: &Path) -> bool {
    let norm = path.to_string_lossy().replace('\\', "/").to_ascii_lowercase();
    norm.contains("/git/usr/bin/link.exe")
        || norm.contains("/usr/bin/link.exe")
        || norm.contains("/msys")
}

fn probe_msvc_linker() -> Option<PathBuf> {
    if !cfg!(target_os = "windows") {
        return None;
    }
    let vswhere = PathBuf::from(
        r"C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe",
    );
    if vswhere.is_file() {
        if let Ok(out) = Command::new(&vswhere)
            .args([
                "-latest",
                "-products",
                "*",
                "-requires",
                "Microsoft.VisualStudio.Component.VC.Tools.x86.x64",
                "-property",
                "installationPath",
            ])
            .output()
        {
            let install_path = String::from_utf8_lossy(&out.stdout).trim().to_string();
            if !install_path.is_empty() {
                return Some(PathBuf::from(install_path));
            }
        }
    }
    if let Some(link) = which_binary("link.exe") {
        if !is_gnu_coreutils_link_path(&link) {
            if let Ok(out) = Command::new(&link).arg("/?").output() {
                let text = format!(
                    "{}{}",
                    String::from_utf8_lossy(&out.stdout),
                    String::from_utf8_lossy(&out.stderr)
                )
                .to_ascii_lowercase();
                if text.contains("microsoft") && text.contains("linker") {
                    return Some(link);
                }
            }
        }
    }
    None
}

fn find_binary_in_dir_or_subdir(root: &Path, file_name: &str) -> Option<PathBuf> {
    let direct = root.join(file_name);
    if direct.is_file() {
        return Some(direct);
    }
    let entries = std::fs::read_dir(root).ok()?;
    let mut subdirs: Vec<PathBuf> = entries
        .flatten()
        .map(|e| e.path())
        .filter(|p| p.is_dir())
        .collect();
    subdirs.sort();
    for dir in subdirs {
        let nested = dir.join(file_name);
        if nested.is_file() {
            return Some(nested);
        }
    }
    None
}

fn find_dotnet_binary(paths: &CastNXPaths) -> Option<PathBuf> {
    let bin = if cfg!(target_os = "windows") {
        "dotnet.exe"
    } else {
        "dotnet"
    };
    let mut cands = vec![paths.toolchains_dir().join("dotnet").join(bin)];
    if let Ok(root) = std::env::var("DOTNET_ROOT") {
        cands.push(PathBuf::from(root).join(bin));
    }
    if let Some(in_path) = which_binary(bin) {
        cands.push(in_path);
    }
    cands.into_iter().find(|p| p.is_file())
}

fn find_android_sdk_dir(paths: &CastNXPaths) -> Option<PathBuf> {
    let mut cands = vec![
        paths.toolchains_dir().join("android-sdk"),
        paths.root.join("android").join("tools").join("android-sdk"),
    ];
    for key in ["ANDROID_HOME", "ANDROID_SDK_ROOT"] {
        if let Ok(val) = std::env::var(key) {
            cands.push(PathBuf::from(val));
        }
    }
    if cfg!(target_os = "windows") {
        if let Ok(local) = std::env::var("LOCALAPPDATA") {
            cands.push(PathBuf::from(local).join("Android").join("Sdk"));
        }
    } else {
        cands.push(PathBuf::from("/opt/homebrew/share/android-commandlinetools"));
    }
    cands
        .into_iter()
        .find(|p| p.join("platform-tools").is_dir() || p.join("ndk").is_dir())
}

fn probe_python_version(py: &Path) -> Option<String> {
    let out = Command::new(py).arg("--version").output().ok()?;
    if !out.status.success() {
        return None;
    }
    let raw = format!(
        "{} {}",
        String::from_utf8_lossy(&out.stdout),
        String::from_utf8_lossy(&out.stderr)
    );
    raw.split_whitespace()
        .find(|tok| tok.chars().next().is_some_and(|c| c.is_ascii_digit()))
        .map(str::to_string)
}

fn find_python_binary(paths: &CastNXPaths) -> Option<PathBuf> {
    let venv_py = if cfg!(target_os = "windows") {
        paths.toolchains_dir().join("venv").join("Scripts").join("python.exe")
    } else {
        paths.toolchains_dir().join("venv").join("bin").join("python3")
    };
    if venv_py.is_file() {
        return Some(venv_py);
    }
    for name in if cfg!(target_os = "windows") {
        ["python.exe", "python3.exe"]
    } else {
        ["python3", "python"]
    } {
        if let Some(p) = which_binary(name) {
            return Some(p);
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_windows_on_arm_per_d008() {
        let woa = assess_host_architecture("windows", "aarch64");
        assert!(woa.is_windows_on_arm);
        assert!(!woa.is_supported_windows_x64);
        assert!(woa.message.contains("D-008"));

        let x64 = assess_host_architecture("windows", "x86_64");
        assert!(!x64.is_windows_on_arm);
        assert!(x64.is_supported_windows_x64);
    }

    #[test]
    fn parses_vulkaninfo_summary_rtx_4060() {
        let sample = "\
Devices:
========
GPU0:
        apiVersion         = 1.3.289 (4206881)
        driverVersion      = 566.14.0.0
        vendorID           = 0x10de
        deviceID           = 0x28e0
        deviceType         = PHYSICAL_DEVICE_TYPE_DISCRETE_GPU
        deviceName         = NVIDIA GeForce RTX 4060 Laptop GPU
        driverInfo         = 566.14
";
        let vk = parse_vulkaninfo_summary(sample).expect("parsed vulkan summary");
        assert_eq!(vk.device_name, "NVIDIA GeForce RTX 4060 Laptop GPU");
        assert_eq!(vk.api_version, "1.3.289");
        assert!(vk.meets_vulkan_1_3);
        assert_eq!(vk.driver_info.as_deref(), Some("566.14"));
    }

    #[test]
    fn flags_old_vulkan_1_2() {
        let sample = "apiVersion = 1.2.198\ndeviceName = Legacy GPU\n";
        let vk = parse_vulkaninfo_summary(sample).unwrap();
        assert!(!vk.meets_vulkan_1_3);
    }

    #[test]
    fn prefers_discrete_rtx_4060_over_integrated_gpu_and_rejects_git_link_exe() {
        let optimus = "\
GPU0:
        apiVersion         = 1.4.311
        deviceType         = PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU
        deviceName         = Intel(R) Iris(R) Xe Graphics
        driverInfo         = 101.6790
GPU1:
        apiVersion         = 1.3.278
        deviceType         = PHYSICAL_DEVICE_TYPE_DISCRETE_GPU
        deviceName         = NVIDIA GeForce RTX 4060 Laptop GPU
        driverInfo         = 555.97
";
        let vk = parse_vulkaninfo_summary(optimus).unwrap();
        assert_eq!(vk.device_name, "NVIDIA GeForce RTX 4060 Laptop GPU");
        assert_eq!(vk.api_version, "1.3.278");
        assert!(vk.meets_vulkan_1_3);
        assert!(is_gnu_coreutils_link_path(Path::new(r"C:\Program Files\Git\usr\bin\link.exe")));
        assert!(!is_gnu_coreutils_link_path(Path::new(r"C:\BuildTools\VC\Tools\MSVC\14.40\bin\Hostx64\x64\link.exe")));
    }
}
