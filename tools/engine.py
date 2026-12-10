#!/usr/bin/env python3
"""Manage the pinned `wufulin/karto-engine` checkout and optional Karto hotfix patches in `engine/`.

Design adapted from LNPANDY/NX2Apple `tools/engine.py` (MIT License; see THIRD_PARTY_LICENSES.md),
retargeted to `wufulin/karto-engine` (Decision D-016) with optional hotfix subdirectories under
`patches/` (`brand/`, `android/`, `apple/`, `windows_x64/`) and Karto brand isolation gates.

Subcommands (Python 3.9+, stdlib + git only):
  sync [--force] [--quiet]     Sync `engine/` to `.upstream-ref` + `patches/series`
  stale [--quiet]              Exit 0 when `engine/` matches pin + series, 1 otherwise
  status                       Show pinned commit, patch queue metadata, and `engine/` state
  check [--tmp DIR]            Validate pin, patch headers, isolation, and dry-run apply in scratch worktree
  stamp-key                    Print the deterministic SHA-256 stamp key (mirrored by Swift EngineLayout)
  export [REV] [--scope DIR]   Export new commits in `engine/` as formatted patches into `patches/<scope>/`
  tree --out DIR [--zip FILE]  Export a git-free engine tree with `.upstream-ref` and `.engine-id`
"""
from __future__ import annotations

import argparse
import dataclasses
import datetime
import hashlib
import os
import re
import shutil
import stat
import subprocess
import sys
import tarfile
import tempfile
import time
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import brand_config as BC  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
UPSTREAM_URL = BC.UPSTREAM_REPO_URL
STAMP = BC.ENGINE_STAMP_NAME
BRANCH = BC.ENGINE_BRANCH
FORK_PATCHES = "dm/karto_patches.txt"
GENERATED_SUBJECT = "Karto: generated patch manifest (dm/karto_patches.txt)"
IDENT = (
    "-c", "user.name=Karto Engine Bot",
    "-c", "user.email=engine@karto.local",
    "-c", "commit.gpgsign=false",
    "-c", "core.autocrlf=false",
)
SYNC_COMMITTERS = ("engine@karto.local", "patches@karto.local")
VALID_UPSTREAM_STATUS = ("Submitted", "Pending", "Inappropriate", "Backport", "Accepted")
TREE_PATHS = ("dm", "scripts", "docs", "ref", "AGENTS.md", "LICENSE")
ENGINE_ID_FILE = ".engine-id"
UPSTREAM_DATE_FILE = ".upstream-date"
ENGINE_FILES_FILE = ".engine-files"
ZIP_TIME = (2020, 1, 1, 0, 0, 0)


class Fail(RuntimeError):
    """Expected operator-facing error."""


def say(msg: str) -> None:
    print(msg, flush=True)


def clean_env() -> dict[str, str]:
    env = os.environ.copy()
    for k in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_PREFIX", "GIT_COMMON_DIR"):
        env.pop(k, None)
    return env


def git(*args: str, cwd: Path, check: bool = True, binary: bool = False) -> subprocess.CompletedProcess:
    res = subprocess.run(
        ["git", *args],
        cwd=str(cwd),
        env=clean_env(),
        capture_output=True,
        text=not binary,
        encoding=None if binary else "utf-8",
        errors=None if binary else "replace",
        check=False,
    )
    if check and res.returncode != 0:
        err = res.stderr if not binary else res.stderr.decode("utf-8", errors="replace")
        out = res.stdout if not binary else res.stdout.decode("utf-8", errors="replace")
        detail = (err or out).strip().splitlines()
        raise Fail(f"git {' '.join(args[:4])} failed ({res.returncode}): {detail[-1] if detail else 'unknown error'}")
    return res


def read_lf_bytes(path: Path) -> bytes:
    return path.read_bytes().replace(b"\r\n", b"\n")


def engine_dir(root: Path) -> Path:
    return root / BC.ENGINE_DIR_NAME


def pin(root: Path) -> str:
    ref_file = root / BC.UPSTREAM_PIN_FILE
    if not ref_file.is_file():
        raise Fail(f"{ref_file} is missing: this is not a Karto checkout")
    sha = ref_file.read_text(encoding="utf-8").strip()
    if not re.fullmatch(r"[0-9a-f]{40}", sha):
        raise Fail(f"{BC.UPSTREAM_PIN_FILE} must contain a 40-char commit SHA (got: {sha!r})")
    return sha


