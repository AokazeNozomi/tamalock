#!/usr/bin/env python3
"""Generate a Tamalock GitHub Release body with What's Changed and Downloads."""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
from pathlib import Path


def _run_git(args: list[str], cwd: Path | None = None) -> str:
    result = subprocess.run(
        ["git", *args],
        cwd=str(cwd) if cwd else None,
        capture_output=True,
        text=True,
        check=False,
    )
    if result.returncode != 0:
        return ""
    return result.stdout


def extract_changelog_section(changelog_text: str, tag: str) -> str | None:
    """Extract the markdown body for `tag` (with or without leading `v`)."""
    ver = tag[1:] if tag.startswith("v") else tag
    heading_re = re.compile(
        r"^##\s+\[?v?"
        + re.escape(ver)
        + r"\]?(?:\s*[-–—]\s*\d{4}-\d{2}-\d{2})?\s*$"
    )
    lines = changelog_text.splitlines()
    collecting = False
    collected: list[str] = []
    for line in lines:
        if heading_re.match(line.strip()):
            collecting = True
            continue
        if collecting and re.match(r"^##\s+", line):
            break
        if collecting:
            collected.append(line)
    body = "\n".join(collected).strip()
    return body if body else None


def find_previous_tag(tag: str, repo_root: Path | None = None) -> str | None:
    """Return the most recent version tag merged into `tag` prior to `tag`."""
    out = _run_git(
        ["tag", "--merged", tag, "--sort=-version:refname"],
        cwd=repo_root,
    )
    for line in out.splitlines():
        candidate = line.strip()
        if candidate and candidate != tag:
            return candidate
    return None


def extract_tag_annotation(tag: str, repo_root: Path | None = None) -> str | None:
    """Return non-boilerplate annotated git tag message body, if any."""
    content = _run_git(
        ["tag", "-l", "--format=%(contents)", tag],
        cwd=repo_root,
    ).strip()
    if not content:
        return None
    ver = tag[1:] if tag.startswith("v") else tag
    boilerplate = {
        tag.lower(),
        ver.lower(),
        f"release {tag}".lower(),
        f"release {ver}".lower(),
        f"tamalock {tag}".lower(),
        f"tamalock {ver}".lower(),
    }
    if "\n" not in content and content.rstrip(".").lower() in boilerplate:
        return None
    return content


def _is_version_bump_subject(subject: str) -> bool:
    return bool(re.match(r"^chore:\s*bump version\b", subject, re.IGNORECASE))


def extract_git_log_notes(
    tag: str,
    prev_tag: str | None,
    repo_root: Path | None = None,
) -> str | None:
    """Build bullet list from commits in `prev_tag..tag` (or `tag`)."""
    rev_range = f"{prev_tag}..{tag}" if prev_tag else tag
    raw = _run_git(
        ["log", "--no-merges", "--format=%h%x1f%s%x1f%b%x1e", rev_range],
        cwd=repo_root,
    )
    commits: list[tuple[str, str, str]] = []
    for record in raw.split("\x1e"):
        record = record.strip()
        if not record:
            continue
        parts = record.split("\x1f")
        if len(parts) < 2:
            continue
        short_sha = parts[0].strip()
        subject = parts[1].strip()
        body = parts[2].strip() if len(parts) > 2 else ""
        if short_sha and subject:
            commits.append((short_sha, subject, body))
    if not commits:
        return None

    filtered = [c for c in commits if not _is_version_bump_subject(c[1])]
    if filtered:
        commits = filtered

    expand_bullets = len(commits) <= 2
    lines: list[str] = []
    for short_sha, subject, body in commits:
        lines.append(f"- {subject} ({short_sha})")
        if expand_bullets and body:
            for body_line in body.splitlines():
                stripped = body_line.strip()
                if stripped.startswith("- "):
                    lines.append(f"  {stripped}")
    return "\n".join(lines) if lines else None


def resolve_whats_changed(
    tag: str,
    changelog_path: Path | None,
    repo_root: Path | None = None,
) -> tuple[str, str | None]:
    """Resolve `(whats_changed_markdown, prev_tag)` using the 3-tier fallback."""
    prev_tag = find_previous_tag(tag, repo_root=repo_root)

    if changelog_path and changelog_path.is_file():
        section = extract_changelog_section(
            changelog_path.read_text(encoding="utf-8"),
            tag,
        )
        if section:
            return section, prev_tag

    annotation = extract_tag_annotation(tag, repo_root=repo_root)
    if annotation:
        return annotation, prev_tag

    log_notes = extract_git_log_notes(tag, prev_tag, repo_root=repo_root)
    if log_notes:
        return log_notes, prev_tag

    return f"- Maintenance release {tag}.", prev_tag


def _find_asset(assets: list[str], pattern: str) -> str | None:
    regex = re.compile(pattern)
    for name in sorted(assets):
        if regex.match(name):
            return name
    return None


