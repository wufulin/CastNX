#!/bin/bash
# Build or prepare the CastNX iOS 26+ Shared Shell Xcode project embedding one or more DmGame<TID>.framework bundles.
# MIT License — adapted from LNPANDY/NX2Apple frontend-ios/Shell/build_shell.sh for CastNX.
#
# Usage:
#   ios-shell/build_shell.sh [--prepare-xcode] [path/to/DmGame<TID>.framework ...]
#
# Environment:
#   DM_BUNDLE_ID           Bundle identifier (default: io.github.wufulin.castnx.shell)
#   DM_TEAM_ID             Apple Development team ID (default: 0000000000)
#   DM_SHELL_PROJECT_DIR   Output directory for generated Xcode project (default: ios-shell/.build/shell-project)
#   DM_ENTITLEMENTS        Entitlements plist path, or empty string "" to omit Increased Memory Limit (default: auto)
#   DM_PYTHON / FONT_PY    Python 3.12+ interpreter with fontTools for make_ext_font.py (default: python3)
#   CASTNX_ENGINE_DIR      Path to engine checkout (default: <repo>/engine)
#   CASTNX_SHELL_ICON      Path to 1024x1024 PNG icon (default: frontend/Sources/CastNXLauncher/Resources/Brand/CastNXDockIcon.png)
set -euo pipefail

SHELL_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_DIR=$(cd "$SHELL_DIR/.." && pwd)
ENGINE_DIR=${CASTNX_ENGINE_DIR:-$REPO_DIR/engine}
PY=${DM_PYTHON:-python3}
FONT_PY=${FONT_PY:-$PY}

PREPARE_XCODE=0
FRAMEWORKS=()
for arg in "$@"; do
  if [ "$arg" = "--prepare-xcode" ]; then
    PREPARE_XCODE=1
  else
    FRAMEWORKS+=("$arg")
  fi
done

t() { echo "[$(date +%T)] $*"; }
die() { t "FAIL: $*"; exit 1; }

export LC_ALL=C
export DM_BUNDLE_ID=${DM_BUNDLE_ID:-io.github.wufulin.castnx.shell}
export DM_TEAM_ID=${DM_TEAM_ID:-0000000000}

PROJ_DIR=${DM_SHELL_PROJECT_DIR:-$SHELL_DIR/.build/shell-project}
mkdir -p "$PROJ_DIR/Gen/dm/font" "$PROJ_DIR/Gen/Assets.xcassets/AppIcon.appiconset"
PROJ_DIR=$(cd "$PROJ_DIR" && pwd)

ln -sfn "$SHELL_DIR/App" "$PROJ_DIR/App"

# 1. Shared Switch fonts (copied/generated once and reused across shell rebuilds)
STD_FONT=${STD_FONT:-/System/Library/Fonts/Supplemental/Arial Unicode.ttf}
if [ ! -f "$PROJ_DIR/Gen/dm/font/standard.ttf" ]; then
  [ -f "$STD_FONT" ] || die "standard font missing: $STD_FONT"
  cp "$STD_FONT" "$PROJ_DIR/Gen/dm/font/standard.ttf"
fi
if [ ! -f "$PROJ_DIR/Gen/dm/font/nintendo_ext.ttf" ]; then
  MAKE_EXT="$ENGINE_DIR/dm/tools/make_ext_font.py"
  [ -f "$MAKE_EXT" ] || die "make_ext_font.py not found at $MAKE_EXT (run tools/engine.py sync)"
  "$FONT_PY" "$MAKE_EXT" "$PROJ_DIR/Gen/dm/font/nintendo_ext.ttf" > /dev/null \
    || die "make_ext_font.py failed (needs fontTools in $FONT_PY)"
fi

# 2. CastNX 1024x1024 App Icon asset catalog
ICON_SRC=${CASTNX_SHELL_ICON:-$REPO_DIR/frontend/Sources/CastNXLauncher/Resources/Brand/CastNXDockIcon.png}
printf '{"info":{"author":"xcode","version":1}}\n' > "$PROJ_DIR/Gen/Assets.xcassets/Contents.json"
if [ -f "$ICON_SRC" ]; then
  sips -s format png -z 1024 1024 "$ICON_SRC" --out "$PROJ_DIR/Gen/Assets.xcassets/AppIcon.appiconset/icon.png" > /dev/null \
    || die "sips failed converting $ICON_SRC"
  printf '{"images":[{"filename":"icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}\n' \
    > "$PROJ_DIR/Gen/Assets.xcassets/AppIcon.appiconset/Contents.json"
else
  t "warning: CastNX icon not found at $ICON_SRC"
fi

# 3. Entitlements (Increased Memory Limit by default; pass DM_ENTITLEMENTS="" for free Apple IDs)
ENT_SETTING=""
if [ -n "${DM_ENTITLEMENTS-default}" ]; then
  if [ -n "${DM_ENTITLEMENTS:-}" ]; then
    cp "$DM_ENTITLEMENTS" "$PROJ_DIR/Gen/CastNXShell.entitlements" || die "copy DM_ENTITLEMENTS"
  else
    cat > "$PROJ_DIR/Gen/CastNXShell.entitlements" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.developer.kernel.increased-memory-limit</key>
  <true/>
