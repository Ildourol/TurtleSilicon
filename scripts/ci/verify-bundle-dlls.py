#!/usr/bin/env python3
"""Fail-closed DLL staging and integrity verifier for Tortoise WoW bundles.

Supports both SwiftPM CLI flat resource bundles (<bundle>/Patching) and
Xcode-style resource bundles (<bundle>/Contents/Resources/Patching), and
verifies pinned Preview 3.3.0 FEX DLLs against Packaging/WineRuntime/
preview-runtime-lock.json across source, pre-sign, post-sign, and
mounted-DMG stages.

Python 3.9+ standard library only.
"""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import stat
import sys
from typing import Dict, List, Optional, Tuple


CHANNELS = ("preview-3.3.0-fex", "r17-rosetta")
MODES = ("resolve-layout", "source", "pre-sign", "post-sign", "mounted-dmg")
PREVIEW_ONLY_SENTINEL = "DllLoader/libDllLdr.dll"
HASH_CHUNK_SIZE = 1024 * 1024
MAX_DIAG_DIRS = 40
MANIFEST_SCHEMA_VERSION = 1


class VerificationError(Exception):
    """Raised when any bundle layout or DLL integrity check fails."""


def _is_hex_sha256(value: object) -> bool:
    if not isinstance(value, str) or len(value) != 64:
        return False
    return all(ch in "0123456789abcdefABCDEF" for ch in value)


def _validate_relative_path(raw: object) -> str:
    if not isinstance(raw, str) or not raw.strip():
        raise VerificationError(f"Invalid DLL relativePath: {raw!r}")
    if "\x00" in raw or "\\" in raw:
        raise VerificationError(f"Disallowed character in DLL relativePath: {raw!r}")
    if raw.startswith("/") or raw.startswith("~"):
        raise VerificationError(f"Absolute path not allowed in DLL relativePath: {raw!r}")
    parts = raw.split("/")
    if any(part in ("", ".", "..") for part in parts):
        raise VerificationError(f"Path traversal or empty segment in DLL relativePath: {raw!r}")
    normalized = PurePosixPath(*parts).as_posix()
    if normalized != raw:
        raise VerificationError(f"Non-canonical DLL relativePath: {raw!r} (expected {normalized!r})")
    return normalized


def _parse_dll_entry(rel_path: object, meta: object) -> Tuple[str, Dict[str, object]]:
    rel = _validate_relative_path(rel_path)
    if not isinstance(meta, dict):
        raise VerificationError(f"Lock entry for {rel!r} must be an object, got {type(meta).__name__}")
    size = meta.get("sizeBytes")
    if isinstance(size, bool) or not isinstance(size, int) or size <= 0:
        raise VerificationError(f"Lock entry for {rel!r} has invalid sizeBytes: {size!r}")
    sha = meta.get("sha256")
    if not _is_hex_sha256(sha):
        raise VerificationError(f"Lock entry for {rel!r} has invalid sha256: {sha!r}")
    return rel, {"sizeBytes": size, "sha256": str(sha).lower()}


def load_lock_dll_resources(lock_path: Path, channel: str) -> Dict[str, Dict[str, object]]:
    if not lock_path.exists():
        raise VerificationError(f"Lock file not found: {lock_path}")
    if lock_path.is_dir():
        raise VerificationError(f"Lock path is a directory, not a file: {lock_path}")
    try:
        data = json.loads(lock_path.read_text(encoding="utf-8"))
    except Exception as exc:
        raise VerificationError(f"Failed to parse lock JSON {lock_path}: {exc}") from exc
    if not isinstance(data, dict):
        raise VerificationError(f"Lock JSON root must be an object: {lock_path}")

    if "dllResources" not in data:
        if channel == "r17-rosetta":
            return {}
        raise VerificationError(
            f"Lock file {lock_path} is missing required 'dllResources' field"
        )

    raw_resources = data["dllResources"]
    resources: Dict[str, Dict[str, object]] = {}

    if isinstance(raw_resources, list):
        for idx, item in enumerate(raw_resources):
            if not isinstance(item, dict):
                raise VerificationError(
                    f"dllResources[{idx}] must be an object, got {type(item).__name__}"
                )
            rel, entry = _parse_dll_entry(item.get("relativePath"), item)
            if rel in resources:
                raise VerificationError(f"Duplicate DLL relativePath in lock file: {rel!r}")
            resources[rel] = entry
    elif isinstance(raw_resources, dict):
        for raw_rel, meta in raw_resources.items():
            rel, entry = _parse_dll_entry(raw_rel, meta)
            if rel in resources:
                raise VerificationError(f"Duplicate DLL relativePath in lock file: {rel!r}")
            resources[rel] = entry
    else:
        raise VerificationError(
            f"'dllResources' in {lock_path} must be a list or object, "
            f"got {type(raw_resources).__name__}"
        )

    if channel == "preview-3.3.0-fex" and not resources:
        raise VerificationError(
            f"Lock file {lock_path} contains no 'dllResources' entries for channel {channel}"
        )

    return resources


