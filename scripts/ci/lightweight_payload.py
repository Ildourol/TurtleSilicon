#!/usr/bin/env python3
"""Fail-closed verifier for lightweight universal TurtleSilicon app payloads.

A lightweight universal app ships only the launcher, shared resources, and
declarative runtime manifests. Wine runtimes, runtime-specific patching
payloads, archives, and temporary staging directories are installed on demand
and must never be bundled inside the app.
"""

from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import sys
from typing import Any, Dict, List, Optional, Tuple


MARKER_NAME = "universal-runtime"
MARKER_CONTENT = b"universal-on-demand\n"
REQUIRED_MANIFESTS = (
    "fex-preview-3.3.0-r18.json",
    "rosetta-v3.2.2-r17.json",
)
REQUIRED_SHARED_FILES = (
    "Audio/wowsilicon-audio.exe",
    "turtle.icns",
)
FORBIDDEN_ARCHIVE_SUFFIXES = (
    ".dmg",
    ".zip",
    ".tar",
    ".tar.gz",
    ".tar.xz",
    ".tar.bz2",
    ".7z",
    ".pkg",
)
FORBIDDEN_PATCHING_ENTRIES = {
    "d9vk",
    "dxvk-kosmickrisp",
    "winerosetta",
    "dllloader",
    "rosettax87",
    "x87sidecar",
    "x87",
    "libsiliconpatch",
}
FORBIDDEN_BUNDLE_ENTRIES = {
    "wowsilicon.app",
    "standard-runtime",
}


def _resolve_layout(path_value: Any) -> Tuple[Optional[Path], Optional[Path], List[str]]:
    """Return (bundle_root, resources_root, errors) for a .app or Resources path."""
    path = Path(path_value)
    if not path.exists():
        if path.is_symlink():
            return None, None, [f"Payload path is a dangling symlink: {path}"]
        return None, None, [f"Payload path does not exist: {path}"]
    if not path.is_dir():
        return None, None, [f"Payload path is not a directory: {path}"]

    if (path / "Contents" / "Resources").is_dir():
        bundle_root = path
        resources_root = path / "Contents" / "Resources"
    elif path.name == "Contents" and (path / "Resources").is_dir():
        bundle_root = path.parent
        resources_root = path / "Resources"
    elif path.name == "Resources" and path.parent.name == "Contents":
        bundle_root = path.parent.parent
        resources_root = path
    elif path.suffix.lower() == ".app" or (path / "Contents").exists():
        return None, None, [
            f"Missing Contents/Resources directory in app bundle: {path}"
        ]
    else:
        # Allow callers to pass a bare Contents/Resources directory under any name.
        bundle_root = path
        resources_root = path

    return bundle_root.resolve(), resources_root.resolve(), []


def _is_within(target: str, root: str) -> bool:
    target_norm = os.path.normcase(os.path.realpath(target))
    root_norm = os.path.normcase(os.path.realpath(root))
    try:
        return os.path.commonpath([target_norm, root_norm]) == root_norm
    except ValueError:
        # Different Windows drives cannot share a common path.
        return False


def _is_staging_name(name: str) -> bool:
    lower = name.lower()
    return (
        lower == "staging"
        or lower.startswith(".activating-")
        or lower.startswith(".replaced-")
    )


def _record_forbidden_names(
    entry_path: Path,
    name: str,
    parent_name: str,
    rel_bundle: str,
    errors: List[str],
) -> None:
    lower = name.lower()

    if parent_name.lower() == "bin" and lower in {"wine", "wineserver"}:
        errors.append(f"Forbidden bundled Wine binary: {rel_bundle}")
    elif lower == "wine":
        try:
            is_wine_entry = entry_path.is_dir() or entry_path.is_file()
        except OSError:
            is_wine_entry = False
        if is_wine_entry or entry_path.is_symlink():
            errors.append(f"Forbidden bundled Wine directory: {rel_bundle}")

    for suffix in FORBIDDEN_ARCHIVE_SUFFIXES:
        if lower.endswith(suffix):
            errors.append(f"Forbidden bundled archive ({suffix}): {rel_bundle}")
            break

    if lower in FORBIDDEN_PATCHING_ENTRIES:
        errors.append(f"Forbidden runtime-specific patching payload: {rel_bundle}")

    if lower in FORBIDDEN_BUNDLE_ENTRIES:
        if lower == "wowsilicon.app":
            errors.append(f"Forbidden embedded upstream app bundle: {rel_bundle}")
        else:
            errors.append(f"Forbidden Standard runtime marker: {rel_bundle}")

    if _is_staging_name(name):
        errors.append(f"Forbidden temporary staging entry: {rel_bundle}")

    if lower.endswith("runtime-lock.json"):
        errors.append(f"Forbidden bundled Wine runtime lock file: {rel_bundle}")

    if lower.endswith(".dll"):
        errors.append(f"Forbidden bundled Windows DLL in lightweight launcher: {rel_bundle}")


