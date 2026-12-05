#!/usr/bin/env python3
"""CastNX Phase S (Spike) helper: Android device profiler (S1) & APK 16 KB alignment checker.

Zero third-party dependencies. Never touches other launchers' data directories or package namespaces.
"""
from __future__ import annotations

import argparse
import datetime
import json
import re
import shutil
import struct
import subprocess
import sys
import zipfile
from pathlib import Path
from typing import Any

PAGE_16K = 16384

PROPS_TO_READ = [
    "ro.product.manufacturer",
    "ro.product.brand",
    "ro.product.model",
    "ro.product.marketname",
    "ro.vendor.oplus.market.name",
    "ro.product.device",
    "ro.board.platform",
    "ro.soc.manufacturer",
    "ro.soc.model",
    "ro.product.cpu.abi",
    "ro.product.cpu.abilist",
    "ro.build.version.release",
    "ro.build.version.sdk",
    "ro.build.display.id",
    "ro.build.version.oplusrom",
    "ro.hardware.egl",
    "ro.hardware.vulkan",
]

INTERESTING_VK_FEATURES = [
    "textureCompressionBC",
    "textureCompressionASTC_LDR",
    "vertexPipelineStoresAndAtomics",
    "fragmentStoresAndAtomics",
    "geometryShader",
    "tessellationShader",
    "dualSrcBlend",
    "logicOp",
    "depthClamp",
    "depthBiasClamp",
    "fillModeNonSolid",
    "wideLines",
    "multiDrawIndirect",
    "drawIndirectFirstInstance",
    "independentBlend",
    "shaderInt64",
    "shaderInt16",
    "shaderFloat64",
    "sparseBinding",
    "sparseResidencyBuffer",
    "sparseResidencyImage2D",
    "sparseResidencyImage3D",
    "robustBufferAccess",
]

INTERESTING_VK_LIMITS = [
    "maxImageDimension2D",
    "maxImageDimension3D",
    "maxComputeSharedMemorySize",
    "maxComputeWorkGroupInvocations",
    "maxBoundDescriptorSets",
    "maxColorAttachments",
    "maxVertexOutputComponents",
    "maxFragmentInputComponents",
    "minUniformBufferOffsetAlignment",
    "minStorageBufferOffsetAlignment",
    "timestampPeriod",
]


def find_adb() -> str:
    adb = shutil.which("adb")
    if adb:
        return adb
    candidates = [
        Path("/opt/homebrew/share/android-commandlinetools/platform-tools/adb"),
        Path.home() / "Library/Android/sdk/platform-tools/adb",
    ]
    for path in candidates:
        if path.is_file():
            return str(path)
    raise SystemExit("adb not found on PATH or standard Android SDK locations.")


def run_adb(adb: str, args: list[str], serial: str | None = None, timeout: int = 20) -> subprocess.CompletedProcess[str]:
    cmd = [adb]
    if serial:
        cmd.extend(["-s", serial])
    cmd.extend(args)
    return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, check=False)


def list_devices(adb: str) -> list[dict[str, str]]:
    res = run_adb(adb, ["devices", "-l"])
    if res.returncode != 0:
        raise SystemExit(f"adb devices failed: {res.stderr.strip()}")
    devices: list[dict[str, str]] = []
    for line in res.stdout.splitlines()[1:]:
        line = line.strip()
        if not line:
            continue
        parts = line.split()
        if len(parts) < 2:
            continue
        entry = {"serial": parts[0], "state": parts[1], "details": " ".join(parts[2:])}
        devices.append(entry)
    return devices


def pick_serial(adb: str, requested: str | None) -> str:
    devices = list_devices(adb)
    if requested:
        matches = [d for d in devices if d["serial"] == requested]
        if not matches:
            raise SystemExit(f"Requested device '{requested}' not found. Connected: {devices}")
        if matches[0]["state"] != "device":
            raise SystemExit(f"Device '{requested}' is in state '{matches[0]['state']}' (expected 'device').")
        return requested
    ready = [d for d in devices if d["state"] == "device"]
    if len(ready) == 1:
        return ready[0]["serial"]
    if not devices:
        raise SystemExit("No Android devices connected. Plug in OPPO Find X10 (USB debugging or wireless ADB) and retry.")
    if not ready:
        summary = ", ".join(f"{d['serial']} ({d['state']})" for d in devices)
        raise SystemExit(f"Device(s) connected but not authorized/ready: {summary}")
    summary = ", ".join(f"{d['serial']} ({d['details']})" for d in ready)
    raise SystemExit(f"Multiple ready devices connected; pass --serial. Devices: {summary}")


