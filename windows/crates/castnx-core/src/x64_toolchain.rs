//! Toolchain discovery for CastNX Phase W2 (`droidplay-x64` Windows 11 x64 host):
//! `llvm-mingw` (Clang UCRT x86_64), `dynarmic` (0BSD), CMake/Ninja, and `glslc`.

use crate::engine_layout;
use crate::paths::CastNXPaths;
use crate::toolchain::{
    which_binary, ResolvedWindowsToolchains, ToolchainComponentStatus, WindowsToolchainFixKind,
};
use std::path::{Path, PathBuf};

/// Discovers `llvm-mingw` root containing `bin/x86_64-w64-mingw32-clang(.exe)`.
pub fn find_llvm_mingw_dir(paths: &CastNXPaths) -> Option<PathBuf> {
    let mut cands: Vec<PathBuf> = Vec::new();
    if let Ok(env_dir) = std::env::var("CASTNX_LLVM_MINGW") {
        let trimmed = env_dir.trim();
        if !trimmed.is_empty() {
            cands.push(PathBuf::from(trimmed));
        }
    }
    if let Ok(entries) = std::fs::read_dir(paths.toolchains_dir()) {
        let mut dirs: Vec<PathBuf> = entries
            .flatten()
            .map(|e| e.path())
            .filter(|p| {
                p.is_dir()
                    && p.file_name()
                        .and_then(|n| n.to_str())
                        .is_some_and(|n| n.starts_with("llvm-mingw"))
            })
            .collect();
        dirs.sort();
        dirs.reverse();
        cands.extend(dirs);
    }
    let cc_name = if cfg!(target_os = "windows") {
        "x86_64-w64-mingw32-clang.exe"
    } else {
        "x86_64-w64-mingw32-clang"
    };
    cands
        .into_iter()
        .find(|d| d.join("bin").join(cc_name).is_file())
}

/// Discovers installed `dynarmic` prefix (`include/dynarmic` + `lib/libdynarmic.a`) and optional build dir.
pub fn find_dynarmic_dirs(paths: &CastNXPaths) -> (Option<PathBuf>, Option<PathBuf>) {
    let mut install_cands: Vec<PathBuf> = Vec::new();
    if let Ok(env_dir) = std::env::var("CASTNX_DYNARMIC_DIR") {
        let trimmed = env_dir.trim();
        if !trimmed.is_empty() {
            install_cands.push(PathBuf::from(trimmed));
        }
    }
    install_cands.push(paths.toolchains_dir().join("dynarmic-install"));

    let install = install_cands.into_iter().find(|d| {
        d.join("lib").join("libdynarmic.a").is_file() && d.join("include").join("dynarmic").is_dir()
    });

    let mut build_cands: Vec<PathBuf> = Vec::new();
    if let Ok(env_dir) = std::env::var("CASTNX_DYNARMIC_BUILD_DIR") {
        let trimmed = env_dir.trim();
        if !trimmed.is_empty() {
            build_cands.push(PathBuf::from(trimmed));
        }
    }
    build_cands.push(paths.toolchains_dir().join("dynarmic-build"));
    let build = build_cands.into_iter().find(|d| d.is_dir());

    (install, build)
}

/// Discovers `cmake` and `ninja` inside `<toolchains>/android-sdk/cmake/*` or PATH.
pub fn find_cmake_and_ninja(paths: &CastNXPaths) -> (Option<PathBuf>, Option<PathBuf>) {
    let cmake_name = if cfg!(target_os = "windows") {
        "cmake.exe"
    } else {
        "cmake"
    };
    let ninja_name = if cfg!(target_os = "windows") {
        "ninja.exe"
    } else {
        "ninja"
    };
    let mut cm_cands = Vec::new();
    let mut nj_cands = Vec::new();
    let sdk_cmake = paths.toolchains_dir().join("android-sdk").join("cmake");
    if let Ok(entries) = std::fs::read_dir(&sdk_cmake) {
        let mut vers: Vec<PathBuf> = entries
            .flatten()
            .map(|e| e.path())
            .filter(|p| p.is_dir())
            .collect();
        vers.sort();
        vers.reverse();
        for v in vers {
            cm_cands.push(v.join("bin").join(cmake_name));
            nj_cands.push(v.join("bin").join(ninja_name));
        }
    }
    if let Some(p) = which_binary(cmake_name) {
        cm_cands.push(p);
    }
    if let Some(p) = which_binary(ninja_name) {
        nj_cands.push(p);
    }
    (
        cm_cands.into_iter().find(|p| p.is_file()),
        nj_cands.into_iter().find(|p| p.is_file()),
    )
}