def read_series(root: Path) -> list[str]:
    series_file = root / "patches" / "series"
    if not series_file.is_file():
        return []
    entries: list[str] = []
    for raw in series_file.read_text(encoding="utf-8").splitlines():
        line = raw.split("#", 1)[0].strip()
        if line:
            entries.append(line)
    return entries


def stamp_key(root: Path) -> str:
    """Compute SHA-256 over pin + ordered patch names & normalized contents.

    Mirrored verbatim in `frontend/Sources/KartoCore/EngineLayout.swift`.
    """
    h = hashlib.sha256()
    h.update(b"pin " + pin(root).encode("utf-8") + b"\n")
    for rel in read_series(root):
        p = root / "patches" / rel
        if not p.is_file():
            raise Fail(f"Listed in patches/series but missing: patches/{rel}")
        digest = hashlib.sha256(read_lf_bytes(p)).hexdigest().encode("utf-8")
        h.update(b"patch " + rel.encode("utf-8") + b"\n" + digest + b"\n")
    return h.hexdigest()


def engine_id(root: Path) -> str:
    return f"{pin(root)}-{stamp_key(root)[:12]}"


@dataclasses.dataclass
class PatchInfo:
    rel: str
    path: Path
    subject: str
    upstream_status: str
    reason: str
    files: list[str]

    def problems(self) -> list[str]:
        issues: list[str] = []
        if not self.subject:
            issues.append("missing Subject: header")
        if not self.upstream_status:
            issues.append("missing Upstream-Status: header")
        elif not any(self.upstream_status.startswith(v) for v in VALID_UPSTREAM_STATUS):
            issues.append(
                f"invalid Upstream-Status '{self.upstream_status}' "
                f"(expected one of {', '.join(VALID_UPSTREAM_STATUS)})"
            )
        if not self.reason:
            issues.append("missing Reason: header")
        if not self.files:
            issues.append("contains no diff hunks (`diff --git`)")
        return issues


def parse_patch(root: Path, rel: str) -> PatchInfo:
    path = root / "patches" / rel
    if not path.is_file():
        raise Fail(f"Listed in patches/series but missing: patches/{rel}")
    text = path.read_text(encoding="utf-8", errors="replace")
    head = text.split("\n---\n", 1)[0]
    subj_m = re.search(r"(?m)^Subject:\s*(?:\[PATCH[^\]]*\]\s*)?(.*)$", head)
    status_m = re.search(r"(?m)^Upstream-Status:\s*(.+)$", head)
    reason_m = re.search(r"(?m)^Reason:\s*(.+)$", head)
    files = sorted({
        m.group(2)
        for m in re.finditer(r"(?m)^diff --git a/(\S+) b/(\S+)$", text)
    })
    return PatchInfo(
        rel=rel,
        path=path,
        subject=subj_m.group(1).strip() if subj_m else "",
        upstream_status=status_m.group(1).strip() if status_m else "",
        reason=reason_m.group(1).strip() if reason_m else "",
        files=files,
    )


def load_patches(root: Path) -> list[PatchInfo]:
    seen: set[str] = set()
    out: list[PatchInfo] = []
    for rel in read_series(root):
        if rel in seen:
            raise Fail(f"Duplicate entry in patches/series: {rel}")
        seen.add(rel)
        out.append(parse_patch(root, rel))
    return out


def read_stamp(eng: Path) -> dict[str, str]:
    stamp_file = eng / ".git" / STAMP
    if not stamp_file.is_file():
        return {}
    out: dict[str, str] = {}
    for line in stamp_file.read_text(encoding="utf-8").splitlines():
        if " " in line:
            k, v = line.split(" ", 1)
            out[k] = v
    return out


def write_stamp(eng: Path, root: Path, commit_head: str, key: str | None = None) -> None:
    payload = (
        f"karto-engine 1\n"
        f"pin {pin(root)}\n"
        f"key {key or stamp_key(root)}\n"
        f"head {commit_head}\n"
    )
    (eng / ".git" / STAMP).write_bytes(payload.encode("utf-8"))


