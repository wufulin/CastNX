//! Isolated CastNX data directory hierarchy across Windows 11 x64, macOS, and Linux.
//!
//! Matches `docs/00-master-architecture.md` §4–5, `docs/06-windows-w1-design.md` §2,
//! `tools/brand_config.py`, and `frontend/Sources/CastNXCore/CastNXPaths.swift`.

use crate::brand::{self, BrandError, DATA_DIR_NAME, KEYSTORE_FILENAME};
use serde::Serialize;
use std::collections::BTreeMap;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HostOs {
    Windows,
    MacOS,
    Linux,
}

impl HostOs {
    pub fn current() -> Self {
        if cfg!(target_os = "windows") {
            Self::Windows
        } else if cfg!(target_os = "macos") {
            Self::MacOS
        } else {
            Self::Linux
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CastNXPaths {
    pub root: PathBuf,
}

impl CastNXPaths {
    pub fn new(root: impl Into<PathBuf>) -> Self {
        Self { root: root.into() }
    }

    pub fn resolved() -> Self {
        let env_map: BTreeMap<String, String> = std::env::vars().collect();
        Self::resolved_for(HostOs::current(), &env_map)
    }

    pub fn resolved_for(os: HostOs, env: &BTreeMap<String, String>) -> Self {
        if let Some(override_dir) = env.get("CASTNX_DATA_DIR").map(|s| s.trim()).filter(|s| !s.is_empty()) {
            return Self::new(expand_home(override_dir, env));
        }
        let home = home_dir(env);
        let root = match os {
            HostOs::Windows => {
                let base = env
                    .get("LOCALAPPDATA")
                    .map(|s| s.trim())
                    .filter(|s| !s.is_empty())
                    .map(PathBuf::from)
                    .unwrap_or_else(|| home.join("AppData").join("Local"));
                base.join(DATA_DIR_NAME)
            }
            HostOs::MacOS => home
                .join("Library")
                .join("Application Support")
                .join(DATA_DIR_NAME),
            HostOs::Linux => {
                let base = env
                    .get("XDG_DATA_HOME")
                    .map(|s| s.trim())
                    .filter(|s| !s.is_empty() && Path::new(s).is_absolute())
                    .map(PathBuf::from)
                    .unwrap_or_else(|| home.join(".local").join("share"));
                base.join(DATA_DIR_NAME)
            }
        };
        Self::new(root)
    }

    pub fn config_dir(&self) -> PathBuf {
        self.root.join("config")
    }
    pub fn preferences_file(&self) -> PathBuf {
        self.config_dir().join("preferences.json")
    }
    pub fn keystore_dir(&self) -> PathBuf {
        self.config_dir().join("keystore")
    }
    pub fn default_keystore_file(&self) -> PathBuf {
        self.keystore_dir().join(KEYSTORE_FILENAME)
    }

    pub fn keys_dir(&self) -> PathBuf {
        self.root.join("keys")
    }
    pub fn prod_keys_file(&self) -> PathBuf {
        self.keys_dir().join("prod.keys")
    }

    pub fn library_dir(&self) -> PathBuf {
        self.root.join("library")
    }
    pub fn catalog_file(&self) -> PathBuf {
        self.library_dir().join("catalog.json")
    }
    pub fn covers_dir(&self) -> PathBuf {
        self.library_dir().join("covers")
    }

    pub fn engines_dir(&self) -> PathBuf {
        self.root.join("engines")
    }
    pub fn arm64_engine_dir(&self) -> PathBuf {
        self.engines_dir().join("arm64")
    }
    pub fn x64_engines_dir(&self) -> PathBuf {
        self.engines_dir().join("x64")
    }
    pub fn x64_engine_dir(&self, engine_id: &str) -> PathBuf {
        self.x64_engines_dir().join(engine_id)
    }

    pub fn toolchains_dir(&self) -> PathBuf {
        self.root.join("toolchains")
    }
    pub fn build_seeds_dir(&self) -> PathBuf {
        self.root.join("build-seeds")
    }
    pub fn build_work_dir(&self) -> PathBuf {
        self.root.join("build-work")
    }

    pub fn exports_dir(&self) -> PathBuf {
        self.root.join("exports")
    }
    pub fn windows_exports_dir(&self) -> PathBuf {
        self.exports_dir().join("windows")
    }
    pub fn android_exports_dir(&self) -> PathBuf {
        self.exports_dir().join("android")
    }

    pub fn saves_dir(&self) -> PathBuf {
        self.root.join("saves")
    }

    pub fn build_seed_dir(&self, title_id: &str) -> Result<PathBuf, BrandError> {
        Ok(self.build_seeds_dir().join(brand::normalize_title_id(title_id)?))
    }

    pub fn game_build_work_dir(&self, title_id: &str) -> Result<PathBuf, BrandError> {
        Ok(self.build_work_dir().join(brand::normalize_title_id(title_id)?))
    }

    /// Short Cargo target directory to avoid MSVC's 260-character path limit during Kirikae builds.
    pub fn kirikae_short_target_dir(&self) -> PathBuf {
        self.build_work_dir().join("kt")
    }

    pub fn save_dir(&self, title_id: &str) -> Result<PathBuf, BrandError> {
        Ok(self.saves_dir().join(brand::normalize_title_id(title_id)?))
    }

    /// Shared `dm/host` account save dir (`saves/<TID>/save/`), matching macOS & W2 `droidplay-core`.
    pub fn dm_host_save_dir(&self, title_id: &str) -> Result<PathBuf, BrandError> {
        Ok(self.save_dir(title_id)?.join("save"))
    }

    /// Optional `dm/host` device save dir (`saves/<TID>/save_device/`, `<DM_SAVE>_device` in `hle_fs.c`).
    pub fn dm_host_device_save_dir(&self, title_id: &str) -> Result<PathBuf, BrandError> {
        Ok(self.save_dir(title_id)?.join("save_device"))
    }

    /// Transactional staging dir (`saves/<TID>/save.work/`) used by `hle_fs.c`.
    pub fn dm_host_work_save_dir(&self, title_id: &str) -> Result<PathBuf, BrandError> {
        Ok(self.save_dir(title_id)?.join("save.work"))
    }

    /// Isolated `KIRIKAE_SAVES` root (`saves/<TID>/kirikae/`).
    pub fn kirikae_save_dir(&self, title_id: &str) -> Result<PathBuf, BrandError> {
        Ok(self.save_dir(title_id)?.join("kirikae"))
    }

    /// Kirikae per-title subdirectory (`saves/<TID>/kirikae/<tid_lower>/`).
    pub fn kirikae_title_save_dir(&self, title_id: &str) -> Result<PathBuf, BrandError> {
        let tid = brand::normalize_title_id(title_id)?;
        Ok(self.kirikae_save_dir(&tid)?.join(tid.to_ascii_lowercase()))
    }

    /// Kirikae default account save dir (`account-0000000070736e65`, derived from `Cor3Duo/kirikae` `USER_ID`).
    pub fn kirikae_default_account_save_dir(&self, title_id: &str) -> Result<PathBuf, BrandError> {
        Ok(self
            .kirikae_title_save_dir(title_id)?
            .join("account-0000000070736e65"))
    }

    /// Kirikae default device save dir (`device-0000000000000000`).
    pub fn kirikae_default_device_save_dir(&self, title_id: &str) -> Result<PathBuf, BrandError> {
        Ok(self
            .kirikae_title_save_dir(title_id)?
            .join("device-0000000000000000"))
    }

    pub fn phone_backups_dir(&self, title_id: &str) -> Result<PathBuf, BrandError> {
        Ok(self.save_dir(title_id)?.join("phone-backups"))
    }

    /// Local Windows snapshots & automatic `pre-restore-*.zip` rollback directory (`saves/<TID>/win-snapshots/`).
    pub fn win_snapshots_dir(&self, title_id: &str) -> Result<PathBuf, BrandError> {
        Ok(self.save_dir(title_id)?.join("win-snapshots"))
    }

    pub fn android_export_dir(&self, title_id: &str) -> Result<PathBuf, BrandError> {
        Ok(self
            .android_exports_dir()
            .join(brand::normalize_title_id(title_id)?))
    }

    pub fn windows_export_dir(&self, safe_game_name: &str) -> PathBuf {
        self.windows_exports_dir()
            .join(crate::sanitize_filename(safe_game_name))
    }

    pub fn ensure_base_dirs(&self) -> io::Result<()> {
        for dir in [
            self.config_dir(),
            self.keystore_dir(),
            self.keys_dir(),
            self.library_dir(),
            self.covers_dir(),
            self.arm64_engine_dir(),
            self.x64_engines_dir(),
            self.toolchains_dir(),
            self.build_seeds_dir(),
            self.build_work_dir(),
            self.windows_exports_dir(),
            self.android_exports_dir(),
            self.saves_dir(),
        ] {
            fs::create_dir_all(dir)?;
        }
        Ok(())
    }
}

fn home_dir(env: &BTreeMap<String, String>) -> PathBuf {
    env.get("HOME")
        .or_else(|| env.get("USERPROFILE"))
        .map(|s| s.trim())
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("."))
}

fn expand_home(raw: &str, env: &BTreeMap<String, String>) -> PathBuf {
    if let Some(rest) = raw.strip_prefix("~/").or_else(|| raw.strip_prefix("~\\")) {
        home_dir(env).join(rest)
    } else if raw == "~" {
        home_dir(env)
    } else {
        PathBuf::from(raw)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn resolves_windows_macos_linux_and_override() {
        let mut env = BTreeMap::new();
        env.insert("LOCALAPPDATA".into(), r"C:\Users\Alice\AppData\Local".into());
        env.insert("HOME".into(), "/Users/alice".into());

        let win = CastNXPaths::resolved_for(HostOs::Windows, &env);
        assert!(win.root.to_string_lossy().ends_with("CastNX"));
        assert!(win.root.to_string_lossy().contains("AppData"));

        let mac = CastNXPaths::resolved_for(HostOs::MacOS, &env);
        assert_eq!(
            mac.root,
            PathBuf::from("/Users/alice/Library/Application Support/CastNX")
        );

        let linux = CastNXPaths::resolved_for(HostOs::Linux, &env);
        assert_eq!(linux.root, PathBuf::from("/Users/alice/.local/share/CastNX"));

        env.insert("CASTNX_DATA_DIR".into(), "/tmp/castnx-sandbox".into());
        let custom = CastNXPaths::resolved_for(HostOs::Windows, &env);
        assert_eq!(custom.root, PathBuf::from("/tmp/castnx-sandbox"));
    }
}