/// Discovers `glslc` from `CASTNX_GLSLC`, NDK `shader-tools`, `VULKAN_SDK`, or PATH.
pub fn find_glslc_binary(paths: &CastNXPaths) -> Option<PathBuf> {
    let mut cands: Vec<PathBuf> = Vec::new();
    if let Ok(env_p) = std::env::var("CASTNX_GLSLC") {
        let trimmed = env_p.trim();
        if !trimmed.is_empty() {
            cands.push(PathBuf::from(trimmed));
        }
    }
    let exe_name = if cfg!(target_os = "windows") {
        "glslc.exe"
    } else {
        "glslc"
    };
    let host_tag = if cfg!(target_os = "windows") {
        "windows-x86_64"
    } else {
        "darwin-x86_64"
    };
    let ndk_root = paths.toolchains_dir().join("android-sdk").join("ndk");
    if let Ok(entries) = std::fs::read_dir(&ndk_root) {
        let mut ndks: Vec<PathBuf> = entries
            .flatten()
            .map(|e| e.path())
            .filter(|p| p.is_dir())
            .collect();
        ndks.sort();
        ndks.reverse();
        for ndk in ndks {
            cands.push(ndk.join("shader-tools").join(host_tag).join(exe_name));
        }
    }
    if let Ok(vk_sdk) = std::env::var("VULKAN_SDK") {
        let trimmed = vk_sdk.trim();
        if !trimmed.is_empty() {
            cands.push(PathBuf::from(trimmed).join("Bin").join(exe_name));
        }
    }
    if let Some(p) = which_binary(exe_name) {
        cands.push(p);
    }
    cands.into_iter().find(|p| p.is_file())
}

/// Appends the `droidplay-x64` toolchain status entries and populates `resolved`.
pub fn append_droidplay_x64_components(
    paths: &CastNXPaths,
    repo_root: Option<&Path>,
    components: &mut Vec<ToolchainComponentStatus>,
    resolved: &mut ResolvedWindowsToolchains,
) {
    if let Some(root) = repo_root {
        let state = engine_layout::inspect(root);
        let has_win_x64 = root
            .join("engine")
            .join("dm")
            .join("windows_x64")
            .join("CMakeLists.txt")
            .is_file();
        let ready = state.is_ready() && has_win_x64;
        components.push(ToolchainComponentStatus {
            id: "droidplay-x64-engine".into(),
            name: "droidplay-core x64 宿主（含 W2 补丁队列）".into(),
            is_ready: ready,
            resolved_path: Some(root.join("engine").to_string_lossy().to_string()),
            detail: if ready {
                "已同步 droidplay-core 与 dm/windows_x64 宿主（四端同源）".into()
            } else {
                "需要执行 python3 tools/engine.py sync 同步引擎与 W2 补丁".into()
            },
            fix_kind: if ready {
                None
            } else {
                Some(WindowsToolchainFixKind::SyncDroidplayEngine)
            },
        });
    }

    let mingw = find_llvm_mingw_dir(paths);
    resolved.llvm_mingw_dir = mingw.as_ref().map(|p| p.to_string_lossy().to_string());
    components.push(ToolchainComponentStatus {
        id: "llvm-mingw".into(),
        name: "llvm-mingw (UCRT x86_64 Clang)".into(),
        is_ready: mingw.is_some(),
        resolved_path: resolved.llvm_mingw_dir.clone(),
        detail: if mingw.is_some() {
            "已就绪（编译 dm/windows_x64 宿主，无需 MSVC）".into()
        } else {
            format!(
                "请安装 llvm-mingw (UCRT x86_64) 到 {}",
                paths.toolchains_dir().to_string_lossy()
            )
        },
        fix_kind: if mingw.is_some() {
            None
        } else {
            Some(WindowsToolchainFixKind::InstallDroidplayX64Toolchain)
        },
    });

    let (dyn_install, dyn_build) = find_dynarmic_dirs(paths);
    resolved.dynarmic_dir = dyn_install.as_ref().map(|p| p.to_string_lossy().to_string());
    resolved.dynarmic_build_dir = dyn_build.as_ref().map(|p| p.to_string_lossy().to_string());
    components.push(ToolchainComponentStatus {
        id: "dynarmic-jit".into(),
        name: "dynarmic ARM64 JIT 库（0BSD）".into(),
        is_ready: dyn_install.is_some(),
        resolved_path: resolved.dynarmic_dir.clone(),
        detail: if dyn_install.is_some() {
            "libdynarmic.a 已就绪（0BSD 许可）".into()
        } else {
            format!(
                "缺少 {}\\dynarmic-install（libdynarmic.a）",
                paths.toolchains_dir().to_string_lossy()
            )
        },
        fix_kind: if dyn_install.is_some() {
            None
        } else {
            Some(WindowsToolchainFixKind::InstallDroidplayX64Toolchain)
        },
    });

    let (cmake, ninja) = find_cmake_and_ninja(paths);
    let glslc = find_glslc_binary(paths);
    resolved.cmake_path = cmake.as_ref().map(|p| p.to_string_lossy().to_string());
    resolved.ninja_path = ninja.as_ref().map(|p| p.to_string_lossy().to_string());
    resolved.glslc_path = glslc.as_ref().map(|p| p.to_string_lossy().to_string());
    let tools_ok = cmake.is_some() && ninja.is_some() && glslc.is_some();
    components.push(ToolchainComponentStatus {
        id: "cmake-ninja-glslc".into(),
        name: "CMake / Ninja / glslc".into(),
        is_ready: tools_ok,
        resolved_path: resolved.glslc_path.clone().or_else(|| resolved.cmake_path.clone()),
        detail: if tools_ok {
            "CMake + Ninja + glslc 已就绪（编译内置 Vulkan 着色器与宿主）".into()
        } else {
            "需要 CMake、Ninja 与 glslc（可复用 Android NDK 或 Vulkan SDK）".into()
        },
        fix_kind: if tools_ok {
            None
        } else {
            Some(WindowsToolchainFixKind::InstallDroidplayX64Toolchain)
        },
    });
}