def is_repo(eng: Path) -> bool:
    if not (eng / ".git").exists():
        return False
    top = git("rev-parse", "--show-toplevel", cwd=eng, check=False).stdout.strip()
    return bool(top) and Path(top).resolve() == eng.resolve()


def head(eng: Path) -> str:
    r = git("rev-parse", "--verify", "--quiet", "HEAD", cwd=eng, check=False)
    return r.stdout.strip() if r.returncode == 0 else ""


def have_commit(eng: Path, sha: str) -> bool:
    return git("cat-file", "-e", f"{sha}^{{commit}}", cwd=eng, check=False).returncode == 0


def made_by_sync(eng: Path, h: str, pins: tuple[str | None, ...]) -> bool:
    pin_set = {p for p in pins if p}
    n = 0
    while h and h not in pin_set:
        r = git("log", "-1", "--format=%P%n%ce", h, cwd=eng, check=False).stdout.split("\n")
        if len(r) < 2 or len(r[0].split()) != 1 or r[1] not in SYNC_COMMITTERS:
            return False
        h, n = r[0], n + 1
    return n > 0


def local_work(eng: Path, st: dict[str, str], pins: tuple[str | None, ...] = ()) -> list[str]:
    out: list[str] = []
    h = head(eng)
    if st.get("head") and h and h != st["head"] and not made_by_sync(eng, h, pins):
        cnt = git("rev-list", "--count", f'{st["head"]}..{h}', cwd=eng, check=False).stdout.strip() or "?"
        out.append(f"{cnt} commit(s) after the last sync (HEAD {h[:12]})")
    dirty = git("status", "--porcelain", cwd=eng, check=False).stdout.splitlines()
    if dirty:
        out.append(f"{len(dirty)} changed/untracked file(s), e.g. {dirty[0][3:]}")
    return out


def why_stale(root: Path) -> str:
    eng = engine_dir(root)
    if not is_repo(eng):
        return "engine/ is missing"
    st = read_stamp(eng)
    if not st:
        return "engine/ has no Karto stamp (not created by tools/engine.py sync)"
    if st.get("key") != stamp_key(root):
        return "the upstream pin moved" if st.get("pin") != pin(root) else "patches/ changed"
    if st.get("head") != head(eng):
        return "engine/ HEAD differs from the last sync"
    return ""


def resolve_fetch_source(root: Path, sha: str, explicit_url: str | None = None) -> str:
    if explicit_url:
        return explicit_url
    env_url = os.environ.get("KARTO_ENGINE_URL", "").strip()
    if env_url:
        return env_url
    for name in ("karto-engine", "droidplay-core"):
        local_seed = root / "engines" / name
        if is_repo(local_seed) and have_commit(local_seed, sha):
            return str(local_seed)
    return UPSTREAM_URL


def fetch(root: Path, eng: Path, sha: str, url: str | None = None) -> str:
    if have_commit(eng, sha):
        return "already cached"
    source = resolve_fetch_source(root, sha, explicit_url=url)
    r = git("fetch", "--quiet", "--no-tags", "--depth", "1", source, sha, cwd=eng, check=False)
    if r.returncode != 0 or not have_commit(eng, sha):
        detail = (r.stderr or "").strip().splitlines()
        raise Fail(
            f"Cannot fetch {sha[:12]} from {source}: {detail[-1] if detail else 'unknown error'}\n"
            f"  Set KARTO_ENGINE_URL to a local clone or mirror holding {sha[:12]}."
        )
    return f"from {source}"


def ensure_repo(eng: Path) -> None:
    if is_repo(eng):
        git("config", "core.autocrlf", "false", cwd=eng)
        if git("remote", "set-url", "upstream", UPSTREAM_URL, cwd=eng, check=False).returncode != 0:
            git("remote", "add", "upstream", UPSTREAM_URL, cwd=eng, check=False)
        return
    if eng.exists() and any(eng.iterdir()):
        if not any(f.is_file() for f in eng.rglob("*")):
            shutil.rmtree(eng, ignore_errors=True)
        else:
            raise Fail(f"{eng} exists and is not a git repo created by tools/engine.py: move it aside and retry")
    eng.mkdir(parents=True, exist_ok=True)
    git("init", "--quiet", cwd=eng)
    git("config", "advice.detachedHead", "false", cwd=eng)
    git("config", "core.autocrlf", "false", cwd=eng)
    git("remote", "add", "upstream", UPSTREAM_URL, cwd=eng, check=False)


