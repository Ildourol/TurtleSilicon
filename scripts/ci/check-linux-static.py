#!/usr/bin/env python3
"""Platform-independent static checks for Tortoise WoW (Ildourol/TurtleSilicon).

Runs on Linux, Windows, and macOS using Python 3.9+ stdlib only (optional PyYAML
is used for deeper workflow parsing when installed).
"""

from __future__ import annotations

import argparse
import json
import plistlib
import re
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

try:
    import yaml  # type: ignore
except ImportError:
    yaml = None  # type: ignore


SHA256_RE = re.compile(r"^[0-9a-f]{64}$")
UPSTREAM_ENDPOINT_RE = re.compile(
    r"wowsilicon\.github\.io|telemetry\.wowsilicon\.workers\.dev"
)
LEGACY_VERSION_RE = re.compile(r"BurningSilicon|WrathSilicon|2\.4\.3|3\.3\.5")
EXPECTED_BASH_SHEBANG = "#!/usr/bin/env bash"
MIN_SWIFT_TEST_FILES = 34

# Build banned literals dynamically so this checker itself does not carry raw
# personal-path or token prefixes while still scanning every file under
# scripts/ci/ and .github/workflows/.
_UNIX_HOME_PREFIX = "/" + "Users" + "/"
_WIN_HOME_SINGLE = "C:" + "\\" + "Users" + "\\"
_WIN_HOME_ESCAPED = "C:" + "\\\\" + "Users" + "\\\\"
_TOK_GHP = "gh" + "p_"
_TOK_GHO = "gh" + "o_"
_TOK_GHS = "gh" + "s_"
_TOK_GHU = "gh" + "u_"
_TOK_PAT = "github" + "_pat_"
_TOK_AWS = "AK" + "IA"

PERSONAL_PATH_RE = re.compile(
    re.escape(_UNIX_HOME_PREFIX)
    + "|"
    + re.escape(_WIN_HOME_ESCAPED)
    + "|"
    + re.escape(_WIN_HOME_SINGLE)
)
TOKEN_PATTERN_RE = re.compile(
    r"(?:"
    + re.escape(_TOK_GHP)
    + "|"
    + re.escape(_TOK_GHO)
    + "|"
    + re.escape(_TOK_GHS)
    + "|"
    + re.escape(_TOK_GHU)
    + "|"
    + re.escape(_TOK_PAT)
    + "|"
    + re.escape(_TOK_AWS)
    + r")[A-Za-z0-9_]*"
)


class CheckReport:
    def __init__(self, repo_root: Path) -> None:
        self.repo_root = repo_root
        self.checks: List[Dict[str, Any]] = []
        self.errors: List[str] = []
        self.warnings: List[str] = []
        self.notices: List[str] = []

    def add_ok(self, check_id: str, message: str) -> None:
        self.checks.append({"id": check_id, "status": "ok", "message": message})

    def add_notice(self, check_id: str, message: str) -> None:
        self.notices.append(f"[{check_id}] {message}")
        self.checks.append({"id": check_id, "status": "notice", "message": message})

    def add_warning(self, check_id: str, message: str) -> None:
        self.warnings.append(f"[{check_id}] {message}")
        self.checks.append({"id": check_id, "status": "warn", "message": message})

    def add_error(self, check_id: str, message: str) -> None:
        self.errors.append(f"[{check_id}] {message}")
        self.checks.append({"id": check_id, "status": "fail", "message": message})

    def to_dict(self) -> Dict[str, Any]:
        return {
            "repoRoot": str(self.repo_root),
            "ok": len(self.errors) == 0,
            "errorCount": len(self.errors),
            "warningCount": len(self.warnings),
            "noticeCount": len(self.notices),
            "pyyamlAvailable": yaml is not None,
            "checks": self.checks,
            "errors": self.errors,
            "warnings": self.warnings,
            "notices": self.notices,
        }


def _read_text_if_text(path: Path) -> Optional[str]:
    try:
        data = path.read_bytes()
    except OSError:
        return None
    if b"\x00" in data:
        return None
    return data.decode("utf-8", errors="ignore")


