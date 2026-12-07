//! Validates Switch 1 `prod.keys` without ever logging or storing secret key material.
//!
//! Exact mirror of `frontend/Sources/CastNXCore/ProdKeysValidator.swift`.

use serde::Serialize;
use std::collections::BTreeSet;
use std::fs;
use std::path::Path;

const REQUIRED_KEYS: [&str; 3] = [
    "header_key",
    "master_key_00",
    "key_area_key_application_00",
];

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ProdKeysValidationResult {
    pub is_valid: bool,
    pub key_count: usize,
    pub highest_master_key_revision: Option<u32>,
    pub summary: String,
    pub failure_reason: Option<String>,
}

pub fn validate_file(path: &Path) -> ProdKeysValidationResult {
    match fs::read_to_string(path) {
        Ok(text) => validate_contents(&text),
        Err(_) => ProdKeysValidationResult {
            is_valid: false,
            key_count: 0,
            highest_master_key_revision: None,
            summary: "无法读取文件".into(),
            failure_reason: Some("无法读取 prod.keys（文件不存在或不是 UTF-8 文本）".into()),
        },
    }
}

pub fn validate_contents(contents: &str) -> ProdKeysValidationResult {
    let mut found = BTreeSet::new();
    let mut highest_master_key: Option<u32> = None;

    for raw_line in contents.lines() {
        let line = raw_line.trim();
        if line.is_empty() || line.starts_with('#') || line.starts_with(';') {
            continue;
        }
        let Some((raw_name, raw_val)) = line.split_once('=') else {
            continue;
        };
        let name = raw_name.trim().to_ascii_lowercase();
        let val = raw_val.trim();
        if name.is_empty()
            || val.len() < 16
            || val.len() % 2 != 0
            || !val.bytes().all(|b| b.is_ascii_hexdigit())
        {
            continue;
        }
        found.insert(name.clone());
        if let Some(suffix) = name.strip_prefix("master_key_") {
            if let Ok(rev) = u32::from_str_radix(suffix, 16) {
                highest_master_key = Some(highest_master_key.map_or(rev, |prev| prev.max(rev)));
            }
        }
    }

    let missing: Vec<&str> = REQUIRED_KEYS
        .iter()
        .copied()
        .filter(|k| !found.contains(*k))
        .collect();
    if !missing.is_empty() {
        return ProdKeysValidationResult {
            is_valid: false,
            key_count: found.len(),
            highest_master_key_revision: highest_master_key,
            summary: "校验未通过".into(),
            failure_reason: Some(format!(
                "prod.keys 缺少必需项（{}），请重新从自有 Switch 导出",
                missing.join(", ")
            )),
        };
    }

    let rev_label = highest_master_key
        .map(|r| format!("master_key_{r:02x}"))
        .unwrap_or_else(|| "已包含基础密钥".into());
    ProdKeysValidationResult {
        is_valid: true,
        key_count: found.len(),
        highest_master_key_revision: highest_master_key,
        summary: format!("已校验（{} 项 · 最高 {rev_label}）", found.len()),
        failure_reason: None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn accepts_valid_prod_keys_and_reports_highest_rev() {
        let sample = "\
# comment
header_key = 00112233445566778899AABBCCDDEEFF00112233445566778899AABBCCDDEEFF
master_key_00 = 00112233445566778899AABBCCDDEEFF
master_key_12 = 00112233445566778899AABBCCDDEEFF
key_area_key_application_00 = 00112233445566778899AABBCCDDEEFF
";
        let res = validate_contents(sample);
        assert!(res.is_valid);
        assert_eq!(res.key_count, 4);
        assert_eq!(res.highest_master_key_revision, Some(0x12));
        assert!(res.summary.contains("master_key_12"));
    }

    #[test]
    fn rejects_missing_required_keys() {
        let res = validate_contents("master_key_00 = 00112233445566778899AABBCCDDEEFF\n");
        assert!(!res.is_valid);
        let reason = res.failure_reason.unwrap();
        assert!(reason.contains("header_key"));
        assert!(reason.contains("key_area_key_application_00"));
    }
}
