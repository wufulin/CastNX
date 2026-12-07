//! Input asset classification and TitleID grouping for Switch 1, Switch 2, and Windows x64 dumps.
//!
//! Mirrors `frontend/Sources/CastNXCore/GameInputClassifier.swift` and extends it for Kirikae
//! `.dnsp` decrypted packages and `mkw-recomp` `.nx` Switch 2 dumps.

use crate::brand;
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::{Path, PathBuf};

pub const EXTERNAL_ROMFS_THRESHOLD_BYTES: u64 = 2 * 1024 * 1024 * 1024; // 2 GiB

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SwitchGeneration {
    Switch1,
    Switch2,
}

impl SwitchGeneration {
    pub fn display_label(self) -> &'static str {
        match self {
            Self::Switch1 => "Switch 1",
            Self::Switch2 => "Switch 2",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum GameImportWarningKind {
    UpdateOnlyWithoutBase,
    DlcOnlyWithoutBase,
    ProdKeysTooOld,
    DlcMismatch,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GameImportWarning {
    pub kind: GameImportWarningKind,
    pub message: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum GameInputKind {
    Switch1BaseOrPackage, // .nsp, .nsz, .xci, .xcz
    KirikaeDecryptedDnsp, // .dnsp (plaintext PFS0 accepted directly by kirikae)
    Switch2Nup,           // .nup / .nx (unencrypted Switch 2 dump, no prod.keys required)
    DecryptedDumpFolder,  // folder containing exefs/main.npdm (+ optional romfs/)
    CastNXBuildSeed,      // CastNX build-seeds/<TID>/ with seed.json
    Unknown,
}

impl GameInputKind {
    pub fn requires_prod_keys(self) -> bool {
        matches!(self, Self::Switch1BaseOrPackage)
    }

    pub fn is_kirikae_direct_input(self) -> bool {
        matches!(self, Self::DecryptedDumpFolder | Self::KirikaeDecryptedDnsp)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum GameContentRole {
    Base,
    Update,
    Dlc,
    SeedOrContainer,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ClassifiedInput {
    pub path: String,
    pub kind: GameInputKind,
    pub role: GameContentRole,
    pub title_id: Option<String>,
    pub base_title_id: Option<String>,
    pub version_tag: Option<String>,
    pub file_size_bytes: u64,
}

impl ClassifiedInput {
    pub fn is_compressed_container(&self) -> bool {
        let ext = Path::new(&self.path)
            .extension()
            .and_then(|s| s.to_str())
            .map(|s| s.to_ascii_lowercase())
            .unwrap_or_default();
        matches!(ext.as_str(), "nsz" | "xcz")
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GroupedGameInput {
    pub base_title_id: String,
    pub display_name: String,
    pub generation: SwitchGeneration,
    pub requires_prod_keys: bool,
    pub has_base: bool,
    pub has_update: bool,
    pub dlc_count: usize,
    pub total_size_bytes: u64,
    pub contains_compressed_container: bool,
    pub has_kirikae_direct_input: bool,
    pub base_version: Option<String>,
    pub latest_update_version: Option<String>,
    pub items: Vec<ClassifiedInput>,
    pub warnings: Vec<GameImportWarning>,
}

/// Derives the base application TitleID from a Switch 1/2 content TitleID:
/// - `...000` => Base
/// - `...800` => Update (clear low 12 bits)
/// - other    => DLC/AOC (clear low 12 bits and subtract 0x1000)
pub fn derive_base_title_id(title_id: &str) -> Option<(String, GameContentRole)> {
    let normalized = brand::normalize_title_id(title_id).ok()?;
    let value = u64::from_str_radix(&normalized, 16).ok()?;
    let low12 = value & 0xFFF;
    if low12 == 0x000 {
        Some((normalized, GameContentRole::Base))
    } else if low12 == 0x800 {
        let base = value & !0xFFFu64;
        Some((format!("{base:016X}"), GameContentRole::Update))
    } else {
        let masked = value & !0xFFFu64;
        let base = if masked >= 0x1000 {
            masked - 0x1000
        } else {
            masked
        };
        Some((format!("{base:016X}"), GameContentRole::Dlc))
    }
}

/// Extracts the first standalone 16-hex Switch TitleID (`0100...` or `0400...`) from a filename/path.
pub fn extract_title_id(name: &str) -> Option<String> {
    let bytes = name.as_bytes();
    if bytes.len() < 16 {
        return None;
    }
    for i in 0..=(bytes.len() - 16) {
        if !bytes[i..i + 16].iter().all(|b| b.is_ascii_hexdigit()) {
            continue;
        }
        if i > 0 && bytes[i - 1].is_ascii_hexdigit() {
            continue;
        }
        if i + 16 < bytes.len() && bytes[i + 16].is_ascii_hexdigit() {
            continue;
        }
        let candidate = std::str::from_utf8(&bytes[i..i + 16])
            .ok()?
            .to_ascii_uppercase();
        if candidate.starts_with("0100") || candidate.starts_with("0400") {
            return Some(candidate);
        }
    }
    None
}

/// Extracts a version tag such as `[v131072]` or `v1.2.1` from a filename if present.
pub fn extract_version_tag(name: &str) -> Option<String> {
    // 1) Bracketed form: [v131072] or [v1.2.1]
    let bytes = name.as_bytes();
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'[' {
            if let Some(close_rel) = name[i + 1..].find(']') {
                let inner = &name[i + 1..i + 1 + close_rel];
                if is_version_token(inner, true) {
                    return Some(inner.to_string());
                }
                i += close_rel + 2;
                continue;
            }
        }
        i += 1;
    }
    // 2) Bare dotted version: v1.2.1
    for token in name.split(|c: char| !c.is_ascii_alphanumeric() && c != '.') {
        if is_version_token(token, false) {
            return Some(token.to_string());
        }
    }
    None
}

fn is_version_token(token: &str, allow_integer: bool) -> bool {
    let Some(rest) = token
        .strip_prefix('v')
        .or_else(|| token.strip_prefix('V'))
    else {
        return false;
    };
    if rest.is_empty() {
        return false;
    }
    let parts: Vec<&str> = rest.split('.').collect();
    if !allow_integer && parts.len() < 2 {
        return false;
    }
    parts
        .iter()
        .all(|p| !p.is_empty() && p.bytes().all(|b| b.is_ascii_digit()))
}

pub fn classify_path(path: &Path) -> ClassifiedInput {
    let std_path = path.to_path_buf();
    let path_str = std_path.to_string_lossy().to_string();

    if std_path.is_dir() {
        let seed_manifest = std_path.join("seed.json");
        if seed_manifest.is_file() {
            if let Ok(text) = fs::read_to_string(&seed_manifest) {
                if let Ok(val) = serde_json::from_str::<serde_json::Value>(&text) {
                    if let Some(tid) = val.get("title_id").and_then(|v| v.as_str()) {
                        if let Ok(norm) = brand::normalize_title_id(tid) {
                            let ver = val
                                .get("display_version")
                                .and_then(|v| v.as_str())
                                .map(|s| s.to_string());
                            return ClassifiedInput {
                                path: path_str,
                                kind: GameInputKind::CastNXBuildSeed,
                                role: GameContentRole::SeedOrContainer,
                                title_id: Some(norm.clone()),
                                base_title_id: Some(norm),
                                version_tag: ver,
                                file_size_bytes: directory_size(&std_path),
                            };
                        }
                    }
                }
            }
        }

        let exefs_main = std_path.join("exefs").join("main.npdm");
        let base_exefs = std_path.join("base").join("exefs").join("main.npdm");
        if exefs_main.is_file() || base_exefs.is_file() {
            let folder_name = std_path
                .file_name()
                .and_then(|s| s.to_str())
                .unwrap_or("");
            let tid = extract_title_id(folder_name);
            let derived = tid.as_deref().and_then(derive_base_title_id);
            return ClassifiedInput {
                path: path_str,
                kind: GameInputKind::DecryptedDumpFolder,
                role: GameContentRole::SeedOrContainer,
                base_title_id: derived.as_ref().map(|d| d.0.clone()).or_else(|| tid.clone()),
                title_id: tid,
                version_tag: extract_version_tag(folder_name),
                file_size_bytes: directory_size(&std_path),
            };
        }

        return ClassifiedInput {
            path: path_str,
            kind: GameInputKind::Unknown,
            role: GameContentRole::Base,
            title_id: None,
            base_title_id: None,
            version_tag: None,
            file_size_bytes: 0,
        };
    }

    let file_name = std_path
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("");
    let parent_name = std_path
        .parent()
        .and_then(|p| p.file_name())
        .and_then(|s| s.to_str())
        .unwrap_or("");
    let ext = std_path
        .extension()
        .and_then(|s| s.to_str())
        .map(|s| s.to_ascii_lowercase())
        .unwrap_or_default();

    let tid = extract_title_id(file_name).or_else(|| extract_title_id(parent_name));
    let ver = extract_version_tag(file_name);
    let size = fs::metadata(&std_path).map(|m| m.len()).unwrap_or(0);
    let derived = tid.as_deref().and_then(derive_base_title_id);

    match ext.as_str() {
        "nup" | "nx" => ClassifiedInput {
            path: path_str,
            kind: GameInputKind::Switch2Nup,
            role: GameContentRole::SeedOrContainer,
            base_title_id: derived.as_ref().map(|d| d.0.clone()).or_else(|| tid.clone()),
            title_id: tid,
            version_tag: ver,
            file_size_bytes: size,
        },
        "dnsp" => ClassifiedInput {
            path: path_str,
            kind: GameInputKind::KirikaeDecryptedDnsp,
            role: derived.as_ref().map(|d| d.1).unwrap_or(GameContentRole::Base),
            base_title_id: derived.as_ref().map(|d| d.0.clone()).or_else(|| tid.clone()),
            title_id: tid,
            version_tag: ver,
            file_size_bytes: size,
        },
        "nsp" | "nsz" | "xci" | "xcz" => ClassifiedInput {
            path: path_str,
            kind: GameInputKind::Switch1BaseOrPackage,
            role: derived.as_ref().map(|d| d.1).unwrap_or(GameContentRole::Base),
            base_title_id: derived.as_ref().map(|d| d.0.clone()).or_else(|| tid.clone()),
            title_id: tid,
            version_tag: ver,
            file_size_bytes: size,
        },
        _ => ClassifiedInput {
            path: path_str,
            kind: GameInputKind::Unknown,
            role: GameContentRole::Base,
            title_id: tid,
            base_title_id: None,
            version_tag: ver,
            file_size_bytes: size,
        },
    }
}

pub fn group_dropped_paths(paths: &[PathBuf]) -> Vec<GroupedGameInput> {
    let mut classified = Vec::new();
    let mut visited = BTreeSet::new();

    for path in paths {
        collect_recursive(path, 0, &mut visited, &mut classified);
    }

    let mut buckets: BTreeMap<String, Vec<ClassifiedInput>> = BTreeMap::new();
    for item in classified {
        if let Some(base) = item.base_title_id.clone() {
            buckets.entry(base).or_default().push(item);
        }
    }

    buckets
        .into_iter()
        .map(|(base_tid, items)| build_group(base_tid, items))
        .collect()
}

fn collect_recursive(
    path: &Path,
    depth: usize,
    visited: &mut BTreeSet<String>,
    out: &mut Vec<ClassifiedInput>,
) {
    let key = path.to_string_lossy().to_string();
    if !visited.insert(key) {
        return;
    }

    let item = classify_path(path);
    if matches!(
        item.kind,
        GameInputKind::CastNXBuildSeed | GameInputKind::DecryptedDumpFolder
    ) {
        out.push(item);
        return;
    }

    if path.is_dir() {
        if depth >= 3 {
            return;
        }
        if let Ok(entries) = fs::read_dir(path) {
            let mut children: Vec<PathBuf> = entries.flatten().map(|e| e.path()).collect();
            children.sort();
            for child in children {
                let name = child.file_name().and_then(|s| s.to_str()).unwrap_or("");
                if name.starts_with('.') || name.ends_with("_build") {
                    continue;
                }
                collect_recursive(&child, depth + 1, visited, out);
            }
        }
    } else if item.kind != GameInputKind::Unknown {
        out.push(item);
    }
}

fn build_group(base_tid: String, items: Vec<ClassifiedInput>) -> GroupedGameInput {
    let generation = if base_tid.starts_with("0400")
        || items.iter().any(|i| i.kind == GameInputKind::Switch2Nup)
    {
        SwitchGeneration::Switch2
    } else {
        SwitchGeneration::Switch1
    };

    let requires_prod_keys = if generation == SwitchGeneration::Switch2 {
        false
    } else {
        items.iter().any(|i| i.kind.requires_prod_keys())
    };

    let has_base = items
        .iter()
        .any(|i| matches!(i.role, GameContentRole::Base | GameContentRole::SeedOrContainer));
    let has_update = items.iter().any(|i| i.role == GameContentRole::Update);
    let dlc_count = items.iter().filter(|i| i.role == GameContentRole::Dlc).count();
    let total_size_bytes = items.iter().fold(0u64, |acc, i| acc.saturating_add(i.file_size_bytes));
    let contains_compressed_container = items.iter().any(ClassifiedInput::is_compressed_container);
    let has_kirikae_direct_input = items.iter().any(|i| i.kind.is_kirikae_direct_input());

    let base_version = items
        .iter()
        .find(|i| matches!(i.role, GameContentRole::Base | GameContentRole::SeedOrContainer))
        .and_then(|i| i.version_tag.clone());

    let mut update_versions: Vec<String> = items
        .iter()
        .filter(|i| i.role == GameContentRole::Update)
        .filter_map(|i| i.version_tag.clone())
        .collect();
    update_versions.sort();
    let latest_update_version = update_versions.pop();

    let mut warnings = Vec::new();
    if !has_base && has_update {
        warnings.push(GameImportWarning {
            kind: GameImportWarningKind::UpdateOnlyWithoutBase,
            message: "只检测到更新包，缺少游戏本体（请一并拖入本体文件）".into(),
        });
    } else if !has_base && dlc_count > 0 {
        warnings.push(GameImportWarning {
            kind: GameImportWarningKind::DlcOnlyWithoutBase,
            message: "只检测到 DLC，缺少对应的游戏本体".into(),
        });
    }

    let display_name = infer_display_name(&base_tid, &items);

    GroupedGameInput {
        base_title_id: base_tid,
        display_name,
        generation,
        requires_prod_keys,
        has_base,
        has_update,
        dlc_count,
        total_size_bytes,
        contains_compressed_container,
        has_kirikae_direct_input,
        base_version,
        latest_update_version,
        items,
        warnings,
    }
}

/// Computes the common parent source directory to pass to `droidplay-core` build scripts.
pub fn resolved_source_directory(source_paths: &[String]) -> Option<PathBuf> {
    if source_paths.is_empty() {
        return None;
    }
    let dirs: Vec<PathBuf> = source_paths
        .iter()
        .map(|raw| {
            let p = PathBuf::from(raw);
            if p.is_dir() {
                p
            } else {
                p.parent().map(Path::to_path_buf).unwrap_or(p)
            }
        })
        .collect();
    if dirs.len() == 1 {
        return Some(dirs[0].clone());
    }
    let mut common: Vec<_> = dirs[0].components().collect();
    for dir in &dirs[1..] {
        let comps: Vec<_> = dir.components().collect();
        let mut idx = 0;
        while idx < common.len() && idx < comps.len() && common[idx] == comps[idx] {
            idx += 1;
        }
        common.truncate(idx);
    }
    if common.is_empty() {
        Some(dirs[0].clone())
    } else {
        Some(common.into_iter().collect())
    }
}

fn infer_display_name(base_tid: &str, items: &[ClassifiedInput]) -> String {
    if let Some(seed) = items.iter().find(|i| i.kind == GameInputKind::CastNXBuildSeed) {
        if let Ok(text) = fs::read_to_string(Path::new(&seed.path).join("seed.json")) {
            if let Ok(val) = serde_json::from_str::<serde_json::Value>(&text) {
                if let Some(name) = val.get("app_name").and_then(|v| v.as_str()) {
                    let trimmed = name.trim();
                    if !trimmed.is_empty() {
                        return trimmed.to_string();
                    }
                }
            }
        }
    }

    let mut ordered = items.to_vec();
    ordered.sort_by_key(|i| match i.role {
        GameContentRole::Base | GameContentRole::SeedOrContainer => 0,
        GameContentRole::Update => 1,
        GameContentRole::Dlc => 2,
    });

    for item in &ordered {
        let stem = Path::new(&item.path)
            .file_stem()
            .and_then(|s| s.to_str())
            .unwrap_or("");
        let cleaned = clean_game_name(stem);
        if !cleaned.is_empty() {
            return cleaned;
        }
    }
    base_tid.to_string()
}

fn clean_game_name(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    let mut bracket_depth = 0u32;
    let mut paren_depth = 0u32;
    for ch in raw.chars() {
        match ch {
            '[' => bracket_depth += 1,
            ']' => bracket_depth = bracket_depth.saturating_sub(1),
            '(' => paren_depth += 1,
            ')' => paren_depth = paren_depth.saturating_sub(1),
            _ if bracket_depth == 0 && paren_depth == 0 => out.push(ch),
            _ => {}
        }
    }
    out.split_whitespace().collect::<Vec<_>>().join(" ")
}

pub fn directory_size(dir: &Path) -> u64 {
    let Ok(entries) = fs::read_dir(dir) else {
        return 0;
    };
    let mut total = 0u64;
    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_dir() {
            total = total.saturating_add(directory_size(&path));
        } else if let Ok(meta) = entry.metadata() {
            total = total.saturating_add(meta.len());
        }
    }
    total
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::tempdir;

    #[test]
    fn derives_base_update_and_dlc_title_ids() {
        assert_eq!(
            derive_base_title_id("0100ABF008968000"),
            Some(("0100ABF008968000".into(), GameContentRole::Base))
        );
        assert_eq!(
            derive_base_title_id("0100ABF008968800"),
            Some(("0100ABF008968000".into(), GameContentRole::Update))
        );
        assert_eq!(
            derive_base_title_id("0100ABF008969001"),
            Some(("0100ABF008968000".into(), GameContentRole::Dlc))
        );
    }

    #[test]
    fn groups_mixed_switch1_switch2_and_kirikae_dnsp() {
        let dir = tempdir().unwrap();
        let sw1 = dir.path().join("Octopath");
        fs::create_dir_all(&sw1).unwrap();
        fs::write(sw1.join("OCTOPATH TRAVELER II [0100A3501946E000][v0].nsz"), b"base").unwrap();
        fs::write(sw1.join("OCTOPATH TRAVELER II [0100A3501946E800][v131072].nsz"), b"upd").unwrap();

        let sw2 = dir.path().join("Mario Kart World [0400C3F00006E000][v1.8.0].nup");
        fs::write(&sw2, b"nup").unwrap();

        let dnsp = dir.path().join("Sample [0100111122220000].dnsp");
        fs::write(&dnsp, b"dnsp").unwrap();

        let groups = group_dropped_paths(&[dir.path().to_path_buf()]);
        assert_eq!(groups.len(), 3);

        let ot2 = groups.iter().find(|g| g.base_title_id == "0100A3501946E000").unwrap();
        assert_eq!(ot2.generation, SwitchGeneration::Switch1);
        assert!(ot2.requires_prod_keys);
        assert!(ot2.has_base && ot2.has_update);
        assert!(ot2.contains_compressed_container);

        let mkw = groups.iter().find(|g| g.base_title_id == "0400C3F00006E000").unwrap();
        assert_eq!(mkw.generation, SwitchGeneration::Switch2);
        assert!(!mkw.requires_prod_keys);

        let kir = groups.iter().find(|g| g.base_title_id == "0100111122220000").unwrap();
        assert!(kir.has_kirikae_direct_input);
        assert!(!kir.requires_prod_keys);
    }

    #[test]
    fn emits_warning_for_update_without_base() {
        let dir = tempdir().unwrap();
        let upd = dir.path().join("Game [0100F2C0115B6800][v1.2.1].nsp");
        fs::write(&upd, b"upd").unwrap();
        let groups = group_dropped_paths(&[upd]);
        assert_eq!(groups.len(), 1);
        assert_eq!(groups[0].warnings.len(), 1);
        assert_eq!(groups[0].warnings[0].kind, GameImportWarningKind::UpdateOnlyWithoutBase);
    }
}