def _iter_files(root: Path, targets: List[str]) -> List[Path]:
    out: List[Path] = []
    for rel in targets:
        target = root / rel
        if not target.exists():
            continue
        if target.is_file():
            out.append(target)
        else:
            out.extend(sorted(p for p in target.rglob("*") if p.is_file()))
    return out


def _rel(root: Path, path: Path) -> str:
    try:
        return path.relative_to(root).as_posix()
    except ValueError:
        return path.as_posix()


def check_info_plist(root: Path, report: CheckReport) -> None:
    cid = "info-plist"
    path = root / "Packaging" / "Info.plist"
    if not path.is_file():
        report.add_error(cid, "Missing Packaging/Info.plist")
        return
    try:
        plist = plistlib.loads(path.read_bytes())
    except Exception as exc:
        report.add_error(cid, f"Failed to parse Packaging/Info.plist: {exc}")
        return

    expected = {
        "CFBundleDisplayName": "Tortoise WoW",
        "CFBundleName": "Tortoise WoW",
        "CFBundleIdentifier": "com.tortoisesilicon.mod",
        "SUEnableAutomaticChecks": False,
        "SUFeedURL": "",
        "SUPublicEDKey": "",
    }
    failures: List[str] = []
    for key, want in expected.items():
        if key not in plist:
            failures.append(f"missing key {key}")
            continue
        got = plist[key]
        if isinstance(want, bool):
            if got is not want:
                failures.append(f"{key}={got!r} (expected {want!r})")
        elif got != want:
            failures.append(f"{key}={got!r} (expected {want!r})")

    if failures:
        report.add_error(cid, "Info.plist isolation check failed: " + "; ".join(failures))
    else:
        report.add_ok(
            cid,
            "Packaging/Info.plist identity and disabled Sparkle verified",
        )


def check_upstream_endpoints(root: Path, report: CheckReport) -> None:
    cid = "upstream-endpoints"
    hits: List[str] = []
    for path in _iter_files(root, ["Sources", "Packaging", "Project.swift"]):
        text = _read_text_if_text(path)
        if text is None:
            continue
        for lineno, line in enumerate(text.splitlines(), 1):
            if UPSTREAM_ENDPOINT_RE.search(line):
                hits.append(f"{_rel(root, path)}:{lineno}")
    if hits:
        report.add_error(
            cid,
            "Active upstream endpoint reference(s) found: " + ", ".join(hits[:10]),
        )
    else:
        report.add_ok(cid, "No active upstream endpoints in Sources/, Packaging/, Project.swift")


def check_legacy_versions(root: Path, report: CheckReport) -> None:
    cid = "legacy-versions"
    hits: List[str] = []
    for path in _iter_files(root, ["Sources"]):
        text = _read_text_if_text(path)
        if text is None:
            continue
        for lineno, line in enumerate(text.splitlines(), 1):
            if LEGACY_VERSION_RE.search(line):
                hits.append(f"{_rel(root, path)}:{lineno}")
    if hits:
        report.add_error(
            cid,
            "Re-introduced legacy client reference(s) in Sources/: " + ", ".join(hits[:10]),
        )
    else:
        report.add_ok(cid, "No removed BurningSilicon/WrathSilicon/2.4.3/3.3.5 references in Sources/")


def _load_json_dict(path: Path) -> Tuple[Optional[Dict[str, Any]], Optional[str]]:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except Exception as exc:
        return None, f"invalid JSON: {exc}"
    if not isinstance(data, dict):
        return None, "top-level JSON value must be an object"
    return data, None


def _validate_sha256_fields(obj: Any, prefix: str, errors: List[str]) -> None:
    if isinstance(obj, dict):
        for k, v in obj.items():
            key_path = f"{prefix}.{k}" if prefix else k
            if isinstance(v, str) and ("sha256" in k.lower()):
                if not SHA256_RE.match(v):
                    errors.append(f"{key_path} is not a 64-char lowercase hex SHA-256")
            elif isinstance(v, (dict, list)):
                _validate_sha256_fields(v, key_path, errors)
    elif isinstance(obj, list):
        for idx, item in enumerate(obj):
            _validate_sha256_fields(item, f"{prefix}[{idx}]", errors)