def _list_bundle_dirs(bundle_dir: Path) -> List[str]:
    found: List[str] = []
    for root, dirs, _files in os.walk(bundle_dir, followlinks=False):
        dirs.sort()
        rel_root = Path(root).relative_to(bundle_dir)
        for name in dirs:
            rel = (rel_root / name).as_posix() if rel_root != Path(".") else name
            found.append(rel)
            if len(found) >= MAX_DIAG_DIRS:
                found.append("... (truncated)")
                return found
    return found


def resolve_patching_layout(bundle_dir: Path) -> Tuple[str, Path]:
    if not bundle_dir.exists():
        raise VerificationError(f"Resource bundle not found: {bundle_dir}")
    if not bundle_dir.is_dir():
        raise VerificationError(f"Resource bundle is not a directory: {bundle_dir}")

    xcode_path = bundle_dir / "Contents" / "Resources" / "Patching"
    flat_path = bundle_dir / "Patching"

    xcode_exists = os.path.lexists(xcode_path)
    flat_exists = os.path.lexists(flat_path)

    if xcode_exists and flat_exists:
        raise VerificationError(
            "Ambiguous dual Patching layout detected in resource bundle: "
            f"both {xcode_path} and {flat_path} exist. Refusing to continue."
        )
    if not xcode_exists and not flat_exists:
        dirs = _list_bundle_dirs(bundle_dir)
        listing = "\n  ".join(dirs) if dirs else "(no subdirectories)"
        raise VerificationError(
            f"Missing Patching directory in resource bundle {bundle_dir}.\n"
            f"Expected either {xcode_path} or {flat_path}.\n"
            f"Directories present:\n  {listing}"
        )

    if xcode_exists:
        layout = "xcode"
        target = xcode_path
        parents_to_check = [
            bundle_dir / "Contents",
            bundle_dir / "Contents" / "Resources",
            xcode_path,
        ]
    else:
        layout = "flat"
        target = flat_path
        parents_to_check = [flat_path]

    for candidate in parents_to_check:
        st = os.lstat(candidate)
        if stat.S_ISLNK(st.st_mode):
            raise VerificationError(f"Refusing symlink inside bundle layout path: {candidate}")
        if not stat.S_ISDIR(st.st_mode):
            raise VerificationError(f"Expected directory inside bundle layout path: {candidate}")

    return layout, target


def _verify_no_symlink_components(base_dir: Path, rel_path: str) -> Path:
    current = base_dir
    parts = rel_path.split("/")
    for idx, part in enumerate(parts):
        current = current / part
        if not os.path.lexists(current):
            raise VerificationError(f"Missing required DLL file: {current}")
        st = os.lstat(current)
        if stat.S_ISLNK(st.st_mode):
            raise VerificationError(f"Refusing symlink for DLL path component: {current}")
        is_last = idx == len(parts) - 1
        if is_last:
            if not stat.S_ISREG(st.st_mode):
                raise VerificationError(f"Required DLL path is not a regular file: {current}")
            if st.st_size <= 0:
                raise VerificationError(f"Required DLL file is empty (0 bytes): {current}")
        else:
            if not stat.S_ISDIR(st.st_mode):
                raise VerificationError(f"Expected directory for DLL parent component: {current}")
    return current


def _sha256_and_size(path: Path) -> Tuple[int, str]:
    digest = hashlib.sha256()
    total = 0
    with path.open("rb") as fh:
        while True:
            chunk = fh.read(HASH_CHUNK_SIZE)
            if not chunk:
                break
            total += len(chunk)
            digest.update(chunk)
    return total, digest.hexdigest()


def _files_equal_bytes(path_a: Path, path_b: Path) -> bool:
    with path_a.open("rb") as fa, path_b.open("rb") as fb:
        while True:
            ca = fa.read(HASH_CHUNK_SIZE)
            cb = fb.read(HASH_CHUNK_SIZE)
            if ca != cb:
                return False
            if not ca:
                return True


