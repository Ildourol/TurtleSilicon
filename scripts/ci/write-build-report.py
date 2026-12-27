#!/usr/bin/env python3
"""Generate Markdown and JSON CI build reports for Tortoise WoW.

Python 3.9+ standard library only. Missing metrics are explicitly recorded as
"not measured / unavailable" and are never fabricated.
"""

from __future__ import annotations

import argparse
import json
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

NA = "not measured / unavailable"

CANONICAL_STAGES: List[Tuple[str, str]] = [
    ("compile", "Swift compile (`swift build`)"),
    ("test", "Unit tests (`swift test`)"),
    ("mingw-w64", "Audio helper toolchain (`mingw-w64`)"),
    ("runtime-restore", "Wine runtime restore & verify"),
    ("packaging", "App bundle & DMG packaging"),
    ("verification", "DMG mount & content verification"),
    ("upload", "Artifact upload"),
]

STAGE_ALIASES: Dict[str, str] = {
    "build": "compile",
    "swift-build": "compile",
    "swift_build": "compile",
    "swift-test": "test",
    "swift_test": "test",
    "tests": "test",
    "mingw": "mingw-w64",
    "mingw_w64": "mingw-w64",
    "runtime": "runtime-restore",
    "runtime_restore": "runtime-restore",
    "package": "packaging",
    "dmg-build": "packaging",
    "dmg_build": "packaging",
    "package-dmg": "packaging",
    "verify": "verification",
    "dmg-verify": "verification",
    "dmg_verify": "verification",
    "artifact-upload": "upload",
    "artifact_upload": "upload",
}


def format_duration(seconds: Optional[float]) -> str:
    if seconds is None:
        return NA
    if seconds < 0:
        return NA
    total = int(round(seconds))
    mins, secs = divmod(total, 60)
    hours, mins = divmod(mins, 60)
    if hours > 0:
        return f"{hours}h {mins}m {secs}s ({seconds:.1f}s)"
    if mins > 0:
        return f"{mins}m {secs}s ({seconds:.1f}s)"
    return f"{seconds:.1f}s"


def format_bytes(size_bytes: Optional[int]) -> str:
    if size_bytes is None or size_bytes < 0:
        return NA
    mib = size_bytes / (1024 * 1024)
    return f"{size_bytes:,} B ({mib:.2f} MiB)"


def _parse_float(value: Any) -> Optional[float]:
    if value is None or isinstance(value, bool):
        return None
    if isinstance(value, (int, float)):
        return float(value)
    text = str(value).strip()
    if not text:
        return None
    try:
        return float(text)
    except ValueError:
        return None


def _parse_int(value: Any) -> Optional[int]:
    if value is None or isinstance(value, bool):
        return None
    if isinstance(value, int):
        return value
    text = str(value).strip()
    if not text:
        return None
    try:
        return int(float(text))
    except ValueError:
        return None


def _canonical_stage(raw_name: str) -> str:
    key = raw_name.strip().lower().replace(" ", "-")
    return STAGE_ALIASES.get(key, key)