</dict>
</plist>
PLIST
  fi
  ENT_SETTING="      CODE_SIGN_ENTITLEMENTS: Gen/CastNXShell.entitlements"
else
  rm -f "$PROJ_DIR/Gen/CastNXShell.entitlements"
  ENT_SETTING="      CODE_SIGN_ENTITLEMENTS: \"\""
fi

# 4. Validate embedded DmGame<TID>.framework bundles and render project.yml
"$PY" - "$SHELL_DIR/project-shell.yml" "$PROJ_DIR/project.yml" "$ENT_SETTING" "${FRAMEWORKS[@]+"${FRAMEWORKS[@]}"}" << 'PYEOF'
import json
import os
import shutil
import sys
from pathlib import Path

template_path = Path(sys.argv[1])
output_path = Path(sys.argv[2])
ent_setting = sys.argv[3]
fw_args = sys.argv[4:]

seen_tids = {}
dep_lines = []
for raw in fw_args:
    fw = Path(raw).expanduser().resolve()
    if not fw.is_dir() or fw.suffix != '.framework':
        raise SystemExit(f'FAIL: not a .framework bundle: {fw}')
    manifest_path = fw / 'game.manifest.json'
    if not manifest_path.is_file():
        raise SystemExit(f'FAIL: missing game.manifest.json inside {fw}')
    manifest = json.loads(manifest_path.read_text(encoding='utf-8'))
    tid = str(manifest.get('title_id', '')).upper()
    loader = str(manifest.get('loader', ''))
    if len(tid) != 16:
        raise SystemExit(f'FAIL: invalid title_id in {manifest_path}: {tid!r}')
    if loader != 'FH':
        raise SystemExit(f'FAIL: framework {fw.name} uses loader={loader!r}, expected FH')
    if tid in seen_tids:
        raise SystemExit(f'FAIL: duplicate title_id {tid} in {seen_tids[tid]} and {fw}')
    seen_tids[tid] = fw
    # Ensure no embedded msl/ folder bloats the signed app bundle (shaders live in romfs.img DMMSLTR1 trailer)
    stale_msl = fw / 'msl'
    if stale_msl.exists():
        shutil.rmtree(stale_msl)
    quoted = json.dumps(str(fw))
    dep_lines.extend([
        f'      - framework: {quoted}',
        '        embed: true',
        '        link: false',
        '        codeSign: true',
    ])

if not dep_lines:
    dep_lines = ['      - sdk: UIKit.framework']

text = template_path.read_text(encoding='utf-8')
text = text.replace('__CASTNX_EMBEDDED_FRAMEWORKS__', '\n'.join(dep_lines))
text = text.replace('__CASTNX_ENTITLEMENTS_SETTING__', ent_setting)
output_path.write_text(text, encoding='utf-8')
print(f'CastNXShell project.yml: {len(seen_tids)} embedded game framework(s)')
PYEOF

# 5. Generate CastNXShell.xcodeproj with xcodegen
XCODEGEN=$(command -v xcodegen || true)
if [ -z "$XCODEGEN" ] && [ -x /opt/homebrew/bin/xcodegen ]; then XCODEGEN=/opt/homebrew/bin/xcodegen; fi
if [ -z "$XCODEGEN" ] && [ -x /usr/local/bin/xcodegen ]; then XCODEGEN=/usr/local/bin/xcodegen; fi
[ -n "$XCODEGEN" ] || die "xcodegen not found (install via brew install xcodegen)"

(cd "$PROJ_DIR" && "$XCODEGEN" generate -q) || die "xcodegen failed in $PROJ_DIR"
t "prepared Xcode project: $PROJ_DIR/CastNXShell.xcodeproj (bundle=$DM_BUNDLE_ID, team=$DM_TEAM_ID, games=${#FRAMEWORKS[@]})"

if [ "$PREPARE_XCODE" = 1 ]; then
  exit 0
fi

# Unsigned compile verification when invoked directly without --prepare-xcode
DD="$PROJ_DIR/DerivedData"
t "xcodebuild (Release, unsigned, iphoneos)"
xcodebuild -project "$PROJ_DIR/CastNXShell.xcodeproj" \
  -scheme CastNXShell \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath "$DD" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= \
  build > "$PROJ_DIR/build-shell.log" 2>&1 \
  || { grep -E 'error:' "$PROJ_DIR/build-shell.log" | head -25; die "xcodebuild failed (log: $PROJ_DIR/build-shell.log)"; }

APP="$DD/Build/Products/Release-iphoneos/CastNX.app"
[ -d "$APP" ] || die "CastNX.app not produced at $APP"
t "done: $APP ($(du -sh "$APP" | cut -f1))"
