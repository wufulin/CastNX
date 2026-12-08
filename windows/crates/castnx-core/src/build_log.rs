//! Parses real-time build output from both `droidplay-core` (`--progress json` / plain lines)
//! and Windows x64 engines (`kirikae`, `totk-pc-recomp`, `mkw-recomp`), classifies canonical
//! failure recovery modes, and redacts sensitive paths/serials/keys before diagnostic export.

use crate::brand::PlatformTarget;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ExportMilestoneKind {
    CheckProfileAndExtract = 0,
    RewriteOrLiftCode = 1,
    TranslateShaders = 2,
    LinkAndPackage = 3,
    InstallAndPushData = 4,
}

impl ExportMilestoneKind {
    pub fn milestones_for(platform: PlatformTarget) -> &'static [Self] {
        match platform {
            PlatformTarget::WindowsX64 => &[
                Self::CheckProfileAndExtract,
                Self::RewriteOrLiftCode,
                Self::TranslateShaders,
                Self::LinkAndPackage,
            ],
            PlatformTarget::Android => &[
                Self::CheckProfileAndExtract,
                Self::RewriteOrLiftCode,
                Self::TranslateShaders,
                Self::LinkAndPackage,
                Self::InstallAndPushData,
            ],
            PlatformTarget::MacOS => &[
                Self::CheckProfileAndExtract,
                Self::RewriteOrLiftCode,
                Self::TranslateShaders,
                Self::LinkAndPackage,
            ],
            PlatformTarget::IOS => &[],
        }
    }

    pub fn title_for(self, platform: PlatformTarget) -> &'static str {
        match (platform, self) {
            (PlatformTarget::WindowsX64, Self::CheckProfileAndExtract) => "检查游戏文件与引擎环境",
            (PlatformTarget::WindowsX64, Self::RewriteOrLiftCode) => "提升 ARM64 代码并重编译（Cranelift / AOT）",
            (PlatformTarget::WindowsX64, Self::TranslateShaders) => "准备 Vulkan 着色器与管线缓存",
            (PlatformTarget::WindowsX64, Self::LinkAndPackage) => "MSVC 链接并封装 Windows .exe",
            (_, Self::CheckProfileAndExtract) => "检查 Profile 与解包",
            (_, Self::RewriteOrLiftCode) => "改写游戏代码",
            (_, Self::TranslateShaders) => "翻译着色器",
            (_, Self::LinkAndPackage) => "链接与封装签名包",
            (_, Self::InstallAndPushData) => "安装与推送数据",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BuildProgressUpdate {
    pub milestone: Option<ExportMilestoneKind>,
    pub fraction: Option<f64>,
    pub detail_text: Option<String>,
    pub transfer_speed_mib_per_sec: Option<f64>,
    pub reused_seed: bool,
    pub waiting_for_phone_confirm: bool,
    pub hash_skipped_push: bool,
    pub display_log_line: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ExportFailureKind {
    NoProfile,
    ToolDownloadFailed,
    BuildOrLinkFailed,
    InstallDeniedByUser,
    PhoneOutOfSpace,
    MsvcPathTooLong,
    KirikaeRequiresDecryptedDump,
    VulkanTooOld,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ExportFailureInfo {
    pub kind: ExportFailureKind,
    pub platform: PlatformTarget,
    pub milestone: ExportMilestoneKind,
    pub headline: String,
    pub detail: String,
    pub primary_action_title: String,
}

/// Telemetry parsed from a `KIRIKAE_STATS=1` output line (never fabricated).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct KirikaeStatsSample {
    pub fps: Option<f64>,
    pub native_ratio_percent: Option<f64>,
    pub raw_line: String,
}

pub fn parse_line(raw_line: &str, platform: PlatformTarget) -> Option<BuildProgressUpdate> {
    let trimmed = raw_line.trim();
    if trimmed.is_empty() {
        return None;
    }
    if trimmed.starts_with('{') {
        if let Ok(obj) = serde_json::from_str::<serde_json::Value>(trimmed) {
            if let Some(ev) = obj.get("ev").and_then(|v| v.as_str()) {
                return parse_json_event(ev, &obj, platform);
            }
        }
    }
    Some(parse_plain_line(trimmed, platform))
}

fn parse_json_event(
    ev: &str,
    obj: &serde_json::Value,
    platform: PlatformTarget,
) -> Option<BuildProgressUpdate> {
    let name = obj.get("name").and_then(|v| v.as_str()).unwrap_or("");
    let step = obj.get("step").and_then(|v| v.as_str()).unwrap_or("");
    let msg = obj.get("msg").and_then(|v| v.as_str()).unwrap_or("");
    let summary = obj.get("summary").and_then(|v| v.as_str()).unwrap_or("");
    let frac = obj.get("frac").and_then(|v| v.as_f64());
    let combined = format!("{name} {step} {msg} {summary}").to_ascii_lowercase();

    let milestone = map_stage_name_to_milestone(&combined, platform);
    let reused_seed = combined.contains("seed")
        && (combined.contains("reus") || combined.contains("cached") || combined.contains("build-seed"));
    let waiting_confirm = combined.contains("confirm on phone")
        || combined.contains("installing apk")
        || combined.contains("coloros");
    let hash_skipped = combined.contains("skipping push")
        || combined.contains("up to date")
        || combined.contains("already on phone");
    let speed = extract_speed_mib_per_sec(&format!("{step} {msg} {summary}"));

    match ev {
        "stage" => Some(BuildProgressUpdate {
            milestone,
            fraction: Some(0.0),
            detail_text: if reused_seed {
                Some("已复用解包种子".into())
            } else {
                None
            },
            transfer_speed_mib_per_sec: speed,
            reused_seed,
            waiting_for_phone_confirm: waiting_confirm,
            hash_skipped_push: hash_skipped,
            display_log_line: Some(format!("[{}] {name}", platform.display_name())),
        }),
        "step" | "progress" => {
            let detail = if waiting_confirm {
                Some("请在手机上确认安装（ColorOS 可能需验证密码）".into())
            } else if hash_skipped {
                Some("同哈希数据已跳过推送".into())
            } else if !step.is_empty() {
                Some(step.to_string())
            } else {
                None
            };
            Some(BuildProgressUpdate {
                milestone,
                fraction: frac,
                detail_text: detail,
                transfer_speed_mib_per_sec: speed,
                reused_seed,
                waiting_for_phone_confirm: waiting_confirm,
                hash_skipped_push: hash_skipped,
                display_log_line: if ev == "step" {
                    Some(format!("[{}] {name} · {step}", platform.display_name()))
                } else {
                    None
                },
            })
        }
        "stage_end" => {
            let ok = obj.get("ok").and_then(|v| v.as_bool()).unwrap_or(true);
            let mark = if ok { "✓" } else { "✕" };
            Some(BuildProgressUpdate {
                milestone,
                fraction: if ok { Some(1.0) } else { None },
                detail_text: if reused_seed {
                    Some("已复用".into())
                } else if !summary.is_empty() {
                    Some(summary.to_string())
                } else {
                    None
                },
                transfer_speed_mib_per_sec: speed,
                reused_seed,
                waiting_for_phone_confirm: false,
                hash_skipped_push: hash_skipped,
                display_log_line: Some(format!(
                    "[{}] {mark} {name}{}",
                    platform.display_name(),
                    if summary.is_empty() {
                        String::new()
                    } else {
                        format!(" · {summary}")
                    }
                )),
            })
        }
        "say" => Some(BuildProgressUpdate {
            milestone,
            fraction: None,
            detail_text: if hash_skipped {
                Some("同哈希数据已跳过推送".into())
            } else if waiting_confirm {
                Some("请在手机上确认安装（ColorOS 可能需验证密码）".into())
            } else {
                None
            },
            transfer_speed_mib_per_sec: speed,
            reused_seed,
            waiting_for_phone_confirm: waiting_confirm,
            hash_skipped_push: hash_skipped,
            display_log_line: if msg.is_empty() {
                None
            } else {
                Some(format!("[{}] {msg}", platform.display_name()))
            },
        }),
        _ => None,
    }
}

fn parse_plain_line(line: &str, platform: PlatformTarget) -> BuildProgressUpdate {
    let lower = line.to_ascii_lowercase();
    let milestone = map_stage_name_to_milestone(&lower, platform);
    let speed = extract_speed_mib_per_sec(line);
    let waiting_confirm = lower.contains("confirm on phone") || lower.contains("pm install");
    let hash_skipped = lower.contains("skipping push") || lower.contains("hash match");
    let reused_seed = lower.contains("seed")
        && (lower.contains("reus") || lower.contains("already") || lower.contains("cached"));

    let detail = if waiting_confirm {
        Some("请在手机上确认安装（ColorOS 可能需验证密码）".into())
    } else if hash_skipped {
        Some("同哈希数据已跳过推送".into())
    } else if let Some(s) = speed {
        Some(format!("推送 .romfs {s:.1} MiB/s"))
    } else {
        None
    };

    BuildProgressUpdate {
        milestone,
        fraction: None,
        detail_text: detail,
        transfer_speed_mib_per_sec: speed,
        reused_seed,
        waiting_for_phone_confirm: waiting_confirm,
        hash_skipped_push: hash_skipped,
        display_log_line: Some(line.to_string()),
    }
}

pub fn map_stage_name_to_milestone(
    lower: &str,
    platform: PlatformTarget,
) -> Option<ExportMilestoneKind> {
    if lower.contains("install")
        || lower.contains("adb")
        || lower.contains("transferring")
        || lower.contains("verified push")
        || (lower.contains("romfs") && lower.contains("push"))
    {
        return if platform == PlatformTarget::Android {
            Some(ExportMilestoneKind::InstallAndPushData)
        } else {
            None
        };
    }
    if lower.contains("game app")
        || lower.contains("apk")
        || lower.contains("link")
        || lower.contains("cargo build")
        || lower.contains("game.exe")
        || lower.contains("pack")
    {
        return Some(ExportMilestoneKind::LinkAndPackage);
    }
    if lower.contains("shader")
        || lower.contains("spv")
        || lower.contains("xlate")
        || lower.contains("ptxas")
        || lower.contains("maxwell")
    {
        return Some(ExportMilestoneKind::TranslateShaders);
    }
    if lower.contains("patch")
        || lower.contains("rewrite")
        || lower.contains("cranelift")
        || lower.contains("lift")
        || lower.contains("discover")
        || lower.contains("nso")
    {
        return Some(ExportMilestoneKind::RewriteOrLiftCode);
    }
    if lower.contains("extract")
        || lower.contains("profile")
        || lower.contains("unpack")
        || lower.contains("loader")
        || lower.contains("seed")
    {
        return Some(ExportMilestoneKind::CheckProfileAndExtract);
    }
    None
}

pub fn extract_speed_mib_per_sec(text: &str) -> Option<f64> {
    let lower = text.to_ascii_lowercase();
    let idx = lower.find("mib/s").or_else(|| lower.find("mb/s"))?;
    let prefix = text[..idx].trim_end();
    let num_token = prefix
        .rsplit(|c: char| !c.is_ascii_digit() && c != '.')
        .next()?;
    num_token.parse::<f64>().ok()
}

pub fn parse_kirikae_stats_line(line: &str) -> Option<KirikaeStatsSample> {
    let lower = line.to_ascii_lowercase();
    if !lower.contains("fps") {
        return None;
    }
    let fps = extract_number_before(&lower, "fps");
    let native_ratio = extract_number_before(&lower, "% native")
        .or_else(|| extract_number_before(&lower, "%"));
    Some(KirikaeStatsSample {
        fps,
        native_ratio_percent: native_ratio,
        raw_line: line.trim().to_string(),
    })
}

fn extract_number_before(lower: &str, marker: &str) -> Option<f64> {
    let idx = lower.find(marker)?;
    let prefix = lower[..idx].trim_end();
    let tok = prefix
        .rsplit(|c: char| !c.is_ascii_digit() && c != '.')
        .next()?;
    tok.parse::<f64>().ok()
}

pub fn classify_failure(
    logs: &[String],
    platform: PlatformTarget,
    last_milestone: ExportMilestoneKind,
) -> ExportFailureInfo {
    let start = logs.len().saturating_sub(80);
    let joined = logs[start..].join("\n");
    let lower = joined.to_ascii_lowercase();

    if lower.contains("no space left on device")
        || lower.contains("install_failed_insufficient_storage")
        || lower.contains("insufficient storage")
    {
        return ExportFailureInfo {
            kind: ExportFailureKind::PhoneOutOfSpace,
            platform,
            milestone: ExportMilestoneKind::InstallAndPushData,
            headline: "手机剩余空间不足，无法完成安装或推送".into(),
            detail: "清理手机空间后点「空间够了，重试」，已编译完成的 APK 和着色器不会重做".into(),
            primary_action_title: "空间够了，重试".into(),
        };
    }

    if lower.contains("[-99]")
        || lower.contains("install_failed_user_restricted")
        || lower.contains("cancelled by user")
        || lower.contains("confirmation timed out")
        || lower.contains("user denied")
    {
        return ExportFailureInfo {
            kind: ExportFailureKind::InstallDeniedByUser,
            platform,
            milestone: ExportMilestoneKind::InstallAndPushData,
            headline: "安装未在手机端确认（或已超时取消）".into(),
            detail: "请解锁手机，点击「重新安装」后在 ColorOS 安装页点击「继续安装」".into(),
            primary_action_title: "重新安装".into(),
        };
    }

    if platform == PlatformTarget::WindowsX64
        && (lower.contains("lnk1104") || lower.contains("filename or extension is too long") || lower.contains("260"))
    {
        return ExportFailureInfo {
            kind: ExportFailureKind::MsvcPathTooLong,
            platform,
            milestone: ExportMilestoneKind::LinkAndPackage,
            headline: "MSVC 链接器路径超出 Windows 260 字符限制".into(),
            detail: "请将构建工作目录 / CARGO_TARGET_DIR 切换到短路径（例如 C:\\CastNXWork）后重试".into(),
            primary_action_title: "切换短路径并重试".into(),
        };
    }

    if platform == PlatformTarget::WindowsX64
        && (lower.contains("encrypted") || lower.contains("kirikae never decrypts") || lower.contains("not a valid dnsp"))
    {
        return ExportFailureInfo {
            kind: ExportFailureKind::KirikaeRequiresDecryptedDump,
            platform,
            milestone: ExportMilestoneKind::CheckProfileAndExtract,
            headline: "Kirikae 需要已解密的 exefs/+romfs/ 目录或 .dnsp".into(),
            detail: "Kirikae 本身不执行解密，请从自有主机导出解密目录（nxdumptool）后重新拖入".into(),
            primary_action_title: "重新选择解密目录".into(),
        };
    }

    if platform == PlatformTarget::WindowsX64
        && (lower.contains("vulkan 1.3") || lower.contains("vk_error_incompatible_driver"))
    {
        return ExportFailureInfo {
            kind: ExportFailureKind::VulkanTooOld,
            platform,
            milestone: ExportMilestoneKind::CheckProfileAndExtract,
            headline: "显卡驱动不支持 Vulkan 1.3".into(),
            detail: "请更新 NVIDIA / AMD / Intel 显卡驱动后重试".into(),
            primary_action_title: "重新检测驱动".into(),
        };
    }

    if lower.contains("no profile")
        || lower.contains("unsupported game")
        || lower.contains("not in dm/games")
    {
        return ExportFailureInfo {
            kind: ExportFailureKind::NoProfile,
            platform,
            milestone: ExportMilestoneKind::CheckProfileAndExtract,
            headline: "这款游戏还没有现成 Profile".into(),
            detail: "可以尝试自动分析生成实验构建，不保证能进入游戏".into(),
            primary_action_title: "尝试实验构建".into(),
        };
    }

    if lower.contains("failed to download")
        || lower.contains("connection reset")
        || lower.contains("urlopen error")
        || lower.contains("could not resolve host")
    {
        return ExportFailureInfo {
            kind: ExportFailureKind::ToolDownloadFailed,
            platform,
            milestone: ExportMilestoneKind::CheckProfileAndExtract,
            headline: "构建组件或依赖下载失败：网络连接中断".into(),
            detail: "已下载的内容会保留，检查网络后点击重试".into(),
            primary_action_title: "重试".into(),
        };
    }

    let snippet = logs
        .iter()
        .rev()
        .find(|l| !l.trim().is_empty())
        .cloned()
        .unwrap_or_else(|| "请保存完整报告排查具体错误".into());
    ExportFailureInfo {
        kind: ExportFailureKind::BuildOrLinkFailed,
        platform,
        milestone: last_milestone,
        headline: "构建或链接步骤失败".into(),
        detail: redact_diagnostic_text(&snippet, None),
        primary_action_title: "保存完整报告".into(),
    }
}

/// Redacts user home paths, device serials, and hex key strings from diagnostic log exports.
pub fn redact_diagnostic_text(raw: &str, device_serial: Option<&str>) -> String {
    let mut out = raw.to_string();
    for env_var in ["USERPROFILE", "HOME"] {
        if let Ok(home) = std::env::var(env_var) {
            if !home.is_empty() {
                out = out.replace(&home, "<USER_HOME>");
            }
        }
    }
    if let Some(serial) = device_serial.filter(|s| s.len() >= 4) {
        out = out.replace(serial, "<DEVICE_SERIAL>");
    }
    // Redact any contiguous 32+ ASCII hex run (handles key=..., quoted keys, raw hashes)
    let bytes = out.as_bytes();
    let mut clean = String::with_capacity(out.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i].is_ascii_hexdigit() {
            let start = i;
            while i < bytes.len() && bytes[i].is_ascii_hexdigit() {
                i += 1;
            }
            if i - start >= 32 {
                clean.push_str("<REDACTED_HEX>");
            } else {
                clean.push_str(&out[start..i]);
            }
        } else {
            let ch = out[i..].chars().next().unwrap();
            clean.push(ch);
            i += ch.len_utf8();
        }
    }
    clean
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_droidplay_ndjson_and_kirikae_stats() {
        let ev = r#"{"ev":"step","name":"Install","step":"Installing APK — confirm on phone","frac":0.5}"#;
        let parsed = parse_line(ev, PlatformTarget::Android).unwrap();
        assert_eq!(parsed.milestone, Some(ExportMilestoneKind::InstallAndPushData));
        assert!(parsed.waiting_for_phone_confirm);

        let speed_line = "verified push: 1024/5800 MiB (24.6 MiB/s)";
        let parsed2 = parse_line(speed_line, PlatformTarget::Android).unwrap();
        assert_eq!(parsed2.transfer_speed_mib_per_sec, Some(24.6));

        let stats = parse_kirikae_stats_line("10.0s: 300 frames, 30.0 fps (58.2 unthrottled), 99.4% native").unwrap();
        assert_eq!(stats.fps, Some(30.0));
        assert_eq!(stats.native_ratio_percent, Some(99.4));
    }

    #[test]
    fn redacts_serial_and_keys() {
        let s = "adb -s 3B169C0062X00000 push key=00112233445566778899aabbccddeeff";
        let clean = redact_diagnostic_text(s, Some("3B169C0062X00000"));
        assert!(!clean.contains("3B169C0062X00000"));
        assert!(!clean.contains("00112233445566778899aabbccddeeff"));
    }
}