def shell(adb: str, serial: str, cmd: str, timeout: int = 20) -> str:
    res = run_adb(adb, ["shell", cmd], serial=serial, timeout=timeout)
    if res.returncode != 0:
        return ""
    return res.stdout.strip()


def decode_vk_api_version(version: int) -> str:
    variant = (version >> 29) & 0x7
    major = (version >> 22) & 0x7F
    minor = (version >> 12) & 0x3FF
    patch = version & 0xFFF
    suffix = f" (variant {variant})" if variant else ""
    return f"{major}.{minor}.{patch}{suffix}"


def parse_meminfo(raw: str) -> dict[str, Any]:
    out: dict[str, Any] = {}
    for line in raw.splitlines():
        m = re.match(r"^(\w+):\s+(\d+)\s+kB$", line.strip())
        if not m:
            continue
        key, kb = m.group(1), int(m.group(2))
        if key in {"MemTotal", "MemFree", "MemAvailable", "SwapTotal", "SwapFree"}:
            out[key] = {"kB": kb, "GiB": round(kb / (1024 * 1024), 2)}
    return out


def parse_df_data(raw: str) -> dict[str, Any]:
    lines = [ln.strip() for ln in raw.splitlines() if ln.strip()]
    if len(lines) < 2:
        return {"raw": raw}
    cols = lines[-1].split()
    if len(cols) >= 6:
        try:
            total_kb = int(cols[1])
            used_kb = int(cols[2])
            avail_kb = int(cols[3])
            return {
                "filesystem": cols[0],
                "total_GiB": round(total_kb / (1024 * 1024), 2),
                "used_GiB": round(used_kb / (1024 * 1024), 2),
                "avail_GiB": round(avail_kb / (1024 * 1024), 2),
                "use_pct": cols[4],
                "mount": cols[5],
            }
        except ValueError:
            pass
    return {"raw": raw}


def to_int(val: Any) -> int | None:
    if isinstance(val, bool):
        return int(val)
    if isinstance(val, int):
        return val
    if isinstance(val, float) and val.is_integer():
        return int(val)
    if isinstance(val, str):
        try:
            return int(val, 0)
        except ValueError:
            return None
    return None


def parse_vkjson(raw: str) -> dict[str, Any]:
    if not raw:
        return {}
    try:
        data = json.loads(raw)
    except json.JSONDecodeError as exc:
        return {"parse_error": str(exc), "raw_prefix": raw[:300]}

    devices_summary: list[dict[str, Any]] = []
    for dev in data.get("devices", []):
        props = dev.get("properties", {})
        api_int = to_int(props.get("apiVersion"))
        drv_int = to_int(props.get("driverVersion"))
        vendor_int = to_int(props.get("vendorID"))
        dev_int = to_int(props.get("deviceID"))
        features_raw = dev.get("features", {})
        limits_raw = props.get("limits", {})
        extensions = sorted(
            ext.get("extensionName", "")
            for ext in dev.get("extensions", [])
            if isinstance(ext, dict) and ext.get("extensionName")
        )
        selected_features = {}
        for k in INTERESTING_VK_FEATURES:
            if k in features_raw:
                iv = to_int(features_raw.get(k))
                selected_features[k] = bool(iv) if iv is not None else features_raw.get(k)
        selected_limits = {}
        for k in INTERESTING_VK_LIMITS:
            if k in limits_raw:
                iv = to_int(limits_raw.get(k))
                selected_limits[k] = iv if iv is not None else limits_raw.get(k)
        devices_summary.append(
            {
                "deviceName": props.get("deviceName"),
                "deviceType": props.get("deviceType"),
                "vendorID": hex(vendor_int) if vendor_int is not None else props.get("vendorID"),
                "deviceID": hex(dev_int) if dev_int is not None else props.get("deviceID"),
                "apiVersionRaw": api_int if api_int is not None else props.get("apiVersion"),
                "apiVersion": decode_vk_api_version(api_int) if api_int is not None else str(props.get("apiVersion")),
                "driverVersion": drv_int if drv_int is not None else props.get("driverVersion"),
                "driverVersionHex": hex(drv_int) if drv_int is not None else None,
                "selectedFeatures": selected_features,
                "selectedLimits": selected_limits,
                "extensionCount": len(extensions),
                "extensions": extensions,
            }
        )
    inst_api = to_int(data.get("apiVersion"))
    return {
        "instanceApiVersion": decode_vk_api_version(inst_api) if inst_api is not None else data.get("apiVersion"),
        "instanceExtensionCount": len(data.get("extensions", [])),
        "devices": devices_summary,
    }


