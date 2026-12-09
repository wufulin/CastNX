#!/usr/bin/env python3
"""CastNX Phase W0 Windows 11 x64 RTX 4060 benchmark & host profiling kit.

Pure Python 3.9+ stdlib — runs identically on Windows 11 x64 (PowerShell), macOS, and Linux.
Never fabricates numbers: every unmeasured metric is recorded as `null` / `未测`.

Subcommands:
  profile [--out FILE]
      Inspect host OS/arch (enforcing D-008: Windows x64 only), GPU/Vulkan 1.3 + extensions,
      Rust/MSVC/.NET 10/Python/OpenSSL/ADB toolchains, and free disk space.
  record --engine <totk-pc-recomp|mkw-recomp|droidplay-x64> --title-id TID --game-name NAME --out FILE [...]
      Record real measured benchmark results from GUI/installer/host runs.
  render-report --in DIR --out MD
      Render a Markdown W0 benchmark report strictly from recorded JSON files.
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import platform
import re
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent))
import brand_config as BC  # noqa: E402

ALLOWED_ENGINES = ("totk-pc-recomp", "mkw-recomp", "droidplay-x64")
ALLOWED_STATUSES = ("playable", "in-game", "booted", "build-only", "failed")


def _run_capture(cmd: list[str], timeout: int = 15) -> tuple[int, str, str]:
    try:
        res = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=timeout,
            check=False,
        )
        return res.returncode, res.stdout, res.stderr
    except (OSError, subprocess.SubprocessError) as exc:
        return -1, "", str(exc)


def parse_vulkaninfo_summary(text: str) -> dict[str, Any] | None:
    """Parse `vulkaninfo --summary` stdout, preferring discrete GPUs on hybrid (Optimus) laptops."""
    gpus: list[dict[str, Any]] = []
    cur: dict[str, Any] | None = None

    for raw in text.splitlines():
        line = raw.strip()
        if re.match(r"^GPU\d+:$", line):
            if cur and cur.get("api_version"):
                gpus.append(cur)
            cur = {"device_name": None, "api_version": None, "driver_info": None, "vendor_id": None, "device_type": None}
            continue
        if "=" not in line:
            continue
        if cur is None:
            cur = {"device_name": None, "api_version": None, "driver_info": None, "vendor_id": None, "device_type": None}
        key, val = (p.strip() for p in line.split("=", 1))
        if key == "apiVersion" and cur["api_version"] is None:
            cur["api_version"] = val.split()[0] if val else None
        elif key == "deviceName" and cur["device_name"] is None:
            cur["device_name"] = val
        elif key == "driverInfo" and cur["driver_info"] is None:
            cur["driver_info"] = val
        elif key == "vendorID" and cur["vendor_id"] is None:
            cur["vendor_id"] = val
        elif key == "deviceType" and cur["device_type"] is None:
            cur["device_type"] = val

    if cur and cur.get("api_version"):
        gpus.append(cur)
    if not gpus:
        return None

    def _rank(gpu: dict[str, Any]) -> tuple[int, int]:
        dt = (gpu.get("device_type") or "").upper()
        is_discrete = 1 if "DISCRETE_GPU" in dt else 0
        parts = [int(p) for p in re.findall(r"\d+", gpu["api_version"])[:2]]
        meets = 1 if (len(parts) >= 2 and (parts[0], parts[1]) >= (1, 3)) else 0
        return (is_discrete, meets)

    chosen = max(gpus, key=_rank)
    parts = [int(p) for p in re.findall(r"\d+", chosen["api_version"])[:2]]
    meets_1_3 = len(parts) >= 2 and (parts[0], parts[1]) >= (1, 3)
    return {
        "device_name": chosen["device_name"] or "Vulkan GPU",
        "api_version": chosen["api_version"],
        "meets_vulkan_1_3": meets_1_3,
        "driver_info": chosen["driver_info"],
        "vendor_id": chosen["vendor_id"],
        "device_type": chosen["device_type"],
        "all_gpus": [
            {
                "device_name": g["device_name"] or "Vulkan GPU",
                "api_version": g["api_version"],
                "device_type": g["device_type"],
                "driver_info": g["driver_info"],
            }
            for g in gpus
        ],
    }


def parse_vulkan_extensions(full_vulkaninfo: str) -> dict[str, bool]:
    """Check key Vulkan extensions relevant to TotK Recomp & MKW Recomp."""
    return {
        "VK_EXT_external_memory_host": "VK_EXT_external_memory_host" in full_vulkaninfo,
        "VK_EXT_mesh_shader": "VK_EXT_mesh_shader" in full_vulkaninfo,
        "VK_KHR_dynamic_rendering": "VK_KHR_dynamic_rendering" in full_vulkaninfo,
    }


def _find_openssl() -> str | None:
    candidates: list[str] = []
    if os.name == "nt":
        candidates.extend([
            r"C:\Program Files\Git\usr\bin\openssl.exe",
            r"C:\Program Files (x86)\Git\usr\bin\openssl.exe",
        ])
        local = os.environ.get("LOCALAPPDATA", "")
        if local:
            candidates.append(str(Path(local) / r"Programs\Git\usr\bin\openssl.exe"))
    else:
        candidates.extend(["/usr/bin/openssl", "/opt/homebrew/bin/openssl"])
    found = shutil.which("openssl")
    if found:
        candidates.append(found)
    for c in candidates:
        if c and Path(c).is_file():
            return c
    return None


def is_gnu_coreutils_link_path(path_str: str) -> bool:
    """Reject Git/MSYS/Cygwin GNU `link.exe` (hardlink utility), which is NOT MSVC linker."""
    norm = path_str.replace("\\", "/").lower()
    return "/git/usr/bin/link.exe" in norm or "/usr/bin/link.exe" in norm or "/msys" in norm


def _find_msvc_vswhere() -> str | None:
    if os.name != "nt":
        return None
    vswhere = Path(r"C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe")
    if vswhere.is_file():
        rc, out, _ = _run_capture([
            str(vswhere), "-latest", "-products", "*",
            "-requires", "Microsoft.VisualStudio.Component.VC.Tools.x86.x64",
            "-property", "installationPath",
        ])
        if rc == 0 and out.strip():
            return out.strip()
    link = shutil.which("link.exe")
    if link and not is_gnu_coreutils_link_path(link):
        rc, out, err = _run_capture([link, "/?"], timeout=5)
        if "microsoft" in (out + err).lower() and "linker" in (out + err).lower():
            return link
    return None


def _total_ram_bytes() -> int | None:
    if sys.platform == "darwin":
        rc, out, _ = _run_capture(["sysctl", "-n", "hw.memsize"])
        return int(out.strip()) if rc == 0 and out.strip().isdigit() else None
    if os.name == "nt":
        rc, out, _ = _run_capture([
            "powershell", "-NoProfile", "-Command",
            "(Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory",
        ])
        return int(out.strip()) if rc == 0 and out.strip().isdigit() else None
    meminfo = Path("/proc/meminfo")
    if meminfo.is_file():
        for line in meminfo.read_text(encoding="utf-8", errors="replace").splitlines():
            if line.startswith("MemTotal:"):
                kb = int(line.split()[1])
                return kb * 1024
    return None


def collect_host_profile() -> dict[str, Any]:
    sys_name = platform.system()
    machine = platform.machine()
    arch_l = machine.lower()
    is_win = sys_name.lower().startswith("win")
    is_arm = arch_l in ("arm64", "aarch64", "arm")
    is_x64 = arch_l in ("amd64", "x86_64", "x64")

    vk_bin = shutil.which("vulkaninfo")
    vk_summary = None
    vk_exts: dict[str, bool] = {}
    if vk_bin:
        rc, out, _ = _run_capture([vk_bin, "--summary"], timeout=20)
        if rc == 0:
            vk_summary = parse_vulkaninfo_summary(out)
        rc2, out2, _ = _run_capture([vk_bin], timeout=25)
        if rc2 == 0:
            vk_exts = parse_vulkan_extensions(out2)

    def _tool_ver(bin_name: str, ver_arg: str = "--version") -> dict[str, Any]:
        p = shutil.which(bin_name)
        if not p:
            return {"present": False, "path": None, "version": None}
        rc, out, err = _run_capture([p, ver_arg])
        first = ((out or err).strip().splitlines() or [None])[0]
        return {"present": True, "path": p, "version": first if rc == 0 else None}

    usage = shutil.disk_usage(Path.cwd())
    openssl_path = _find_openssl()
    msvc_path = _find_msvc_vswhere()

    return {
        "schema": "castnx-w0-host-profile-v1",
        "captured_at": dt.datetime.now(dt.timezone.utc).isoformat(),
        "os": sys_name,
        "os_version": platform.version(),
        "arch": machine,
        "is_windows_on_arm": bool(is_win and is_arm),
        "is_supported_windows_x64": bool(is_win and is_x64),
        "cpu_cores_logical": os.cpu_count(),
        "ram_bytes": _total_ram_bytes(),
        "cwd_disk_free_bytes": usage.free,
        "cwd_disk_total_bytes": usage.total,
        "data_root": str(BC.data_root()),
        "vulkan": vk_summary,
        "vulkan_extensions": vk_exts,
        "toolchains": {
            "rustc": _tool_ver("rustc"),
            "cargo": _tool_ver("cargo"),
            "msvc": {"present": msvc_path is not None, "path": msvc_path},
            "python": {"present": True, "path": sys.executable, "version": platform.python_version()},
            "dotnet": _tool_ver("dotnet"),
            "adb": _tool_ver("adb", "version"),
            "openssl": {"present": openssl_path is not None, "path": openssl_path},
            "android_home": os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT"),
        },
    }


def cmd_profile(args: argparse.Namespace) -> int:
    profile = collect_host_profile()
    if args.out:
        out_path = Path(args.out)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(json.dumps(profile, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print(f"Saved host profile to {out_path}")
    print(json.dumps(profile, indent=2, ensure_ascii=False))
    if profile["is_windows_on_arm"]:
        print(
            "ERROR: Windows on Arm detected — unsupported per CastNX Decision D-008 (Windows 11 x64 only).",
            file=sys.stderr,
        )
        return 2
    return 0


def cmd_record(args: argparse.Namespace) -> int:
    tid = BC.normalize_title_id(args.title_id)
    record = {
        "schema": "castnx-w0-benchmark-record-v1",
        "recorded_at": dt.datetime.now(dt.timezone.utc).isoformat(),
        "engine": args.engine,
        "title_id": tid,
        "game_name": args.game_name,
        "game_version": args.game_version,
        "pgo_profile_used": bool(args.pgo_profile_used),
        "build_seconds": args.build_seconds,
        "peak_disk_gib": args.peak_disk_gib,
        "fps_p50": args.fps_p50,
        "fps_min": args.fps_min,
        "native_ratio_pct_p50": args.native_ratio_pct,
        "resolution": args.resolution,
        "upscaler": args.upscaler,
        "status": args.status,
        "save_layout": args.save_layout,
        "notes": args.notes or "",
    }
    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(record, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"Recorded W0 benchmark to {out_path}")
    return 0


def render_markdown_report(host_profile: dict[str, Any] | None, records: list[dict[str, Any]]) -> str:
    def _fmt(val: Any, suffix: str = "") -> str:
        if val is None or val == "":
            return "未测"
        return f"{val}{suffix}"

    lines = [
        "# Phase W0 · RTX 4060 Windows 11 x64 候选引擎实测报告",
        "",
        f"> 生成时间：{dt.datetime.now(dt.timezone.utc).strftime('%Y-%m-%d %H:%M UTC')} · 数据来源：`tools/w0_benchmark.py`（所有数字均为实测记录，未测项标记为「未测」）。",
        "",
        "## 1. 测试主机画像",
        "",
    ]

    if host_profile:
        vk = host_profile.get("vulkan") or {}
        exts = host_profile.get("vulkan_extensions") or {}
        tc = host_profile.get("toolchains") or {}
        ram_gib = round(host_profile["ram_bytes"] / (1024**3), 2) if host_profile.get("ram_bytes") else None
        free_gib = round(host_profile["cwd_disk_free_bytes"] / (1024**3), 1) if host_profile.get("cwd_disk_free_bytes") else None
        lines.extend([
            "| 维度 | 实测值 |",
            "|---|---|",
            f"| 操作系统 / 架构 | `{host_profile.get('os', '未知')}` / `{host_profile.get('arch', '未知')}`（Windows x64 合规：{host_profile.get('is_supported_windows_x64')}） |",
            f"| CPU 逻辑核心 / 内存 | {_fmt(host_profile.get('cpu_cores_logical'), ' 线程')} / {_fmt(ram_gib, ' GiB')} |",
            f"| GPU / Vulkan 版本 | {_fmt(vk.get('device_name'))} · Vulkan {_fmt(vk.get('api_version'))}（驱动 {_fmt(vk.get('driver_info'))}） |",
            f"| 关键 Vulkan 扩展 | `VK_EXT_external_memory_host`: {exts.get('VK_EXT_external_memory_host', '未测')} · `VK_EXT_mesh_shader`: {exts.get('VK_EXT_mesh_shader', '未测')} |",
            f"| 磁盘可用空间 | {_fmt(free_gib, ' GiB')} |",
            f"| Rust / MSVC / .NET 10 / OpenSSL | Rust: {(tc.get('rustc') or {}).get('version') or '未装'} · MSVC: {'已就绪' if (tc.get('msvc') or {}).get('present') else '未装'} · .NET: {(tc.get('dotnet') or {}).get('version') or '未装'} · OpenSSL: {'已就绪' if (tc.get('openssl') or {}).get('present') else '未装'} |",
            "",
        ])
    else:
        lines.extend(["尚未采集 `host-profile.json`。", ""])

    lines.extend([
        "## 2. 候选引擎实测汇总",
        "",
        "| 引擎 | 游戏（TitleID） | 版本 | 构建耗时 | 峰值空间 | 帧率 p50 / min | Native 命中率 | 状态 | 备注 |",
        "|---|---|---|---|---|---|---|---|---|",
    ])
    if not records:
        lines.append("| — | 尚无实测记录 | — | 未测 | 未测 | 未测 | 未测 | — | — |")
    else:
        for r in records:
            fps_str = (
                f"{r['fps_p50']} / {r['fps_min']} fps"
                if r.get("fps_p50") is not None and r.get("fps_min") is not None
                else _fmt(r.get("fps_p50"), " fps")
            )
            lines.append(
                f"| `{r.get('engine')}` | {r.get('game_name')} (`{r.get('title_id')}`) "
                f"| {_fmt(r.get('game_version'))} "
                f"| {_fmt(r.get('build_seconds'), ' s')} "
                f"| {_fmt(r.get('peak_disk_gib'), ' GiB')} "
                f"| {fps_str} "
                f"| {_fmt(r.get('native_ratio_pct_p50'), '%')} "
                f"| `{r.get('status')}` "
                f"| {r.get('notes') or '—'} |"
            )

    lines.extend([
        "",
        "## 3. 存档目录布局核验（为 Phase W3 做准备）",
        "",
    ])
    if not records:
        lines.append("- 待实测记录写入。")
    else:
        for r in records:
            lines.append(f"- **`{r.get('engine')}`**（`{r.get('title_id')}`）：`{_fmt(r.get('save_layout'))}`")
    lines.append("")
    return "\n".join(lines)


def cmd_render_report(args: argparse.Namespace) -> int:
    in_dir = Path(args.in_dir)
    host_profile = None
    records: list[dict[str, Any]] = []
    for path in sorted(in_dir.rglob("*.json")):
        try:
            obj = json.loads(path.read_text(encoding="utf-8"))
        except Exception:
            continue
        schema = obj.get("schema")
        if schema == "castnx-w0-host-profile-v1":
            host_profile = obj
        elif schema == "castnx-w0-benchmark-record-v1":
            records.append(obj)

    md = render_markdown_report(host_profile, records)
    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(md, encoding="utf-8")
    print(f"Rendered W0 benchmark report ({len(records)} record(s)) to {out_path}")
    return 0


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(description="CastNX Phase W0 Windows 11 x64 benchmark kit")
    sub = p.add_subparsers(dest="subcommand", required=True)

    sp = sub.add_parser("profile", help="Probe host OS/arch, Vulkan 1.3 GPU, and Windows toolchains")
    sp.add_argument("--out", help="Optional output JSON path")
    sp.set_defaults(func=cmd_profile)

    sr = sub.add_parser("record", help="Record real measured W0 results into standardized JSON")
    sr.add_argument("--engine", required=True, choices=ALLOWED_ENGINES)
    sr.add_argument("--title-id", required=True)
    sr.add_argument("--game-name", required=True)
    sr.add_argument("--game-version", default=None)
    sr.add_argument("--pgo-profile-used", action="store_true")
    sr.add_argument("--build-seconds", type=float, default=None)
    sr.add_argument("--peak-disk-gib", type=float, default=None)
    sr.add_argument("--fps-p50", type=float, default=None)
    sr.add_argument("--fps-min", type=float, default=None)
    sr.add_argument("--native-ratio-pct", type=float, default=None)
    sr.add_argument("--resolution", default=None)
    sr.add_argument("--upscaler", default=None)
    sr.add_argument("--status", required=True, choices=ALLOWED_STATUSES)
    sr.add_argument("--save-layout", default=None)
    sr.add_argument("--notes", default="")
    sr.add_argument("--out", required=True, help="Output JSON path")
    sr.set_defaults(func=cmd_record)

    srep = sub.add_parser("render-report", help="Render Markdown W0 report from recorded JSON directory")
    srep.add_argument("--in", dest="in_dir", required=True, help="Directory containing W0 JSON results")
    srep.add_argument("--out", required=True, help="Destination Markdown report path")
    srep.set_defaults(func=cmd_render_report)

    return p


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    return int(args.func(args))


if __name__ == "__main__":
    raise SystemExit(main())