def load_manifest(manifest_path: Path) -> Dict[str, object]:
    if not manifest_path.exists() or manifest_path.is_dir():
        raise VerificationError(f"Manifest file not found: {manifest_path}")
    try:
        data = json.loads(manifest_path.read_text(encoding="utf-8"))
    except Exception as exc:
        raise VerificationError(f"Failed to parse manifest JSON {manifest_path}: {exc}") from exc
    if not isinstance(data, dict):
        raise VerificationError(f"Manifest root must be an object: {manifest_path}")
    if data.get("schemaVersion") != MANIFEST_SCHEMA_VERSION:
        raise VerificationError(
            f"Unsupported manifest schemaVersion in {manifest_path}: {data.get('schemaVersion')!r}"
        )
    if data.get("channel") not in CHANNELS:
        raise VerificationError(
            f"Invalid manifest channel in {manifest_path}: {data.get('channel')!r}"
        )
    dlls = data.get("dlls")
    if not isinstance(dlls, dict):
        raise VerificationError(f"Manifest 'dlls' must be an object: {manifest_path}")
    return data


def _verify_against_manifest(
    manifest: Dict[str, object],
    channel: str,
    layout: Optional[str],
    observed: Dict[str, Dict[str, object]],
    check_layout: bool,
) -> None:
    if manifest.get("channel") != channel:
        raise VerificationError(
            f"Manifest channel mismatch: expected {channel!r}, manifest has {manifest.get('channel')!r}"
        )
    if check_layout and manifest.get("layout") != layout:
        raise VerificationError(
            f"Manifest layout mismatch: expected {layout!r}, manifest has {manifest.get('layout')!r}"
        )
    expected_dlls = manifest["dlls"]
    assert isinstance(expected_dlls, dict)
    expected_keys = set(expected_dlls.keys())
    observed_keys = set(observed.keys())
    if expected_keys != observed_keys:
        missing = sorted(expected_keys - observed_keys)
        extra = sorted(observed_keys - expected_keys)
        raise VerificationError(
            f"Manifest DLL set mismatch: missing={missing}, extra={extra}"
        )
    for rel in sorted(expected_keys):
        exp = expected_dlls[rel]
        obs = observed[rel]
        if not isinstance(exp, dict):
            raise VerificationError(f"Manifest entry for {rel!r} is not an object")
        if exp.get("sizeBytes") != obs.get("sizeBytes"):
            raise VerificationError(
                f"Manifest size mismatch for {rel}: expected {exp.get('sizeBytes')}, got {obs.get('sizeBytes')}"
            )
        if str(exp.get("sha256", "")).lower() != str(obs.get("sha256", "")).lower():
            raise VerificationError(
                f"Manifest SHA-256 mismatch for {rel}: "
                f"expected {exp.get('sha256')}, got {obs.get('sha256')}"
            )


def _check_no_preview_contamination(base_dir: Path, label: str) -> None:
    sentinel = base_dir / PurePosixPath(PREVIEW_ONLY_SENTINEL)
    if os.path.lexists(sentinel):
        raise VerificationError(
            f"Preview-only contamination detected in r17-rosetta {label}: {sentinel}"
        )
    dxvk_path = base_dir / PurePosixPath("dxvk-kosmickrisp/d3d9.dll")
    if dxvk_path.is_file() and not dxvk_path.is_symlink():
        _, actual_sha = _sha256_and_size(dxvk_path)
        if actual_sha.lower().startswith("2a8f5f76a0332665"):
            raise VerificationError(
                f"Preview 3.3.0 DXVK 3.1.1 contamination detected in r17-rosetta {label}: {dxvk_path}"
            )


def _verify_preview_dlls(
    target_dir: Path,
    lock_entries: Dict[str, Dict[str, object]],
    source_dir: Optional[Path],
) -> Dict[str, Dict[str, object]]:
    verified: Dict[str, Dict[str, object]] = {}
    for rel in sorted(lock_entries.keys()):
        expected = lock_entries[rel]
        expected_size = int(expected["sizeBytes"])
        expected_sha = str(expected["sha256"])

        target_file = _verify_no_symlink_components(target_dir, rel)
        actual_size, actual_sha = _sha256_and_size(target_file)
        if actual_size != expected_size:
            raise VerificationError(
                f"DLL size mismatch for {rel} at {target_file}: "
                f"expected {expected_size} bytes, got {actual_size} bytes"
            )
        if actual_sha != expected_sha:
            raise VerificationError(
                f"DLL SHA-256 mismatch for {rel} at {target_file}: "
                f"expected {expected_sha}, got {actual_sha}"
            )

        if source_dir is not None and source_dir.resolve() != target_dir.resolve():
            src_file = _verify_no_symlink_components(source_dir, rel)
            src_size, src_sha = _sha256_and_size(src_file)
            if src_size != expected_size or src_sha != expected_sha:
                raise VerificationError(
                    f"Source DLL mismatch against lock for {rel} at {src_file}: "
                    f"expected ({expected_size}, {expected_sha}), got ({src_size}, {src_sha})"
                )
            if not _files_equal_bytes(src_file, target_file):
                raise VerificationError(
                    f"Byte-for-byte mismatch between source {src_file} and target {target_file}"
                )

        verified[rel] = {
            "sizeBytes": actual_size,
            "sha256": actual_sha,
        }
    return verified