def apply_series(target_dir: Path, patches: list[PatchInfo]) -> tuple[list[PatchInfo], list[PatchInfo], list[tuple[PatchInfo, str]]]:
    applied: list[PatchInfo] = []
    empty: list[PatchInfo] = []
    conflicts: list[tuple[PatchInfo, str]] = []
    for p in patches:
        r = git(*IDENT, "am", "--3way", "--keep-cr", str(p.path), cwd=target_dir, check=False)
        if r.returncode == 0:
            applied.append(p)
            continue
        stderr = (r.stderr or "") + "\n" + (r.stdout or "")
        if "Patch is empty" in stderr or "No changes" in stderr:
            git("am", "--skip", cwd=target_dir, check=False)
            empty.append(p)
            continue
        git("am", "--abort", cwd=target_dir, check=False)
        conflicts.append((p, stderr.strip()[-800:]))
        break
    return applied, empty, conflicts


def build_tree(root: Path, eng: Path, patches: list[PatchInfo], sha: str) -> tuple[list[PatchInfo], list[PatchInfo]]:
    git("checkout", "--quiet", "--force", "-B", BRANCH, sha, cwd=eng)
    git("clean", "--quiet", "-fd", cwd=eng)
    applied, empty, conflicts = apply_series(eng, patches)
    if conflicts:
        p, msg = conflicts[0]
        raise Fail(
            f"Patch {p.rel} failed to apply on pinned upstream {sha[:12]}\n"
            f"  Reason: {p.reason}\n  Upstream-Status: {p.upstream_status}\n{msg}"
        )
    manifest_lines = [
        f"# Karto engine patch manifest (upstream {sha})",
        *(f"{p.rel}\t{p.upstream_status}\t{p.subject}" for p in applied),
    ]
    manifest_path = eng / FORK_PATCHES
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    manifest_path.write_text("\n".join(manifest_lines) + "\n", encoding="utf-8")
    git("add", "--force", "--", FORK_PATCHES, cwd=eng)
    git(*IDENT, "commit", "--quiet", "--allow-empty", "-m", GENERATED_SUBJECT, cwd=eng)
    return applied, empty


def cmd_sync(args: argparse.Namespace) -> int:
    root = args.root
    eng = engine_dir(root)
    reason = why_stale(root)
    if not reason and not args.force:
        if not args.quiet:
            say(f"engine: up to date (upstream {pin(root)[:12]}, {len(read_series(root))} patches) in {eng}")
        return 0
    patches = load_patches(root)
    ensure_repo(eng)
    st = read_stamp(eng)
    work = local_work(eng, st, (pin(root), st.get("pin"))) if head(eng) else []
    if work and st and not args.force:
        raise Fail(
            "engine/ has unexported local work: " + "; ".join(work) + ".\n"
            "  Export commits first with `python3 tools/engine.py export`, or pass `--force` to back them up on a branch."
        )
    if head(eng) and (work or not st):
        backup = f"karto-backup-{time.strftime('%Y%m%d-%H%M%S')}"
        git(*IDENT, "stash", "--include-untracked", "--quiet", cwd=eng, check=False)
        git("branch", "--force", backup, "HEAD", cwd=eng, check=False)
        say(f"engine: saved previous HEAD on backup branch {backup}")
    sha = pin(root)
    got = fetch(root, eng, sha, url=args.url)
    if not args.quiet:
        say(f"engine: building {sha[:12]} + {len(patches)} patches ({reason or 'forced'}; upstream {got})")
    before = head(eng)
    prev_branch = git("symbolic-ref", "--quiet", "--short", "HEAD", cwd=eng, check=False).stdout.strip()
    try:
        applied, empty = build_tree(root, eng, patches, sha)
    except Fail:
        if before:
            git("am", "--abort", cwd=eng, check=False)
            git("checkout", "--quiet", "--force", "-B", BRANCH, before, cwd=eng, check=False)
            if prev_branch and prev_branch != BRANCH:
                git("checkout", "--quiet", "--force", prev_branch, cwd=eng, check=False)
        raise
    if empty:
        say("engine: warning — empty patches on current pin: " + ", ".join(p.rel for p in empty))
    write_stamp(eng, root, head(eng))
    if not args.quiet:
        say(f"engine: ready ({len(applied)} patches applied on {sha[:12]}) in {eng}")
    return 0


