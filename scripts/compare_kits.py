#!/usr/bin/env python3
"""Compare two migration kits (old machine vs new machine).

Usage:
    python3 compare_kits.py OLD_KIT_DIR NEW_KIT_DIR [-o report.md]

Lists, per category, what the old machine had that the new one does not.
Works for kits made by scan-windows.ps1, scan-wsl.sh and scan-macos.sh.
Only the Python standard library is used.
"""
from __future__ import annotations

import argparse
import csv
import json
import re
import sys
from pathlib import Path


def read_lines(path: Path) -> list[str]:
    if not path.is_file():
        return []
    return path.read_text(encoding="utf-8-sig", errors="replace").splitlines()


def read_csv_column(path: Path, column: str) -> set[str]:
    if not path.is_file():
        return set()
    with path.open(encoding="utf-8-sig", errors="replace", newline="") as f:
        return {row[column].strip() for row in csv.DictReader(f) if row.get(column, "").strip()}


def winget_ids(kit: Path) -> set[str]:
    p = kit / "winget-packages.json"
    if not p.is_file():
        return set()
    try:
        data = json.loads(p.read_text(encoding="utf-8-sig"))
    except (json.JSONDecodeError, OSError):
        return set()
    return {
        pkg.get("PackageIdentifier", "")
        for src in data.get("Sources", [])
        for pkg in src.get("Packages", [])
        if pkg.get("PackageIdentifier")
    }


def vscode_extensions(kit: Path) -> set[str]:
    out = set()
    for line in read_lines(kit / "vscode-extensions.txt"):
        line = line.strip()
        if re.match(r"^[\w.-]+\.[\w.-]+(@.*)?$", line):
            out.add(line.split("@")[0].lower())
    return out


def brewfile(kit: Path) -> set[str]:
    out = set()
    for line in read_lines(kit / "Brewfile"):
        m = re.match(r'^(tap|brew|cask|mas|vscode)\s+"([^"]+)"', line.strip())
        if m:
            out.add(f"{m.group(1)} {m.group(2)}")
    return out


def plain_list(kit: Path, rel: str) -> set[str]:
    return {l.strip() for l in read_lines(kit / rel) if l.strip() and not l.startswith("#")}


def pip_packages(kit: Path) -> set[str]:
    out = set()
    for rel in ("python/pip-user-freeze.txt", "python/pip-global-freeze.txt"):
        for line in read_lines(kit / rel):
            m = re.match(r"^([A-Za-z0-9_.\-]+)==", line.strip())
            if m:
                out.add(m.group(1).lower())
    return out


def conda_envs(kit: Path) -> set[str]:
    d = kit / "python" / "conda-envs"
    return {p.stem for p in d.glob("*.yml")} if d.is_dir() else set()


def npm_globals(kit: Path) -> set[str]:
    out = set()
    # lines look like "├── typescript@5.4.5", "+-- @scope/pkg@1.0.0" or "`-- npm@10.2.0"
    for line in read_lines(kit / "lang" / "npm-global.txt"):
        tokens = line.split()
        if len(tokens) < 2 or not re.match(r"^[├└`+|\\-]", tokens[0]):
            continue
        last = tokens[-1]
        if "@" in last[1:]:
            out.add(last.rsplit("@", 1)[0])
    return out


def cargo_installed(kit: Path) -> set[str]:
    out = set()
    for line in read_lines(kit / "lang" / "cargo-installed.txt"):
        m = re.match(r"^(\S+) v[\d.]+", line)
        if m:
            out.add(m.group(1))
    return out


def tools(kit: Path) -> set[str]:
    out = set()
    for line in read_lines(kit / "tool-versions.txt"):
        parts = line.split(None, 1)
        if len(parts) == 2 and parts[1].strip() not in ("missing", "error"):
            out.add(parts[0])
    return out


def repo_remotes(kit: Path) -> set[str]:
    """Repositories keyed by remote URL; repos without a remote by folder name."""
    p = kit / "git-repos.csv"
    if not p.is_file():
        return set()
    out = set()
    with p.open(encoding="utf-8-sig", errors="replace", newline="") as f:
        for row in csv.DictReader(f):
            remote = (row.get("remote") or "").strip()
            path = (row.get("path") or "").strip().replace("\\", "/").rstrip("/")
            if remote and remote != "none":
                out.add(remote)
            elif path:
                out.add(f"(no remote) {path.rsplit('/', 1)[-1]}")
    return out


def config_files(kit: Path) -> set[str]:
    d = kit / "config"
    return {p.name for p in d.rglob("*") if p.is_file()} if d.is_dir() else set()


CATEGORIES = [
    ("winget packages", winget_ids),
    ("Installed programs (Windows registry)", lambda k: read_csv_column(k / "programs.csv", "name")),
    ("Store apps (Windows)", lambda k: read_csv_column(k / "store-apps.csv", "Name")),
    ("Homebrew / App Store (Brewfile)", brewfile),
    ("Applications (macOS)", lambda k: read_csv_column(k / "applications.csv", "name")),
    ("apt packages (manual)", lambda k: plain_list(k, "apt-manual.txt")),
    ("VS Code extensions", vscode_extensions),
    ("Developer tools on PATH", tools),
    ("pip packages", pip_packages),
    ("conda environments", conda_envs),
    ("npm global packages", npm_globals),
    ("cargo installed binaries", cargo_installed),
    ("Go binaries", lambda k: plain_list(k, "lang/go-bin.txt")),
    ("Git repositories (by remote)", repo_remotes),
    ("Config files copied", config_files),
    ("User fonts", lambda k: plain_list(k, "user-fonts.txt")),
]


def compare(old: Path, new: Path) -> str:
    lines = [
        "# Migration check: old vs new",
        "",
        f"- Old kit: `{old}`",
        f"- New kit: `{new}`",
        "",
        "Items below exist on the old machine but were not found on the new one.",
        "Some differences are intended (tools you dropped, apps replaced by others).",
        "",
    ]
    total_missing = 0
    for title, fn in CATEGORIES:
        a, b = fn(old), fn(new)
        if not a and not b:
            continue
        missing = sorted(a - b, key=str.lower)
        added = len(b - a)
        total_missing += len(missing)
        lines.append(f"## {title}")
        lines.append("")
        lines.append(f"old {len(a)} / new {len(b)} / missing on new {len(missing)} / only on new {added}")
        lines.append("")
        for item in missing:
            lines.append(f"- {item}")
        if missing:
            lines.append("")
    lines.insert(7, f"**Total missing items: {total_missing}**")
    lines.insert(8, "")
    return "\n".join(lines) + "\n"


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("old_kit", type=Path)
    ap.add_argument("new_kit", type=Path)
    ap.add_argument("-o", "--output", type=Path, help="write the report to this file instead of stdout")
    args = ap.parse_args()
    for k in (args.old_kit, args.new_kit):
        if not k.is_dir():
            print(f"not a folder: {k}", file=sys.stderr)
            return 2
    report = compare(args.old_kit.resolve(), args.new_kit.resolve())
    if args.output:
        args.output.write_text(report, encoding="utf-8")
        print(f"written: {args.output}")
    else:
        sys.stdout.write(report)
    return 0


if __name__ == "__main__":
    sys.exit(main())
