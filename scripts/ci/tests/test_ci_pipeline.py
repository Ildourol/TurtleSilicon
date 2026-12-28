#!/usr/bin/env python3
"""Offline unit tests for Tortoise WoW CI pipeline scripts.

Uses synthetic temporary fixtures only (no network, no repo mutation).
Tests for sibling scripts skip cleanly when those scripts are not yet present.
"""

from __future__ import annotations

import hashlib
import json
import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Dict, List, Optional


REPO_ROOT = Path(__file__).resolve().parents[3]
CI_DIR = REPO_ROOT / "scripts" / "ci"

CHECK_STATIC = CI_DIR / "check-linux-static.py"
VERIFY_DLLS = CI_DIR / "verify-bundle-dlls.py"
CACHE_KEY = CI_DIR / "runtime-cache-key.py"
BUILD_REPORT = CI_DIR / "write-build-report.py"
CHECK_RUNNER_SH = CI_DIR / "check-runner-compat.sh"
RESTORE_RUNTIME_SH = CI_DIR / "restore-runtime.sh"
PACKAGE_DMG_SH = CI_DIR / "package-dmg.sh"

REQUIRED_PREVIEW_DLLS = [
    "DllLoader/libDllLdr.dll",
    "dxvk-kosmickrisp/d3d9.dll",
    "libSiliconPatch/vanilla/libSiliconPatch.dll",
]


def _sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _run_py(script: Path, args: List[str], cwd: Optional[Path] = None) -> subprocess.CompletedProcess:
    return subprocess.run(
        [sys.executable, str(script), *args],
        cwd=str(cwd) if cwd else None,
        capture_output=True,
        text=True,
    )


def _create_valid_minimal_repo(root: Path) -> None:
    """Create a minimal synthetic repo satisfying check-linux-static.py."""
    (root / "Packaging" / "WineRuntime").mkdir(parents=True)
    (root / "Packaging" / "X87Sidecar").mkdir(parents=True)
    (root / "Sources" / "WoWSiliconSwift").mkdir(parents=True)
    (root / "Tests" / "WoWSiliconSwiftTests").mkdir(parents=True)
    (root / ".github" / "workflows").mkdir(parents=True)
    (root / "scripts" / "ci").mkdir(parents=True)

    plist_bytes = plistlib.dumps(
        {
            "CFBundleDisplayName": "Tortoise WoW",
            "CFBundleName": "Tortoise WoW",
            "CFBundleIdentifier": "com.tortoisesilicon.mod",
            "SUEnableAutomaticChecks": False,
            "SUFeedURL": "",
            "SUPublicEDKey": "",
        }
    )
    (root / "Packaging" / "Info.plist").write_bytes(plist_bytes)

    (root / "Sources" / "WoWSiliconSwift" / "App.swift").write_text(
        "// Clean 1.12.1 stub\nlet appName = \"Tortoise WoW\"\n", encoding="utf-8"
    )
    (root / "Project.swift").write_text(
        "let project = \"Tortoise WoW\"\n", encoding="utf-8"
    )

    dummy_sha = "0" * 64
    (root / "Packaging" / "WineRuntime" / "runtime-lock.json").write_text(
        json.dumps(
            {
                "schemaVersion": 1,
                "runtimeRevision": 17,
                "wine": {"version": "11.13"},
                "mtld3d": {"version": "v0.7.0"},
                "overlays": {"mtld3d": [{"sha256": dummy_sha}]},
            }
        )
        + "\n",
        encoding="utf-8",
    )
    (root / "Packaging" / "WineRuntime" / "artifact-lock.json").write_text(
        json.dumps(
            {
                "schemaVersion": 1,
                "runtimeRevision": 17,
                "releaseTag": "wine-runtime-r17",
                "asset": "runtime.tar.xz",
                "sizeBytes": 123,
                "sha256": dummy_sha,
            }
        )
        + "\n",
        encoding="utf-8",
    )
    (root / "Packaging" / "X87Sidecar" / "x87sidecar-lock.json").write_text(
        json.dumps(
            {
                "schemaVersion": 1,
                "version": "v1.7.0",
                "asset": "x87sidecar.tar.xz",
                "assetSha256": dummy_sha,
                "binarySha256": dummy_sha,
            }
        )
        + "\n",
        encoding="utf-8",
    )

    (root / "Package.swift").write_text(
        "// swift-tools-version: 6.0\n"
        "import PackageDescription\n"
        "let package = Package(name: \"WoWSilicon-swift\", platforms: [.macOS(.v14)])\n",
        encoding="utf-8",
    )
    (root / "Package.resolved").write_text(
        json.dumps(
            {
                "pins": [
                    {
                        "identity": "sparkle",
                        "kind": "remoteSourceControl",
                        "state": {"revision": "abc123", "version": "2.9.1"},
                    }
                ],
                "version": 3,
            }
        )
        + "\n",
        encoding="utf-8",
    )

    (root / ".github" / "workflows" / "release.yml").write_text(
        "name: Release (Disabled)\n"
        "on:\n"
        "  workflow_dispatch:\n"
        "permissions:\n"
        "  contents: read\n"
        "jobs:\n"
        "  disabled:\n"
        "    runs-on: ubuntu-latest\n"
        "    steps:\n"
        "      - run: |\n"
        "          echo disabled\n"
        "          exit 1\n",
        encoding="utf-8",
    )
    (root / ".github" / "workflows" / "ci-macos.yml").write_text(
        "name: CI\n"
        "on:\n"
        "  workflow_dispatch:\n"
        "permissions:\n"
        "  contents: read\n"
        "jobs:\n"
        "  check:\n"
        "    runs-on: ubuntu-latest\n"
        "    steps:\n"
        "      - name: Hello\n"
        "        run: echo ok\n",
        encoding="utf-8",
    )

    for idx in range(34):
        (root / "Tests" / "WoWSiliconSwiftTests" / f"Synthetic{idx:02d}Tests.swift").write_text(
            "import XCTest\n", encoding="utf-8"
        )