def cmd_stale(args: argparse.Namespace) -> int:
    reason = why_stale(args.root)
    if reason:
        if not args.quiet:
            say(f"engine: stale ({reason}): run `python3 tools/engine.py sync`")
        return 1
    if not args.quiet:
        say("engine: up to date")
    return 0


def cmd_stamp_key(args: argparse.Namespace) -> int:
    print(stamp_key(args.root))
    return 0


def cmd_status(args: argparse.Namespace) -> int:
    root = args.root
    sha = pin(root)
    patches = load_patches(root)
    say(f"Karto engine pin: {sha} ({UPSTREAM_URL})")
    say(f"Series digest:     {stamp_key(root)[:12]} ({len(patches)} patch(es))")
    for idx, p in enumerate(patches, 1):
        say(f"  {idx:02d}. {p.rel}")
        say(f"      Status: {p.upstream_status or '(missing)'} | Subject: {p.subject or '(missing)'}")
        if p.reason:
            say(f"      Reason: {p.reason}")
    reason = why_stale(root)
    say(f"engine/ state:     {'up to date' if not reason else 'stale (' + reason + ')'}")
    eng = engine_dir(root)
    if is_repo(eng):
        work = local_work(eng, read_stamp(eng))
        if work:
            say("engine/ unexported: " + "; ".join(work))
    return 0


def cmd_check(args: argparse.Namespace) -> int:
    root = args.root
    sha = pin(root)
    patches = load_patches(root)
    bad: list[str] = []
    pd = root / "patches"
    listed = {p.rel for p in patches}
    if pd.is_dir():
        disk_patches = sorted(p.relative_to(pd).as_posix() for p in pd.rglob("*.patch"))
        stray = [rel for rel in disk_patches if rel not in listed]
        if stray:
            bad.append("patch files not listed in patches/series: " + ", ".join(stray))
    for p in patches:
        for issue in p.problems():
            bad.append(f"{p.rel}: {issue}")
        if FORK_PATCHES in p.files:
            bad.append(f"{p.rel}: must not patch generated file {FORK_PATCHES}")
    if bad:
        say("patch queue: INVALID\n  " + "\n  ".join(bad))
        return 1

    eng = engine_dir(root)
    ensure_repo(eng)
    fetch(root, eng, sha, url=args.url)
    tmp_parent = args.tmp or os.environ.get("PATCHES_TMP") or None
    with tempfile.TemporaryDirectory(prefix="karto-engine-check-", dir=tmp_parent) as td:
        wt = Path(td) / "wt"
        git("worktree", "add", "--detach", "--quiet", str(wt), sha, cwd=eng)
        try:
            applied, empty, conflicts = apply_series(wt, patches)
        finally:
            git("worktree", "remove", "--force", str(wt), cwd=eng, check=False)
            git("worktree", "prune", cwd=eng, check=False)
    if conflicts:
        p, msg = conflicts[0]
        say(f"patch queue: CONFLICT applying {p.rel} to {sha[:12]}\n  Reason: {p.reason}\n{msg}")
        return 1
    if empty:
        say("patch queue: EMPTY patches on current pin: " + ", ".join(p.rel for p in empty))
        return 1
    say(f"patch queue: OK ({len(applied)} patches apply cleanly to {sha[:12]}, key {stamp_key(root)[:12]})")
    return 0


def slugify(text: str) -> str:
    s = re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")
    return (s[:52].rstrip("-")) or "patch"


