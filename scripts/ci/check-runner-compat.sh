#!/usr/bin/env bash
set -euo pipefail

# Validates macOS runner architecture and OS version compatibility before
# downloading SwiftPM caches, Wine runtimes, or starting compilation.
#
# Environment overrides (ONLY for offline unit tests):
#   TORTOISE_FAKE_ARCH          Overrides `uname -m`
#   TORTOISE_FAKE_MACOS_VERSION Overrides `sw_vers -productVersion`

usage() {
  cat >&2 <<'EOF'
Usage: check-runner-compat.sh [options]

Required:
  --runner-label <label>        GitHub runner label (e.g. macos-26, macos-15, macos-15-intel)
  --runtime-channel <channel>   lightweight | preview-3.3.0-fex | r17-rosetta
  --build-dmg <true|false>      Whether DMG packaging will be performed
  --mode <test-only|package|compat>

Optional:
  --output-json <path>          Write structured compatibility report JSON
  --github-output <path>        Append GitHub Actions step outputs
  -h, --help                    Show this help message
EOF
  exit 2
}

runner_label=""
runtime_channel=""
build_dmg=""
mode=""
output_json=""
github_output=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --runner-label)
      [[ $# -ge 2 ]] || usage
      runner_label="$2"
      shift 2
      ;;
    --runtime-channel)
      [[ $# -ge 2 ]] || usage
      runtime_channel="$2"
      shift 2
      ;;
    --build-dmg)
      [[ $# -ge 2 ]] || usage
      build_dmg="$2"
      shift 2
      ;;
    --mode)
      [[ $# -ge 2 ]] || usage
      mode="$2"
      shift 2
      ;;
    --output-json)
      [[ $# -ge 2 ]] || usage
      output_json="$2"
      shift 2
      ;;
    --github-output)
      [[ $# -ge 2 ]] || usage
      github_output="$2"
      shift 2
      ;;
    -h|--help)
      usage
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage
      ;;
  esac
done

[[ -n "$runner_label" ]] || { echo "Missing --runner-label" >&2; usage; }
[[ -n "$runtime_channel" ]] || { echo "Missing --runtime-channel" >&2; usage; }
[[ -n "$build_dmg" ]] || { echo "Missing --build-dmg" >&2; usage; }
[[ -n "$mode" ]] || { echo "Missing --mode" >&2; usage; }

case "$runtime_channel" in
  lightweight|preview-3.3.0-fex|r17-rosetta) ;;
  *)
    echo "Unsupported --runtime-channel: $runtime_channel (expected lightweight, preview-3.3.0-fex or r17-rosetta)" >&2
    exit 2
    ;;
esac

case "$build_dmg" in
  true|false) ;;
  *)
    echo "Invalid --build-dmg: $build_dmg (expected true or false)" >&2
    exit 2
    ;;
esac

case "$mode" in
  test-only|package|compat) ;;
  *)
    echo "Invalid --mode: $mode (expected test-only, package, or compat)" >&2
    exit 2
    ;;
esac

env_override_used="false"
if [[ -n "${TORTOISE_FAKE_ARCH:-}" ]]; then
  host_arch="${TORTOISE_FAKE_ARCH}"
  env_override_used="true"
else
  host_arch="$(uname -m)"
fi

if [[ -n "${TORTOISE_FAKE_MACOS_VERSION:-}" ]]; then
  macos_version="${TORTOISE_FAKE_MACOS_VERSION}"
  env_override_used="true"
elif command -v sw_vers >/dev/null 2>&1; then
  macos_version="$(sw_vers -productVersion)"
else
  macos_version="0.0.0"
fi

# Parse major.minor.patch safely from macOS version string.
IFS='.' read -r ver_major ver_minor ver_patch <<< "${macos_version%%[^0-9.]*}"
ver_major="${ver_major:-0}"
ver_minor="${ver_minor:-0}"
ver_patch="${ver_patch:-0}"
[[ "$ver_major" =~ ^[0-9]+$ ]] || ver_major=0
[[ "$ver_minor" =~ ^[0-9]+$ ]] || ver_minor=0
[[ "$ver_patch" =~ ^[0-9]+$ ]] || ver_patch=0

requires_runtime_macos="14.0"
if [[ "$runtime_channel" == "preview-3.3.0-fex" ]]; then
  requires_runtime_macos="26.5"
fi

is_packaging="false"
if [[ "$mode" == "package" || "$build_dmg" == "true" ]]; then
  is_packaging="true"
fi

compatible="true"
reason="Compatible runner configuration."
warnings=()
notes=()

add_warning() {
  warnings+=("$1")
  echo "WARNING: $1" >&2
}