def load_json_file(path: Optional[str]) -> Optional[Dict[str, Any]]:
    if not path:
        return None
    p = Path(path)
    if not p.is_file():
        return None
    try:
        data = json.loads(p.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else None
    except (OSError, json.JSONDecodeError):
        return None


def record_stage(
    stages: Dict[str, Dict[str, Any]],
    raw_name: str,
    seconds: Optional[float],
    status: Optional[str] = None,
    detail: Optional[str] = None,
) -> None:
    key = _canonical_stage(raw_name)
    entry = stages.setdefault(key, {"seconds": None, "status": None, "detail": None})
    if seconds is not None:
        entry["seconds"] = seconds
    if status:
        entry["status"] = str(status)
    if detail:
        entry["detail"] = str(detail)


def load_timings(timings_dir: Optional[str]) -> Tuple[Dict[str, Dict[str, Any]], List[str]]:
    stages: Dict[str, Dict[str, Any]] = {}
    notes: List[str] = []
    if not timings_dir:
        return stages, notes
    root = Path(timings_dir)
    if not root.is_dir():
        notes.append(f"Timings directory not found: {timings_dir}")
        return stages, notes

    for path in sorted(root.iterdir()):
        if not path.is_file():
            continue
        if path.suffix == ".json":
            data = load_json_file(str(path))
            if data is None:
                notes.append(f"Could not parse timing JSON: {path.name}")
                continue
            # Support single-stage record {"stage": ..., "seconds": ..., "status": ...}
            if "stage" in data:
                secs = (
                    _parse_float(data.get("seconds"))
                    if "seconds" in data
                    else _parse_float(
                        data.get("duration_seconds", data.get("elapsed_seconds"))
                    )
                )
                record_stage(
                    stages,
                    str(data["stage"]),
                    secs,
                    data.get("status"),
                    data.get("detail"),
                )
            # Support multi-stage metrics emitted as a list (e.g. package-dmg.sh)
            elif isinstance(data.get("stages"), list):
                for item in data["stages"]:
                    if not isinstance(item, dict) or "stage" not in item:
                        continue
                    dur_ms = _parse_float(item.get("durationMs"))
                    secs = (
                        round(dur_ms / 1000.0, 3)
                        if dur_ms is not None
                        else _parse_float(
                            item.get(
                                "seconds",
                                item.get(
                                    "duration_seconds", item.get("elapsed_seconds")
                                ),
                            )
                        )
                    )
                    st_raw = str(item["stage"])
                    st_key = "verification" if st_raw == "verify-mounted-dmg" else st_raw
                    record_stage(stages, st_key, secs, item.get("status"), item.get("detail"))
            # Support multi-stage metrics dicts emitted by restore/package scripts.
            elif isinstance(data.get("stages"), dict):
                for st_name, st_val in data["stages"].items():
                    if isinstance(st_val, dict):
                        secs = _parse_float(
                            st_val.get(
                                "seconds",
                                st_val.get(
                                    "duration_seconds", st_val.get("elapsed_seconds")
                                ),
                            )
                        )
                        record_stage(
                            stages,
                            str(st_name),
                            secs,
                            st_val.get("status"),
                            st_val.get("detail"),
                        )
                    else:
                        record_stage(stages, str(st_name), _parse_float(st_val))
            else:
                # Extract known numeric timing fields from arbitrary metrics JSON.
                is_runtime_metrics = "archiveSha256" in data or "downloadSeconds" in data
                field_map = {
                    "download_seconds": "runtime-download",
                    "downloadSeconds": "runtime-download",
                    "extract_seconds": "runtime-extract",
                    "extractSeconds": "runtime-extract",
                    "promoteSeconds": "runtime-promote",
                    "verify_seconds": "runtime-verify" if is_runtime_metrics else "verification",
                    "verifySeconds": "runtime-verify" if is_runtime_metrics else "verification",
                    "dmg_verify_seconds": "verification",
                    "package_seconds": "packaging",
                    "dmg_build_seconds": "packaging",
                    "bundle_seconds": "bundle-staging",
                    "total_seconds": path.stem.replace("-metrics", ""),
                    "totalSeconds": path.stem.replace("-metrics", ""),
                }
                for field, target_stage in field_map.items():
                    if field in data:
                        record_stage(stages, target_stage, _parse_float(data.get(field)))
        elif path.suffix == ".seconds":
            try:
                secs = _parse_float(path.read_text(encoding="utf-8").strip())
                record_stage(stages, path.stem, secs)
            except OSError:
                notes.append(f"Could not read timing file: {path.name}")
        elif path.suffix in (".tsv", ".txt"):
            try:
                for line in path.read_text(encoding="utf-8").splitlines():
                    stripped = line.strip()
                    if not stripped or stripped.startswith("#"):
                        continue
                    if "\t" in stripped:
                        parts = stripped.split("\t")
                        name = parts[0]
                        secs = _parse_float(parts[1]) if len(parts) > 1 else None
                        status = parts[2] if len(parts) > 2 else None
                        record_stage(stages, name, secs, status)
                    elif "=" in stripped:
                        name, val = stripped.split("=", 1)
                        record_stage(stages, name, _parse_float(val))
            except OSError:
                notes.append(f"Could not read timing file: {path.name}")

    return stages, notes


def extract_artifact_info(manifest: Optional[Dict[str, Any]]) -> Dict[str, Any]:
    if not manifest:
        return {
            "present": False,
            "name": NA,
            "size_bytes": None,
            "sha256": NA,
            "runtime_channel": NA,
            "min_macos": NA,
            "arch": NA,
            "codesign_identity": NA,
            "app_version": NA,
        }

    artifact = manifest.get("artifact") if isinstance(manifest.get("artifact"), dict) else {}
    dmg_path = (
        manifest.get("dmgFilename")
        or manifest.get("dmg_path")
        or manifest.get("dmgPath")
        or artifact.get("path")
        or artifact.get("filename")
        or manifest.get("dmg_name")
        or manifest.get("filename")
    )
    dmg_name = Path(str(dmg_path)).name if dmg_path else NA
    size_bytes = _parse_int(
        manifest.get("dmgBytes")
        or manifest.get("dmg_size_bytes")
        or manifest.get("dmgSizeBytes")
        or manifest.get("size_bytes")
        or manifest.get("sizeBytes")
        or artifact.get("size_bytes")
        or artifact.get("sizeBytes")
    )
    sha256 = (
        manifest.get("dmg_sha256")
        or manifest.get("dmgSha256")
        or manifest.get("sha256")
        or artifact.get("sha256")
        or NA
    )
    runtime = manifest.get("runtime") if isinstance(manifest.get("runtime"), dict) else {}
    channel = (
        manifest.get("runtime_channel")
        or manifest.get("channel")
        or runtime.get("channel")
        or NA
    )
    min_macos = (
        manifest.get("minimumMacOSVersion")
        or manifest.get("min_macos_version")
        or manifest.get("ls_minimum_system_version")
        or manifest.get("minimum_macos")
        or runtime.get("min_macos_version")
        or NA
    )
    arch = manifest.get("arch") or manifest.get("target_arch") or NA
    codesign = manifest.get("codesign_identity") or manifest.get("codesignIdentity") or NA
    app_version = manifest.get("app_version") or manifest.get("version") or NA
    return {
        "present": True,
        "name": str(dmg_name),
        "size_bytes": size_bytes,
        "sha256": str(sha256),
        "runtime_channel": str(channel),
        "min_macos": str(min_macos),
        "arch": str(arch),
        "codesign_identity": str(codesign),
        "app_version": str(app_version),
    }


def _clean(value: Optional[str]) -> str:
    if value is None:
        return NA
    text = str(value).strip()
    return text if text else NA


def build_report_data(args: argparse.Namespace) -> Dict[str, Any]:
    stages, timing_notes = load_timings(args.timings_dir)
    manifest = load_json_file(args.manifest)
    compat = load_json_file(args.compat_json)
    artifact = extract_artifact_info(manifest)

    queue_seconds = _parse_float(args.queue_seconds)
    measured_exec_values = [
        v["seconds"]
        for k, v in stages.items()
        if k in {s[0] for s in CANONICAL_STAGES} and v["seconds"] is not None
    ]
    total_measured_exec = (
        round(sum(measured_exec_values), 3) if measured_exec_values else None
    )

    stage_rows: List[Dict[str, Any]] = []
    seen = set()
    for key, label in CANONICAL_STAGES:
        seen.add(key)
        entry = stages.get(key)
        stage_rows.append(
            {
                "key": key,
                "label": label,
                "seconds": entry["seconds"] if entry else None,
                "formatted": format_duration(entry["seconds"] if entry else None),
                "status": entry["status"] if entry and entry.get("status") else NA,
                "detail": entry["detail"] if entry and entry.get("detail") else None,
            }
        )

    extra_rows: List[Dict[str, Any]] = []
    for key in sorted(stages):
        if key in seen:
            continue
        entry = stages[key]
        extra_rows.append(
            {
                "key": key,
                "label": key,
                "seconds": entry["seconds"],
                "formatted": format_duration(entry["seconds"]),
                "status": entry["status"] if entry.get("status") else NA,
                "detail": entry["detail"] if entry.get("detail") else None,
            }
        )

    host_arch = _clean(args.host_arch or (compat or {}).get("host_arch"))
    macos_version = _clean(args.macos_version or (compat or {}).get("macos_version"))
    runner_label = _clean(args.runner_label or (compat or {}).get("runner_label"))
    runtime_channel = _clean(
        args.runtime_channel
        or (artifact["runtime_channel"] if artifact["runtime_channel"] != NA else None)
        or (compat or {}).get("runtime_channel")
    )
    mode = _clean(args.mode or (compat or {}).get("mode"))

    return {
        "schema_version": 1,
        "generated_at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "run": {
            "run_id": _clean(args.run_id),
            "commit_sha": _clean(args.commit_sha),
            "runner_label": runner_label,
            "mode": mode,
            "runtime_channel": runtime_channel,
        },
        "toolchain": {
            "host_arch": host_arch,
            "macos_version": macos_version,
            "xcode_version": _clean(args.xcode_version),
            "swift_version": _clean(args.swift_version),
        },
        "compatibility": {
            "compatible": compat.get("compatible") if compat else None,
            "reason": compat.get("reason") if compat else NA,
            "warnings": compat.get("warnings", []) if compat else [],
        },
        "cache": {
            "runtime_cache_status": args.cache_status,
            "spm_cache_status": _clean(args.spm_cache_status),
        },
        "test_status": _clean(args.test_status),
        "queue_wait": {
            "seconds": queue_seconds,
            "formatted": format_duration(queue_seconds),
        },
        "execution": {
            "measured_sum_seconds": total_measured_exec,
            "measured_sum_formatted": format_duration(total_measured_exec),
            "stages": stage_rows,
            "extra_stages": extra_rows,
        },
        "artifact": artifact,
        "notes": timing_notes,
    }