def cmd_export(args: argparse.Namespace) -> int:
    root = args.root
    eng = engine_dir(root)
    if not is_repo(eng):
        raise Fail("engine/ is missing: run `python3 tools/engine.py sync` first")
    st = read_stamp(eng)
    rev = args.rev or (f'{st["head"]}..HEAD' if st.get("head") else None)
    if not rev:
        raise Fail("engine/ has no stamp: pass an explicit commit range, e.g. HEAD~1..HEAD")
    spec = rev if ".." in rev else f"{rev}^..{rev}"
    commits = git("rev-list", "--reverse", spec, cwd=eng).stdout.split()
    if not commits:
        raise Fail(f"No commits in {spec}")
    scope_dir = root / "patches" / args.scope
    scope_dir.mkdir(parents=True, exist_ok=True)
    existing_nums = [
        int(m.group(1))
        for p in scope_dir.glob("*.patch")
        for m in [re.match(r"(\d+)-", p.name)]
        if m
    ]
    next_num = max(existing_nums or [0])
    series_path = root / "patches" / "series"
    series_text = series_path.read_text(encoding="utf-8") if series_path.is_file() else ""
    if series_text and not series_text.endswith("\n"):
        series_text += "\n"
    written: list[str] = []
    for c in commits:
        subj = git("log", "-1", "--format=%s", c, cwd=eng).stdout.strip()
        if subj == GENERATED_SUBJECT:
            continue
        raw = git(
            "format-patch", "--binary", "--zero-commit", "--no-signature", "--no-numbered",
            "--stdout", f"{c}^..{c}", "--", ".", f":(exclude){FORK_PATCHES}",
            cwd=eng, binary=True,
        ).stdout.decode("utf-8", errors="surrogateescape")
        if not re.search(r"(?m)^diff --git ", raw):
            continue
        head_part, sep, rest = raw.partition("\n---\n")
        extra = [
            f"{k}: {v}"
            for k, v in (("Upstream-Status", args.status), ("Reason", args.reason))
            if not re.search(r"(?m)^" + k + ":", head_part)
        ]
        if extra:
            head_part = head_part.rstrip("\n") + "\n\n" + "\n".join(extra) + "\n"
        next_num += 1
        rel = f"{args.scope}/{next_num:04d}-{slugify(subj)}.patch"
        (root / "patches" / rel).write_bytes((head_part + sep + rest).encode("utf-8", errors="surrogateescape"))
        series_text += rel + "\n"
        written.append(rel)
    series_path.write_text(series_text, encoding="utf-8")
    for rel in written:
        say(f"wrote patches/{rel}")
    if written and st:
        write_stamp(eng, root, head(eng), key=st.get("key"))
    return 0


def extract_tree(eng: Path, out: Path) -> int:
    names = [n for n in TREE_PATHS if git("cat-file", "-e", f"HEAD:{n}", cwd=eng, check=False).returncode == 0]
    if not names:
        raise Fail(f"{eng} holds none of {', '.join(TREE_PATHS)}")
    proc = subprocess.Popen(
        ["git", "archive", "--format=tar", "HEAD", "--", *names],
        cwd=str(eng), stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=clean_env(),
    )
    count = 0
    assert proc.stdout is not None
    with tarfile.open(fileobj=proc.stdout, mode="r|") as tar:
        for member in tar:
            dest = out / member.name
            if member.isdir():
                dest.mkdir(parents=True, exist_ok=True)
            elif member.isreg():
                dest.parent.mkdir(parents=True, exist_ok=True)
                with tar.extractfile(member) as src, dest.open("wb") as dst:
                    assert src is not None
                    shutil.copyfileobj(src, dst)
                dest.chmod(0o755 if member.mode & 0o111 else 0o644)
                count += 1
            elif member.issym():
                dest.parent.mkdir(parents=True, exist_ok=True)
                os.symlink(member.linkname, dest)
                count += 1
    proc.stdout.close()
    if proc.wait() != 0:
        err = proc.stderr.read().decode("utf-8", errors="replace") if proc.stderr else ""
        raise Fail(f"git archive failed: {err.strip()[-400:]}")
    return count


def write_zip(tree: Path, zpath: Path) -> int:
    entries: list[tuple[str, Path]] = []
    for dp, dns, fns in os.walk(tree):
        dns.sort()
        for name in fns + [d for d in dns if os.path.islink(os.path.join(dp, d))]:
            full = Path(dp) / name
            entries.append((full.relative_to(tree).as_posix(), full))
    entries.sort(key=lambda item: item[0])
    zpath.parent.mkdir(parents=True, exist_ok=True)
    tmp = zpath.with_name(zpath.name + ".part")
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
        for rel, full in entries:
            zi = zipfile.ZipInfo(rel, ZIP_TIME)
            zi.create_system = 3
            if full.is_symlink():
                zi.external_attr = (stat.S_IFLNK | 0o755) << 16
                z.writestr(zi, os.readlink(full))
            else:
                zi.compress_type = zipfile.ZIP_DEFLATED
                zi.external_attr = (stat.S_IFREG | (0o755 if os.access(full, os.X_OK) else 0o644)) << 16
                z.writestr(zi, full.read_bytes(), compresslevel=6)
    os.replace(tmp, zpath)
    return len(entries)


