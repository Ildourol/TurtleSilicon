#!/usr/bin/env bash
set -euo pipefail

# 12-stage DMG packaging & fail-closed verification pipeline for Tortoise WoW.
# Supports the default runtime-independent `lightweight` channel as well as
# opt-in integration channels (`preview-3.3.0-fex`, `r17-rosetta`).
# Does NOT sign with Apple Developer ID, notarize, publish releases, or touch
# upstream WoWSilicon/wowsilicon.github.io.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
VERIFIER="$SCRIPT_DIR/verify-bundle-dlls.py"
LIGHTWEIGHT_VERIFIER="$SCRIPT_DIR/lightweight_payload.py"
PREVIEW_LOCK="$REPO_ROOT/Packaging/WineRuntime/preview-runtime-lock.json"
MANIFESTS_DIR="$REPO_ROOT/Packaging/RuntimeManifests"
INFO_PLIST_SRC="$REPO_ROOT/Packaging/Info.plist"
BUILD_DIR="$REPO_ROOT/.build"
APP_BUNDLE="$BUILD_DIR/WoWSilicon.app"
DMG_STAGING_DIR="$BUILD_DIR/dmg-staging"
BUNDLE_DIR_NAME="WoWSilicon-swift_WoWSiliconSwift.bundle"
STAGED_APP_NAME="Tortoise WoW.app"
EXPECTED_DISPLAY_NAME="Tortoise WoW"
EXPECTED_BUNDLE_ID="com.tortoisesilicon.mod"

CHANNEL=""
RUNTIME_DIR=""
DLL_SOURCE_DIR=""
OUTPUT_DIR=""
CODESIGN_IDENTITY="-"
METRICS_JSON=""
MANIFEST_JSON=""
RUNNER_LABEL="${RUNNER_NAME:-unknown}"
DRY_RUN=0

STAGE_LOG=""
WORK_TMP=""
MOUNT_DIR=""
PIPELINE_STATUS="running"
CURRENT_STAGE=""
CURRENT_STAGE_START="0"

usage() {
  cat <<'EOF'
Usage: package-dmg.sh \
  --channel <lightweight|preview-3.3.0-fex|r17-rosetta> \
  [--runtime-dir <path>] \
  [--dll-source-dir <path>] \
  --output-dir <path> \
  [--codesign-identity -] \
  [--metrics-json <path>] \
  [--manifest-json <path>] \
  [--runner-label <label>] \
  [--dry-run]

Stages:
   1. validate-runtime
   2. validate-dll-source
   3. build-artifacts
   4. construct-app-bundle
   5. stage-resources
   6. pre-sign-verify
   7. codesign-app
   8. post-sign-verify
   9. create-dmg
  10. checksum-dmg
  11. verify-mounted-dmg
  12. emit-manifest
EOF
}

