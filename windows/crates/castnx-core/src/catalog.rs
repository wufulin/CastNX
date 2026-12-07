//! Game catalog persistence (`library/catalog.json`) backward-compatible with macOS `LibraryStore.swift`
//! and extended with Windows 11 x64 build artifacts and engine metadata.

use crate::brand::PlatformTarget;
use crate::classifier::{GameImportWarning, GroupedGameInput, SwitchGeneration};
use crate::paths::CastNXPaths;
use crate::windows_engines::{self, WindowsEngineOption};
use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use std::fs;
use std::io;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CompatBadge {
    pub tier: String,
    pub label: String,
    #[serde(default)]
    pub detail: Option<String>,
}

impl Default for CompatBadge {
    fn default() -> Self {
        Self {
            tier: "unverified".into(),
            label: "未实测".into(),
            detail: None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GameCatalogEntry {
    #[serde(alias = "titleID")]
    pub title_id: String,
    pub title: String,
    #[serde(default)]
    pub english_title: Option<String>,
    pub switch_generation: SwitchGeneration,
    #[serde(default)]
    pub base_version: Option<String>,
    #[serde(default)]
    pub update_version: Option<String>,
    pub source_paths: Vec<String>,
    pub requires_prod_keys: bool,
    #[serde(default = "default_true")]
    pub has_base: bool,
    pub has_update: bool,
    pub dlc_count: usize,
    #[serde(default)]
    pub total_size_bytes: u64,
    #[serde(default)]
    pub contains_compressed_container: bool,
    #[serde(default)]
    pub has_kirikae_direct_input: bool,
    #[serde(default)]
    pub warnings: Vec<GameImportWarning>,
    #[serde(default)]
    pub exported_platforms: Vec<PlatformTarget>,
    #[serde(default)]
    pub mac_app_path: Option<String>,
    #[serde(default)]
    pub windows_exe_path: Option<String>,
    #[serde(default)]
    pub windows_engine: Option<WindowsEngineOption>,
    #[serde(default)]
    pub android_apk_path: Option<String>,
    #[serde(default)]
    pub android_romfs_path: Option<String>,
    #[serde(default)]
    pub android_compat: CompatBadge,
    #[serde(default)]
    pub windows_compat: CompatBadge,
    #[serde(default = "Utc::now")]
    pub added_at: DateTime<Utc>,
}

fn default_true() -> bool {
    true
}

impl GameCatalogEntry {
    pub fn from_grouped(group: &GroupedGameInput) -> Self {
        let default_win =
            windows_engines::default_windows_engine(&group.base_title_id, group.generation);
        let android_compat = match group.base_title_id.as_str() {
            "0100A3501946E000" => CompatBadge {
                tier: "verifiedOnDevice".into(),
                label: "已在 Find X10 进局".into(),
                detail: Some("Phase S 实测 · 26–29 fps · 双向存档往返通过".into()),
            },
            "0100ABF008968000" => CompatBadge {
                tier: "verifiedOnDevice".into(),
                label: "已在 Find X10 进局".into(),
                detail: Some("Phase S 实测 · 稳跑 30 fps · 41,516 着色器含 2 项 DLC".into()),
            },
            _ => CompatBadge::default(),
        };

        Self {
            title_id: group.base_title_id.clone(),
            title: group.display_name.clone(),
            english_title: None,
            switch_generation: group.generation,
            base_version: group.base_version.clone(),
            update_version: group.latest_update_version.clone(),
            source_paths: group.items.iter().map(|i| i.path.clone()).collect(),
            requires_prod_keys: group.requires_prod_keys,
            has_base: group.has_base,
            has_update: group.has_update,
            dlc_count: group.dlc_count,
            total_size_bytes: group.total_size_bytes,
            contains_compressed_container: group.contains_compressed_container,
            has_kirikae_direct_input: group.has_kirikae_direct_input,
            warnings: group.warnings.clone(),
            exported_platforms: Vec::new(),
            mac_app_path: None,
            windows_exe_path: None,
            windows_engine: default_win,
            android_apk_path: None,
            android_romfs_path: None,
            android_compat,
            windows_compat: CompatBadge {
                tier: "unverified".into(),
                label: "待 RTX 4060 W0 实测".into(),
                detail: None,
            },
            added_at: Utc::now(),
        }
    }

    pub fn matches_query(&self, query: &str) -> bool {
        let q = query.trim().to_ascii_lowercase();
        if q.is_empty() {
            return true;
        }
        self.title.to_ascii_lowercase().contains(&q)
            || self.title_id.to_ascii_lowercase().contains(&q)
            || self
                .english_title
                .as_deref()
                .is_some_and(|e| e.to_ascii_lowercase().contains(&q))
    }
}

pub fn load_catalog(paths: &CastNXPaths) -> Vec<GameCatalogEntry> {
    let Ok(text) = fs::read_to_string(paths.catalog_file()) else {
        return Vec::new();
    };
    serde_json::from_str(&text).unwrap_or_default()
}

pub fn save_catalog(paths: &CastNXPaths, entries: &[GameCatalogEntry]) -> io::Result<()> {
    fs::create_dir_all(paths.library_dir())?;
    let json = serde_json::to_string_pretty(entries)
        .map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e))?;
    fs::write(paths.catalog_file(), json + "\n")
}

pub fn upsert_grouped_games(
    paths: &CastNXPaths,
    groups: &[GroupedGameInput],
) -> io::Result<Vec<GameCatalogEntry>> {
    let mut catalog = load_catalog(paths);
    for group in groups {
        let incoming = GameCatalogEntry::from_grouped(group);
        if let Some(existing) = catalog.iter_mut().find(|e| e.title_id == incoming.title_id) {
            existing.source_paths = incoming.source_paths;
            existing.has_base = incoming.has_base;
            existing.has_update = incoming.has_update;
            existing.dlc_count = incoming.dlc_count;
            existing.total_size_bytes = incoming.total_size_bytes;
            existing.base_version = incoming.base_version;
            existing.update_version = incoming.update_version;
            existing.contains_compressed_container = incoming.contains_compressed_container;
            existing.has_kirikae_direct_input = incoming.has_kirikae_direct_input;
            existing.warnings = incoming.warnings;
        } else {
            catalog.push(incoming);
        }
    }
    catalog.sort_by(|a, b| a.title.cmp(&b.title));
    save_catalog(paths, &catalog)?;
    Ok(catalog)
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::tempdir;

    #[test]
    fn decodes_macos_catalog_json_backward_compatibly() {
        let mac_json = r#"[
          {
            "titleID": "0100A3501946E000",
            "title": "OCTOPATH TRAVELER II",
            "switchGeneration": "switch1",
            "sourcePaths": ["/tmp/ot2.nsz"],
            "requiresProdKeys": true,
            "hasBase": true,
            "hasUpdate": true,
            "dlcCount": 0,
            "exportedPlatforms": ["macOS", "android"]
          }
        ]"#;
        let mac_entries: Vec<GameCatalogEntry> = serde_json::from_str(mac_json).unwrap();
        assert_eq!(mac_entries.len(), 1);
        assert_eq!(mac_entries[0].title_id, "0100A3501946E000");
        assert_eq!(mac_entries[0].exported_platforms, vec![PlatformTarget::MacOS, PlatformTarget::Android]);

        let dir = tempdir().unwrap();
        let paths = CastNXPaths::new(dir.path().join("CastNX"));
        let entry = GameCatalogEntry {
            title_id: "0100A3501946E000".into(),
            title: "OCTOPATH TRAVELER II".into(),
            english_title: Some("Octopath Traveler II".into()),
            switch_generation: SwitchGeneration::Switch1,
            base_version: Some("v0".into()),
            update_version: Some("v1.1.1".into()),
            source_paths: vec![r"D:\Dumps\ot2.nsz".into()],
            requires_prod_keys: true,
            has_base: true,
            has_update: true,
            dlc_count: 0,
            total_size_bytes: 6_000_000_000,
            contains_compressed_container: true,
            has_kirikae_direct_input: false,
            warnings: Vec::new(),
            exported_platforms: vec![PlatformTarget::Android],
            mac_app_path: None,
            windows_exe_path: None,
            windows_engine: Some(WindowsEngineOption::Kirikae),
            android_apk_path: None,
            android_romfs_path: None,
            android_compat: CompatBadge::default(),
            windows_compat: CompatBadge::default(),
            added_at: Utc::now(),
        };
        save_catalog(&paths, &[entry.clone()]).unwrap();
        let loaded = load_catalog(&paths);
        assert_eq!(loaded.len(), 1);
        assert_eq!(loaded[0].title_id, "0100A3501946E000");
        assert!(loaded[0].matches_query("octopath"));
    }
}