def _create_fake_dll_tree(
    base: Path, contents: Optional[Dict[str, bytes]] = None
) -> Dict[str, Dict[str, object]]:
    entries: Dict[str, Dict[str, object]] = {}
    for rel in REQUIRED_PREVIEW_DLLS:
        data = (contents or {}).get(rel, f"synthetic-dll:{rel}".encode("utf-8"))
        dst = base / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.write_bytes(data)
        entries[rel] = {"sizeBytes": len(data), "sha256": _sha256(data)}
    return entries


def _write_lock(path: Path, entries: Dict[str, Dict[str, object]]) -> Path:
    path.write_text(
        json.dumps(
            {
                "schemaVersion": 1,
                "runtimeRevision": 18,
                "releaseTag": "Preview3.3.0",
                "asset": "WoWSilicon_3.3.0_Preview.zip",
                "sizeBytes": 123456,
                "sha256": "a" * 64,
                "runtimeArch": "arm64",
                "macOSMinimumVersion": "26.5",
                "fex": {"sourceCommit": "e9c1034"},
                "mtld3d": {"version": "v0.13.0"},
                "dxvk": {"version": "3.1"},
                "kosmickrisp": {"sdk": "26.5", "driver": "test"},
                "dllResources": [
                    {
                        "relativePath": rel,
                        "sizeBytes": meta["sizeBytes"],
                        "sha256": meta["sha256"],
                    }
                    for rel, meta in sorted(entries.items())
                ],
            },
            indent=2,
        )
        + "\n",
        encoding="utf-8",
    )
    return path