def check_lockfiles(
    root: Path, report: CheckReport, allow_missing_optional: bool
) -> None:
    required_locks: List[Tuple[str, List[str]]] = [
        (
            "Packaging/WineRuntime/runtime-lock.json",
            ["schemaVersion", "runtimeRevision", "wine", "mtld3d", "overlays"],
        ),
        (
            "Packaging/WineRuntime/artifact-lock.json",
            ["schemaVersion", "runtimeRevision", "releaseTag", "asset", "sizeBytes", "sha256"],
        ),
        (
            "Packaging/X87Sidecar/x87sidecar-lock.json",
            ["schemaVersion", "version", "asset", "assetSha256", "binarySha256"],
        ),
    ]

    for rel, required_fields in required_locks:
        cid = f"lock:{Path(rel).name}"
        path = root / rel
        if not path.is_file():
            if allow_missing_optional:
                report.add_notice(cid, f"Skipped missing lockfile {rel} (--allow-missing-optional)")
            else:
                report.add_error(cid, f"Missing required lockfile: {rel}")
            continue
        data, err = _load_json_dict(path)
        if err or data is None:
            report.add_error(cid, f"{rel}: {err}")
            continue
        missing = [k for k in required_fields if k not in data]
        field_errors: List[str] = []
        if missing:
            field_errors.append(f"missing field(s): {', '.join(missing)}")
        _validate_sha256_fields(data, "", field_errors)
        if field_errors:
            report.add_error(cid, f"{rel}: " + "; ".join(field_errors))
        else:
            report.add_ok(cid, f"{rel} JSON and required fields valid")

    preview_rel = "Packaging/WineRuntime/preview-runtime-lock.json"
    preview_cid = "lock:preview-runtime-lock.json"
    preview_path = root / preview_rel
    if not preview_path.is_file():
        report.add_notice(
            preview_cid,
            f"{preview_rel} not present yet (will be validated when created)",
        )
    else:
        data, err = _load_json_dict(preview_path)
        if err or data is None:
            report.add_error(preview_cid, f"{preview_rel}: {err}")
        else:
            field_errors = []
            for req in ("schemaVersion", "channel", "sizeBytes", "sha256", "runtimeArch", "macOSMinimumVersion", "dllResources"):
                if req not in data:
                    field_errors.append(f"missing required key '{req}'")
            dlls = data.get("dllResources")
            if dlls is not None and (not isinstance(dlls, (list, dict)) or len(dlls) == 0):
                field_errors.append("'dllResources' must be a non-empty list or object")
            _validate_sha256_fields(data, "", field_errors)
            if field_errors:
                report.add_error(preview_cid, f"{preview_rel}: " + "; ".join(field_errors))
            else:
                report.add_ok(preview_cid, f"{preview_rel} JSON valid")


def check_swift_package(
    root: Path, report: CheckReport, allow_missing_optional: bool
) -> None:
    resolved_cid = "package-resolved"
    resolved_path = root / "Package.resolved"
    if not resolved_path.is_file():
        if allow_missing_optional:
            report.add_notice(resolved_cid, "Missing Package.resolved (--allow-missing-optional)")
        else:
            report.add_error(resolved_cid, "Missing Package.resolved")
    else:
        data, err = _load_json_dict(resolved_path)
        if err or data is None:
            report.add_error(resolved_cid, f"Package.resolved: {err}")
        else:
            pins = data.get("pins")
            if not isinstance(pins, list):
                report.add_error(resolved_cid, "Package.resolved missing 'pins' list")
            else:
                sparkle_pins = [
                    p
                    for p in pins
                    if isinstance(p, dict)
                    and str(p.get("identity", "")).lower() == "sparkle"
                ]
                if not sparkle_pins:
                    report.add_error(resolved_cid, "Package.resolved missing pinned Sparkle entry")
                else:
                    state = sparkle_pins[0].get("state", {})
                    if not isinstance(state, dict) or not (
                        state.get("revision") or state.get("version")
                    ):
                        report.add_error(
                            resolved_cid,
                            "Package.resolved Sparkle pin missing revision/version",
                        )
                    else:
                        report.add_ok(
                            resolved_cid,
                            f"Package.resolved Sparkle pin valid ({state.get('version', state.get('revision'))})",
                        )

    swift_cid = "package-swift"
    swift_path = root / "Package.swift"
    if not swift_path.is_file():
        if allow_missing_optional:
            report.add_notice(swift_cid, "Missing Package.swift (--allow-missing-optional)")
        else:
            report.add_error(swift_cid, "Missing Package.swift")
    else:
        text = swift_path.read_text(encoding="utf-8")
        missing_parts: List[str] = []
        if "swift-tools-version: 6.0" not in text:
            missing_parts.append("swift-tools-version: 6.0")
        if ".macOS(.v14)" not in text:
            missing_parts.append(".macOS(.v14)")
        if missing_parts:
            report.add_error(
                swift_cid,
                "Package.swift missing required declaration(s): " + ", ".join(missing_parts),
            )
        else:
            report.add_ok(swift_cid, "Package.swift contains swift-tools-version: 6.0 and .macOS(.v14)")