def _scan_bundle(bundle_root: Path, errors: List[str]) -> None:
    """Walk the bundle without following symlinks and collect policy violations."""
    root_text = str(bundle_root)

    def visit(directory: Path) -> None:
        try:
            with os.scandir(directory) as iterator:
                entries = sorted(iterator, key=lambda item: item.name)
        except OSError as exc:
            errors.append(f"Cannot read bundle directory {directory}: {exc}")
            return

        for entry in entries:
            entry_path = Path(entry.path)
            try:
                rel_bundle = entry_path.relative_to(bundle_root).as_posix()
            except ValueError:
                rel_bundle = str(entry_path)
            try:
                is_link = entry.is_symlink()
            except OSError:
                is_link = entry_path.is_symlink()

            _record_forbidden_names(
                entry_path,
                entry.name,
                directory.name,
                rel_bundle,
                errors,
            )

            if is_link:
                try:
                    link_target = os.readlink(entry_path)
                except OSError:
                    link_target = "<unreadable>"
                if not _is_within(str(entry_path), root_text):
                    errors.append(
                        f"Symlink escapes bundle root: {rel_bundle} -> {link_target}"
                    )
                continue

            try:
                is_dir = entry.is_dir(follow_symlinks=False)
            except OSError:
                is_dir = False
            if is_dir:
                visit(entry_path)

    visit(bundle_root)


def _has_symlink_component(base: Path, relative_path: str) -> bool:
    current = base
    for part in relative_path.split("/"):
        current = current / part
        if current.is_symlink():
            return True
    return False


def _require_real_nonempty_file(
    resources_root: Path,
    bundle_root: Path,
    relative_path: str,
    errors: List[str],
) -> Optional[Path]:
    target = resources_root / relative_path
    if _has_symlink_component(resources_root, relative_path):
        errors.append(f"Required file must not be or traverse a symlink: {relative_path}")
        return None
    if not target.exists():
        errors.append(f"Missing required file: {relative_path}")
        return None
    if not target.is_file():
        errors.append(f"Required path is not a regular file: {relative_path}")
        return None
    if not _is_within(str(target), str(bundle_root)):
        errors.append(f"Required file escapes bundle root: {relative_path}")
        return None
    try:
        size = target.stat().st_size
    except OSError as exc:
        errors.append(f"Cannot stat required file {relative_path}: {exc}")
        return None
    if size <= 0:
        errors.append(f"Required file is empty: {relative_path}")
        return None
    return target


def collect_errors(payload_path: Any) -> List[str]:
    """Return every lightweight payload policy violation for a .app or Resources path."""
    bundle_root, resources_root, errors = _resolve_layout(payload_path)
    if errors or bundle_root is None or resources_root is None:
        return errors

    _scan_bundle(bundle_root, errors)

    marker_path = resources_root / MARKER_NAME
    if _has_symlink_component(resources_root, MARKER_NAME):
        errors.append(f"Runtime marker must not be a symlink: {MARKER_NAME}")
    elif not marker_path.exists():
        errors.append(f"Missing runtime marker: {MARKER_NAME}")
    elif not marker_path.is_file():
        errors.append(f"Runtime marker is not a regular file: {MARKER_NAME}")
    else:
        try:
            marker_content = marker_path.read_bytes()
        except OSError as exc:
            errors.append(f"Cannot read runtime marker {MARKER_NAME}: {exc}")
        else:
            if marker_content != MARKER_CONTENT:
                errors.append(
                    "Invalid runtime marker content: expected "
                    f"{MARKER_CONTENT!r}, got {marker_content!r}"
                )

    for manifest_name in REQUIRED_MANIFESTS:
        rel_manifest = f"RuntimeManifests/{manifest_name}"
        manifest_path = _require_real_nonempty_file(
            resources_root,
            bundle_root,
            rel_manifest,
            errors,
        )
        if manifest_path is None:
            continue
        try:
            loaded = json.loads(manifest_path.read_text(encoding="utf-8"))
        except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
            errors.append(f"Invalid JSON in required manifest {rel_manifest}: {exc}")
        else:
            if not isinstance(loaded, dict):
                errors.append(
                    f"Required manifest {rel_manifest} must contain a JSON object"
                )
            else:
                validator_path = Path(__file__).resolve().parent / "validate-runtime-manifests.py"
                if validator_path.is_file():
                    import importlib.util
                    spec = importlib.util.spec_from_file_location(
                        "validate_runtime_manifests_lightweight", validator_path
                    )
                    if spec is not None and spec.loader is not None:
                        mod = importlib.util.module_from_spec(spec)
                        spec.loader.exec_module(mod)
                        errors.extend(mod.validate_manifest(loaded, rel_manifest))

    for shared_rel in REQUIRED_SHARED_FILES:
        _require_real_nonempty_file(resources_root, bundle_root, shared_rel, errors)

    return errors