class TestCheckLinuxStatic(unittest.TestCase):
    """Self-tests for scripts/ci/check-linux-static.py."""

    def test_valid_minimal_repo_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _create_valid_minimal_repo(root)
            json_out = root / "out" / "report.json"
            proc = _run_py(
                CHECK_STATIC,
                ["--repo-root", str(root), "--json-out", str(json_out)],
            )
            self.assertEqual(proc.returncode, 0, msg=proc.stdout + proc.stderr)
            self.assertTrue(json_out.is_file())
            report = json.loads(json_out.read_text(encoding="utf-8"))
            self.assertTrue(report["ok"])
            self.assertEqual(report["errorCount"], 0)

    def test_bad_info_plist_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _create_valid_minimal_repo(root)
            plist = root / "Packaging" / "Info.plist"
            plist.write_bytes(
                plistlib.dumps(
                    {
                        "CFBundleDisplayName": "Tortoise WoW",
                        "CFBundleName": "Tortoise WoW",
                        "CFBundleIdentifier": "com.wowsilicon.app",
                        "SUEnableAutomaticChecks": True,
                        "SUFeedURL": "https://example.invalid/appcast.xml",
                        "SUPublicEDKey": "abc",
                    }
                )
            )
            proc = _run_py(CHECK_STATIC, ["--repo-root", str(root)])
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("info-plist", proc.stdout)

    def test_upstream_telemetry_endpoint_in_sources_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _create_valid_minimal_repo(root)
            bad_url = "https://" + "telemetry.wowsilicon.workers.dev" + "/v1"
            (root / "Sources" / "WoWSiliconSwift" / "Telemetry.swift").write_text(
                f'let endpoint = "{bad_url}"\n', encoding="utf-8"
            )
            proc = _run_py(CHECK_STATIC, ["--repo-root", str(root)])
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("upstream-endpoints", proc.stdout)

    def test_reenabled_release_workflow_with_tags_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _create_valid_minimal_repo(root)
            (root / ".github" / "workflows" / "release.yml").write_text(
                "name: Release\n"
                "on:\n"
                "  push:\n"
                "    tags:\n"
                "      - 'v*.*.*'\n"
                "permissions:\n"
                "  contents: read\n"
                "jobs:\n"
                "  disabled:\n"
                "    runs-on: ubuntu-latest\n"
                "    steps:\n"
                "      - run: exit 1\n",
                encoding="utf-8",
            )
            proc = _run_py(CHECK_STATIC, ["--repo-root", str(root)])
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("workflow:release.yml", proc.stdout)

    def test_personal_path_in_scripts_ci_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _create_valid_minimal_repo(root)
            fake_home = "/" + "Users" + "/alice/game"
            (root / "scripts" / "ci" / "leaked.py").write_text(
                f'PATH = "{fake_home}"\n', encoding="utf-8"
            )
            proc = _run_py(CHECK_STATIC, ["--repo-root", str(root)])
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("paths-and-secrets", proc.stdout)

    def test_malformed_preview_lockfile_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _create_valid_minimal_repo(root)
            (root / "Packaging" / "WineRuntime" / "preview-runtime-lock.json").write_text(
                "{not valid json", encoding="utf-8"
            )
            proc = _run_py(CHECK_STATIC, ["--repo-root", str(root)])
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("lock:preview-runtime-lock.json", proc.stdout)