def collect_device_profile(adb: str, serial: str) -> dict[str, Any]:
    props = {k: shell(adb, serial, f"getprop {k}") for k in PROPS_TO_READ}
    page_size_str = shell(adb, serial, "getconf PAGE_SIZE")
    page_size = int(page_size_str) if page_size_str.isdigit() else page_size_str
    nproc = shell(adb, serial, "nproc")
    uname = shell(adb, serial, "uname -a")
    meminfo = parse_meminfo(shell(adb, serial, "cat /proc/meminfo"))
    storage_data = parse_df_data(shell(adb, serial, "df -k /data"))

    sf_raw = shell(adb, serial, "dumpsys SurfaceFlinger", timeout=25)
    gles_line = next((ln.strip() for ln in sf_raw.splitlines() if ln.strip().startswith("GLES:")), "")

    features_raw = shell(adb, serial, "pm list features")
    vk_features = sorted(
        ln.replace("feature:", "", 1).strip()
        for ln in features_raw.splitlines()
        if any(tok in ln for tok in ("vulkan", "opengles", "aep"))
    )

    vkjson_raw = shell(adb, serial, "cmd gpu vkjson", timeout=25)
    vkjson = parse_vkjson(vkjson_raw)

    return {
        "captured_at": datetime.datetime.now().astimezone().isoformat(timespec="seconds"),
        "props": props,
        "kernel": uname,
        "cpu_cores": int(nproc) if nproc.isdigit() else nproc,
        "page_size_bytes": page_size,
        "memory": meminfo,
        "storage_data": storage_data,
        "surfaceflinger_gles": gles_line,
        "android_graphics_features": vk_features,
        "vulkan": vkjson,
    }


def render_markdown(profile: dict[str, Any]) -> str:
    p = profile["props"]
    mem = profile["memory"]
    st = profile["storage_data"]
    vk_devs = profile.get("vulkan", {}).get("devices", [])
    vk0 = vk_devs[0] if vk_devs else {}
    feats = vk0.get("selectedFeatures", {})
    limits = vk0.get("selectedLimits", {})

    market = p.get("ro.vendor.oplus.market.name") or p.get("ro.product.marketname") or p.get("ro.product.model") or "Unknown"
    lines = [
        f"### S1 实测画像（采集时间：{profile['captured_at']}）",
        "",
        "| 字段 | 实测值 |",
        "|---|---|",
        f"| 设备名称 / 型号 | {market}（`{p.get('ro.product.model', '')}` / `{p.get('ro.product.device', '')}`） |",
        f"| 系统版本 | Android {p.get('ro.build.version.release', '')}（API {p.get('ro.build.version.sdk', '')}） / ColorOS `{p.get('ro.build.version.oplusrom') or p.get('ro.build.display.id', '')}` |",
        f"| `ro.board.platform` / SoC | `{p.get('ro.board.platform', '')}` / `{p.get('ro.soc.manufacturer', '')} {p.get('ro.soc.model', '')}`（{profile.get('cpu_cores', '')} cores） |",
        f"| ABI 列表 | `{p.get('ro.product.cpu.abilist', '')}` |",
        f"| `getconf PAGE_SIZE` | `{profile.get('page_size_bytes', '')}` bytes |",
        f"| GPU（Vulkan / GLES） | `{vk0.get('deviceName', 'N/A')}`；`{profile.get('surfaceflinger_gles', 'N/A')}` |",
        f"| Vulkan API / 驱动版本 | `{vk0.get('apiVersion', 'N/A')}` / driver `{vk0.get('driverVersion', 'N/A')}`（`{vk0.get('driverVersionHex', '')}`），设备扩展 `{vk0.get('extensionCount', 0)}` 项 |",
        f"| 内存（Total / Available） | {mem.get('MemTotal', {}).get('GiB', 'N/A')} GiB / {mem.get('MemAvailable', {}).get('GiB', 'N/A')} GiB |",
        f"| `/data` 存储（总计 / 剩余） | {st.get('total_GiB', 'N/A')} GiB / {st.get('avail_GiB', 'N/A')} GiB（已用 {st.get('use_pct', 'N/A')}） |",
        "",
        "#### Vulkan 关键特性与限制（Mali 路径核对）",
        "",
        f"- `textureCompressionBC`: `{feats.get('textureCompressionBC')}`",
        f"- `vertexPipelineStoresAndAtomics`: `{feats.get('vertexPipelineStoresAndAtomics')}`",
        f"- `fragmentStoresAndAtomics`: `{feats.get('fragmentStoresAndAtomics')}`",
        f"- `geometryShader`: `{feats.get('geometryShader')}` / `tessellationShader`: `{feats.get('tessellationShader')}`",
        f"- `shaderInt64`: `{feats.get('shaderInt64')}` / `sparseBinding`: `{feats.get('sparseBinding')}` / `sparseResidencyImage2D`: `{feats.get('sparseResidencyImage2D')}`",
        f"- `maxComputeSharedMemorySize`: `{limits.get('maxComputeSharedMemorySize')}` bytes",
        f"- `maxColorAttachments`: `{limits.get('maxColorAttachments')}`",
        f"- `minStorageBufferOffsetAlignment`: `{limits.get('minStorageBufferOffsetAlignment')}` bytes",
    ]
    return "\n".join(lines) + "\n"