def verify(payload_path: Any) -> bool:
    """Verify a lightweight universal payload, raising ValueError on any violation."""
    errors = collect_errors(payload_path)
    if errors:
        detail = "\n".join(f"- {error}" for error in errors)
        raise ValueError(f"Lightweight payload verification failed:\n{detail}")
    return True


def measure_app(payload_path: Any) -> Dict[str, Any]:
    """Measure an app bundle (or resources root) without following symlinks."""
    bundle_root, resources_root, layout_errors = _resolve_layout(payload_path)
    if layout_errors or bundle_root is None or resources_root is None:
        return {
            "path": str(payload_path),
            "bundleRoot": None,
            "resourcesRoot": None,
            "exists": False,
            "totalBytes": 0,
            "mebibytes": 0.0,
            "fileCount": 0,
            "directoryCount": 0,
            "symlinkCount": 0,
        }

    total_bytes = 0
    file_count = 0
    directory_count = 0
    symlink_count = 0

    def visit(directory: Path) -> None:
        nonlocal total_bytes, file_count, directory_count, symlink_count
        try:
            with os.scandir(directory) as iterator:
                entries = list(iterator)
        except OSError:
            return
        for entry in entries:
            entry_path = Path(entry.path)
            try:
                is_link = entry.is_symlink()
            except OSError:
                is_link = entry_path.is_symlink()
            if is_link:
                symlink_count += 1
                try:
                    total_bytes += entry_path.lstat().st_size
                except OSError:
                    pass
                continue
            try:
                is_dir = entry.is_dir(follow_symlinks=False)
            except OSError:
                is_dir = False
            if is_dir:
                directory_count += 1
                visit(entry_path)
                continue
            try:
                total_bytes += entry_path.lstat().st_size
                file_count += 1
            except OSError:
                pass

    visit(bundle_root)
    return {
        "path": str(payload_path),
        "bundleRoot": str(bundle_root),
        "resourcesRoot": str(resources_root),
        "exists": True,
        "totalBytes": total_bytes,
        "mebibytes": round(total_bytes / (1024 * 1024), 2),
        "fileCount": file_count,
        "directoryCount": directory_count,
        "symlinkCount": symlink_count,
    }


def format_size_summary(summary: Dict[str, Any]) -> str:
    return (
        f"App size: {summary['totalBytes']} bytes "
        f"({summary['mebibytes']:.2f} MiB), "
        f"{summary['fileCount']} files, "
        f"{summary['directoryCount']} directories, "
        f"{summary['symlinkCount']} symlinks"
    )


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Fail-closed verification for a lightweight universal "
            "TurtleSilicon .app or Contents/Resources payload."
        )
    )
    parser.add_argument(
        "payload",
        help="Path to TurtleSilicon .app bundle or Contents/Resources directory",
    )
    parser.add_argument(
        "--json-out",
        type=Path,
        help="Write a structured JSON verification report to this path",
    )
    parser.add_argument(
        "--measure",
        action="store_true",
        help="Print an app size summary (bytes, MiB, files, directories)",
    )
    args = parser.parse_args(argv)

    bundle_root, resources_root, _ = _resolve_layout(args.payload)
    errors = collect_errors(args.payload)
    summary = measure_app(args.payload) if args.measure else None

    report: Dict[str, Any] = {
        "ok": not errors,
        "path": str(args.payload),
        "bundleRoot": str(bundle_root) if bundle_root else None,
        "resourcesRoot": str(resources_root) if resources_root else None,
        "errorCount": len(errors),
        "errors": errors,
    }
    if summary is not None:
        report["size"] = summary

    if args.json_out is not None:
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        args.json_out.write_text(
            json.dumps(report, indent=2, sort_keys=True) + "\n",
            encoding="utf-8",
        )

    if summary is not None:
        print(format_size_summary(summary))

    if errors:
        for error in errors:
            print(f"ERROR: {error}", file=sys.stderr)
        print(
            f"Lightweight payload verification FAILED with {len(errors)} error(s).",
            file=sys.stderr,
        )
        return 1

    print(f"Lightweight payload verification passed: {resources_root}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
