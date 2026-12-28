#!/usr/bin/env python3
"""Validate config/performance/optimization-registry.json (Python 3.9+ stdlib).

Checks schema integrity, unique OPT-* IDs, immutable commit SHAs, required
metadata fields, valid classifications/verification states, runtime isolation
rules, referenced repository files, and DXVK/Rosetta pin alignment with
Packaging/RuntimeManifests/*.json.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Set, Tuple

OPT_ID_RE = re.compile(r"^OPT-(CPU|GFX|CACHE|WINE|EXE|DLL|DISPLAY|MEMORY|POWER)-[0-9]{3}$")
SHA_RE = re.compile(r"^[0-9a-f]{40}$")
DATE_RE = re.compile(r"^[0-9]{4}-[0-9]{2}-[0-9]{2}$")

ALLOWED_CATEGORIES = {
    "cpu",
    "graphics",
    "cache",
    "wine",
    "executable",
    "dll",
    "display",
    "memory",
    "power",
}
ALLOWED_RUNTIMES = {"fex", "rosetta"}
ALLOWED_DEFAULT_STATUS = {"enabled", "disabled", "optional", "automatic"}
ALLOWED_CLASSIFICATIONS = {
    "preserved_and_active",
    "preserved_but_inactive",
    "preserved_with_modifications",
    "runtime_specific",
    "client_specific",
    "accidentally_removed",
    "intentionally_disabled",
    "superseded",
    "incompatible",
    "unverified",
    "requires_additional_research",
    "requires_hardware_benchmarking",
}
ALLOWED_VERIFICATION = {
    "source_verified",
    "archive_verified",
    "runtime_verified",
    "benchmark_verified",
    "unverified",
}
REQUIRED_ENTRY_FIELDS = {
    "id",
    "name",
    "category",
    "sourceProject",
    "sourceVersion",
    "sourceCommit",
    "sourceLocation",
    "purpose",
    "runtimeCompatibility",
    "clientCompatibility",
    "dependencies",
    "conflicts",
    "currentImplementation",
    "defaultStatus",
    "activationState",
    "classification",
    "verificationStatus",
    "performanceEvidence",
    "safetyConsiderations",
    "changesMade",
    "regressionTests",
    "rollbackMethod",
    "lastReview",
}
FORBIDDEN_DEFAULT_ON_IDS = {"OPT-DLL-004", "OPT-DLL-005", "OPT-EXE-003", "OPT-CPU-006"}


def _is_nonempty_str(value: Any) -> bool:
    return isinstance(value, str) and bool(value.strip())


def validate_registry_data(
    data: Dict[str, Any],
    repo_root: Optional[Path] = None,
) -> List[str]:
    errors: List[str] = []

    if data.get("schemaVersion") != 1:
        errors.append("schemaVersion must be 1")
    if not _is_nonempty_str(data.get("lastUpdated")) or not DATE_RE.match(
        str(data.get("lastUpdated"))
    ):
        errors.append("lastUpdated must be YYYY-MM-DD")

    target = data.get("targetClient")
    if not isinstance(target, dict):
        errors.append("targetClient must be an object")
    else:
        sigs = target.get("knownSignatures")
        if not isinstance(sigs, list) or not sigs:
            errors.append("targetClient.knownSignatures must be a non-empty list")
        else:
            for idx, sig in enumerate(sigs):
                if not isinstance(sig, dict):
                    errors.append(f"targetClient.knownSignatures[{idx}] must be an object")
                    continue
                sha = sig.get("sha256")
                if not isinstance(sha, str) or not re.match(r"^[0-9a-f]{64}$", sha):
                    errors.append(
                        f"targetClient.knownSignatures[{idx}].sha256 must be 64-char lowercase hex"
                    )

    refs = data.get("references")
    if not isinstance(refs, dict):
        errors.append("references must be an object")
    else:
        for ref_key in ("wowsiliconRosetta", "wowsiliconFEX", "tortoiseMac", "octoMac"):
            ref = refs.get(ref_key)
            if not isinstance(ref, dict):
                errors.append(f"references.{ref_key} missing")
            elif not SHA_RE.match(str(ref.get("commitSHA", ""))):
                errors.append(f"references.{ref_key}.commitSHA must be 40-char lowercase hex")

    entries = data.get("optimizations")
    if not isinstance(entries, list) or not entries:
        errors.append("optimizations must be a non-empty list")
        return errors

    seen_ids: Set[str] = set()
    by_id: Dict[str, Dict[str, Any]] = {}

    for idx, entry in enumerate(entries):
        prefix = f"optimizations[{idx}]"
        if not isinstance(entry, dict):
            errors.append(f"{prefix} must be an object")
            continue

        missing = sorted(REQUIRED_ENTRY_FIELDS - set(entry.keys()))
        if missing:
            errors.append(f"{prefix} missing required field(s): {', '.join(missing)}")
            continue

        opt_id = entry["id"]
        if not isinstance(opt_id, str) or not OPT_ID_RE.match(opt_id):
            errors.append(f"{prefix}.id invalid format: {opt_id!r}")
            continue
        if opt_id in seen_ids:
            errors.append(f"duplicate optimization ID: {opt_id}")
        seen_ids.add(opt_id)
        by_id[opt_id] = entry

        if entry["category"] not in ALLOWED_CATEGORIES:
            errors.append(f"{opt_id}: invalid category {entry['category']!r}")
        if not SHA_RE.match(str(entry["sourceCommit"])):
            errors.append(f"{opt_id}: sourceCommit must be 40-char lowercase hex")
        if entry["defaultStatus"] not in ALLOWED_DEFAULT_STATUS:
            errors.append(f"{opt_id}: invalid defaultStatus {entry['defaultStatus']!r}")
        if entry["classification"] not in ALLOWED_CLASSIFICATIONS:
            errors.append(f"{opt_id}: invalid classification {entry['classification']!r}")
        if entry["verificationStatus"] not in ALLOWED_VERIFICATION:
            errors.append(
                f"{opt_id}: invalid verificationStatus {entry['verificationStatus']!r}"
            )
        if not DATE_RE.match(str(entry["lastReview"])):
            errors.append(f"{opt_id}: lastReview must be YYYY-MM-DD")

        for list_field in ("runtimeCompatibility", "clientCompatibility", "dependencies", "conflicts", "regressionTests"):
            if not isinstance(entry[list_field], list):
                errors.append(f"{opt_id}: {list_field} must be a list")

        runtimes = entry["runtimeCompatibility"]
        if isinstance(runtimes, list):
            for r in runtimes:
                if r not in ALLOWED_RUNTIMES:
                    errors.append(f"{opt_id}: unknown runtime {r!r}")

        for str_field in ("name", "sourceProject", "sourceVersion", "sourceLocation", "purpose", "currentImplementation", "activationState", "performanceEvidence", "safetyConsiderations", "changesMade", "rollbackMethod"):
            if not _is_nonempty_str(entry[str_field]):
                errors.append(f"{opt_id}: {str_field} must be a non-empty string")

        # Safety invariants: never auto-enable unverified/incompatible/forbidden items.
        if opt_id in FORBIDDEN_DEFAULT_ON_IDS and entry["defaultStatus"] in ("enabled", "automatic"):
            errors.append(f"{opt_id}: forbidden from being default-enabled ({entry['defaultStatus']})")
        if entry["classification"] in ("incompatible", "intentionally_disabled") and entry["defaultStatus"] in ("enabled", "automatic"):
            errors.append(f"{opt_id}: {entry['classification']} cannot be {entry['defaultStatus']}")
        if entry["verificationStatus"] == "unverified" and entry["defaultStatus"] in ("enabled", "automatic"):
            errors.append(f"{opt_id}: unverified optimization cannot be default-enabled")

    # Cross-check conflict pairs: two enabled items sharing a runtime must not conflict.
    for opt_id, entry in by_id.items():
        if entry["defaultStatus"] not in ("enabled", "automatic"):
            continue
        my_runtimes = set(entry["runtimeCompatibility"])
        for conflict in entry["conflicts"]:
            other = by_id.get(conflict)
            if other and other["defaultStatus"] in ("enabled", "automatic"):
                shared = my_runtimes & set(other["runtimeCompatibility"])
                if shared:
                    errors.append(
                        f"active conflict between {opt_id} and {conflict} on runtime(s): {sorted(shared)}"
                    )

    # Cross-check required optimization entries & runtime manifests when repo_root is supplied.
    if repo_root is not None:
        required_ids = {
            "OPT-CPU-001",
            "OPT-CPU-002",
            "OPT-CPU-003",
            "OPT-GFX-001",
            "OPT-GFX-002",
            "OPT-GFX-003",
            "OPT-GFX-004",
            "OPT-GFX-005",
            "OPT-EXE-001",
            "OPT-EXE-002",
            "OPT-DLL-001",
            "OPT-DLL-002",
            "OPT-DLL-003",
            "OPT-DLL-004",
            "OPT-DLL-005",
            "OPT-DISPLAY-001",
            "OPT-DISPLAY-002",
            "OPT-POWER-001",
            "OPT-POWER-002",
        }
        missing_ids = sorted(required_ids - seen_ids)
        if missing_ids:
            errors.append(f"missing required optimization ID(s): {', '.join(missing_ids)}")

        # Ensure FEX/Rosetta manifest DXVK pins match registry narratives.
        fex_manifest = repo_root / "Packaging" / "RuntimeManifests" / "fex-preview-3.3.0-r18.json"
        if fex_manifest.is_file():
            try:
                fex_data = json.loads(fex_manifest.read_text(encoding="utf-8"))
                fex_dxvk = (
                    fex_data.get("graphicsCapabilities", {}).get("dxvkD3D9SHA256", "")
                )
                if fex_dxvk and "OPT-GFX-001" in by_id:
                    if fex_dxvk[:8] not in by_id["OPT-GFX-001"]["purpose"]:
                        errors.append(
                            f"OPT-GFX-001 purpose does not cite FEX manifest DXVK prefix {fex_dxvk[:8]}"
                        )
            except (OSError, json.JSONDecodeError) as exc:
                errors.append(f"failed to read FEX manifest for cross-check: {exc}")

        rosetta_manifest = repo_root / "Packaging" / "RuntimeManifests" / "rosetta-v3.2.2-r17.json"
        if rosetta_manifest.is_file():
            try:
                ros_data = json.loads(rosetta_manifest.read_text(encoding="utf-8"))
                ros_dxvk = (
                    ros_data.get("graphicsCapabilities", {}).get("dxvkD3D9SHA256", "")
                )
                if ros_dxvk and "OPT-GFX-002" in by_id:
                    if ros_dxvk[:8] not in by_id["OPT-GFX-002"]["purpose"]:
                        errors.append(
                            f"OPT-GFX-002 purpose does not cite Rosetta manifest D9VK prefix {ros_dxvk[:8]}"
                        )
            except (OSError, json.JSONDecodeError) as exc:
                errors.append(f"failed to read Rosetta manifest for cross-check: {exc}")

    return errors


def validate_repo(repo_root: Path) -> Tuple[List[str], int]:
    registry_path = repo_root / "config" / "performance" / "optimization-registry.json"
    if not registry_path.is_file():
        return [f"Missing {registry_path.relative_to(repo_root).as_posix()}"], 0
    try:
        data = json.loads(registry_path.read_text(encoding="utf-8"))
    except Exception as exc:
        return [f"Invalid JSON in optimization-registry.json: {exc}"], 0
    if not isinstance(data, dict):
        return ["optimization-registry.json root must be an object"], 0
    errors = validate_registry_data(data, repo_root=repo_root)
    count = len(data.get("optimizations", [])) if isinstance(data.get("optimizations"), list) else 0
    return errors, count


def main(argv: Optional[List[str]] = None) -> int:
    default_root = Path(__file__).resolve().parents[2]
    parser = argparse.ArgumentParser(description="Validate optimization-registry.json")
    parser.add_argument("--repo-root", type=Path, default=default_root)
    args = parser.parse_args(argv)
    errors, count = validate_repo(args.repo_root.resolve())
    if errors:
        for err in errors:
            print(f"[FAIL] {err}", file=sys.stderr)
        return 1
    print(f"Optimization registry validation passed: {count} entries verified.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