def cmd_tree(args: argparse.Namespace) -> int:
    root = args.root
    eng = engine_dir(root)
    reason = why_stale(root)
    if reason:
        raise Fail(f"engine/ is stale ({reason}): run `python3 tools/engine.py sync` first")
    work = local_work(eng, read_stamp(eng))
    if work:
        raise Fail("engine/ has unexported changes: " + "; ".join(work))
    out = Path(args.out).resolve()
    if out.exists() and any(out.iterdir()):
        if not (out / ENGINE_ID_FILE).is_file():
            raise Fail(f"{out} exists and is not an engine tree created by tools/engine.py")
        shutil.rmtree(out)
    out.mkdir(parents=True, exist_ok=True)
    count = extract_tree(eng, out)
    sha = pin(root)
    eid = engine_id(root)
    (out / BC.UPSTREAM_PIN_FILE).write_bytes((sha + "\n").encode("utf-8"))
    (out / ENGINE_ID_FILE).write_bytes((eid + "\n").encode("utf-8"))
    ts = git("log", "-1", "--format=%ct", sha, cwd=eng, check=False).stdout.strip()
    if re.fullmatch(r"-?\d+", ts):
        udate = datetime.datetime.fromtimestamp(int(ts), datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        (out / UPSTREAM_DATE_FILE).write_bytes((udate + "\n").encode("utf-8"))
    managed = sorted(
        p.relative_to(out).as_posix()
        for p in out.rglob("*")
        if (p.is_file() or p.is_symlink()) and p.name != ENGINE_FILES_FILE
    )
    (out / ENGINE_FILES_FILE).write_bytes(("\n".join(managed) + "\n").encode("utf-8"))
    say(f"engine tree: {eid} ({count} files) -> {out}")
    if args.zip:
        zpath = Path(args.zip).resolve()
        n_zip = write_zip(out, zpath)
        digest = hashlib.sha256(zpath.read_bytes()).hexdigest()
        say(f"engine zip:  {zpath} ({n_zip} entries, {zpath.stat().st_size:,} bytes, sha256 {digest})")
    return 0


def build_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(description="Karto pinned karto-engine checkout and optional hotfix queue manager")
    ap.add_argument("--root", type=Path, default=REPO, help="Karto repository root")
    ap.add_argument("--url", help="Override upstream git URL or local clone path")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p_sync = sub.add_parser("sync", help="Sync engine/ to .upstream-ref + patches/series")
    p_sync.add_argument("--force", action="store_true")
    p_sync.add_argument("--quiet", action="store_true")
    p_sync.set_defaults(func=cmd_sync)

    p_stale = sub.add_parser("stale", help="Exit 0 if engine/ is synced, 1 if stale")
    p_stale.add_argument("--quiet", action="store_true")
    p_stale.set_defaults(func=cmd_stale)

    p_key = sub.add_parser("stamp-key", help="Print deterministic stamp key")
    p_key.set_defaults(func=cmd_stamp_key)

    p_status = sub.add_parser("status", help="Show pin, patch queue, and engine/ state")
    p_status.set_defaults(func=cmd_status)

    p_check = sub.add_parser("check", help="Validate patch headers and dry-run apply to pin")
    p_check.add_argument("--tmp", help="Scratch directory for verification worktree")
    p_check.set_defaults(func=cmd_check)

    p_exp = sub.add_parser("export", help="Export engine/ commits into patches/<scope>/")
    p_exp.add_argument("rev", nargs="?", help="Commit or range (default: commits since last sync)")
    p_exp.add_argument("--scope", choices=("brand", "android", "apple", "windows_x64"), default="android")
    p_exp.add_argument("--status", default="Pending [Karto]")
    p_exp.add_argument("--reason", default="TODO: explain why this patch is carried in Karto")
    p_exp.set_defaults(func=cmd_export)

    p_tree = sub.add_parser("tree", help="Export git-free engine tree")
    p_tree.add_argument("--out", required=True)
    p_tree.add_argument("--zip")
    p_tree.set_defaults(func=cmd_tree)
    return ap


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        return args.func(args)
    except Fail as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