def build_downloads_section(tag: str, repo: str, assets: list[str]) -> list[str]:
    """Render Downloads bullet list for matching release asset filenames."""
    base = f"https://github.com/{repo}/releases/download/{tag}"
    mac_zip = _find_asset(assets, r"^Tamalock-.*-macos-arm64\.zip$")
    ios_ipa = _find_asset(assets, r"^Tamalock-.*-ios-unsigned\.ipa$")
    android_apk = _find_asset(assets, r"^Tamalock-.*-android\.apk$")
    win_zip = _find_asset(assets, r"^Tamalock-.*-windows-x64-portable\.zip$")
    win_msix = _find_asset(assets, r"^Tamalock-.*-windows-x64\.msix$")
    linux_appimage = _find_asset(assets, r"^Tamalock-.*-x86_64\.AppImage$")
    linux_tar = _find_asset(assets, r"^Tamalock-.*-linux-x86_64\.tar\.gz$")
    checksums = "SHA256SUMS.txt" if "SHA256SUMS.txt" in assets else None

    lines: list[str] = []
    if mac_zip:
        lines.append(
            f"- **macOS (Apple Silicon)**: [`{mac_zip}`]({base}/{mac_zip}) "
            "*(unsigned — right-click → Open or remove quarantine)*"
        )
    if ios_ipa:
        lines.append(
            f"- **iOS / iPadOS**: [`{ios_ipa}`]({base}/{ios_ipa}) "
            "*(unsigned — for AltStore, SideStore, or local Xcode signing)*"
        )
    if android_apk:
        lines.append(f"- **Android**: [`{android_apk}`]({base}/{android_apk})")
    if win_zip and win_msix:
        lines.append(
            f"- **Windows (x64)**: [`{win_zip}`]({base}/{win_zip}) "
            f"(portable + Explorer context menu helper) & [`{win_msix}`]({base}/{win_msix})"
        )
    elif win_zip:
        lines.append(
            f"- **Windows (x64)**: [`{win_zip}`]({base}/{win_zip}) "
            "(portable + Explorer context menu helper)"
        )
    elif win_msix:
        lines.append(f"- **Windows (x64)**: [`{win_msix}`]({base}/{win_msix})")
    if linux_appimage and linux_tar:
        lines.append(
            f"- **Linux (x86_64)**: [`{linux_appimage}`]({base}/{linux_appimage}) "
            f"& [`{linux_tar}`]({base}/{linux_tar})"
        )
    elif linux_appimage:
        lines.append(
            f"- **Linux (x86_64)**: [`{linux_appimage}`]({base}/{linux_appimage})"
        )
    elif linux_tar:
        lines.append(f"- **Linux (x86_64)**: [`{linux_tar}`]({base}/{linux_tar})")
    if checksums:
        lines.append(f"- **Checksums**: [`{checksums}`]({base}/{checksums})")
    return lines


def generate_release_body(
    *,
    tag: str,
    repo: str,
    assets: list[str],
    changelog_path: Path | None,
    repo_root: Path | None = None,
) -> str:
    changes, prev_tag = resolve_whats_changed(
        tag,
        changelog_path=changelog_path,
        repo_root=repo_root,
    )
    sections: list[str] = [
        "Cross-platform builds for **Tamalock** — offline-first, post-quantum encrypted media vault.",
        f"### What's Changed\n{changes}",
    ]
    download_lines = build_downloads_section(tag, repo, assets)
    if download_lines:
        sections.append("### Downloads\n" + "\n".join(download_lines))
    if prev_tag:
        sections.append(
            f"**Full Changelog**: https://github.com/{repo}/compare/{prev_tag}...{tag}"
        )
    else:
        sections.append(
            f"**Full Changelog**: https://github.com/{repo}/commits/{tag}"
        )
    return "\n\n".join(sections) + "\n"


def _collect_assets(args: argparse.Namespace) -> list[str]:
    names: list[str] = list(args.asset_name or [])
    if args.assets_dir:
        assets_dir = Path(args.assets_dir)
        if assets_dir.is_dir():
            for entry in sorted(assets_dir.iterdir()):
                if entry.is_file() and entry.name not in names:
                    names.append(entry.name)
    return names


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tag", required=True, help="Release tag (e.g. v0.5.1)")
    parser.add_argument("--repo", required=True, help="owner/repo slug")
    parser.add_argument("--assets-dir", help="Directory containing release assets")
    parser.add_argument(
        "--asset-name",
        action="append",
        help="Explicit asset filename (repeatable)",
    )
    parser.add_argument(
        "--changelog",
        default="CHANGELOG.md",
        help="Path to CHANGELOG.md (default: CHANGELOG.md)",
    )
    parser.add_argument("--output", help="Output markdown path (stdout if omitted)")
    args = parser.parse_args(argv)

    assets = _collect_assets(args)
    changelog_path = Path(args.changelog) if args.changelog else None
    body = generate_release_body(
        tag=args.tag,
        repo=args.repo,
        assets=assets,
        changelog_path=changelog_path,
    )
    if args.output:
        output_path = Path(args.output)
        output_path.parent.mkdir(parents=True, exist_ok=True)
        output_path.write_text(body, encoding="utf-8")
    else:
        sys.stdout.write(body)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
