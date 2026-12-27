#!/usr/bin/env python3
"""Compute and validate deterministic cache keys for Wine runtime archives.

Dependency-free (Python 3.9+ stdlib only). Normalizes text line endings to LF
before hashing lock files and scripts/ci/restore-runtime.sh so keys stay
identical across Windows, Linux, and macOS runners.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import re
import sys
from typing import Any, Dict, List, Optional, Tuple

SUPPORTED_CHANNELS = ("preview-3.3.0-fex", "r17-rosetta")
SHA256_RE = re.compile(r"^[0-9a-f]{64}$")
KEY_RE = re.compile(
    r"^wine-runtime-v(?P<schema>\d+)-(?P<channel>[a-z0-9._-]+)-"
    r"(?P<arch>arm64|x86_64)-r(?P<rev>\d+)-(?P<archive8>[0-9a-f]{8})-(?P<digest16>[0-9a-f]{16})$"
)


def sha256_lf_bytes(path: pathlib.Path) -> str:
    data = path.read_bytes().replace(b"\r\n", b"\n")
    return hashlib.sha256(data).hexdigest()


def sha256_canonical_json(obj: Any) -> str:
    payload = json.dumps(obj, sort_keys=True, separators=(",", ":")).encode("utf-8")
    return hashlib.sha256(payload).hexdigest()


def require_sha256(value: Any, label: str) -> str:
    if not isinstance(value, str) or not SHA256_RE.match(value):
        raise ValueError(f"Invalid SHA-256 for {label}: {value!r}")
    return value


def load_json(path: pathlib.Path) -> Dict[str, Any]:
    if not path.is_file():
        raise FileNotFoundError(f"Required lock file not found: {path}")
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError(f"Expected JSON object in {path}")
    return data


def build_channel_inputs(
    repo_root: pathlib.Path, channel: str, schema_version: int
) -> Tuple[Dict[str, Any], List[pathlib.Path]]:
    if schema_version < 1:
        raise ValueError(f"Schema version must be >= 1, got {schema_version}")

    restore_script = repo_root / "scripts" / "ci" / "restore-runtime.sh"
    restore_sha256 = sha256_lf_bytes(restore_script) if restore_script.is_file() else "absent"

    if channel == "preview-3.3.0-fex":
        lock_path = repo_root / "Packaging" / "WineRuntime" / "preview-runtime-lock.json"
        lock = load_json(lock_path)
        lock_files = [lock_path]

        archive_sha256 = require_sha256(lock.get("sha256"), "preview-runtime-lock.json:sha256")
        runtime_arch = str(lock.get("runtimeArch") or "")
        if runtime_arch != "arm64":
            raise ValueError(f"Expected runtimeArch 'arm64' for {channel}, got {runtime_arch!r}")

        dll_resources = lock.get("dllResources")
        if not isinstance(dll_resources, list) or not dll_resources:
            raise ValueError("preview-runtime-lock.json:dllResources must be a non-empty list")

        components = {
            "fex": (lock.get("fex") or {}).get("sourceCommit", "unknown"),
            "mtld3d": (lock.get("mtld3d") or {}).get("version", "unknown"),
            "dxvk": (lock.get("dxvk") or {}).get("version", "unknown"),
            "kosmickrispSdk": (lock.get("kosmickrisp") or {}).get("sdk", "unknown"),
            "kosmickrispDriver": (lock.get("kosmickrisp") or {}).get("driver", "unknown"),
        }
        inputs: Dict[str, Any] = {
            "schemaVersion": schema_version,
            "channel": channel,
            "releaseTag": str(lock["releaseTag"]),
            "runtimeRevision": int(lock["runtimeRevision"]),
            "asset": str(lock["asset"]),
            "archiveSizeBytes": int(lock["sizeBytes"]),
            "archiveSha256": archive_sha256,
            "runtimeArch": runtime_arch,
            "macOSMinimumVersion": str(lock.get("macOSMinimumVersion", "unknown")),
            "components": components,
            "dllCompatSha256": sha256_canonical_json(dll_resources),
            "restoreScriptSha256": restore_sha256,
            "lockFiles": {
                p.relative_to(repo_root).as_posix(): sha256_lf_bytes(p) for p in lock_files
            },
        }
        return inputs, lock_files

    if channel == "r17-rosetta":
        artifact_path = repo_root / "Packaging" / "WineRuntime" / "artifact-lock.json"
        runtime_path = repo_root / "Packaging" / "WineRuntime" / "runtime-lock.json"
        artifact_lock = load_json(artifact_path)
        runtime_lock = load_json(runtime_path)
        lock_files = [artifact_path, runtime_path]

        archive_sha256 = require_sha256(
            artifact_lock.get("sha256"), "artifact-lock.json:sha256"
        )
        components = {
            "fex": "none",
            "mtld3d": (runtime_lock.get("mtld3d") or {}).get("version", "unknown"),
            "dxvk": "none",
            "kosmickrispSdk": "none",
            "kosmickrispDriver": "none",
        }
        overlays = runtime_lock.get("overlays")
        if not isinstance(overlays, dict):
            raise ValueError("runtime-lock.json:overlays must be an object")

        inputs = {
            "schemaVersion": schema_version,
            "channel": channel,
            "releaseTag": str(artifact_lock["releaseTag"]),
            "runtimeRevision": int(artifact_lock["runtimeRevision"]),
            "asset": str(artifact_lock["asset"]),
            "archiveSizeBytes": int(artifact_lock["sizeBytes"]),
            "archiveSha256": archive_sha256,
            "runtimeArch": "x86_64",
            "macOSMinimumVersion": "unspecified",
            "components": components,
            "dllCompatSha256": sha256_canonical_json(overlays),
            "restoreScriptSha256": restore_sha256,
            "lockFiles": {
                p.relative_to(repo_root).as_posix(): sha256_lf_bytes(p) for p in lock_files
            },
        }
        return inputs, lock_files

    raise ValueError(
        f"Unknown channel {channel!r}. Expected one of: {', '.join(SUPPORTED_CHANNELS)}"
    )


def compute_key(inputs: Dict[str, Any]) -> Tuple[str, str]:
    digest = sha256_canonical_json(inputs)
    key = (
        f"wine-runtime-v{inputs['schemaVersion']}"
        f"-{inputs['channel']}"
        f"-{inputs['runtimeArch']}"
        f"-r{inputs['runtimeRevision']}"
        f"-{inputs['archiveSha256'][:8]}"
        f"-{digest[:16]}"
    )
    return key, digest


def check_existing_key(existing_key: str, expected_key: str, expected_schema: int) -> Tuple[str, int, str]:
    existing_key = existing_key.strip()
    if existing_key == expected_key:
        return "fresh", 0, f"Cache key matches current schema v{expected_schema} and inputs."

    match = KEY_RE.match(existing_key)
    if not match:
        return (
            "invalid-key",
            4,
            f"Unrecognized cache key format: {existing_key!r} (expected {expected_key!r}).",
        )

    existing_schema = int(match.group("schema"))
    if existing_schema != expected_schema:
        return (
            "stale-schema",
            2,
            f"Stale cache schema: key uses v{existing_schema}, expected v{expected_schema}.",
        )

    return (
        "stale-inputs",
        3,
        f"Cache key schema v{expected_schema} matches, but inputs changed "
        f"(existing={existing_key}, expected={expected_key}).",
    )


def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Compute or validate a deterministic Wine runtime archive cache key."
    )
    parser.add_argument(
        "--channel",
        required=True,
        choices=SUPPORTED_CHANNELS,
        help="Runtime channel identifier.",
    )
    parser.add_argument(
        "--schema-version",
        type=int,
        default=1,
        help="Cache key schema version integer (default: 1).",
    )
    parser.add_argument(
        "--print-json",
        action="store_true",
        help="Print structured JSON including all hashed inputs.",
    )
    parser.add_argument(
        "--repo-root",
        type=pathlib.Path,
        default=pathlib.Path(__file__).resolve().parents[2],
        help="Repository root path (defaults to two levels above this script).",
    )
    parser.add_argument(
        "--check-key",
        default=None,
        help="Compare an existing cache key against the expected key and exit non-zero if stale.",
    )
    return parser.parse_args(argv)


def main(argv: Optional[List[str]] = None) -> int:
    args = parse_args(argv)
    try:
        repo_root = args.repo_root.resolve()
        inputs, _ = build_channel_inputs(repo_root, args.channel, args.schema_version)
        key, digest = compute_key(inputs)
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    if args.check_key is not None:
        status, exit_code, message = check_existing_key(
            args.check_key, key, args.schema_version
        )
        if args.print_json:
            output = {
                "status": status,
                "message": message,
                "existingKey": args.check_key.strip(),
                "expectedKey": key,
                "schemaVersion": args.schema_version,
                "channel": args.channel,
                "digest": digest,
            }
            print(json.dumps(output, indent=2))
        else:
            stream = sys.stdout if exit_code == 0 else sys.stderr
            print(f"{status}: {message}", file=stream)
        return exit_code

    if args.print_json:
        output = {
            "key": key,
            "digest": digest,
            "inputs": inputs,
        }
        print(json.dumps(output, indent=2))
    else:
        print(key)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
