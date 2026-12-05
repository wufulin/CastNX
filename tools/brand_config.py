#!/usr/bin/env python3
"""Single source of truth for CastNX brand identifiers, bundle/package IDs, and isolated data paths.

Mirrors `frontend/Sources/CastNXCore/BrandConfig.swift`. Every Python tool and patch test reads
CastNX identifiers from here so legacy/upstream namespaces are never hard-coded or touched.
"""
from __future__ import annotations

import os
import re
import sys
from pathlib import Path

APP_NAME = "CastNX"
REVERSE_DOMAIN = "io.github.wufulin.castnx"

MAC_LAUNCHER_BUNDLE_ID = f"{REVERSE_DOMAIN}.mac"
MAC_GAME_BUNDLE_PREFIX = f"{REVERSE_DOMAIN}.macgame."
IOS_SHELL_BUNDLE_ID = f"{REVERSE_DOMAIN}.shell"
IOS_GAME_BUNDLE_PREFIX = f"{REVERSE_DOMAIN}.iosgame."
ANDROID_LAUNCHER_PACKAGE = f"{REVERSE_DOMAIN}.android"
ANDROID_GAME_PACKAGE_PREFIX = f"{REVERSE_DOMAIN}.game.t"

DATA_DIR_NAME = APP_NAME
ICLOUD_SAVES_DIR_NAME = f"{APP_NAME} Saves"
KEYSTORE_FILENAME = "castnx-user.p12"
KEYSTORE_ALIAS = "castnx"
KEYSTORE_DNAME = "CN=CastNX User"
KEYSTORE_REL_PATH = Path("config") / "keystore" / KEYSTORE_FILENAME

UPSTREAM_REPO_URL = "https://github.com/enjoyerofslop/droidplay-core.git"
UPSTREAM_PIN_FILE = ".upstream-ref"
ENGINE_DIR_NAME = "engine"
ENGINE_STAMP_NAME = "castnx-stamp"
ENGINE_BRANCH = "castnx"

_TID_RE = re.compile(r"^[0-9A-Fa-f]{16}$")


def normalize_title_id(title_id: str) -> str:
    """Validate and normalize a 16-hex Switch Title ID to uppercase."""
    cleaned = title_id.strip()
    if not _TID_RE.fullmatch(cleaned):
        raise ValueError(f"Expected 16-hex Title ID, got {title_id!r}")
    return cleaned.upper()


def android_game_package(title_id: str) -> str:
    """Return `io.github.wufulin.castnx.game.t<tid16_lower>`."""
    return f"{ANDROID_GAME_PACKAGE_PREFIX}{normalize_title_id(title_id).lower()}"


def mac_game_bundle_id(title_id: str) -> str:
    """Return `io.github.wufulin.castnx.macgame.<tid16_lower>`."""
    return f"{MAC_GAME_BUNDLE_PREFIX}{normalize_title_id(title_id).lower()}"


def ios_game_bundle_id(title_id: str) -> str:
    """Return `io.github.wufulin.castnx.iosgame.<tid16_lower>`."""
    return f"{IOS_GAME_BUNDLE_PREFIX}{normalize_title_id(title_id).lower()}"


def data_root(env: dict[str, str] | None = None, platform: str | None = None) -> Path:
    """Return CastNX's isolated user data directory on macOS, Windows, or Linux."""
    env_map = os.environ if env is None else env
    override = env_map.get("CASTNX_DATA_DIR", "").strip()
    if override:
        return Path(override).expanduser()
    plat = platform or sys.platform
    if plat == "darwin":
        return Path.home() / "Library" / "Application Support" / DATA_DIR_NAME
    if plat.startswith("win") or os.name == "nt":
        local = env_map.get("LOCALAPPDATA", "").strip()
        base = Path(local) if local else Path.home() / "AppData" / "Local"
        return base / DATA_DIR_NAME
    xdg = env_map.get("XDG_DATA_HOME", "").strip()
    base = Path(xdg) if os.path.isabs(xdg) else Path.home() / ".local" / "share"
    return base / DATA_DIR_NAME


def default_keystore_path(env: dict[str, str] | None = None, platform: str | None = None) -> Path:
    env_map = os.environ if env is None else env
    override = env_map.get("CASTNX_KEYSTORE", "").strip()
    if override:
        return Path(override).expanduser()
    return data_root(env_map, platform=platform) / KEYSTORE_REL_PATH


def build_seeds_dir(env: dict[str, str] | None = None, platform: str | None = None) -> Path:
    env_map = os.environ if env is None else env
    override = env_map.get("CASTNX_BUILD_SEEDS_DIR", "").strip()
    if override:
        return Path(override).expanduser()
    return data_root(env_map, platform=platform) / "build-seeds"


def saves_dir(title_id: str | None = None, env: dict[str, str] | None = None, platform: str | None = None) -> Path:
    base = data_root(env, platform=platform) / "saves"
    return base / normalize_title_id(title_id) if title_id else base
