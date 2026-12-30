#!/usr/bin/env python3
"""Unit tests for .github/scripts/generate_release_body.py."""

from __future__ import annotations

import importlib.util
import subprocess
import tempfile
import unittest
from pathlib import Path

_SCRIPT_PATH = Path(__file__).with_name("generate_release_body.py")
_SPEC = importlib.util.spec_from_file_location("generate_release_body", _SCRIPT_PATH)
assert _SPEC and _SPEC.loader
mod = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(mod)


def _git(cwd: Path, *args: str) -> None:
    subprocess.run(
        ["git", *args],
        cwd=str(cwd),
        check=True,
        capture_output=True,
        text=True,
    )


def _init_temp_repo(root: Path) -> None:
    _git(root, "init", "-b", "main")
    _git(root, "config", "user.name", "Test User")
    _git(root, "config", "user.email", "test@example.com")


class GenerateReleaseBodyTests(unittest.TestCase):
    def test_tier1_changelog_sections_for_released_tags(self) -> None:
        changelog = _SCRIPT_PATH.parents[2] / "CHANGELOG.md"
        expected_snippets = {
            "v0.6.0": "Architecture Overhaul",
            "v0.5.1": "directional slide transitions",
            "v0.5.0": "finger-tracking manga page turns",
            "v0.4.1": "Pinned the floating sidebar toggle",
            "v0.1.0": "Initial cross-platform release",
        }
        assets = [
            "Tamalock-0.5.1-macos-arm64.zip",
            "Tamalock-0.5.1-ios-unsigned.ipa",
            "Tamalock-0.5.1-android.apk",
            "Tamalock-0.5.1.0-windows-x64-portable.zip",
            "Tamalock-0.5.1.0-windows-x64.msix",
            "Tamalock-0.5.1-x86_64.AppImage",
            "Tamalock-0.5.1-linux-x86_64.tar.gz",
            "SHA256SUMS.txt",
        ]
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _init_temp_repo(root)
            for tag in ("v0.1.0", "v0.4.1", "v0.5.0", "v0.5.1", "v0.5.3", "v0.6.0"):
                marker = root / "version.txt"
                marker.write_text(f"{tag}\n", encoding="utf-8")
                _git(root, "add", "version.txt")
                _git(root, "commit", "-m", f"Release {tag}")
                _git(root, "tag", "-a", tag, "-m", f"Release {tag}")

            for tag, snippet in expected_snippets.items():
                body = mod.generate_release_body(
                    tag=tag,
                    repo="AokazeNozomi/tamalock",
                    assets=assets,
                    changelog_path=changelog,
                    repo_root=root,
                )
                self.assertIn("### What's Changed", body)
                self.assertIn(snippet, body)
                self.assertIn("### Downloads", body)
                if tag == "v0.1.0":
                    self.assertIn("/commits/v0.1.0", body)
                else:
                    self.assertIn(f"...{tag}", body)
                    self.assertIn(
                        "**Full Changelog**: https://github.com/AokazeNozomi/tamalock/compare/",
                        body,
                    )

    def test_tier2_annotated_tag_message_fallback(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _init_temp_repo(root)
            (root / "a.txt").write_text("one\n", encoding="utf-8")
            _git(root, "add", "a.txt")
            _git(root, "commit", "-m", "feat: initial")
            _git(root, "tag", "-a", "v1.0.0", "-m", "Release v1.0.0")

            (root / "b.txt").write_text("two\n", encoding="utf-8")
            _git(root, "add", "b.txt")
            _git(root, "commit", "-m", "feat: second")
            _git(
                root,
                "tag",
                "-a",
                "v1.1.0",
                "-m",
                "- Added encrypted search\n- Fixed zoom jump",
            )

            changelog = root / "CHANGELOG.md"
            changelog.write_text("# Changelog\n\n## [1.0.0]\n- Old note\n", encoding="utf-8")

            body = mod.generate_release_body(
                tag="v1.1.0",
                repo="AokazeNozomi/tamalock",
                assets=["Tamalock-1.1.0-android.apk"],
                changelog_path=changelog,
                repo_root=root,
            )
            self.assertIn("- Added encrypted search", body)
            self.assertIn("- Fixed zoom jump", body)
            self.assertNotIn("Old note", body)
            self.assertIn("compare/v1.0.0...v1.1.0", body)

    def test_tier3_git_log_fallback_filters_version_bumps(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _init_temp_repo(root)
            (root / "a.txt").write_text("one\n", encoding="utf-8")
            _git(root, "add", "a.txt")
            _git(root, "commit", "-m", "feat: initial")
            _git(root, "tag", "-a", "v1.0.0", "-m", "Release v1.0.0")

            (root / "b.txt").write_text("two\n", encoding="utf-8")
            _git(root, "add", "b.txt")
            _git(
                root,
                "commit",
                "-m",
                "fix: stop hero flash",
                "-m",
                "- Reuse shared thumbnail cache key\n- Keep frameBuilder image visible",
            )
            (root / "c.txt").write_text("three\n", encoding="utf-8")
            _git(root, "add", "c.txt")
            _git(root, "commit", "-m", "chore: bump version to 1.0.1+2")
            _git(root, "tag", "-a", "v1.0.1", "-m", "Release v1.0.1")

            body = mod.generate_release_body(
                tag="v1.0.1",
                repo="AokazeNozomi/tamalock",
                assets=["SHA256SUMS.txt"],
                changelog_path=root / "MISSING.md",
                repo_root=root,
            )
            self.assertIn("- fix: stop hero flash (", body)
            self.assertIn("  - Reuse shared thumbnail cache key", body)
            self.assertNotIn("chore: bump version", body)
            self.assertIn("compare/v1.0.0...v1.0.1", body)


if __name__ == "__main__":
    unittest.main()