def _strip_yaml_comment(line: str) -> str:
    in_single = False
    in_double = False
    i = 0
    while i < len(line):
        ch = line[i]
        if ch == "'" and not in_double:
            if in_single and i + 1 < len(line) and line[i + 1] == "'":
                i += 2
                continue
            in_single = not in_single
        elif ch == '"' and not in_single:
            if i > 0 and line[i - 1] == "\\":
                i += 1
                continue
            in_double = not in_double
        elif ch == "#" and not in_single and not in_double:
            if i == 0 or line[i - 1].isspace():
                return line[:i]
        i += 1
    return line


def _check_balanced_quotes(lines: List[str]) -> List[str]:
    issues: List[str] = []
    block_indent: Optional[int] = None
    for lineno, raw in enumerate(lines, 1):
        stripped = raw.strip()
        if not stripped or stripped.startswith("#"):
            continue
        indent = len(raw) - len(raw.lstrip(" "))
        if block_indent is not None:
            if indent > block_indent:
                continue
            block_indent = None
        code = _strip_yaml_comment(raw).rstrip()
        if not code.strip():
            continue
        if re.search(r":\s*[|>][+-]?\d*\s*$", code):
            block_indent = indent
            continue
        # Only inspect key/value lines outside block scalars.
        in_single = False
        in_double = False
        i = 0
        while i < len(code):
            ch = code[i]
            if ch == "'" and not in_double:
                if in_single and i + 1 < len(code) and code[i + 1] == "'":
                    i += 2
                    continue
                in_single = not in_single
            elif ch == '"' and not in_single:
                if i > 0 and code[i - 1] == "\\":
                    i += 1
                    continue
                in_double = not in_double
            i += 1
        if in_single or in_double:
            issues.append(f"unbalanced quote on line {lineno}")
    return issues