def verify_apk_alignment(apk_path: Path) -> int:
    if not apk_path.is_file():
        print(f"APK not found: {apk_path}", file=sys.stderr)
        return 2

    errors: list[str] = []
    checked_so = 0
    with apk_path.open("rb") as raw_f, zipfile.ZipFile(raw_f, "r") as zf:
        for info in zf.infolist():
            if not info.filename.endswith(".so"):
                continue
            checked_so += 1
            if info.compress_type != zipfile.ZIP_STORED:
                errors.append(f"{info.filename}: expected ZIP_STORED (0), got {info.compress_type}")
                continue
            raw_f.seek(info.header_offset)
            header = raw_f.read(30)
            if len(header) < 30 or header[:4] != b"PK\x03\x04":
                errors.append(f"{info.filename}: invalid ZIP local header at offset {info.header_offset}")
                continue
            name_len, extra_len = struct.unpack("<HH", header[26:30])
            data_offset = info.header_offset + 30 + name_len + extra_len
            if data_offset % PAGE_16K != 0:
                errors.append(
                    f"{info.filename}: data offset {data_offset} (0x{data_offset:x}) is NOT 16 KB aligned "
                    f"(mod 16384 = {data_offset % PAGE_16K})"
                )
            else:
                print(f"OK  16KB-aligned STORED {info.filename} @ 0x{data_offset:x} ({info.file_size:,} bytes)")

    if checked_so == 0:
        errors.append("No .so files found inside APK.")

    if errors:
        print(f"FAIL ({len(errors)} issue(s)) in {apk_path.name}:", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1
    print(f"PASS: {apk_path.name} ({checked_so} .so file(s) verified STORED + 16 KB aligned)")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="CastNX Phase S helper: S1 device profiler & APK alignment checker")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_dev = sub.add_parser("profile", help="Collect S1 Android device profile over adb")
    p_dev.add_argument("--serial", help="ADB device serial (optional when only one device is ready)")
    p_dev.add_argument("--json-out", type=Path, help="Optional path to save full JSON profile (e.g. outside git)")
    p_dev.add_argument("--md-out", type=Path, help="Optional path to save Markdown summary table")

    p_apk = sub.add_parser("verify-apk", help="Verify APK native .so entries are ZIP_STORED and 16 KB aligned")
    p_apk.add_argument("apk", type=Path, help="Path to .apk file")

    args = parser.parse_args()
    if args.cmd == "verify-apk":
        return verify_apk_alignment(args.apk)

    adb = find_adb()
    serial = pick_serial(adb, args.serial)
    profile = collect_device_profile(adb, serial)
    md = render_markdown(profile)
    print(md)
    if args.json_out:
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        args.json_out.write_text(json.dumps(profile, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print(f"Saved JSON profile to {args.json_out}", file=sys.stderr)
    if args.md_out:
        args.md_out.parent.mkdir(parents=True, exist_ok=True)
        args.md_out.write_text(md, encoding="utf-8")
        print(f"Saved Markdown summary to {args.md_out}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