add_note() {
  notes+=("$1")
  echo "NOTE: $1"
}

if [[ "$is_packaging" == "true" ]]; then
  # Makefile builds --arch arm64 and DMG verification enforces arm64 Mach-O.
  if [[ "$host_arch" != "arm64" ]]; then
    compatible="false"
    reason="DMG packaging for channel '$runtime_channel' requires an arm64 macOS host (Makefile builds --arch arm64); got '$host_arch' on runner '$runner_label'. Use mode=compat with build_dmg=false for x86_64 SwiftPM compatibility checks only."
  elif [[ "$runtime_channel" == "preview-3.3.0-fex" ]]; then
    if (( ver_major >= 26 )); then
      reason="ARM64 macOS $macos_version supports preview-3.3.0-fex packaging."
      if (( ver_major == 26 && ver_minor < 5 )); then
        add_warning "Host macOS $macos_version is below preview-3.3.0-fex LSMinimumSystemVersion 26.5; packaging is allowed, but end-testing/runtime requires macOS 26.5+."
      fi
    elif (( ver_major >= 14 )) && [[ "$mode" == "compat" ]]; then
      reason="Cross-deployment-target packaging allowed under explicit mode=compat on arm64 macOS $macos_version."
      add_warning "Building preview-3.3.0-fex (LSMinimumSystemVersion 26.5) on macOS $macos_version (< 26.0) under explicit compat mode. Target runtime still requires macOS 26.5+ and Apple Silicon."
    else
      compatible="false"
      reason="Packaging preview-3.3.0-fex requires macOS 26.x arm64 (LSMinimumSystemVersion 26.5); got macOS $macos_version on '$runner_label'. Use macos-26 for packaging, or pass --mode compat for cross-deployment-target builds."
    fi
  else
    # Lightweight and r17-rosetta packaging requires arm64 + macOS >= 14.0.
    if (( ver_major < 14 )); then
      compatible="false"
      reason="Packaging $runtime_channel requires macOS >= 14.0 arm64; got macOS $macos_version on '$runner_label'."
    else
      reason="ARM64 macOS $macos_version supports $runtime_channel packaging."
    fi
  fi
else
  # Non-packaging runs (test-only or compat without DMG).
  if [[ "$host_arch" == "arm64" ]]; then
    if (( ver_major < 14 )); then
      compatible="false"
      reason="SwiftPM tests require macOS >= 14.0; got macOS $macos_version on '$runner_label'."
    else
      reason="ARM64 macOS $macos_version supports native SwiftPM tests ($mode)."
      if [[ "$runtime_channel" == "preview-3.3.0-fex" && "$ver_major" -lt 26 ]]; then
        add_note "Host macOS $macos_version is below preview-3.3.0-fex runtime minimum (26.5). SwiftPM tests target macOS 14.0+, not runtime launch."
      fi
    fi
  elif [[ "$host_arch" == "x86_64" ]]; then
    if [[ "$mode" == "compat" ]]; then
      reason="x86_64 macOS $macos_version allowed in explicit compat mode for native SwiftPM tests only."
      add_warning "x86_64 host is compat-only: runs native SwiftPM tests only, NOT arm64 DMG packaging, Rosetta, or FEX runtime verification."
    else
      compatible="false"
      reason="Host arch 'x86_64' on '$runner_label' is compat-only and cannot run standard '$mode'. Use macos-26 (arm64) or pass --mode compat --build-dmg false."
    fi
  else
    compatible="false"
    reason="Unsupported host architecture '$host_arch' on runner '$runner_label'."
  fi
fi

# Collect non-fatal toolchain summary.
xcode_version="unavailable"
swift_version="unavailable"
mingw_version="unavailable"

if [[ "$env_override_used" != "true" ]]; then
  if command -v xcodebuild >/dev/null 2>&1; then
    xcode_version="$(xcodebuild -version 2>/dev/null | tr '\n' ' ' | sed 's/[[:space:]]*$//' || echo "unavailable")"
  fi
  if command -v swift >/dev/null 2>&1; then
    swift_version="$(swift --version 2>/dev/null | head -n 1 || echo "unavailable")"
  fi
  if command -v i686-w64-mingw32-gcc >/dev/null 2>&1; then
    mingw_version="$(i686-w64-mingw32-gcc --version 2>/dev/null | head -n 1 || echo "unavailable")"
  fi
fi

echo "=== Runner Compatibility Check ==="
echo "Runner label:          $runner_label"
echo "Runtime channel:       $runtime_channel (runtime min macOS $requires_runtime_macos)"
echo "Mode / build DMG:      $mode / $build_dmg (packaging=$is_packaging)"
echo "Host arch / macOS:     $host_arch / $macos_version"
echo "Env override used:     $env_override_used"
echo "Xcode:                 $xcode_version"
echo "Swift:                 $swift_version"
echo "mingw-w64:             $mingw_version"
echo "Compatible:            $compatible"
echo "Reason:                $reason"