def check_release_workflow(root: Path, report: CheckReport) -> None:
    cid = "workflow:release.yml"
    path = root / ".github" / "workflows" / "release.yml"
    if not path.is_file():
        report.add_error(cid, "Missing .github/workflows/release.yml")
        return
    text = path.read_text(encoding="utf-8")
    lines = text.splitlines()
    issues: List[str] = []

    non_comment = [_strip_yaml_comment(line) for line in lines]

    if any(re.search(r"\bcontents\s*:\s*write\b", line) for line in non_comment):
        issues.append("contains forbidden 'contents: write' permission")

    if not any(re.search(r"\bexit\s+1\b", line) for line in non_comment):
        issues.append("missing 'exit 1' guard")

    # Detect push/tags triggers and forbidden upstream checkout via PyYAML when
    # installed, and always cross-check with line-level inspection.
    if yaml is not None:
        try:
            doc = yaml.safe_load(text)
            if not isinstance(doc, dict):
                issues.append("YAML root is not a mapping")
            else:
                on_block = doc.get("on", doc.get(True))
                if isinstance(on_block, str) and on_block in ("push", "tags"):
                    issues.append(f"forbidden trigger '{on_block}'")
                elif isinstance(on_block, list) and any(
                    t in ("push", "tags") for t in on_block
                ):
                    issues.append("forbidden 'push' or 'tags' trigger in 'on:' list")
                elif isinstance(on_block, dict):
                    if "push" in on_block:
                        issues.append("forbidden 'push:' trigger")
                    if "tags" in on_block:
                        issues.append("forbidden 'tags:' trigger")
                    for val in on_block.values():
                        if isinstance(val, dict) and "tags" in val:
                            issues.append("forbidden 'tags:' trigger filter")
                perms = doc.get("permissions")
                if isinstance(perms, dict) and perms.get("contents") == "write":
                    issues.append("permissions.contents is 'write'")
                jobs = doc.get("jobs", {})
                if isinstance(jobs, dict):
                    for job_name, job in jobs.items():
                        if not isinstance(job, dict):
                            continue
                        jperms = job.get("permissions")
                        if isinstance(jperms, dict) and jperms.get("contents") == "write":
                            issues.append(f"job '{job_name}' has permissions.contents=write")
                        for step in job.get("steps", []) or []:
                            if not isinstance(step, dict):
                                continue
                            with_cfg = step.get("with", {}) or {}
                            if isinstance(with_cfg, dict):
                                repo_val = str(with_cfg.get("repository", ""))
                                if "wowsilicon.github.io" in repo_val.lower():
                                    issues.append(
                                        f"step checks out forbidden repository '{repo_val}'"
                                    )
        except Exception as exc:
            issues.append(f"PyYAML parse error: {exc}")

    # Fallback / defense-in-depth text scan (works even without PyYAML).
    in_on_block = False
    for line in non_comment:
        stripped = line.strip()
        if not stripped:
            continue
        indent = len(line) - len(line.lstrip(" "))
        if indent == 0:
            in_on_block = bool(re.match(r"^on\s*:", stripped))
            if re.match(r"^on\s*:\s*(push|tags|\[\s*(push|tags))", stripped):
                if "forbidden trigger" not in " ".join(issues):
                    issues.append("forbidden 'push'/'tags' trigger")
            continue
        if in_on_block:
            if re.match(r"^push\s*:", stripped) or re.match(r"^-\s*push\b", stripped):
                if "push" not in " ".join(issues):
                    issues.append("forbidden 'push:' trigger")
            if re.match(r"^tags\s*:", stripped) or re.match(r"^-\s*tags\b", stripped):
                if "tags" not in " ".join(issues):
                    issues.append("forbidden 'tags:' trigger")
        if re.search(
            r"\brepository\s*:\s*['\"]?WoWSilicon/wowsilicon\.github\.io",
            stripped,
            re.IGNORECASE,
        ):
            if "checks out forbidden repository" not in " ".join(issues):
                issues.append("checks out forbidden WoWSilicon/wowsilicon.github.io repository")

    if issues:
        report.add_error(cid, "release.yml disabled-state violation: " + "; ".join(issues))
    else:
        report.add_ok(cid, ".github/workflows/release.yml remains safely disabled")