die() {
  echo "ERROR: $*" >&2
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --channel)
      [[ $# -ge 2 ]] || die "--channel requires a value"
      CHANNEL="$2"
      shift 2
      ;;
    --runtime-dir)
      [[ $# -ge 2 ]] || die "--runtime-dir requires a value"
      RUNTIME_DIR="$2"
      shift 2
      ;;
    --dll-source-dir)
      [[ $# -ge 2 ]] || die "--dll-source-dir requires a value"
      DLL_SOURCE_DIR="$2"
      shift 2
      ;;
    --output-dir)
      [[ $# -ge 2 ]] || die "--output-dir requires a value"
      OUTPUT_DIR="$2"
      shift 2
      ;;
    --codesign-identity)
      [[ $# -ge 2 ]] || die "--codesign-identity requires a value"
      CODESIGN_IDENTITY="$2"
      shift 2
      ;;
    --metrics-json)
      [[ $# -ge 2 ]] || die "--metrics-json requires a value"
      METRICS_JSON="$2"
      shift 2
      ;;
    --manifest-json)
      [[ $# -ge 2 ]] || die "--manifest-json requires a value"
      MANIFEST_JSON="$2"
      shift 2
      ;;
    --runner-label)
      [[ $# -ge 2 ]] || die "--runner-label requires a value"
      RUNNER_LABEL="$2"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      usage >&2
      die "Unknown argument: $1"
      ;;
  esac
done

case "$CHANNEL" in
  lightweight|preview-3.3.0-fex|r17-rosetta) ;;
  *) die "--channel must be 'lightweight', 'preview-3.3.0-fex', or 'r17-rosetta' (got '$CHANNEL')" ;;
esac
[[ -n "$OUTPUT_DIR" ]] || die "--output-dir is required"
if [[ "$CHANNEL" != "lightweight" ]]; then
  [[ -n "$RUNTIME_DIR" ]] || die "--runtime-dir is required for channel $CHANNEL"
fi
if [[ "$CHANNEL" == "preview-3.3.0-fex" && -z "$DLL_SOURCE_DIR" ]]; then
  die "--dll-source-dir is required for channel preview-3.3.0-fex"
fi
[[ -n "$CODESIGN_IDENTITY" ]] || die "--codesign-identity must not be empty (use '-' for ad-hoc)"

if [[ "$CHANNEL" == "lightweight" ]]; then
  MIN_MACOS="14.0"
  DMG_FILENAME="TortoiseWoW-Lightweight-test.dmg"
  LOCK_FILE="$MANIFESTS_DIR"
elif [[ "$CHANNEL" == "preview-3.3.0-fex" ]]; then
  MIN_MACOS="26.5"
  DMG_FILENAME="TortoiseWoW-Preview3.3.0-FEX-test.dmg"
  LOCK_FILE="$PREVIEW_LOCK"
else
  MIN_MACOS="26.2"
  DMG_FILENAME="TortoiseWoW-r17-Rosetta-test.dmg"
  LOCK_FILE="$REPO_ROOT/Packaging/WineRuntime/runtime-lock.json"
fi

if [[ "$CODESIGN_IDENTITY" == "-" ]]; then
  SIGNING_STATUS="ad-hoc-unnotarized"
else
  SIGNING_STATUS="signed-unnotarized"
fi

DMG_PATH="$OUTPUT_DIR/$DMG_FILENAME"
SHA_PATH="$DMG_PATH.sha256"

if [[ "$DRY_RUN" -eq 1 ]]; then
  cat <<EOF
DRY RUN: package-dmg.sh validated arguments (no macOS tools invoked)
  channel:          $CHANNEL
  runtime_dir:      $RUNTIME_DIR
  dll_source_dir:   ${DLL_SOURCE_DIR:-<none>}
  output_dir:       $OUTPUT_DIR
  app_name:         $STAGED_APP_NAME
  bundle_id:        $EXPECTED_BUNDLE_ID
  min_macos:        $MIN_MACOS
  codesign:         $CODESIGN_IDENTITY ($SIGNING_STATUS)
  dmg_path:         $DMG_PATH
  runner_label:     $RUNNER_LABEL
  metrics_json:     ${METRICS_JSON:-<none>}
  manifest_json:    ${MANIFEST_JSON:-<none>}

12-stage pipeline:
   1. validate-runtime        Check bin/wine, bin/wineserver, channel runtime lock (r17: tools/wine-runtime/validate.sh)
   2. validate-dll-source     verify-bundle-dlls.py --mode source
   3. build-artifacts         make build audio_helper app_icon
   4. construct-app-bundle    Create .app skeleton, copy Info.plist (LSMinimumSystemVersion=$MIN_MACOS), binary, Sparkle, bundle
   5. stage-resources         resolve-layout + copy pinned DLLs (no Sources/ mutation), Wine runtime, audio helper, turtle.icns
   6. pre-sign-verify         Info.plist identity/Sparkle, lipo arm64, runtime/audio, verify-bundle-dlls.py --mode pre-sign --write-manifest
   7. codesign-app            xattr -cr + codesign --force --deep --sign '$CODESIGN_IDENTITY' ($SIGNING_STATUS)
   8. post-sign-verify        codesign --verify --deep --strict + verify-bundle-dlls.py --mode post-sign --manifest
   9. create-dmg              Stage '$STAGED_APP_NAME' + /Applications symlink, hdiutil create (HFS+ UDZO)
  10. checksum-dmg            Generate portable basename-only $DMG_FILENAME.sha256
  11. verify-mounted-dmg      Mount -nobrowse -readonly, re-verify Info.plist, lipo, codesign, runtime, audio, verify-bundle-dlls.py --mode mounted-dmg
  12. emit-manifest           Write JSON manifest with commit, runner, DMG size/SHA-256, DLL hashes, runtime metadata, UTC timestamp
EOF
  exit 0
fi

command -v python3 >/dev/null 2>&1 || die "python3 is required"
[[ -f "$VERIFIER" ]] || die "Verifier script not found: $VERIFIER"
[[ -f "$INFO_PLIST_SRC" ]] || die "Info.plist not found: $INFO_PLIST_SRC"

WORK_TMP="$(mktemp -d "${TMPDIR:-/tmp}/tortoise-pkg.XXXXXX")"
STAGE_LOG="$WORK_TMP/stages.tsv"
PRE_SIGN_MANIFEST="$WORK_TMP/dll-pre-sign-manifest.json"
: > "$STAGE_LOG"

now_ms() {
  python3 -c 'import time; print(int(time.monotonic() * 1000))'
}

write_metrics_json() {
  local final_status="$1"
  [[ -n "$METRICS_JSON" ]] || return 0
  python3 - "$STAGE_LOG" "$METRICS_JSON" "$CHANNEL" "$RUNNER_LABEL" "$final_status" <<'PY'
import json, pathlib, sys
from datetime import datetime, timezone

stage_log, out_path, channel, runner_label, status = sys.argv[1:6]
stages = []
total_ms = 0
for line in pathlib.Path(stage_log).read_text(encoding="utf-8").splitlines():
    if not line.strip():
        continue
    name, st, dur_s = line.split("\t")
    dur = int(dur_s)
    total_ms += dur
    stages.append({"stage": name, "status": st, "durationMs": dur})

payload = {
    "schemaVersion": 1,
    "channel": channel,
    "runnerLabel": runner_label,
    "status": status,
    "totalDurationMs": total_ms,
    "recordedAtUtc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "stages": stages,
}
dest = pathlib.Path(out_path)
dest.parent.mkdir(parents=True, exist_ok=True)
dest.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8", newline="\n")
PY
}

cleanup() {
  local exit_code=$?
  if [[ -n "$CURRENT_STAGE" ]]; then
    local end_ms
    end_ms="$(now_ms)"
    local dur_ms=$((end_ms - CURRENT_STAGE_START))
    local st="passed"
    if [[ "$exit_code" -ne 0 ]]; then
      st="failed"
    fi
    printf '%s\t%s\t%s\n' "$CURRENT_STAGE" "$st" "$dur_ms" >> "$STAGE_LOG" || true
  fi
  if [[ "$exit_code" -ne 0 ]]; then
    PIPELINE_STATUS="failed"
  elif [[ "$PIPELINE_STATUS" == "running" ]]; then
    PIPELINE_STATUS="passed"
  fi
  if [[ -n "$MOUNT_DIR" && -d "$MOUNT_DIR" ]]; then
    hdiutil detach "$MOUNT_DIR" -quiet || hdiutil detach "$MOUNT_DIR" -force -quiet || true
    rm -rf "$MOUNT_DIR" || true
    MOUNT_DIR=""
  fi
  write_metrics_json "$PIPELINE_STATUS" || true
  if [[ -n "$WORK_TMP" && -d "$WORK_TMP" ]]; then
    rm -rf "$WORK_TMP" || true
  fi
}
trap cleanup EXIT

begin_stage() {
  CURRENT_STAGE="$1"
  CURRENT_STAGE_START="$(now_ms)"
  echo "==> Stage: $CURRENT_STAGE"
}

end_stage() {
  local end_ms
  end_ms="$(now_ms)"
  local dur_ms=$((end_ms - CURRENT_STAGE_START))
  printf '%s\t%s\t%s\n' "$CURRENT_STAGE" "passed" "$dur_ms" >> "$STAGE_LOG"
  echo "    done (${dur_ms} ms)"
  CURRENT_STAGE=""
}

verify_plist_and_app() {
  local app_dir="$1"
  local plist="$app_dir/Contents/Info.plist"
  [[ -f "$plist" ]] || die "Info.plist missing: $plist"
  local display_name bundle_name bundle_id auto_checks feed_url pub_key min_ver
  display_name="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$plist")"
  bundle_name="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleName' "$plist")"
  bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist")"
  auto_checks="$(/usr/libexec/PlistBuddy -c 'Print :SUEnableAutomaticChecks' "$plist")"
  feed_url="$(/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' "$plist")"
  pub_key="$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$plist")"
  min_ver="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$plist")"

  [[ "$display_name" == "$EXPECTED_DISPLAY_NAME" ]] || die "CFBundleDisplayName mismatch: $display_name"
  [[ "$bundle_name" == "$EXPECTED_DISPLAY_NAME" ]] || die "CFBundleName mismatch: $bundle_name"
  [[ "$bundle_id" == "$EXPECTED_BUNDLE_ID" ]] || die "CFBundleIdentifier mismatch: $bundle_id"
  [[ "$auto_checks" == "false" ]] || die "SUEnableAutomaticChecks must be false (got $auto_checks)"
  [[ -z "$feed_url" ]] || die "SUFeedURL must be empty (got '$feed_url')"
  [[ -z "$pub_key" ]] || die "SUPublicEDKey must be empty"
  [[ "$min_ver" == "$MIN_MACOS" ]] || die "LSMinimumSystemVersion mismatch: expected $MIN_MACOS, got $min_ver"

  lipo "$app_dir/Contents/MacOS/WoWSilicon" -verify_arch arm64
  [[ -f "$app_dir/Contents/Resources/Audio/wowsilicon-audio.exe" ]] || die "Missing wowsilicon-audio.exe in $app_dir"
  [[ -f "$app_dir/Contents/Resources/turtle.icns" ]] || die "Missing turtle.icns in $app_dir"
  if [[ "$CHANNEL" == "lightweight" ]]; then
    python3 "$LIGHTWEIGHT_VERIFIER" "$app_dir"
  elif [[ "$CHANNEL" == "preview-3.3.0-fex" ]]; then
    [[ -x "$app_dir/Contents/Resources/Wine/bin/wine" ]] || die "Missing executable Wine binary in $app_dir"
    [[ -x "$app_dir/Contents/Resources/Wine/bin/wineserver" ]] || die "Missing executable wineserver in $app_dir"
    python3 "$SCRIPT_DIR/standard_payload.py" "$app_dir/Contents/Resources"
    [[ -f "$app_dir/Contents/Resources/Wine/share/wowsilicon/arm64-runtime-lock.json" ]] \
      || die "Missing arm64-runtime-lock.json in $app_dir"
  else
    [[ -x "$app_dir/Contents/Resources/Wine/bin/wine" ]] || die "Missing executable Wine binary in $app_dir"
    [[ -x "$app_dir/Contents/Resources/Wine/bin/wineserver" ]] || die "Missing executable wineserver in $app_dir"
    [[ -f "$app_dir/Contents/Resources/Wine/share/wowsilicon/runtime-lock.json" ]] \
      || die "Missing runtime-lock.json in $app_dir"
  fi
}

# 1. validate-runtime
begin_stage "validate-runtime"
if [[ "$CHANNEL" == "lightweight" ]]; then
  python3 "$SCRIPT_DIR/validate-runtime-manifests.py" --repo-root "$REPO_ROOT"
else
  [[ -d "$RUNTIME_DIR" ]] || die "Runtime directory not found: $RUNTIME_DIR"
  [[ -x "$RUNTIME_DIR/bin/wine" ]] || die "Runtime bin/wine is missing or not executable"
  [[ -x "$RUNTIME_DIR/bin/wineserver" ]] || die "Runtime bin/wineserver is missing or not executable"
  if [[ "$CHANNEL" == "preview-3.3.0-fex" ]]; then
    [[ -f "$RUNTIME_DIR/share/wowsilicon/arm64-runtime-lock.json" ]] \
      || die "Preview runtime lock missing: $RUNTIME_DIR/share/wowsilicon/arm64-runtime-lock.json"
    [[ -f "$LOCK_FILE" ]] || die "Repository Preview lock missing: $LOCK_FILE"
  else
    "$REPO_ROOT/tools/wine-runtime/validate.sh" --runtime "$RUNTIME_DIR"
  fi
fi
end_stage

# 2. validate-dll-source
begin_stage "validate-dll-source"
if [[ "$CHANNEL" == "lightweight" ]]; then
  echo "    lightweight: no runtime DLLs bundled; skipping source DLL verification."
elif [[ "$CHANNEL" == "preview-3.3.0-fex" ]]; then
  python3 "$VERIFIER" \
    --mode source \
    --lock "$LOCK_FILE" \
    --channel "$CHANNEL" \
    --source-dir "$DLL_SOURCE_DIR"
elif [[ -n "$DLL_SOURCE_DIR" ]]; then
  python3 "$VERIFIER" \
    --mode source \
    --lock "$LOCK_FILE" \
    --channel "$CHANNEL" \
    --source-dir "$DLL_SOURCE_DIR"
else
  echo "    r17-rosetta: no --dll-source-dir provided; bundle contamination will be checked pre-sign."
fi
end_stage

# 3. build-artifacts
begin_stage "build-artifacts"
(cd "$REPO_ROOT" && make build audio_helper app_icon)
RELEASE_DIR="$(cd "$REPO_ROOT" && make -s bin-path-release)"
[[ -x "$RELEASE_DIR/WoWSilicon" ]] || die "Release binary not found at $RELEASE_DIR/WoWSilicon"
[[ -d "$RELEASE_DIR/Sparkle.framework" ]] || die "Sparkle.framework not found at $RELEASE_DIR/Sparkle.framework"
[[ -d "$RELEASE_DIR/$BUNDLE_DIR_NAME" ]] || die "Resource bundle not found at $RELEASE_DIR/$BUNDLE_DIR_NAME"
end_stage

# 4. construct-app-bundle
begin_stage "construct-app-bundle"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Frameworks" "$APP_BUNDLE/Contents/Resources"
cp "$INFO_PLIST_SRC" "$APP_BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :LSMinimumSystemVersion $MIN_MACOS" "$APP_BUNDLE/Contents/Info.plist"
cp "$RELEASE_DIR/WoWSilicon" "$APP_BUNDLE/Contents/MacOS/WoWSilicon"
chmod +x "$APP_BUNDLE/Contents/MacOS/WoWSilicon"
cp -R "$RELEASE_DIR/Sparkle.framework" "$APP_BUNDLE/Contents/Frameworks/"
if [[ "$CHANNEL" == "lightweight" ]]; then
  printf 'universal-on-demand\n' > "$APP_BUNDLE/Contents/Resources/universal-runtime"
  mkdir -p "$APP_BUNDLE/Contents/Resources/RuntimeManifests"
  cp "$MANIFESTS_DIR"/*.json "$APP_BUNDLE/Contents/Resources/RuntimeManifests/"
  python3 - "$RELEASE_DIR/$BUNDLE_DIR_NAME" "$APP_BUNDLE/Contents/Resources/$BUNDLE_DIR_NAME" <<'PY'
import pathlib, shutil, sys

EXCLUDED = {"d9vk", "dxvk-kosmickrisp", "winerosetta", "DllLoader", "rosettax87", "x87", "x87sidecar", "libSiliconPatch"}

def ignore(directory, names):
    return EXCLUDED.intersection(names) if pathlib.Path(directory).name == "Patching" else set()

shutil.copytree(sys.argv[1], sys.argv[2], symlinks=True, ignore=ignore)
PY
elif [[ "$CHANNEL" == "preview-3.3.0-fex" ]]; then
  printf '%s\n' "$CHANNEL" > "$APP_BUNDLE/Contents/Resources/standard-runtime"
  python3 - "$SCRIPT_DIR" "$RELEASE_DIR/$BUNDLE_DIR_NAME" "$APP_BUNDLE/Contents/Resources/$BUNDLE_DIR_NAME" <<'PY'
import pathlib, shutil, sys
sys.path.insert(0, sys.argv[1])
from standard_payload import EXCLUDED

def ignore(directory, names):
    return EXCLUDED.intersection(names) if pathlib.Path(directory).name == "Patching" else set()

shutil.copytree(sys.argv[2], sys.argv[3], symlinks=True, ignore=ignore)
PY
else
  cp -R "$RELEASE_DIR/$BUNDLE_DIR_NAME" "$APP_BUNDLE/Contents/Resources/"
fi
end_stage

# 5. stage-resources
begin_stage "stage-resources"
STAGED_BUNDLE="$APP_BUNDLE/Contents/Resources/$BUNDLE_DIR_NAME"
if [[ "$CHANNEL" != "lightweight" ]]; then
  RESOLVED_PATCHES="$(python3 "$VERIFIER" --mode resolve-layout --lock "$LOCK_FILE" --channel "$CHANNEL" --bundle "$STAGED_BUNDLE")"
  [[ -d "$RESOLVED_PATCHES" ]] || die "Resolved Patching directory does not exist: $RESOLVED_PATCHES"
  echo "    Resolved Patching layout: $RESOLVED_PATCHES"
fi

if [[ "$CHANNEL" == "preview-3.3.0-fex" ]]; then
  # Stage pinned DLLs into resolved bundle Patching/ path without mutating Sources/.
  python3 - "$LOCK_FILE" "$DLL_SOURCE_DIR" "$RESOLVED_PATCHES" <<'PY'
import json, pathlib, shutil, sys

lock_path, src_dir, dst_dir = map(pathlib.Path, sys.argv[1:4])
data = json.loads(lock_path.read_text(encoding="utf-8"))
raw = data["dllResources"]
items = [e["relativePath"] for e in raw] if isinstance(raw, list) else list(raw.keys())
for rel in items:
    src = src_dir / rel
    dst = dst_dir / rel
    if src.is_symlink():
        raise SystemExit(f"ERROR: source DLL must not be a symlink: {src}")
    if not src.is_file():
        raise SystemExit(f"ERROR: missing source DLL {src}")
    if dst.is_symlink():
        raise SystemExit(f"ERROR: destination DLL path must not be a symlink: {dst}")
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, dst, follow_symlinks=False)
print(f"    Staged {len(items)} pinned DLL(s) into {dst_dir}")
PY
fi

if [[ "$CHANNEL" != "lightweight" ]]; then
  mkdir -p "$APP_BUNDLE/Contents/Resources/Wine"
  cp -R "$RUNTIME_DIR/." "$APP_BUNDLE/Contents/Resources/Wine/"
  find "$APP_BUNDLE/Contents/Resources/Wine" -name '.DS_Store' -delete
fi
mkdir -p "$APP_BUNDLE/Contents/Resources/Audio"
cp "$BUILD_DIR/audio-helper/wowsilicon-audio.exe" "$APP_BUNDLE/Contents/Resources/Audio/"
cp "$BUILD_DIR/turtle.icns" "$APP_BUNDLE/Contents/Resources/turtle.icns"
end_stage

# 6. pre-sign-verify
begin_stage "pre-sign-verify"
verify_plist_and_app "$APP_BUNDLE"
if [[ "$CHANNEL" != "lightweight" ]]; then
  pre_args=(
    --mode pre-sign
    --lock "$LOCK_FILE"
    --channel "$CHANNEL"
    --bundle "$STAGED_BUNDLE"
    --write-manifest "$PRE_SIGN_MANIFEST"
  )
  if [[ -n "$DLL_SOURCE_DIR" ]]; then
    pre_args+=(--source-dir "$DLL_SOURCE_DIR")
  fi
  python3 "$VERIFIER" "${pre_args[@]}"
else
  printf '{"layout":"universal-lightweight","patchingRelativePath":null,"dlls":{}}\n' > "$PRE_SIGN_MANIFEST"
fi
end_stage

# 7. codesign-app
begin_stage "codesign-app"
xattr -cr "$APP_BUNDLE"
codesign --force --deep --sign "$CODESIGN_IDENTITY" "$APP_BUNDLE"
echo "    Signed with identity '$CODESIGN_IDENTITY' ($SIGNING_STATUS)"
end_stage

# 8. post-sign-verify
begin_stage "post-sign-verify"
codesign --verify --deep --strict "$APP_BUNDLE"
verify_plist_and_app "$APP_BUNDLE"
if [[ "$CHANNEL" != "lightweight" ]]; then
  python3 "$VERIFIER" \
    --mode post-sign \
    --lock "$LOCK_FILE" \
    --channel "$CHANNEL" \
    --bundle "$STAGED_BUNDLE" \
    --manifest "$PRE_SIGN_MANIFEST"
fi
end_stage

# 9. create-dmg
begin_stage "create-dmg"
rm -rf "$DMG_STAGING_DIR"
mkdir -p "$DMG_STAGING_DIR" "$OUTPUT_DIR"
cp -R "$APP_BUNDLE" "$DMG_STAGING_DIR/$STAGED_APP_NAME"
ln -s /Applications "$DMG_STAGING_DIR/Applications"
rm -f "$DMG_PATH" "$SHA_PATH"
hdiutil create -volname "Tortoise WoW" -fs HFS+ -format UDZO -srcfolder "$DMG_STAGING_DIR" "$DMG_PATH" >/dev/null
[[ -f "$DMG_PATH" ]] || die "DMG was not created at $DMG_PATH"
end_stage

# 10. checksum-dmg
begin_stage "checksum-dmg"
(cd "$OUTPUT_DIR" && shasum -a 256 "$(basename "$DMG_PATH")") | tee "$SHA_PATH"
end_stage

# 11. verify-mounted-dmg
begin_stage "verify-mounted-dmg"
MOUNT_DIR="$(mktemp -d "${TMPDIR:-/tmp}/tortoise-dmg-check.XXXXXX")"
hdiutil attach "$DMG_PATH" -mountpoint "$MOUNT_DIR" -nobrowse -readonly -quiet
MOUNTED_APP="$MOUNT_DIR/$STAGED_APP_NAME"
[[ -d "$MOUNTED_APP" ]] || die "Expected app bundle '$STAGED_APP_NAME' not found in mounted DMG"
verify_plist_and_app "$MOUNTED_APP"
codesign --verify --deep --strict "$MOUNTED_APP"
if [[ "$CHANNEL" != "lightweight" ]]; then
  python3 "$VERIFIER" \
    --mode mounted-dmg \
    --lock "$LOCK_FILE" \
    --channel "$CHANNEL" \
    --bundle "$MOUNTED_APP/Contents/Resources/$BUNDLE_DIR_NAME" \
    --manifest "$PRE_SIGN_MANIFEST"
fi
hdiutil detach "$MOUNT_DIR" -quiet
rm -rf "$MOUNT_DIR"
MOUNT_DIR=""
end_stage

# 12. emit-manifest
begin_stage "emit-manifest"
if [[ -n "$MANIFEST_JSON" ]]; then
  COMMIT_SHA="$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
  GIT_BRANCH="$(git -C "$REPO_ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null || echo unknown)"
  RUNTIME_LOCK_PATH=""
  if [[ "$CHANNEL" == "preview-3.3.0-fex" ]]; then
    RUNTIME_LOCK_PATH="$RUNTIME_DIR/share/wowsilicon/arm64-runtime-lock.json"
  elif [[ "$CHANNEL" != "lightweight" ]]; then
    RUNTIME_LOCK_PATH="$RUNTIME_DIR/share/wowsilicon/runtime-lock.json"
  fi
  APP_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_BUNDLE/Contents/Info.plist" 2>/dev/null || echo unknown)"
  python3 - "$MANIFEST_JSON" "$PRE_SIGN_MANIFEST" "$DMG_PATH" "$SHA_PATH" \
    "$COMMIT_SHA" "$GIT_BRANCH" "$RUNNER_LABEL" "$CHANNEL" \
    "$STAGED_APP_NAME" "$EXPECTED_BUNDLE_ID" "$MIN_MACOS" \
    "$CODESIGN_IDENTITY" "$SIGNING_STATUS" "$RUNTIME_LOCK_PATH" "$APP_VERSION" <<'PY'
import json, pathlib, sys
from datetime import datetime, timezone

(
    out_path,
    dll_manifest_path,
    dmg_path_s,
    sha_path_s,
    commit_sha,
    git_branch,
    runner_label,
    channel,
    app_name,
    bundle_id,
    min_macos,
    codesign_identity,
    signing_status,
    runtime_lock_s,
    app_version,
) = sys.argv[1:16]

dmg_path = pathlib.Path(dmg_path_s)
sha_line = pathlib.Path(sha_path_s).read_text(encoding="utf-8").strip()
dmg_sha256 = sha_line.split()[0]
dll_manifest = json.loads(pathlib.Path(dll_manifest_path).read_text(encoding="utf-8"))
runtime_lock = None
runtime_lock_path = pathlib.Path(runtime_lock_s)
if runtime_lock_path.is_file():
    runtime_lock = json.loads(runtime_lock_path.read_text(encoding="utf-8"))

payload = {
    "schemaVersion": 1,
    "commitSha": commit_sha,
    "branch": git_branch,
    "runnerLabel": runner_label,
    "channel": channel,
    "arch": "arm64",
    "appVersion": app_version,
    "appName": app_name,
    "bundleIdentifier": bundle_id,
    "minimumMacOSVersion": min_macos,
    "codesignIdentity": codesign_identity,
    "signingStatus": signing_status,
    "dmgFilename": dmg_path.name,
    "dmgBytes": dmg_path.stat().st_size,
    "dmgSha256": dmg_sha256,
    "bundleLayout": dll_manifest.get("layout"),
    "patchingRelativePath": dll_manifest.get("patchingRelativePath"),
    "verifiedDlls": dll_manifest.get("dlls", {}),
    "runtimeMetadata": {
        "runtimeRevision": runtime_lock.get("runtimeRevision") if isinstance(runtime_lock, dict) else None,
        "wine": runtime_lock.get("wine") if isinstance(runtime_lock, dict) else None,
        "mtld3d": runtime_lock.get("mtld3d") if isinstance(runtime_lock, dict) else None,
        "fex": runtime_lock.get("fex") if isinstance(runtime_lock, dict) else None,
    },
    "builtAtUtc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
}
dest = pathlib.Path(out_path)
dest.parent.mkdir(parents=True, exist_ok=True)
dest.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8", newline="\n")
print(f"    Wrote build manifest: {dest}")
PY
else
  echo "    --manifest-json not requested; skipping manifest file emission."
fi
end_stage

PIPELINE_STATUS="passed"
echo "DMG packaging & verification passed: $DMG_PATH"