def render_markdown(report: Dict[str, Any]) -> str:
    run = report["run"]
    tc = report["toolchain"]
    compat = report["compatibility"]
    cache = report["cache"]
    art = report["artifact"]

    lines: List[str] = [
        "## Tortoise WoW macOS CI Build Report",
        "",
        f"Generated: `{report['generated_at_utc']}`",
        "",
        "### Run & Toolchain Metadata",
        "",
        "| Field | Value |",
        "|---|---|",
        f"| Run ID | `{run['run_id']}` |",
        f"| Commit SHA | `{run['commit_sha']}` |",
        f"| Runner label | `{run['runner_label']}` |",
        f"| Mode | `{run['mode']}` |",
        f"| Runtime channel | `{run['runtime_channel']}` |",
        f"| Host arch | `{tc['host_arch']}` |",
        f"| macOS version | `{tc['macos_version']}` |",
        f"| Xcode version | `{tc['xcode_version']}` |",
        f"| Swift version | `{tc['swift_version']}` |",
        f"| Runner compatibility | `{compat['compatible'] if compat['compatible'] is not None else NA}` ({compat['reason']}) |",
        f"| Unit test status | `{report['test_status']}` |",
        f"| Runtime cache status | `{cache['runtime_cache_status']}` |",
        f"| SwiftPM cache status | `{cache['spm_cache_status']}` |",
        "",
        "### Queue Wait vs Execution Stages",
        "",
        "> Queue wait is tracked separately from runner execution time so GitHub runner capacity delays are not conflated with build/packaging performance.",
        "",
        "| Phase / Stage | Duration | Status | Notes |",
        "|---|---:|---|---|",
        f"| Queue wait (before runner pickup) | {report['queue_wait']['formatted']} | {'measured' if report['queue_wait']['seconds'] is not None else NA} | Separate from execution |",
    ]

    for row in report["execution"]["stages"]:
        note = row["detail"] or "-"
        lines.append(f"| {row['label']} | {row['formatted']} | `{row['status']}` | {note} |")

    for row in report["execution"]["extra_stages"]:
        note = row["detail"] or "-"
        lines.append(f"| {row['label']} (sub-stage) | {row['formatted']} | `{row['status']}` | {note} |")

    lines.append(
        f"| **Measured execution sum** | **{report['execution']['measured_sum_formatted']}** | - | Sum of measured canonical stages only |"
    )

    lines.extend(
        [
            "",
            "### Packaged Artifact",
            "",
            "| Field | Value |",
            "|---|---|",
            f"| DMG file | `{art['name']}` |",
            f"| Size | {format_bytes(art['size_bytes'])} |",
            f"| SHA-256 | `{art['sha256']}` |",
            f"| App version | `{art['app_version']}` |",
            f"| Target arch | `{art['arch']}` |",
            f"| Min macOS | `{art['min_macos']}` |",
            f"| Codesign identity | `{art['codesign_identity']}` |",
        ]
    )

    if compat.get("warnings"):
        lines.extend(["", "### Compatibility Warnings", ""])
        for warning in compat["warnings"]:
            lines.append(f"- {warning}")

    if report.get("notes"):
        lines.extend(["", "### Report Notes", ""])
        for note in report["notes"]:
            lines.append(f"- {note}")

    lines.append("")
    return "\n".join(lines)