def _write_manifest(
    path: Path,
    mode: str,
    channel: str,
    layout: Optional[str],
    lock_path: Path,
    verified_dlls: Dict[str, Dict[str, object]],
) -> None:
    patching_rel: Optional[str]
    if layout == "xcode":
        patching_rel = "Contents/Resources/Patching"
    elif layout == "flat":
        patching_rel = "Patching"
    else:
        patching_rel = None

    payload: Dict[str, object] = {
        "schemaVersion": MANIFEST_SCHEMA_VERSION,
        "mode": mode,
        "channel": channel,
        "layout": layout,
        "patchingRelativePath": patching_rel,
        "lockPath": lock_path.as_posix(),
        "verifiedAtUtc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "dlls": verified_dlls,
    }
    if channel == "r17-rosetta":
        payload["previewContaminationCheck"] = "passed"

    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8", newline="\n")


def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Resolve SwiftPM bundle Patching layout and verify pinned DLL integrity."
    )
    parser.add_argument("--mode", required=True, choices=MODES)
    parser.add_argument("--lock", required=True, type=Path)
    parser.add_argument("--channel", default="preview-3.3.0-fex", choices=CHANNELS)
    parser.add_argument("--source-dir", type=Path, default=None)
    parser.add_argument("--bundle", type=Path, default=None)
    parser.add_argument("--manifest", type=Path, default=None)
    parser.add_argument("--write-manifest", type=Path, default=None)
    return parser.parse_args(argv)


def main(argv: Optional[List[str]] = None) -> int:
    args = parse_args(argv)

    try:
        if args.mode == "resolve-layout":
            if args.bundle is None:
                raise VerificationError("--bundle is required for --mode resolve-layout")
            _layout, patching_path = resolve_patching_layout(args.bundle)
            # Exact path only on stdout for shell capture.
            sys.stdout.write(f"{patching_path}\n")
            return 0

        lock_entries = load_lock_dll_resources(args.lock, args.channel)
        prior_manifest = load_manifest(args.manifest) if args.manifest is not None else None

        layout: Optional[str] = None
        verified_dlls: Dict[str, Dict[str, object]] = {}

        if args.mode == "source":
            if args.source_dir is None:
                raise VerificationError("--source-dir is required for --mode source")
            if not args.source_dir.is_dir():
                raise VerificationError(f"Source directory not found: {args.source_dir}")
            if args.channel == "preview-3.3.0-fex":
                verified_dlls = _verify_preview_dlls(
                    target_dir=args.source_dir,
                    lock_entries=lock_entries,
                    source_dir=None,
                )
            else:
                _check_no_preview_contamination(args.source_dir, "source directory")

            if prior_manifest is not None:
                _verify_against_manifest(
                    prior_manifest,
                    channel=args.channel,
                    layout=None,
                    observed=verified_dlls,
                    check_layout=False,
                )
        else:
            # pre-sign, post-sign, mounted-dmg
            if args.bundle is None:
                raise VerificationError(f"--bundle is required for --mode {args.mode}")
            layout, patching_path = resolve_patching_layout(args.bundle)

            if args.channel == "preview-3.3.0-fex":
                if args.source_dir is not None and not args.source_dir.is_dir():
                    raise VerificationError(f"Source directory not found: {args.source_dir}")
                verified_dlls = _verify_preview_dlls(
                    target_dir=patching_path,
                    lock_entries=lock_entries,
                    source_dir=args.source_dir,
                )
            else:
                _check_no_preview_contamination(patching_path, f"bundle ({layout})")
                if args.source_dir is not None and args.source_dir.is_dir():
                    _check_no_preview_contamination(args.source_dir, "source directory")

            if prior_manifest is not None:
                _verify_against_manifest(
                    prior_manifest,
                    channel=args.channel,
                    layout=layout,
                    observed=verified_dlls,
                    check_layout=True,
                )

        if args.write_manifest is not None:
            _write_manifest(
                path=args.write_manifest,
                mode=args.mode,
                channel=args.channel,
                layout=layout,
                lock_path=args.lock,
                verified_dlls=verified_dlls,
            )

        if args.channel == "preview-3.3.0-fex":
            print(
                f"OK [{args.mode}] channel={args.channel} layout={layout or 'source'} "
                f"verified={len(verified_dlls)} DLL(s)"
            )
        else:
            print(
                f"OK [{args.mode}] channel={args.channel} layout={layout or 'source'} "
                f"preview-contamination=none"
            )
        return 0
    except VerificationError as exc:
        print(f"ERROR [{args.mode}]: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