def check_ci_macos_workflow(
    root: Path, report: CheckReport, allow_missing_optional: bool
) -> None:
    cid = "workflow:ci-macos.yml"
    path = root / ".github" / "workflows" / "ci-macos.yml"
    if not path.is_file():
        if allow_missing_optional:
            report.add_notice(cid, "Missing .github/workflows/ci-macos.yml (--allow-missing-optional)")
        else:
            report.add_error(cid, "Missing .github/workflows/ci-macos.yml")
        return

    text = path.read_text(encoding="utf-8")
    lines = text.splitlines()
    issues: List[str] = []

    tab_lines = [str(i) for i, line in enumerate(lines, 1) if "\t" in line]
    if tab_lines:
        issues.append(f"contains tab character(s) on line(s): {', '.join(tab_lines[:10])}")

    non_comment = [_strip_yaml_comment(line) for line in lines]
    if any(re.search(r"\bcontents\s*:\s*write\b", line) for line in non_comment):
        issues.append("contains forbidden 'contents: write'")

    if not re.search(r"^\s*permissions\s*:", "\n".join(non_comment), re.MULTILINE):
        issues.append("missing 'permissions:' block")
    if not re.search(r"\bcontents\s*:\s*read\b", "\n".join(non_comment)):
        issues.append("missing 'contents: read' permission")

    if TOKEN_PATTERN_RE.search(text):
        issues.append("contains potential hardcoded token pattern")
    if "PRIVATE KEY-----" in text:
        issues.append("contains potential private key material")

    quote_issues = _check_balanced_quotes(lines)
    if quote_issues:
        issues.extend(quote_issues[:5])

    if yaml is not None:
        try:
            doc = yaml.safe_load(text)
            if not isinstance(doc, dict):
                issues.append("YAML root is not a mapping")
            else:
                perms = doc.get("permissions")
                if not isinstance(perms, dict) or perms.get("contents") != "read":
                    issues.append("top-level permissions.contents must be 'read'")
                if isinstance(perms, dict) and any(v == "write" for v in perms.values()):
                    issues.append("top-level permissions contains write scope")
                jobs = doc.get("jobs", {})
                if isinstance(jobs, dict):
                    for job_name, job in jobs.items():
                        if not isinstance(job, dict):
                            continue
                        jperms = job.get("permissions")
                        if isinstance(jperms, dict) and jperms.get("contents") == "write":
                            issues.append(f"job '{job_name}' grants contents: write")
        except Exception as exc:
            issues.append(f"PyYAML parse error: {exc}")
    else:
        report.add_notice(cid, "PyYAML not installed; ran stdlib workflow checks only")

    if issues:
        report.add_error(cid, "ci-macos.yml check failed: " + "; ".join(issues))
    else:
        parser_note = " (PyYAML parsed)" if yaml is not None else " (stdlib check)"
        report.add_ok(cid, f".github/workflows/ci-macos.yml structure OK{parser_note}")


def check_shell_scripts(root: Path, report: CheckReport) -> None:
    ci_dir = root / "scripts" / "ci"
    ci_scripts = sorted(ci_dir.glob("*.sh")) if ci_dir.is_dir() else []
    if not ci_scripts:
        report.add_notice("shell:scripts/ci", "No scripts/ci/*.sh files present yet")
    else:
        for script in ci_scripts:
            cid = f"shell:{_rel(root, script)}"
            raw = script.read_bytes()
            issues: List[str] = []
            if b"\r\n" in raw or b"\r" in raw:
                issues.append("contains CRLF/CR line endings (must be LF)")
            first_line = raw.splitlines()[0].decode("utf-8", errors="replace") if raw else ""
            if first_line != EXPECTED_BASH_SHEBANG:
                issues.append(f"invalid shebang {first_line!r} (expected {EXPECTED_BASH_SHEBANG!r})")
            if issues:
                report.add_error(cid, "; ".join(issues))
            else:
                report.add_ok(cid, f"{_rel(root, script)} shebang and LF OK")

    wr_dir = root / "tools" / "wine-runtime"
    wr_scripts = sorted(wr_dir.glob("*.sh")) if wr_dir.is_dir() else []
    if not wr_scripts:
        report.add_notice("shell:tools/wine-runtime", "No tools/wine-runtime/*.sh files found")
    else:
        crlf_files: List[str] = []
        bad_shebangs: List[str] = []
        for script in wr_scripts:
            raw = script.read_bytes()
            if b"\r\n" in raw or b"\r" in raw:
                crlf_files.append(_rel(root, script))
            first_line = (
                raw.splitlines()[0].decode("utf-8", errors="replace").rstrip("\r")
                if raw
                else ""
            )
            if first_line != EXPECTED_BASH_SHEBANG:
                bad_shebangs.append(f"{_rel(root, script)} ({first_line!r})")
        if bad_shebangs:
            report.add_error(
                "shell:tools/wine-runtime",
                "Invalid shebang(s): " + ", ".join(bad_shebangs),
            )
        elif crlf_files:
            report.add_warning(
                "shell:tools/wine-runtime",
                f"Legacy CRLF working-tree endings in {len(crlf_files)} file(s) "
                f"(shebangs OK): {', '.join(crlf_files[:5])}"
                + (" ..." if len(crlf_files) > 5 else ""),
            )
        else:
            report.add_ok(
                "shell:tools/wine-runtime",
                f"All {len(wr_scripts)} tools/wine-runtime/*.sh scripts have valid shebang and LF",
            )