write_json_report() {
  local dest="$1"
  mkdir -p "$(dirname "$dest")"

  local py_bin=""
  for candidate in python3 python; do
    if command -v "$candidate" >/dev/null 2>&1 && "$candidate" -c 'import json' >/dev/null 2>&1; then
      py_bin="$candidate"
      break
    fi
  done

  local warnings_joined=""
  if (( ${#warnings[@]} > 0 )); then
    warnings_joined="$(printf '%s\n' "${warnings[@]}")"
  fi
  local notes_joined=""
  if (( ${#notes[@]} > 0 )); then
    notes_joined="$(printf '%s\n' "${notes[@]}")"
  fi

  if [[ -n "$py_bin" ]]; then
    RC_RUNNER_LABEL="$runner_label" \
    RC_RUNTIME_CHANNEL="$runtime_channel" \
    RC_MODE="$mode" \
    RC_BUILD_DMG="$build_dmg" \
    RC_IS_PACKAGING="$is_packaging" \
    RC_HOST_ARCH="$host_arch" \
    RC_MACOS_VERSION="$macos_version" \
    RC_REQUIRES_RUNTIME_MACOS="$requires_runtime_macos" \
    RC_COMPATIBLE="$compatible" \
    RC_REASON="$reason" \
    RC_ENV_OVERRIDE="$env_override_used" \
    RC_XCODE="$xcode_version" \
    RC_SWIFT="$swift_version" \
    RC_MINGW="$mingw_version" \
    RC_WARNINGS="$warnings_joined" \
    RC_NOTES="$notes_joined" \
    "$py_bin" - "$dest" <<'PY'
import json
import os
import sys
from pathlib import Path

dest = Path(sys.argv[1])
warnings = [line for line in os.environ.get("RC_WARNINGS", "").splitlines() if line]
notes = [line for line in os.environ.get("RC_NOTES", "").splitlines() if line]
payload = {
    "compatible": os.environ["RC_COMPATIBLE"] == "true",
    "reason": os.environ["RC_REASON"],
    "runner_label": os.environ["RC_RUNNER_LABEL"],
    "runtime_channel": os.environ["RC_RUNTIME_CHANNEL"],
    "mode": os.environ["RC_MODE"],
    "build_dmg": os.environ["RC_BUILD_DMG"] == "true",
    "is_packaging": os.environ["RC_IS_PACKAGING"] == "true",
    "host_arch": os.environ["RC_HOST_ARCH"],
    "macos_version": os.environ["RC_MACOS_VERSION"],
    "requires_runtime_macos": os.environ["RC_REQUIRES_RUNTIME_MACOS"],
    "env_override_used": os.environ["RC_ENV_OVERRIDE"] == "true",
    "toolchain": {
        "xcode": os.environ["RC_XCODE"],
        "swift": os.environ["RC_SWIFT"],
        "mingw_w64": os.environ["RC_MINGW"],
    },
    "warnings": warnings,
    "notes": notes,
}
dest.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8", newline="\n")
PY
  else
    # Minimal fallback if Python is unavailable.
    local escaped_reason="${reason//\\/\\\\}"
    escaped_reason="${escaped_reason//\"/\\\"}"
    printf '{\n  "compatible": %s,\n  "host_arch": "%s",\n  "macos_version": "%s",\n  "runner_label": "%s",\n  "runtime_channel": "%s",\n  "mode": "%s",\n  "build_dmg": %s,\n  "requires_runtime_macos": "%s",\n  "reason": "%s"\n}\n' \
      "$compatible" "$host_arch" "$macos_version" "$runner_label" "$runtime_channel" "$mode" "$build_dmg" "$requires_runtime_macos" "$escaped_reason" \
      > "$dest"
  fi
}

if [[ -n "$output_json" ]]; then
  write_json_report "$output_json"
fi

if [[ -n "$github_output" ]]; then
  mkdir -p "$(dirname "$github_output")"
  safe_reason="${reason//$'\n'/ }"
  {
    echo "compatible=$compatible"
    echo "host_arch=$host_arch"
    echo "macos_version=$macos_version"
    echo "requires_runtime_macos=$requires_runtime_macos"
    echo "is_packaging=$is_packaging"
    echo "reason=$safe_reason"
    echo "warnings_count=${#warnings[@]}"
  } >> "$github_output"
fi

if [[ "$compatible" != "true" ]]; then
  echo "ERROR: $reason" >&2
  exit 1
fi

exit 0
