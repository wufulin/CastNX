//! Cross-platform ADB discovery, device profiling, `/data` free-space preflight, and USB guides.
//!
//! Mirrors `frontend/Sources/CastNXCore/AdbClient.swift` and `docs/02-ui-ux-design-spec.md` §4.4.

use crate::paths::CastNXPaths;
use crate::toolchain::which_binary;
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};
use std::process::Command;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum AndroidGpuVendor {
    Mali,
    Adreno,
    Xclipse,
    Unknown,
}

impl AndroidGpuVendor {
    pub fn classify(renderer_or_gpu: &str) -> Self {
        let l = renderer_or_gpu.to_ascii_lowercase();
        if l.contains("mali") || l.contains("immortalis") {
            Self::Mali
        } else if l.contains("adreno") || l.contains("qualcomm") {
            Self::Adreno
        } else if l.contains("xclipse") || l.contains("samsung") {
            Self::Xclipse
        } else {
            Self::Unknown
        }
    }

    pub fn supports_turnip(self) -> bool {
        self == Self::Adreno
    }

    pub fn display_name(self) -> &'static str {
        match self {
            Self::Mali => "Mali",
            Self::Adreno => "Adreno",
            Self::Xclipse => "Xclipse",
            Self::Unknown => "未知 GPU",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AndroidDeviceInfo {
    pub serial: String,
    pub display_name: String,
    pub short_name: String,
    pub soc: String,
    pub android_version: String,
    pub gpu_model: String,
    pub gpu_vendor: AndroidGpuVendor,
    pub supports_turnip: bool,
    pub free_data_bytes: Option<u64>,
    pub is_wireless: bool,
    pub inline_summary: String,
}

impl AndroidDeviceInfo {
    pub fn build_summary(&mut self) {
        let mut parts = vec![self.display_name.clone()];
        if !self.soc.is_empty() {
            parts.push(self.soc.clone());
        }
        if !self.android_version.is_empty() {
            parts.push(format!("Android {}", self.android_version));
        }
        if let Some(free) = self.free_data_bytes {
            parts.push(format!("剩余 {}", crate::format_bytes(free)));
        }
        parts.push(format!(
            "GPU {}",
            if self.gpu_model.is_empty() {
                self.gpu_vendor.display_name()
            } else {
                &self.gpu_model
            }
        ));
        self.inline_summary = parts.join(" · ");
    }
}

/// Seven canonical idle ADB connection states from `docs/02-ui-ux-design-spec.md` §4.4.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(tag = "kind", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum AdbConnectionState {
    NoAdb {
        pill_text: String,
        message: String,
    },
    NoDevice {
        pill_text: String,
        message: String,
    },
    Unauthorized {
        serial: String,
        pill_text: String,
        message: String,
    },
    Offline {
        serial: String,
        pill_text: String,
        message: String,
    },
    Ready {
        device: AndroidDeviceInfo,
        pill_text: String,
        message: String,
    },
    MultipleDevices {
        devices: Vec<AndroidDeviceInfo>,
        selected_serial: String,
        pill_text: String,
        message: String,
    },
    WirelessPairing {
        pill_text: String,
        message: String,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RawAdbDeviceEntry {
    pub serial: String,
    pub state: String,
    pub model_token: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PhoneSpaceCheckResult {
    pub sufficient: bool,
    pub available_bytes: Option<u64>,
    pub required_bytes: u64,
    pub deficit_bytes: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct UsbDebuggingBrandGuide {
    pub brand: String,
    pub steps: Vec<String>,
}

/// ColorOS-prioritized USB debugging guides for Windows 11 x64 users.
pub fn usb_debugging_guides() -> Vec<UsbDebuggingBrandGuide> {
    vec![
        UsbDebuggingBrandGuide {
            brand: "OPPO / 一加（ColorOS · 优先）".into(),
            steps: vec![
                "打开「设置 → 关于本机 → 版本信息」，连点 7 次「版本号」开启开发者模式".into(),
                "进入「设置 → 系统与更新 → 开发者选项」，打开「USB 调试」与「禁止权限监控」".into(),
                "用数据线连接 Windows 电脑（确保已安装 OPPO / Google USB 驱动），在手机上点「允许 USB 调试」".into(),
                "出包安装 APK 时请在手机端解锁并确认 ColorOS 安装页".into(),
            ],
        },
        UsbDebuggingBrandGuide {
            brand: "无线调试（Android 11+ 免驱动 / 免数据线）".into(),
            steps: vec![
                "确保手机与 Windows 电脑处于同一局域网 Wi-Fi".into(),
                "在手机「开发者选项 → 无线调试」中点击「使用配对码配对设备」".into(),
                "在 CastNX 顶栏设备浮层输入 6 位配对码与 IP:端口完成配对".into(),
            ],
        },
        UsbDebuggingBrandGuide {
            brand: "其他 Android 品牌（Pixel / 三星 / 小米等）".into(),
            steps: vec![
                "打开「设置 → 关于手机」，连点 7 次「版本号」开启开发者选项".into(),
                "开启「USB 调试」（小米 / 澎湃 OS 需同时开启「USB 安装」）".into(),
                "在 Windows 连接后勾选「一律允许」并点击确定".into(),
            ],
        },
    ]
}

pub fn parse_adb_devices_list(stdout: &str) -> Vec<RawAdbDeviceEntry> {
    let mut entries = Vec::new();
    for raw in stdout.lines() {
        let line = raw.trim();
        if line.is_empty()
            || line.starts_with("List of devices")
            || line.starts_with('*')
        {
            continue;
        }
        let mut parts = line.split_whitespace();
        let Some(serial) = parts.next() else { continue };
        let Some(state) = parts.next() else { continue };
        let model_token = parts
            .find_map(|tok| tok.strip_prefix("model:"))
            .map(|s| s.replace('_', " "));
        entries.push(RawAdbDeviceEntry {
            serial: serial.to_string(),
            state: state.to_string(),
            model_token,
        });
    }
    entries
}

/// Parses `adb shell df -k /data` output and returns available bytes.
pub fn parse_df_k_available_bytes(stdout: &str) -> Option<u64> {
    for line in stdout.lines().skip(1) {
        let cols: Vec<&str> = line.split_whitespace().collect();
        if cols.len() >= 4 {
            if let Ok(avail_kb) = cols[3].parse::<u64>() {
                return Some(avail_kb.saturating_mul(1024));
            }
        }
    }
    None
}

pub fn check_phone_space(available_bytes: Option<u64>, required_bytes: u64) -> PhoneSpaceCheckResult {
    match available_bytes {
        Some(avail) if avail >= required_bytes => PhoneSpaceCheckResult {
            sufficient: true,
            available_bytes: Some(avail),
            required_bytes,
            deficit_bytes: 0,
        },
        Some(avail) => PhoneSpaceCheckResult {
            sufficient: false,
            available_bytes: Some(avail),
            required_bytes,
            deficit_bytes: required_bytes - avail,
        },
        None => PhoneSpaceCheckResult {
            sufficient: true,
            available_bytes: None,
            required_bytes,
            deficit_bytes: 0,
        },
    }
}

pub fn find_adb_binary(paths: &CastNXPaths) -> Option<PathBuf> {
    let bin_name = if cfg!(target_os = "windows") {
        "adb.exe"
    } else {
        "adb"
    };
    let mut candidates = vec![paths
        .toolchains_dir()
        .join("android-sdk")
        .join("platform-tools")
        .join(bin_name)];
    for env_key in ["ANDROID_HOME", "ANDROID_SDK_ROOT"] {
        if let Ok(sdk) = std::env::var(env_key) {
            candidates.push(PathBuf::from(sdk).join("platform-tools").join(bin_name));
        }
    }
    if cfg!(target_os = "windows") {
        if let Ok(local) = std::env::var("LOCALAPPDATA") {
            candidates.push(
                PathBuf::from(local)
                    .join("Android")
                    .join("Sdk")
                    .join("platform-tools")
                    .join("adb.exe"),
            );
        }
    } else {
        candidates.push(PathBuf::from("/opt/homebrew/bin/adb"));
        candidates.push(PathBuf::from(
            "/opt/homebrew/share/android-commandlinetools/platform-tools/adb",
        ));
    }
    if let Some(in_path) = which_binary(bin_name) {
        candidates.push(in_path);
    }
    candidates.into_iter().find(|p| p.is_file())
}

pub fn probe_adb_state(paths: &CastNXPaths) -> AdbConnectionState {
    let Some(adb) = find_adb_binary(paths) else {
        return AdbConnectionState::NoAdb {
            pill_text: "需要连接工具".into(),
            message: "需要安装 Android 连接工具（adb）".into(),
        };
    };
    let Ok(out) = Command::new(&adb).args(["devices", "-l"]).output() else {
        return AdbConnectionState::NoDevice {
            pill_text: "没有设备".into(),
            message: "用数据线连接手机，或使用无线调试".into(),
        };
    };
    let entries = parse_adb_devices_list(&String::from_utf8_lossy(&out.stdout));
    if entries.is_empty() {
        return AdbConnectionState::NoDevice {
            pill_text: "没有设备".into(),
            message: "用数据线连接手机，或使用无线调试".into(),
        };
    }

    let mut ready_devices = Vec::new();
    for entry in &entries {
        if entry.state == "device" {
            ready_devices.push(inspect_connected_device(&adb, entry));
        }
    }

    if ready_devices.len() == 1 {
        let dev = ready_devices.remove(0);
        return AdbConnectionState::Ready {
            pill_text: format!("{} · 已连接", dev.short_name),
            message: dev.inline_summary.clone(),
            device: dev,
        };
    }
    if ready_devices.len() > 1 {
        let selected = ready_devices[0].serial.clone();
        let message = ready_devices[0].inline_summary.clone();
        let count = ready_devices.len();
        return AdbConnectionState::MultipleDevices {
            devices: ready_devices,
            selected_serial: selected,
            pill_text: format!("{count} 台设备"),
            message,
        };
    }

    if let Some(unauth) = entries.iter().find(|e| e.state == "unauthorized") {
        return AdbConnectionState::Unauthorized {
            serial: unauth.serial.clone(),
            pill_text: "等待授权".into(),
            message: "请在手机上点「允许 USB 调试」".into(),
        };
    }
    let off = &entries[0];
    AdbConnectionState::Offline {
        serial: off.serial.clone(),
        pill_text: "连接不稳定".into(),
        message: "连接不稳定，请重新插拔".into(),
    }
}

fn inspect_connected_device(adb: &Path, entry: &RawAdbDeviceEntry) -> AndroidDeviceInfo {
    let prop = |key: &str| -> String {
        Command::new(adb)
            .args(["-s", &entry.serial, "shell", "getprop", key])
            .output()
            .ok()
            .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string())
            .unwrap_or_default()
    };

    let market = prop("ro.vendor.oplus.market.name");
    let display_name = if !market.is_empty() {
        market
    } else {
        let m = prop("ro.product.model");
        if !m.is_empty() {
            m
        } else {
            entry
                .model_token
                .clone()
                .unwrap_or_else(|| entry.serial.clone())
        }
    };
    let short_name = display_name
        .strip_prefix("OPPO ")
        .unwrap_or(&display_name)
        .to_string();
    let soc = {
        let s = prop("ro.soc.model");
        if !s.is_empty() {
            s
        } else {
            prop("ro.hardware")
        }
    };
    let android_version = prop("ro.build.version.release");
    let gpu_model = {
        let egl = prop("ro.hardware.egl");
        let gles = Command::new(adb)
            .args(["-s", &entry.serial, "shell", "dumpsys", "SurfaceFlinger"])
            .output()
            .ok()
            .and_then(|o| {
                String::from_utf8_lossy(&o.stdout)
                    .lines()
                    .find(|l| l.contains("GLES:"))
                    .map(|l| l.trim().to_string())
            })
            .unwrap_or_default();
        if !gles.is_empty() {
            gles.split(',').nth(1).unwrap_or(&gles).trim().to_string()
        } else {
            egl
        }
    };
    let gpu_vendor = AndroidGpuVendor::classify(&gpu_model);
    let free_data_bytes = Command::new(adb)
        .args(["-s", &entry.serial, "shell", "df", "-k", "/data"])
        .output()
        .ok()
        .and_then(|o| parse_df_k_available_bytes(&String::from_utf8_lossy(&o.stdout)));

    let mut info = AndroidDeviceInfo {
        serial: entry.serial.clone(),
        display_name,
        short_name,
        soc,
        android_version,
        gpu_model,
        gpu_vendor,
        supports_turnip: gpu_vendor.supports_turnip(),
        free_data_bytes,
        is_wireless: entry.serial.contains(':'),
        inline_summary: String::new(),
    };
    info.build_summary();
    info
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_devices_list_and_df_k_data() {
        let raw = "\
List of devices attached
3B169C0062X00000       device usb:1-1 product:PMW110 model:PMW110 device:OP5D0DL1
192.168.1.25:5555      unauthorized
";
        let list = parse_adb_devices_list(raw);
        assert_eq!(list.len(), 2);
        assert_eq!(list[0].serial, "3B169C0062X00000");
        assert_eq!(list[0].state, "device");
        assert_eq!(list[1].state, "unauthorized");

        let df_out = "\
Filesystem      1K-blocks     Used Available Use% Mounted on
/dev/block/dm-5 240000000 80000000 160000000  34% /data
";
        let avail = parse_df_k_available_bytes(df_out).unwrap();
        assert_eq!(avail, 160_000_000 * 1024);
        assert!(check_phone_space(Some(avail), 5 * 1024 * 1024 * 1024).sufficient);
        let fail = check_phone_space(Some(avail), 300 * 1024 * 1024 * 1024);
        assert!(!fail.sufficient);
        assert!(fail.deficit_bytes > 0);
    }

    #[test]
    fn mali_disables_turnip_and_adreno_enables_turnip() {
        assert!(!AndroidGpuVendor::classify("Mali-G1-Ultra MC12").supports_turnip());
        assert!(AndroidGpuVendor::classify("Adreno (TM) 830").supports_turnip());
    }

    #[test]
    fn serializes_adb_state_fields_in_camel_case_for_ipc() {
        let state = AdbConnectionState::NoDevice {
            pill_text: "没有设备".into(),
            message: "请连接手机".into(),
        };
        let json = serde_json::to_string(&state).unwrap();
        assert!(json.contains("\"kind\":\"noDevice\""));
        assert!(json.contains("\"pillText\":\"没有设备\""));
        assert!(!json.contains("pill_text"));
    }
}