def check_sparkle_local_test_script(root: Path, report: CheckReport) -> None:
    cid = "legacy:local_sparkle_update_test.sh"
    path = root / "tools" / "release" / "local_sparkle_update_test.sh"
    if not path.is_file():
        report.add_notice(cid, "tools/release/local_sparkle_update_test.sh not present")
        return
    raw = path.read_bytes()
    first_line = (
        raw.splitlines()[0].decode("utf-8", errors="replace").rstrip("\r")
        if raw
        else ""
    )
    if first_line != EXPECTED_BASH_SHEBANG:
        report.add_warning(
            cid,
            f"Known malformed shebang in untouched legacy script: {first_line!r} "
            f"(expected {EXPECTED_BASH_SHEBANG!r})",
        )
    else:
        report.add_ok(cid, "tools/release/local_sparkle_update_test.sh shebang OK")


def check_swift_test_count(
    root: Path, report: CheckReport, allow_missing_optional: bool
) -> None:
    cid = "swift-tests-count"
    test_dir = root / "Tests" / "WoWSiliconSwiftTests"
    if not test_dir.is_dir():
        if allow_missing_optional:
            report.add_notice(cid, "Tests/WoWSiliconSwiftTests not present (--allow-missing-optional)")
        else:
            report.add_error(cid, "Missing Tests/WoWSiliconSwiftTests directory")
        return
    swift_files = sorted(test_dir.glob("*.swift"))
    count = len(swift_files)
    if count < MIN_SWIFT_TEST_FILES:
        report.add_error(
            cid,
            f"Found only {count} Swift test files in Tests/WoWSiliconSwiftTests/ "
            f"(expected >= {MIN_SWIFT_TEST_FILES})",
        )
    else:
        report.add_ok(
            cid,
            f"Found {count} Swift test files (>= {MIN_SWIFT_TEST_FILES}); "
            "execution requires macOS SDK (not run on Linux/Windows)",
        )


def check_paths_and_secrets(root: Path, report: CheckReport) -> None:
    cid = "paths-and-secrets"
    hits: List[str] = []
    for path in _iter_files(root, ["scripts/ci", ".github/workflows"]):
        text = _read_text_if_text(path)
        if text is None:
            continue
        for lineno, line in enumerate(text.splitlines(), 1):
            if PERSONAL_PATH_RE.search(line):
                hits.append(f"{_rel(root, path)}:{lineno} (personal path)")
            if TOKEN_PATTERN_RE.search(line):
                hits.append(f"{_rel(root, path)}:{lineno} (token pattern)")
    if hits:
        report.add_error(
            cid,
            "Found personal absolute path or token pattern: " + ", ".join(hits[:10]),
        )
    else:
        report.add_ok(
            cid,
            "No personal absolute paths or token patterns in scripts/ci/ and .github/workflows/",
        )


def check_runtime_manifests(root: Path, report: CheckReport) -> None:
    cid = "runtime-manifests"
    manifests_dir = root / "Packaging" / "RuntimeManifests"
    validator = root / "scripts" / "ci" / "validate-runtime-manifests.py"
    if not manifests_dir.is_dir():
        report.add_notice(cid, "Packaging/RuntimeManifests not present")
        return
    if not validator.is_file():
        report.add_error(cid, "Missing scripts/ci/validate-runtime-manifests.py")
        return
    import importlib.util
    spec = importlib.util.spec_from_file_location("validate_runtime_manifests", validator)
    if spec is None or spec.loader is None:
        report.add_error(cid, "Could not load validate-runtime-manifests.py")
        return
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    if hasattr(mod, "validate_repo"):
        errors = mod.validate_repo(root)
        if errors:
            report.add_error(cid, "; ".join(errors[:10]))
        else:
            report.add_ok(cid, "Packaging/RuntimeManifests/*.json validated (no shell exec, pins & conservative minos OK)")
    else:
        import subprocess
        res = subprocess.run(
            [sys.executable, "-B", str(validator), "--repo-root", str(root)],
            capture_output=True, text=True, check=False
        )
        if res.returncode != 0:
            report.add_error(cid, (res.stderr or res.stdout).strip().splitlines()[-1] if (res.stderr or res.stdout).strip() else "validation failed")
        else:
            report.add_ok(cid, "Packaging/RuntimeManifests/*.json validated")