class TestVerifyBundleDlls(unittest.TestCase):
    """Contract tests for scripts/ci/verify-bundle-dlls.py."""

    def setUp(self) -> None:
        if not VERIFY_DLLS.is_file():
            self.skipTest(f"sibling script not yet present: {VERIFY_DLLS}")

    def test_missing_libdllldr_reproduces_52169989808_failure(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bundle = root / "WoWSilicon-swift_WoWSiliconSwift.bundle"
            patches = bundle / "Contents" / "Resources" / "Patching"
            entries = _create_fake_dll_tree(patches)
            (patches / "DllLoader" / "libDllLdr.dll").unlink()
            lock = _write_lock(root / "lock.json", entries)
            proc = _run_py(
                VERIFY_DLLS,
                ["--mode", "pre-sign", "--lock", str(lock), "--bundle", str(bundle)],
            )
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("libDllLdr.dll", proc.stdout + proc.stderr)

    def test_flat_swiftpm_layout_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bundle = root / "WoWSilicon-swift_WoWSiliconSwift.bundle"
            entries = _create_fake_dll_tree(bundle / "Patching")
            lock = _write_lock(root / "lock.json", entries)
            proc = _run_py(
                VERIFY_DLLS,
                ["--mode", "pre-sign", "--lock", str(lock), "--bundle", str(bundle)],
            )
            self.assertEqual(proc.returncode, 0, msg=proc.stdout + proc.stderr)
            self.assertIn("layout=flat", proc.stdout)

    def test_nested_xcode_layout_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bundle = root / "WoWSilicon-swift_WoWSiliconSwift.bundle"
            entries = _create_fake_dll_tree(bundle / "Contents" / "Resources" / "Patching")
            lock = _write_lock(root / "lock.json", entries)
            proc = _run_py(
                VERIFY_DLLS,
                ["--mode", "pre-sign", "--lock", str(lock), "--bundle", str(bundle)],
            )
            self.assertEqual(proc.returncode, 0, msg=proc.stdout + proc.stderr)
            self.assertIn("layout=xcode", proc.stdout)

    def test_ambiguous_dual_layout_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bundle = root / "WoWSilicon-swift_WoWSiliconSwift.bundle"
            entries = _create_fake_dll_tree(bundle / "Patching")
            _create_fake_dll_tree(bundle / "Contents" / "Resources" / "Patching")
            lock = _write_lock(root / "lock.json", entries)
            proc = _run_py(
                VERIFY_DLLS,
                ["--mode", "pre-sign", "--lock", str(lock), "--bundle", str(bundle)],
            )
            self.assertNotEqual(proc.returncode, 0, msg=proc.stdout + proc.stderr)
            self.assertIn("Ambiguous", proc.stderr)

    def test_empty_dll_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bundle = root / "WoWSilicon-swift_WoWSiliconSwift.bundle"
            contents = {rel: b"" for rel in REQUIRED_PREVIEW_DLLS}
            entries = _create_fake_dll_tree(bundle / "Patching", contents=contents)
            lock = _write_lock(root / "lock.json", entries)
            proc = _run_py(
                VERIFY_DLLS,
                ["--mode", "pre-sign", "--lock", str(lock), "--bundle", str(bundle)],
            )
            self.assertNotEqual(proc.returncode, 0)

    def test_sha256_mismatch_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bundle = root / "WoWSilicon-swift_WoWSiliconSwift.bundle"
            entries = _create_fake_dll_tree(bundle / "Patching")
            entries["dxvk-kosmickrisp/d3d9.dll"]["sha256"] = "f" * 64
            lock = _write_lock(root / "lock.json", entries)
            proc = _run_py(
                VERIFY_DLLS,
                ["--mode", "pre-sign", "--lock", str(lock), "--bundle", str(bundle)],
            )
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("SHA-256 mismatch", proc.stderr)

    def test_symlink_escape_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            outside = root / "outside.dll"
            outside.write_bytes(b"escaped-content")
            bundle = root / "WoWSilicon-swift_WoWSiliconSwift.bundle"
            patches = bundle / "Patching"
            entries = _create_fake_dll_tree(patches)
            target = patches / "DllLoader" / "libDllLdr.dll"
            target.unlink()
            try:
                os.symlink(outside, target)
            except (OSError, NotImplementedError) as exc:
                self.skipTest(f"symlinks unavailable on this host: {exc}")
            entries["DllLoader/libDllLdr.dll"] = {
                "sizeBytes": len(b"escaped-content"),
                "sha256": _sha256(b"escaped-content"),
            }
            lock = _write_lock(root / "lock.json", entries)
            proc = _run_py(
                VERIFY_DLLS,
                ["--mode", "pre-sign", "--lock", str(lock), "--bundle", str(bundle)],
            )
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("symlink", proc.stderr.lower())

    def test_mounted_dmg_manifest_mismatch_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            dmg_mount = root / "mounted-dmg"
            bundle = (
                dmg_mount
                / "Tortoise WoW.app"
                / "Contents"
                / "Resources"
                / "WoWSilicon-swift_WoWSiliconSwift.bundle"
            )
            entries = _create_fake_dll_tree(bundle / "Contents" / "Resources" / "Patching")
            lock = _write_lock(root / "lock.json", entries)
            manifest = root / "manifest.json"

            # Record valid post-sign manifest first.
            ok_proc = _run_py(
                VERIFY_DLLS,
                [
                    "--mode",
                    "post-sign",
                    "--lock",
                    str(lock),
                    "--bundle",
                    str(bundle),
                    "--write-manifest",
                    str(manifest),
                ],
            )
            self.assertEqual(ok_proc.returncode, 0, msg=ok_proc.stdout + ok_proc.stderr)

            # Mutate manifest entry so mounted-dmg verification fails closed.
            mdata = json.loads(manifest.read_text(encoding="utf-8"))
            mdata["dlls"]["libSiliconPatch/vanilla/libSiliconPatch.dll"]["sha256"] = "e" * 64
            manifest.write_text(json.dumps(mdata), encoding="utf-8")

            bad_proc = _run_py(
                VERIFY_DLLS,
                [
                    "--mode",
                    "mounted-dmg",
                    "--lock",
                    str(lock),
                    "--bundle",
                    str(bundle),
                    "--manifest",
                    str(manifest),
                ],
            )
            self.assertNotEqual(bad_proc.returncode, 0)
            self.assertIn("manifest", bad_proc.stderr.lower())


class TestRuntimeCacheKey(unittest.TestCase):
    """Contract tests for scripts/ci/runtime-cache-key.py."""

    def setUp(self) -> None:
        if not CACHE_KEY.is_file():
            self.skipTest(f"sibling script not yet present: {CACHE_KEY}")

    def test_deterministic_and_channel_separated_and_schema_versioned(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _create_valid_minimal_repo(root)
            _write_lock(
                root / "Packaging" / "WineRuntime" / "preview-runtime-lock.json",
                {
                    "DllLoader/libDllLdr.dll": {
                        "sizeBytes": 42,
                        "sha256": "b" * 64,
                    }
                },
            )

            p1 = _run_py(
                CACHE_KEY,
                ["--repo-root", str(root), "--channel", "preview-3.3.0-fex"],
            )
            p2 = _run_py(
                CACHE_KEY,
                ["--repo-root", str(root), "--channel", "preview-3.3.0-fex"],
            )
            self.assertEqual(p1.returncode, 0, msg=p1.stdout + p1.stderr)
            self.assertEqual(p2.returncode, 0, msg=p2.stdout + p2.stderr)
            key_preview = p1.stdout.strip()
            self.assertEqual(key_preview, p2.stdout.strip())
            self.assertTrue(key_preview)

            p_r17 = _run_py(
                CACHE_KEY,
                ["--repo-root", str(root), "--channel", "r17-rosetta"],
            )
            self.assertEqual(p_r17.returncode, 0, msg=p_r17.stdout + p_r17.stderr)
            self.assertNotEqual(key_preview, p_r17.stdout.strip())

            p_bump = _run_py(
                CACHE_KEY,
                [
                    "--repo-root",
                    str(root),
                    "--channel",
                    "preview-3.3.0-fex",
                    "--schema-version",
                    "2",
                ],
            )
            self.assertEqual(p_bump.returncode, 0, msg=p_bump.stdout + p_bump.stderr)
            self.assertNotEqual(key_preview, p_bump.stdout.strip())

            p_stale = _run_py(
                CACHE_KEY,
                [
                    "--repo-root",
                    str(root),
                    "--channel",
                    "preview-3.3.0-fex",
                    "--schema-version",
                    "2",
                    "--check-key",
                    key_preview,
                ],
            )
            self.assertNotEqual(p_stale.returncode, 0)
            self.assertIn("stale-schema", p_stale.stderr)


class TestWriteBuildReport(unittest.TestCase):
    """Contract tests for scripts/ci/write-build-report.py."""

    def setUp(self) -> None:
        if not BUILD_REPORT.is_file():
            self.skipTest(f"sibling script not yet present: {BUILD_REPORT}")

    def test_cold_warm_corrupt_and_missing_timings(self) -> None:
        cases = [
            ("miss", {}),
            ("hit", {"compile": 12.5}),
            ("corrupt-fallback", {}),
        ]
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for cache_status, timings in cases:
                tdir = root / f"timings-{cache_status}"
                tdir.mkdir()
                for stage, secs in timings.items():
                    (tdir / f"{stage}.seconds").write_text(f"{secs}\n", encoding="utf-8")

                md_out = root / f"{cache_status}.md"
                json_out = root / f"{cache_status}.json"
                proc = _run_py(
                    BUILD_REPORT,
                    [
                        "--output-md",
                        str(md_out),
                        "--output-json",
                        str(json_out),
                        "--timings-dir",
                        str(tdir),
                        "--cache-status",
                        cache_status,
                    ],
                )
                self.assertEqual(proc.returncode, 0, msg=proc.stdout + proc.stderr)
                self.assertTrue(md_out.is_file())
                self.assertTrue(json_out.is_file())
                md_text = md_out.read_text(encoding="utf-8")
                out_json = json.loads(json_out.read_text(encoding="utf-8"))
                self.assertIn(cache_status, md_text)
                self.assertEqual(out_json["cache"]["runtime_cache_status"], cache_status)
                if not timings:
                    self.assertIn("not measured / unavailable", md_text)
                    self.assertIsNone(out_json["execution"]["measured_sum_seconds"])
                else:
                    self.assertAlmostEqual(
                        out_json["execution"]["measured_sum_seconds"], 12.5
                    )


class TestShellScriptsStaticAndCompat(unittest.TestCase):
    """Static checks for sibling shell scripts and optional bash compat matrix."""

    def _assert_shell_contract(self, path: Path) -> None:
        if not path.is_file():
            self.skipTest(f"sibling script not yet present: {path}")
        raw = path.read_bytes()
        self.assertNotIn(b"\r\n", raw, f"{path.name} must use LF line endings")
        self.assertNotIn(b"\r", raw, f"{path.name} must not contain CR bytes")
        text = raw.decode("utf-8")
        lines = text.splitlines()
        self.assertTrue(lines, f"{path.name} is empty")
        self.assertEqual(lines[0], "#!/usr/bin/env bash", f"{path.name} bad shebang")
        self.assertIn("set -euo pipefail", text, f"{path.name} missing 'set -euo pipefail'")
        # Disallow unconditional top-level `exit 0` bypasses before EOF and
        # disallow `|| exit 0` / `&& exit 0` / `; exit 0` swallow patterns.
        # Scoped exits inside `-h|--help` or `--dry-run` blocks (indented) are allowed.
        non_empty = [idx for idx, line in enumerate(lines) if line.strip()]
        last_idx = non_empty[-1] if non_empty else -1
        for idx, line in enumerate(lines):
            stripped = line.lstrip()
            if stripped.startswith("#"):
                continue
            self.assertIsNone(
                re.search(r"(?:\|\||&&|;)\s*exit\s+0\b", line),
                f"{path.name}:{idx + 1} contains error-swallowing 'exit 0' bypass",
            )
            if re.match(r"^exit\s+0\b", line):
                self.assertEqual(
                    idx,
                    last_idx,
                    f"{path.name}:{idx + 1} contains non-terminal top-level 'exit 0' bypass",
                )

    def test_check_runner_compat_static(self) -> None:
        self._assert_shell_contract(CHECK_RUNNER_SH)

    def test_restore_runtime_static(self) -> None:
        self._assert_shell_contract(RESTORE_RUNTIME_SH)

    def test_package_dmg_static(self) -> None:
        self._assert_shell_contract(PACKAGE_DMG_SH)

    def test_check_runner_compat_matrix_with_bash(self) -> None:
        if not CHECK_RUNNER_SH.is_file():
            self.skipTest(f"sibling script not yet present: {CHECK_RUNNER_SH}")
        bash = shutil.which("bash")
        if not bash:
            self.skipTest("bash not available on this host; skipping compat matrix execution")

        matrix = [
            ("arm64", "26.5", "lightweight", "package", "true", True),
            ("x86_64", "26.5", "lightweight", "package", "true", False),
            ("arm64", "13.6", "lightweight", "package", "true", False),
            ("arm64", "26.5", "preview-3.3.0-fex", "package", "true", True),
            ("arm64", "15.4", "preview-3.3.0-fex", "package", "true", False),
            ("x86_64", "26.5", "preview-3.3.0-fex", "package", "true", False),
        ]
        for arch, macos_ver, channel, mode, build_dmg, should_pass in matrix:
            env = os.environ.copy()
            env["TORTOISE_FAKE_ARCH"] = arch
            env["TORTOISE_FAKE_MACOS_VERSION"] = macos_ver
            proc = subprocess.run(
                [
                    bash,
                    str(CHECK_RUNNER_SH),
                    "--runner-label",
                    "test-runner",
                    "--runtime-channel",
                    channel,
                    "--build-dmg",
                    build_dmg,
                    "--mode",
                    mode,
                ],
                env=env,
                capture_output=True,
                text=True,
            )
            if should_pass:
                self.assertEqual(
                    proc.returncode,
                    0,
                    f"expected pass for arch={arch}, macos={macos_ver}: {proc.stderr}",
                )
            else:
                self.assertNotEqual(
                    proc.returncode,
                    0,
                    f"expected fail for arch={arch}, macos={macos_ver}",
                )


if __name__ == "__main__":
    unittest.main()
