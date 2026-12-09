//! Cross-platform pure-Rust core library for CastNX.
//!
//! Mirrors `frontend/Sources/CastNXCore` (Swift) and `tools/brand_config.py` (Python) with zero
//! GUI dependencies so the entire domain layer compiles and unit-tests identically on macOS,
//! Linux, and Windows 11 x64.

pub mod adb;
pub mod brand;
pub mod build_log;
pub mod catalog;
pub mod classifier;
pub mod design_tokens;
pub mod engine_layout;
pub mod keystore;
pub mod paths;
pub mod prod_keys;
pub mod save_adb;
pub mod save_types;
pub mod save_vault;
pub mod storage;
pub mod toolchain;
pub mod windows_engines;
pub mod x64_toolchain;

/// Formats a byte count into a concise human-readable decimal/binary string (e.g. `12.1 GB`, `356 MB`).
pub fn format_bytes(bytes: u64) -> String {
    const KIB: f64 = 1024.0;
    const MIB: f64 = 1024.0 * 1024.0;
    const GIB: f64 = 1024.0 * 1024.0 * 1024.0;
    let b = bytes as f64;
    if b >= GIB {
        format!("{:.2} GB", b / GIB)
    } else if b >= MIB {
        format!("{:.1} MB", b / MIB)
    } else if b >= KIB {
        format!("{:.1} KB", b / KIB)
    } else {
        format!("{bytes} B")
    }
}

/// Sanitizes a game display name into a safe cross-platform filename component (Windows + macOS).
pub fn sanitize_filename(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    for ch in raw.chars() {
        let forbidden = matches!(
            ch,
            '<' | '>' | ':' | '"' | '/' | '\\' | '|' | '?' | '*' | '\0'..='\x1f'
        );
        if forbidden {
            out.push(' ');
        } else {
            out.push(ch);
        }
    }
    let collapsed = out.split_whitespace().collect::<Vec<_>>().join(" ");
    let trimmed = collapsed.trim_matches(|c| c == '.' || c == ' ');
    if trimmed.is_empty() {
        "CastNXGame".to_string()
    } else {
        trimmed.to_string()
    }
}