def check_optimization_registry(root: Path, report: CheckReport) -> None:
    cid = "optimization-registry"
    registry_path = root / "config" / "performance" / "optimization-registry.json"
    validator = root / "scripts" / "ci" / "validate-optimization-registry.py"
    if not registry_path.is_file():
        report.add_notice(cid, "config/performance/optimization-registry.json not present")
        return
    if not validator.is_file():
        report.add_error(cid, "Missing scripts/ci/validate-optimization-registry.py")
        return
    import importlib.util
    spec = importlib.util.spec_from_file_location("validate_optimization_registry", validator)
    if spec is None or spec.loader is None:
        report.add_error(cid, "Could not load validate-optimization-registry.py")
        return
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    errors, count = mod.validate_repo(root)
    if errors:
        report.add_error(cid, "; ".join(errors[:10]))
    else:
        report.add_ok(cid, f"config/performance/optimization-registry.json validated ({count} entries)")


def check_makefile_guards(root: Path, report: CheckReport) -> None:
    cid = "makefile-guards"
    makefile_path = root / "Makefile"
    if not makefile_path.is_file():
        report.add_notice(cid, "Makefile not present")
        return
    text = makefile_path.read_text(encoding="utf-8")
    errors: List[str] = []
    if "RUNTIME_CHANNEL ?= lightweight" not in text:
        errors.append("Makefile should default RUNTIME_CHANNEL ?= lightweight")
    appcast_idx = text.find("\nappcast:")
    if appcast_idx != -1:
        snippet = text[appcast_idx : appcast_idx + 260]
        if "exit 1" not in snippet:
            errors.append("Makefile appcast target must abort with exit 1 while publishing is disabled")
    if errors:
        report.add_error(cid, "; ".join(errors))
    else:
        report.add_ok(cid, "Makefile defaults to lightweight and guards disabled appcast target")


def run_checks(repo_root: Path, allow_missing_optional: bool = False) -> CheckReport:
    report = CheckReport(repo_root)
    check_info_plist(repo_root, report)
    check_upstream_endpoints(repo_root, report)
    check_legacy_versions(repo_root, report)
    check_lockfiles(repo_root, report, allow_missing_optional)
    check_runtime_manifests(repo_root, report)
    check_optimization_registry(repo_root, report)
    check_swift_package(repo_root, report, allow_missing_optional)
    check_release_workflow(repo_root, report)
    check_ci_macos_workflow(repo_root, report, allow_missing_optional)
    check_makefile_guards(repo_root, report)
    check_shell_scripts(repo_root, report)
    check_sparkle_local_test_script(repo_root, report)
    check_swift_test_count(repo_root, report, allow_missing_optional)
    check_paths_and_secrets(repo_root, report)
    return report


def main(argv: Optional[List[str]] = None) -> int:
    default_root = Path(__file__).resolve().parents[2]
    parser = argparse.ArgumentParser(
        description="Run platform-independent static CI checks for Tortoise WoW."
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=default_root,
        help="Repository root directory (defaults to two levels above this script).",
    )
    parser.add_argument(
        "--allow-missing-optional",
        action="store_true",
        default=False,
        help="Treat missing non-essential files as notices instead of errors.",
    )
    parser.add_argument(
        "--json-out",
        type=Path,
        default=None,
        help="Optional path to write structured JSON check report.",
    )
    args = parser.parse_args(argv)

    repo_root = args.repo_root.resolve()
    report = run_checks(repo_root, allow_missing_optional=args.allow_missing_optional)

    if args.json_out is not None:
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        args.json_out.write_text(
            json.dumps(report.to_dict(), indent=2) + "\n", encoding="utf-8"
        )

    for entry in report.checks:
        tag = entry["status"].upper()
        print(f"[{tag}] {entry['id']}: {entry['message']}")

    print(
        f"Summary: {len(report.checks)} checks, "
        f"{len(report.errors)} failed, "
        f"{len(report.warnings)} warning(s), "
        f"{len(report.notices)} notice(s)"
    )
    return 1 if report.errors else 0


if __name__ == "__main__":
    sys.exit(main())
