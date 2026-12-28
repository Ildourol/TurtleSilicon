#!/usr/bin/env python3
"""Offline unit tests for config/performance/optimization-registry.json validator."""

from __future__ import annotations

import copy
import importlib.util
import json
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[3]
VALIDATOR_PATH = REPO_ROOT / "scripts" / "ci" / "validate-optimization-registry.py"

spec = importlib.util.spec_from_file_location("validate_optimization_registry", VALIDATOR_PATH)
assert spec is not None and spec.loader is not None
validator = importlib.util.module_from_spec(spec)
spec.loader.exec_module(validator)


def _load_real() -> dict:
    path = REPO_ROOT / "config" / "performance" / "optimization-registry.json"
    return json.loads(path.read_text(encoding="utf-8"))


class OptimizationRegistryTests(unittest.TestCase):
    def test_real_repo_registry_passes(self) -> None:
        errors, count = validator.validate_repo(REPO_ROOT)
        self.assertEqual(errors, [])
        self.assertGreaterEqual(count, 18)

    def test_duplicate_id_rejected(self) -> None:
        data = copy.deepcopy(_load_real())
        data["optimizations"].append(copy.deepcopy(data["optimizations"][0]))
        errors = validator.validate_registry_data(data)
        self.assertTrue(any("duplicate optimization ID" in e for e in errors))

    def test_bad_commit_sha_rejected(self) -> None:
        data = copy.deepcopy(_load_real())
        data["optimizations"][0]["sourceCommit"] = "abc123"
        errors = validator.validate_registry_data(data)
        self.assertTrue(any("sourceCommit" in e for e in errors))

    def test_unverified_default_enabled_rejected(self) -> None:
        data = copy.deepcopy(_load_real())
        target = next(e for e in data["optimizations"] if e["id"] == "OPT-CPU-006")
        target["defaultStatus"] = "enabled"
        errors = validator.validate_registry_data(data)
        self.assertTrue(any("forbidden" in e or "unverified" in e for e in errors))

    def test_vanilla_helpers_default_enabled_rejected(self) -> None:
        data = copy.deepcopy(_load_real())
        target = next(e for e in data["optimizations"] if e["id"] == "OPT-DLL-004")
        target["defaultStatus"] = "enabled"
        target["classification"] = "preserved_and_active"
        target["verificationStatus"] = "source_verified"
        errors = validator.validate_registry_data(data)
        self.assertTrue(any("OPT-DLL-004" in e for e in errors))

    def test_wow_turbo_default_enabled_rejected(self) -> None:
        data = copy.deepcopy(_load_real())
        target = next(e for e in data["optimizations"] if e["id"] == "OPT-DLL-005")
        target["defaultStatus"] = "enabled"
        target["classification"] = "preserved_and_active"
        target["verificationStatus"] = "source_verified"
        errors = validator.validate_registry_data(data)
        self.assertTrue(any("OPT-DLL-005" in e for e in errors))

    def test_active_conflict_on_shared_runtime_rejected(self) -> None:
        data = copy.deepcopy(_load_real())
        for e in data["optimizations"]:
            if e["id"] == "OPT-CPU-001":
                e["defaultStatus"] = "enabled"
        errors = validator.validate_registry_data(data)
        self.assertTrue(any("active conflict" in e for e in errors))

    def test_manifest_dxvk_pin_cross_check_catches_drift(self) -> None:
        data = copy.deepcopy(_load_real())
        fex_entry = next(e for e in data["optimizations"] if e["id"] == "OPT-GFX-001")
        fex_entry["purpose"] = "Wrong DXVK hash 00000000"
        errors = validator.validate_registry_data(data, repo_root=REPO_ROOT)
        self.assertTrue(any("OPT-GFX-001" in e for e in errors))

    def test_incompatible_entry_cannot_be_enabled(self) -> None:
        data = copy.deepcopy(_load_real())
        exe = next(e for e in data["optimizations"] if e["id"] == "OPT-EXE-003")
        exe["defaultStatus"] = "enabled"
        errors = validator.validate_registry_data(data)
        self.assertTrue(any("OPT-EXE-003" in e for e in errors))

    def test_invalid_id_format_rejected(self) -> None:
        data = copy.deepcopy(_load_real())
        data["optimizations"][0]["id"] = "BAD-1"
        errors = validator.validate_registry_data(data)
        self.assertTrue(any("invalid format" in e for e in errors))

    def test_no_fake_zero_padded_shas_in_real_registry(self) -> None:
        data = _load_real()
        for entry in data["optimizations"]:
            self.assertNotIn("00000000000000000000", entry["sourceCommit"])


if __name__ == "__main__":
    unittest.main()
