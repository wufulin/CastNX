//! Single source of truth for CastNX brand identifiers in Rust.
//!
//! Mirrors `frontend/Sources/CastNXCore/BrandConfig.swift` and `tools/brand_config.py`.

use serde::{Deserialize, Serialize};
use thiserror::Error;

pub const APP_NAME: &str = "CastNX";
pub const REVERSE_DOMAIN: &str = "io.github.wufulin.castnx";

pub const MAC_LAUNCHER_BUNDLE_ID: &str = "io.github.wufulin.castnx.mac";
pub const MAC_GAME_BUNDLE_PREFIX: &str = "io.github.wufulin.castnx.macgame.";
pub const IOS_SHELL_BUNDLE_ID: &str = "io.github.wufulin.castnx.shell";
pub const IOS_GAME_BUNDLE_PREFIX: &str = "io.github.wufulin.castnx.iosgame.";
pub const ANDROID_LAUNCHER_PACKAGE: &str = "io.github.wufulin.castnx.android";
pub const ANDROID_GAME_PACKAGE_PREFIX: &str = "io.github.wufulin.castnx.game.t";
pub const WINDOWS_LAUNCHER_APP_ID: &str = "io.github.wufulin.castnx.win";
pub const WINDOWS_GAME_ID_PREFIX: &str = "io.github.wufulin.castnx.wingame.";

pub const DATA_DIR_NAME: &str = APP_NAME;
pub const KEYSTORE_FILENAME: &str = "castnx-user.p12";
pub const KEYSTORE_ALIAS: &str = "castnx";
pub const KEYSTORE_DNAME: &str = "CN=CastNX User";

pub const UPSTREAM_REPO_URL: &str = "https://github.com/enjoyerofslop/droidplay-core.git";
pub const UPSTREAM_PIN_FILENAME: &str = ".upstream-ref";
pub const ENGINE_DIR_NAME: &str = "engine";
pub const ENGINE_STAMP_FILENAME: &str = "castnx-stamp";

#[derive(Debug, Error, Clone, PartialEq, Eq)]
pub enum BrandError {
    #[error("Expected a 16-character hexadecimal Title ID, got '{0}'.")]
    InvalidTitleId(String),
}

/// Four destination platforms and their CPU engine families (`docs/00-master-architecture.md` §2).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum PlatformTarget {
    #[serde(rename = "macOS")]
    MacOS,
    Android,
    WindowsX64,
    #[serde(rename = "iOS")]
    IOS,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum EngineFamily {
    Arm64NativeRewrite,
    X64Recompile,
}

impl PlatformTarget {
    pub fn display_name(self) -> &'static str {
        match self {
            Self::MacOS => "macOS",
            Self::Android => "Android",
            Self::WindowsX64 => "Windows 11 x64",
            Self::IOS => "iOS",
        }
    }

    pub fn engine_family(self) -> EngineFamily {
        match self {
            Self::MacOS | Self::Android | Self::IOS => EngineFamily::Arm64NativeRewrite,
            Self::WindowsX64 => EngineFamily::X64Recompile,
        }
    }

    pub fn is_supported_in_windows_w1(self) -> bool {
        matches!(self, Self::WindowsX64 | Self::Android)
    }

    pub fn windows_launcher_availability(self) -> &'static str {
        match self {
            Self::WindowsX64 => "Windows 11 x64 原生 .exe（Vulkan 1.3 · 重编译）",
            Self::Android => "每款游戏独立 APK（免 JDK 打包 · adb 安装）",
            Self::MacOS => "macOS 版启动器提供",
            Self::IOS => "macOS 版启动器提供（需 iOS 26+）",
        }
    }
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BrandSummary {
    pub app_name: &'static str,
    pub reverse_domain: &'static str,
    pub windows_launcher_app_id: &'static str,
    pub android_game_package_prefix: &'static str,
    pub keystore_filename: &'static str,
    pub upstream_repo_url: &'static str,
}

pub fn summary() -> BrandSummary {
    BrandSummary {
        app_name: APP_NAME,
        reverse_domain: REVERSE_DOMAIN,
        windows_launcher_app_id: WINDOWS_LAUNCHER_APP_ID,
        android_game_package_prefix: ANDROID_GAME_PACKAGE_PREFIX,
        keystore_filename: KEYSTORE_FILENAME,
        upstream_repo_url: UPSTREAM_REPO_URL,
    }
}

/// Validates and normalizes a 16-hex Switch Title ID to uppercase.
pub fn normalize_title_id(raw: &str) -> Result<String, BrandError> {
    let trimmed = raw.trim();
    if trimmed.len() == 16 && trimmed.bytes().all(|b| b.is_ascii_hexdigit()) {
        Ok(trimmed.to_ascii_uppercase())
    } else {
        Err(BrandError::InvalidTitleId(raw.to_string()))
    }
}

pub fn android_game_package(title_id: &str) -> Result<String, BrandError> {
    let normalized = normalize_title_id(title_id)?;
    Ok(format!(
        "{ANDROID_GAME_PACKAGE_PREFIX}{}",
        normalized.to_ascii_lowercase()
    ))
}

pub fn mac_game_bundle_id(title_id: &str) -> Result<String, BrandError> {
    let normalized = normalize_title_id(title_id)?;
    Ok(format!(
        "{MAC_GAME_BUNDLE_PREFIX}{}",
        normalized.to_ascii_lowercase()
    ))
}

pub fn ios_game_bundle_id(title_id: &str) -> Result<String, BrandError> {
    let normalized = normalize_title_id(title_id)?;
    Ok(format!(
        "{IOS_GAME_BUNDLE_PREFIX}{}",
        normalized.to_ascii_lowercase()
    ))
}