def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-md", required=True, help="Output Markdown report path")
    parser.add_argument("--output-json", help="Optional output JSON report path")
    parser.add_argument("--timings-dir", help="Directory containing stage timing files")
    parser.add_argument("--manifest", help="Optional build-manifest.json path")
    parser.add_argument("--compat-json", help="Optional runner-compat.json path")
    parser.add_argument(
        "--cache-status",
        choices=("hit", "miss", "corrupt-fallback", "none"),
        default="none",
        help="Wine runtime archive cache status",
    )
    parser.add_argument(
        "--spm-cache-status",
        choices=("hit", "miss", "none"),
        default="none",
        help="SwiftPM cache status",
    )
    parser.add_argument("--test-status", default=NA, help="Unit test status summary")
    parser.add_argument("--run-id", default="", help="GitHub Actions run ID")
    parser.add_argument("--commit-sha", default="", help="Git commit SHA")
    parser.add_argument("--runner-label", default="", help="Runner label")
    parser.add_argument("--mode", default="", help="Workflow mode (test-only/package/compat)")
    parser.add_argument("--runtime-channel", default="", help="Runtime channel")
    parser.add_argument("--host-arch", default="", help="Host CPU architecture")
    parser.add_argument("--macos-version", default="", help="Host macOS version")
    parser.add_argument("--xcode-version", default="", help="Xcode version string")
    parser.add_argument("--swift-version", default="", help="Swift version string")
    parser.add_argument("--queue-seconds", default="", help="Queue wait in seconds if measured")
    return parser.parse_args(argv)


def main(argv: Optional[List[str]] = None) -> int:
    args = parse_args(argv)
    report = build_report_data(args)
    markdown = render_markdown(report)

    out_md = Path(args.output_md)
    out_md.parent.mkdir(parents=True, exist_ok=True)
    out_md.write_text(markdown, encoding="utf-8", newline="\n")

    if args.output_json:
        out_json = Path(args.output_json)
        out_json.parent.mkdir(parents=True, exist_ok=True)
        out_json.write_text(
            json.dumps(report, indent=2) + "\n", encoding="utf-8", newline="\n"
        )

    return 0


if __name__ == "__main__":
    sys.exit(main())