pub fn windows_game_id(title_id: &str) -> Result<String, BrandError> {
    let normalized = normalize_title_id(title_id)?;
    Ok(format!(
        "{WINDOWS_GAME_ID_PREFIX}{}",
        normalized.to_ascii_lowercase()
    ))
}

/// Maps a Windows LANGID (from `GetUserDefaultUILanguage`) to a Horizon `DM_LANG` code.
pub fn map_win_langid_to_dm_lang(lang_id: u16) -> &'static str {
    match lang_id {
        0x0804 | 0x1004 => "zh-Hans",
        0x0404 | 0x0C04 | 0x1404 => "zh-Hant",
        0x0411 => "ja",
        0x0412 => "ko",
        0x040C => "fr",
        0x0C0C => "fr-CA",
        0x0407 => "de",
        0x040A => "es",
        0x080A => "es-419",
        0x0410 => "it",
        0x0413 => "nl",
        0x0419 => "ru",
        0x0416 => "pt-BR",
        0x0816 => "pt",
        0x0809 => "en-GB",
        _ => match lang_id & 0x3FF {
            0x04 => match (lang_id >> 10) & 0x3F {
                0x02 | 0x04 => "zh-Hans",
                _ => "zh-Hant",
            },
            0x11 => "ja",
            0x12 => "ko",
            _ => "en-US",
        },
    }
}

/// Maps a POSIX/BCP-47 locale tag (e.g. `zh_CN.UTF-8`, `zh-Hans`, `ja_JP`) to `DM_LANG`.
pub fn map_locale_to_dm_lang(tag: &str) -> &'static str {
    let base = tag
        .split('.')
        .next()
        .unwrap_or("")
        .split('@')
        .next()
        .unwrap_or("")
        .trim()
        .replace('_', "-")
        .to_ascii_lowercase();
    if base.is_empty() || base == "c" || base == "posix" {
        return "en-US";
    }
    if base.starts_with("zh") {
        if base.contains("hant") || base.contains("-tw") || base.contains("-hk") || base.contains("-mo") {
            return "zh-Hant";
        }
        return "zh-Hans";
    }
    if base.starts_with("ja") {
        return "ja";
    }
    if base.starts_with("ko") {
        return "ko";
    }
    if base.starts_with("fr-ca") {
        return "fr-CA";
    }
    if base.starts_with("fr") {
        return "fr";
    }
    if base.starts_with("de") {
        return "de";
    }
    if base.starts_with("it") {
        return "it";
    }
    if base.starts_with("nl") {
        return "nl";
    }
    if base.starts_with("ru") {
        return "ru";
    }
    if base.starts_with("pt-br") {
        return "pt-BR";
    }
    if base.starts_with("pt") {
        return "pt";
    }
    if base.starts_with("es-419") || base.starts_with("es-mx") || base.starts_with("es-ar") {
        return "es-419";
    }
    if base.starts_with("es") {
        return "es";
    }
    if base.starts_with("en-gb") {
        return "en-GB";
    }
    "en-US"
}

/// Detects the default Horizon `DM_LANG` for the current host OS UI language.
pub fn detect_default_dm_lang() -> String {
    if let Ok(v) = std::env::var("DM_LANG") {
        let trimmed = v.trim();
        if !trimmed.is_empty() {
            return trimmed.to_string();
        }
    }
    #[cfg(target_os = "windows")]
    {
        extern "system" {
            fn GetUserDefaultUILanguage() -> u16;
        }
        let lang_id = unsafe { GetUserDefaultUILanguage() };
        return map_win_langid_to_dm_lang(lang_id).to_string();
    }
    #[cfg(not(target_os = "windows"))]
    {
        for key in ["LC_ALL", "LC_MESSAGES", "LANG"] {
            if let Ok(v) = std::env::var(key) {
                let mapped = map_locale_to_dm_lang(&v);
                if mapped != "en-US" || v.to_ascii_lowercase().starts_with("en") {
                    return mapped.to_string();
                }
            }
        }
        "en-US".to_string()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn title_id_normalization_and_packages() {
        assert_eq!(
            normalize_title_id(" 0100f2c0115b6000 ").unwrap(),
            "0100F2C0115B6000"
        );
        assert_eq!(
            android_game_package("0100A3501946E000").unwrap(),
            "io.github.wufulin.castnx.game.t0100a3501946e000"
        );
        assert_eq!(
            windows_game_id("0400C3F00006E000").unwrap(),
            "io.github.wufulin.castnx.wingame.0400c3f00006e000"
        );
        assert!(normalize_title_id("01001234").is_err());
        assert!(normalize_title_id("0100G2C0115B6000").is_err());
    }

    #[test]
    fn dm_lang_locale_and_win_langid_mapping() {
        assert_eq!(map_win_langid_to_dm_lang(0x0804), "zh-Hans");
        assert_eq!(map_win_langid_to_dm_lang(0x0404), "zh-Hant");
        assert_eq!(map_win_langid_to_dm_lang(0x0411), "ja");
        assert_eq!(map_win_langid_to_dm_lang(0x0409), "en-US");
        assert_eq!(map_locale_to_dm_lang("zh_CN.UTF-8"), "zh-Hans");
        assert_eq!(map_locale_to_dm_lang("zh-Hans-CN"), "zh-Hans");
        assert_eq!(map_locale_to_dm_lang("zh_TW.UTF-8"), "zh-Hant");
        assert_eq!(map_locale_to_dm_lang("ja_JP.UTF-8"), "ja");
        assert_eq!(map_locale_to_dm_lang("C"), "en-US");
    }
}
