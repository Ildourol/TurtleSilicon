#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
Usage: restore-runtime.sh \
  --channel <preview-3.3.0-fex|r17-rosetta> \
  --runtime-dir <path> \
  --cache-dir <path> \
  --staging-dir <path> \
  [--dll-staging-dir <path>] \
  [--metrics-json <path>] \
  [--repository <owner/repo>] \
  [--dry-run] \
  [--offline] \
  [--verify-only]
EOF
  exit 1
}

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../.." && pwd)"

channel=""
runtime_dir=""
cache_dir=""
staging_dir=""
dll_staging_dir=""
metrics_json=""
repository=""
dry_run=false
offline=false
verify_only=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --channel)
      [[ $# -ge 2 ]] || usage
      channel="$2"
      shift 2
      ;;
    --runtime-dir)
      [[ $# -ge 2 ]] || usage
      runtime_dir="$2"
      shift 2
      ;;
    --cache-dir)
      [[ $# -ge 2 ]] || usage
      cache_dir="$2"
      shift 2
      ;;
    --staging-dir)
      [[ $# -ge 2 ]] || usage
      staging_dir="$2"
      shift 2
      ;;
    --dll-staging-dir)
      [[ $# -ge 2 ]] || usage
      dll_staging_dir="$2"
      shift 2
      ;;
    --metrics-json)
      [[ $# -ge 2 ]] || usage
      metrics_json="$2"
      shift 2
      ;;
    --repository)
      [[ $# -ge 2 ]] || usage
      repository="$2"
      shift 2
      ;;
    --dry-run)
      dry_run=true
      shift
      ;;
    --offline)
      offline=true
      shift
      ;;
    --verify-only)
      verify_only=true
      shift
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

[[ -n "$channel" && -n "$runtime_dir" && -n "$cache_dir" && -n "$staging_dir" ]] || usage

case "$channel" in
  preview-3.3.0-fex|r17-rosetta) ;;
  *)
    echo "Unsupported runtime channel: $channel" >&2
    exit 1
    ;;
esac

command -v python3 >/dev/null 2>&1 || {
  echo "Required command not found: python3" >&2
  exit 1
}

# Load lock metadata via python3 so parsing is strict and portable.
if [[ "$channel" == "preview-3.3.0-fex" ]]; then
  lock_file="$repo_root/Packaging/WineRuntime/preview-runtime-lock.json"
  min_free_kb=1500000
else
  lock_file="$repo_root/Packaging/WineRuntime/artifact-lock.json"
  min_free_kb=500000
fi

[[ -f "$lock_file" ]] || {
  echo "Lock file not found: $lock_file" >&2
  exit 1
}

meta_lines="$(python3 - "$channel" "$lock_file" "$repository" <<'PY'
import json, pathlib, re, sys

channel, lock_path, repo_override = sys.argv[1], pathlib.Path(sys.argv[2]), sys.argv[3]
data = json.loads(lock_path.read_text(encoding="utf-8"))
sha = data["sha256"]
if not isinstance(sha, str) or not re.fullmatch(r"[0-9a-f]{64}", sha):
    raise SystemExit(f"Invalid sha256 in {lock_path}: {sha!r}")

release_tag = str(data["releaseTag"])
runtime_rev = str(data["runtimeRevision"])
asset_name = str(data["asset"])
size_bytes = str(int(data["sizeBytes"]))

if channel == "preview-3.3.0-fex":
    repo = repo_override or str(data.get("repository") or "WoWSilicon/WoWSilicon")
    if repo_override:
        download_url = f"https://github.com/{repo}/releases/download/{release_tag}/{asset_name}"
    else:
        download_url = str(data.get("downloadUrl") or f"https://github.com/{repo}/releases/download/{release_tag}/{asset_name}")
    runtime_arch = str(data.get("runtimeArch") or "arm64")
    min_macos = str(data.get("macOSMinimumVersion") or "unspecified")
else:
    repo = repo_override or "WoWSilicon/WoWSilicon"
    download_url = f"https://github.com/{repo}/releases/download/{release_tag}/{asset_name}"
    runtime_arch = "x86_64"
    min_macos = "unspecified"

for val in (release_tag, runtime_rev, asset_name, size_bytes, sha, repo, download_url, runtime_arch, min_macos):
    print(val)
PY
)"
meta_lines="$(printf '%s\n' "$meta_lines" | tr -d '\r')"

{
  IFS= read -r release_tag
  IFS= read -r runtime_rev
  IFS= read -r asset_name
  IFS= read -r expected_size
  IFS= read -r expected_sha256
  IFS= read -r resolved_repository
  IFS= read -r download_url
  IFS= read -r runtime_arch
  IFS= read -r min_macos
} <<< "$meta_lines"

cache_archive="$cache_dir/$asset_name"

# Timing and status telemetry.
start_ts="$(date +%s)"
download_seconds=0
verify_seconds=0
extract_seconds=0
promote_seconds=0
cache_status="unknown"
result_status="error"
work_dir=""
runtime_backup=""
runtime_promoted=false
runtime_target_parent=""
runtime_stage_sibling=""
dll_backup=""
dll_promoted=false
dll_stage_sibling=""

write_metrics() {
  local end_ts total_seconds
  [[ -n "$metrics_json" && "$dry_run" == false ]] || return 0
  end_ts="$(date +%s)"
  total_seconds=$((end_ts - start_ts))
  mkdir -p "$(dirname "$metrics_json")"
  python3 - "$metrics_json" "$channel" "$release_tag" "$runtime_rev" "$asset_name" \
    "$expected_size" "$expected_sha256" "$runtime_arch" "$cache_status" \
    "$offline" "$verify_only" "$download_seconds" "$verify_seconds" \
    "$extract_seconds" "$promote_seconds" "$total_seconds" \
    "$runtime_dir" "$dll_staging_dir" "$result_status" <<'PY'
import json, pathlib, sys
(
    out_path, channel, release_tag, runtime_rev, asset_name,
    size_bytes, sha256, arch, cache_status,
    offline, verify_only, dl_s, ver_s, ext_s, pro_s, tot_s,
    runtime_dir, dll_dir, result_status,
) = sys.argv[1:]
payload = {
    "schemaVersion": 1,
    "channel": channel,
    "releaseTag": release_tag,
    "runtimeRevision": int(runtime_rev),
    "archiveName": asset_name,
    "archiveSizeBytes": int(size_bytes),
    "archiveSha256": sha256,
    "runtimeArch": arch,
    "cacheStatus": cache_status,
    "offline": offline == "true",
    "verifyOnly": verify_only == "true",
    "downloadSeconds": int(dl_s),
    "verifySeconds": int(ver_s),
    "extractSeconds": int(ext_s),
    "promoteSeconds": int(pro_s),
    "totalSeconds": int(tot_s),
    "runtimeDir": runtime_dir,
    "dllStagingDir": dll_dir or None,
    "result": result_status,
}
pathlib.Path(out_path).write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
PY
}

cleanup() {
  local exit_code=$?
  # Restore previous runtime if promotion failed after moving it aside.
  if [[ "$runtime_promoted" == false && -n "$runtime_backup" && -e "$runtime_backup" && ! -e "$runtime_dir" ]]; then
    mv "$runtime_backup" "$runtime_dir" 2>/dev/null || true
  fi
  if [[ "$dll_promoted" == false && -n "$dll_backup" && -e "$dll_backup" && -n "$dll_staging_dir" && ! -e "$dll_staging_dir" ]]; then
    mv "$dll_backup" "$dll_staging_dir" 2>/dev/null || true
  fi
  [[ -n "$runtime_stage_sibling" ]] && rm -rf "$runtime_stage_sibling" 2>/dev/null || true
  [[ -n "$dll_stage_sibling" ]] && rm -rf "$dll_stage_sibling" 2>/dev/null || true
  [[ -n "$work_dir" ]] && rm -rf "$work_dir" 2>/dev/null || true
  if [[ $exit_code -ne 0 ]]; then
    result_status="error"
  fi
  write_metrics || true
}
trap cleanup EXIT

sha256_file() {
  local target="$1"
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$target" | awk '{print $1}'
  elif command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$target" | awk '{print $1}'
  else
    python3 -c 'import hashlib, pathlib, sys; print(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$target"
  fi
}

file_size_bytes() {
  wc -c < "$1" | tr -d '[:space:]'
}

verify_archive() {
  local archive_path="$1"
  local label="$2"
  local actual_size actual_sha

  if [[ -L "$archive_path" ]]; then
    echo "WARNING: $label is a symlink (rejected): $archive_path" >&2
    return 1
  fi
  if [[ ! -f "$archive_path" ]]; then
    echo "WARNING: $label is missing or not a regular file: $archive_path" >&2
    return 1
  fi
  actual_size="$(file_size_bytes "$archive_path")"
  if [[ "$actual_size" != "$expected_size" ]]; then
    echo "WARNING: $label size mismatch: expected $expected_size, got $actual_size" >&2
    return 1
  fi
  actual_sha="$(sha256_file "$archive_path")"
  if [[ "$actual_sha" != "$expected_sha256" ]]; then
    echo "WARNING: $label SHA-256 mismatch: expected $expected_sha256, got $actual_sha" >&2
    return 1
  fi
  return 0
}

check_free_space() {
  local target_path="$1"
  local required_kb="$2"
  local probe="$target_path"
  local avail_kb=""

  while [[ ! -e "$probe" ]]; do
    local parent
    parent="$(dirname "$probe")"
    [[ "$parent" != "$probe" ]] || break
    probe="$parent"
  done

  if ! command -v df >/dev/null 2>&1; then
    echo "WARNING: df command unavailable; skipping free-space preflight for $target_path" >&2
    return 0
  fi

  avail_kb="$(df -Pk "$probe" 2>/dev/null | awk 'NR==2 {print $4}')" || true
  if [[ ! "$avail_kb" =~ ^[0-9]+$ ]]; then
    echo "WARNING: Could not parse free disk space for $probe via df -Pk; continuing best-effort" >&2
    return 0
  fi

  if (( avail_kb < required_kb )); then
    echo "ERROR: Insufficient free disk space at $probe: ${avail_kb} KiB available, ${required_kb} KiB required" >&2
    return 1
  fi
  return 0
}

device_id() {
  local target="$1"
  if stat -f '%d' "$target" >/dev/null 2>&1; then
    stat -f '%d' "$target"
  elif stat -c '%d' "$target" >/dev/null 2>&1; then
    stat -c '%d' "$target"
  else
    echo ""
  fi
}

copy_preserving_links() {
  local src="$1"
  local dst="$2"
  if [[ "$(uname -s)" == "Darwin" ]] && command -v ditto >/dev/null 2>&1; then
    ditto "$src" "$dst"
  else
    cp -R -P "$src" "$dst"
  fi
}

verify_preview_runtime() {
  local target_runtime="$1"
  local target_dll_dir="$2"
  local check_dlls="$3"

  python3 - "$lock_file" "$target_runtime" "$target_dll_dir" "$check_dlls" <<'PY'
import hashlib, json, os, pathlib, sys

lock_path = pathlib.Path(sys.argv[1])
runtime_dir = pathlib.Path(sys.argv[2])
dll_dir_arg = sys.argv[3]
check_dlls = sys.argv[4] == "true"

lock = json.loads(lock_path.read_text(encoding="utf-8"))

if not runtime_dir.is_dir():
    raise SystemExit(f"Runtime directory missing: {runtime_dir}")

runtime_resolved = runtime_dir.resolve()

def ensure_contained(path: pathlib.Path, label: str) -> pathlib.Path:
    resolved = path.resolve()
    try:
        resolved.relative_to(runtime_resolved)
    except ValueError as exc:
        raise SystemExit(f"Symlink escapes runtime directory for {label}: {path} -> {resolved}") from exc
    return resolved

def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

for rel in lock.get("requiredRuntimeFiles", []):
    p = runtime_dir / rel
    if p.is_symlink() and not p.exists():
        raise SystemExit(f"Broken symlink for required runtime file: {p}")
    if not p.exists():
        raise SystemExit(f"Required runtime file missing: {p}")
    ensure_contained(p, f"requiredRuntimeFiles:{rel}")

for rel in lock.get("requiredExecutables", []):
    p = runtime_dir / rel
    if p.is_symlink() and not p.exists():
        raise SystemExit(f"Broken symlink for required executable: {p}")
    if not p.exists():
        raise SystemExit(f"Required runtime executable missing: {p}")
    resolved = ensure_contained(p, f"requiredExecutables:{rel}")
    if not os.access(resolved, os.X_OK):
        raise SystemExit(f"Required runtime executable is not executable: {p}")

for rel in lock.get("requiredLicenseEntries", []):
    p = runtime_dir / rel
    if p.is_symlink() and not p.exists():
        raise SystemExit(f"Broken symlink for required license file: {p}")
    if not p.exists():
        raise SystemExit(f"Required license file missing: {p}")
    resolved = ensure_contained(p, f"requiredLicenseEntries:{rel}")
    if not resolved.is_file() or resolved.stat().st_size == 0:
        raise SystemExit(f"Required license file missing or empty: {p}")

arm64_lock_path = runtime_dir / "share/wowsilicon/arm64-runtime-lock.json"
if arm64_lock_path.is_symlink():
    raise SystemExit(f"arm64-runtime-lock.json must be a regular file, not a symlink: {arm64_lock_path}")
if not arm64_lock_path.is_file():
    raise SystemExit(f"Missing arm64-runtime-lock.json: {arm64_lock_path}")
expected_arm64_lock_sha = lock["wine"].get("arm64RuntimeLockSha256")
if expected_arm64_lock_sha:
    actual_arm64_lock_sha = sha256_file(arm64_lock_path)
    if actual_arm64_lock_sha != expected_arm64_lock_sha:
        raise SystemExit(
            f"arm64-runtime-lock.json SHA-256 mismatch: expected {expected_arm64_lock_sha}, got {actual_arm64_lock_sha}"
        )
arm64_lock = json.loads(arm64_lock_path.read_text(encoding="utf-8"))
if arm64_lock.get("schemaVersion") != 1:
    raise SystemExit(f"Unexpected arm64-runtime-lock schemaVersion: {arm64_lock.get('schemaVersion')!r}")
expected_commit = lock["wine"]["commit"]
if arm64_lock.get("wineCommit") != expected_commit:
    raise SystemExit(
        f"arm64-runtime-lock wineCommit mismatch: expected {expected_commit}, got {arm64_lock.get('wineCommit')!r}"
    )
expected_min_os = lock["macOSMinimumVersion"]
if arm64_lock.get("macOSMinimumVersion") != expected_min_os:
    raise SystemExit(
        f"arm64-runtime-lock macOSMinimumVersion mismatch: expected {expected_min_os}, got {arm64_lock.get('macOSMinimumVersion')!r}"
    )

# Verify every file (and contained symlink target) hash recorded inside arm64-runtime-lock.json.
file_hashes = arm64_lock.get("files", {})
if not isinstance(file_hashes, dict) or not file_hashes:
    raise SystemExit("arm64-runtime-lock.json contains no file hashes")

for rel, expected_hash in file_hashes.items():
    p = runtime_dir / rel
    if p.is_symlink():
        if not p.exists():
            raise SystemExit(f"Broken symlink in arm64-runtime-lock files: {p}")
        target = ensure_contained(p, f"files:{rel}")
        if not target.is_file():
            raise SystemExit(f"Symlink target is not a regular file for {rel}: {target}")
        actual_hash = sha256_file(target)
        if actual_hash != expected_hash:
            raise SystemExit(f"SHA-256 mismatch for symlink target {rel} -> {target}: expected {expected_hash}, got {actual_hash}")
        continue
    if not p.is_file():
        raise SystemExit(f"Missing file listed in arm64-runtime-lock.json: {p}")
    actual_hash = sha256_file(p)
    if actual_hash != expected_hash:
        raise SystemExit(f"SHA-256 mismatch for {rel}: expected {expected_hash}, got {actual_hash}")

if check_dlls and dll_dir_arg:
    dll_root = pathlib.Path(dll_dir_arg)
    for entry in lock.get("dllResources", []):
        rel = entry["relativePath"]
        expected_size = int(entry["sizeBytes"])
        expected_sha = entry["sha256"]
        p = dll_root / rel
        if p.is_symlink():
            raise SystemExit(f"DLL resource must be a regular file, not a symlink: {p}")
        if not p.is_file():
            raise SystemExit(f"Required DLL resource missing: {p}")
        actual_size = p.stat().st_size
        if actual_size != expected_size:
            raise SystemExit(f"DLL size mismatch for {rel}: expected {expected_size}, got {actual_size}")
        actual_sha = sha256_file(p)
        if actual_sha != expected_sha:
            raise SystemExit(f"DLL SHA-256 mismatch for {rel}: expected {expected_sha}, got {actual_sha}")

print(f"Verified Preview runtime ({len(file_hashes)} manifest file hashes checked).")
PY
}

stage_preview_dlls() {
  local app_dir="$1"
  local dst_root="$2"
  python3 - "$lock_file" "$app_dir" "$dst_root" <<'PY'
import hashlib, json, pathlib, shutil, sys

lock = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
app_dir = pathlib.Path(sys.argv[2])
dst_root = pathlib.Path(sys.argv[3])
src_base = app_dir / lock["dllBundleBasePath"]

def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

for entry in lock["dllResources"]:
    rel = entry["relativePath"]
    expected_size = int(entry["sizeBytes"])
    expected_sha = entry["sha256"]
    src = src_base / rel
    if src.is_symlink():
        raise SystemExit(f"Archive DLL entry must not be a symlink: {src}")
    if not src.is_file():
        raise SystemExit(f"Archive DLL entry missing: {src}")
    if src.stat().st_size != expected_size:
        raise SystemExit(
            f"Archive DLL size mismatch for {rel}: expected {expected_size}, got {src.stat().st_size}"
        )
    actual_sha = sha256_file(src)
    if actual_sha != expected_sha:
        raise SystemExit(
            f"Archive DLL SHA-256 mismatch for {rel}: expected {expected_sha}, got {actual_sha}"
        )

    dst = dst_root / rel
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, dst, follow_symlinks=False)
    if dst.is_symlink() or not dst.is_file():
        raise SystemExit(f"Staged DLL is not a regular file: {dst}")
    if dst.stat().st_size != expected_size or sha256_file(dst) != expected_sha:
        raise SystemExit(f"Staged DLL failed post-copy verification: {dst}")

print(f"Verified and staged {len(lock['dllResources'])} pinned DLLs into {dst_root}")
PY
}

if [[ "$dry_run" == true ]]; then
  cache_status="dry-run"
  result_status="ok"
  cat <<EOF
DRY RUN — Wine runtime restore plan
  channel:         $channel
  releaseTag:      $release_tag (r$runtime_rev)
  runtimeArch:     $runtime_arch
  repository:      $resolved_repository
  downloadUrl:     $download_url
  asset:           $asset_name ($expected_size bytes)
  sha256:          $expected_sha256
  cacheArchive:    $cache_archive
  stagingDir:      $staging_dir
  runtimeDir:      $runtime_dir
  dllStagingDir:   ${dll_staging_dir:-<none>}
  offline:         $offline
  verifyOnly:      $verify_only
  minFreeSpaceKiB: $min_free_kb
  metricsJson:     ${metrics_json:-<none>}
EOF
  exit 0
fi

# Verify-only mode: never downloads and never modifies --runtime-dir or --dll-staging-dir.
if [[ "$verify_only" == true ]]; then
  t0="$(date +%s)"
  if verify_archive "$cache_archive" "Cached archive"; then
    cache_status="hit"
    echo "cache_status=hit ($cache_archive verified: $expected_size bytes, sha256=$expected_sha256)"
  elif [[ -e "$cache_archive" || -L "$cache_archive" ]]; then
    cache_status="corrupt-verify-fail"
    echo "ERROR: Cached archive failed verification (verify-only mode): $cache_archive" >&2
    exit 1
  else
    cache_status="miss-verify-fail"
    echo "ERROR: Cached archive missing (verify-only mode): $cache_archive" >&2
    exit 1
  fi

  if [[ -d "$runtime_dir" ]]; then
    if [[ "$channel" == "preview-3.3.0-fex" ]]; then
      check_dlls="false"
      [[ -n "$dll_staging_dir" && -d "$dll_staging_dir" ]] && check_dlls="true"
      verify_preview_runtime "$runtime_dir" "$dll_staging_dir" "$check_dlls"
    else
      "$repo_root/tools/wine-runtime/validate.sh" --runtime "$runtime_dir"
    fi
  else
    echo "Runtime directory not present; verified cached archive only: $runtime_dir"
  fi
  verify_seconds=$(( $(date +%s) - t0 ))
  result_status="ok"
  exit 0
fi

# Ensure directories exist before staging and disk-space checks.
mkdir -p "$cache_dir" "$staging_dir"
runtime_target_parent="$(dirname "$runtime_dir")"
mkdir -p "$runtime_target_parent"
work_dir="$(mktemp -d "$staging_dir/runtime-work.XXXXXX")"

# Step 1: Check cache first (archive-first strategy).
t0="$(date +%s)"
need_download=false
if [[ -e "$cache_archive" || -L "$cache_archive" ]]; then
  if verify_archive "$cache_archive" "Cached archive"; then
    cache_status="hit"
    echo "cache_status=hit ($cache_archive verified)"
  else
    if [[ "$offline" == true ]]; then
      cache_status="corrupt-offline-fail"
      echo "ERROR: cache_status=corrupt-offline-fail — refusing to download in --offline mode" >&2
      exit 1
    fi
    cache_status="corrupt-fallback"
    echo "WARNING: cache_status=corrupt-fallback — cached archive failed integrity check, re-downloading" >&2
    need_download=true
  fi
else
  if [[ "$offline" == true ]]; then
    cache_status="miss-offline-fail"
    echo "ERROR: cache_status=miss-offline-fail — cached archive missing in --offline mode: $cache_archive" >&2
    exit 1
  fi
  cache_status="miss"
  echo "cache_status=miss — downloading pinned archive"
  need_download=true
fi
verify_seconds=$(( $(date +%s) - t0 ))

# Step 2: Download into staging dir and atomically update cache if needed.
if [[ "$need_download" == true ]]; then
  command -v curl >/dev/null 2>&1 || {
    echo "Required command not found: curl" >&2
    exit 1
  }
  dl_tmp="$work_dir/$asset_name.part"
  t0="$(date +%s)"
  echo "Downloading $download_url ..."
  curl -fL --retry 3 --retry-all-errors --progress-bar -o "$dl_tmp" "$download_url"
  download_seconds=$(( $(date +%s) - t0 ))

  t0="$(date +%s)"
  verify_archive "$dl_tmp" "Downloaded archive" || {
    echo "ERROR: Downloaded archive failed size/SHA-256 verification; cache left unchanged" >&2
    exit 1
  }
  verify_seconds=$(( verify_seconds + $(date +%s) - t0 ))

  if [[ "$(device_id "$work_dir")" == "$(device_id "$cache_dir")" && -n "$(device_id "$cache_dir")" ]]; then
    mv -f "$dl_tmp" "$cache_archive"
  else
    cache_tmp="$cache_dir/.${asset_name}.tmp.$$"
    cp -p "$dl_tmp" "$cache_tmp"
    verify_archive "$cache_tmp" "Staged cache archive" || {
      rm -f "$cache_tmp"
      exit 1
    }
    mv -f "$cache_tmp" "$cache_archive"
    rm -f "$dl_tmp"
  fi
fi

# Step 3: Free-space preflight before extraction.
check_free_space "$staging_dir" "$min_free_kb"
check_free_space "$runtime_target_parent" "$min_free_kb"

# Step 4: Extract into a clean staging directory and validate thoroughly.
t0="$(date +%s)"
staged_runtime="$work_dir/runtime"
staged_dlls="$work_dir/dlls"

if [[ "$channel" == "preview-3.3.0-fex" ]]; then
  unpacked_dir="$work_dir/unpacked"
  mkdir -p "$unpacked_dir"
  if [[ "$(uname -s)" == "Darwin" ]] && command -v ditto >/dev/null 2>&1; then
    ditto -x -k "$cache_archive" "$unpacked_dir"
  elif command -v unzip >/dev/null 2>&1; then
    echo "WARNING: ditto unavailable; using unzip fallback (macOS metadata/xattrs may differ)" >&2
    unzip -q "$cache_archive" -d "$unpacked_dir"
  else
    echo "ERROR: Neither ditto nor unzip is available to extract $cache_archive" >&2
    exit 1
  fi

  app_dir="$(find "$unpacked_dir" -maxdepth 2 -name '*.app' -print -quit)"
  [[ -n "$app_dir" && -d "$app_dir/Contents/Resources/Wine" ]] || {
    echo "ERROR: Extracted archive does not contain Contents/Resources/Wine inside a .app bundle" >&2
    exit 1
  }

  mv "$app_dir/Contents/Resources/Wine" "$staged_runtime"
  extract_seconds=$(( $(date +%s) - t0 ))

  t0="$(date +%s)"
  if [[ -n "$dll_staging_dir" ]]; then
    mkdir -p "$staged_dlls"
    stage_preview_dlls "$app_dir" "$staged_dlls"
    verify_preview_runtime "$staged_runtime" "$staged_dlls" "true"
  else
    verify_preview_runtime "$staged_runtime" "" "false"
  fi
  verify_seconds=$(( verify_seconds + $(date +%s) - t0 ))
else
  command -v tar >/dev/null 2>&1 || {
    echo "Required command not found: tar" >&2
    exit 1
  }
  archive_root="$(tar -tJf "$cache_archive" | sed -n '1p')"
  [[ "$archive_root" == ".wine-runtime/" ]] || {
    echo "ERROR: Unexpected Wine runtime archive root: $archive_root" >&2
    exit 1
  }
  mkdir -p "$staged_runtime"
  tar -xJf "$cache_archive" --strip-components 1 -C "$staged_runtime"
  extract_seconds=$(( $(date +%s) - t0 ))

  t0="$(date +%s)"
  "$repo_root/tools/wine-runtime/validate.sh" --runtime "$staged_runtime"
  verify_seconds=$(( verify_seconds + $(date +%s) - t0 ))
fi

# Step 5: Atomically promote validated runtime (and optional staged DLLs).
t0="$(date +%s)"
runtime_dev="$(device_id "$runtime_target_parent")"
work_dev="$(device_id "$work_dir")"

if [[ "$runtime_dev" == "$work_dev" && -n "$runtime_dev" ]]; then
  runtime_promote_src="$staged_runtime"
else
  runtime_stage_sibling="$(mktemp -d "$runtime_target_parent/.runtime-promote.XXXXXX")"
  rm -rf "$runtime_stage_sibling"
  copy_preserving_links "$staged_runtime" "$runtime_stage_sibling"
  runtime_promote_src="$runtime_stage_sibling"
fi

if [[ -e "$runtime_dir" || -L "$runtime_dir" ]]; then
  runtime_backup="$runtime_target_parent/.runtime-backup.$$"
  rm -rf "$runtime_backup"
  mv "$runtime_dir" "$runtime_backup"
fi

mv "$runtime_promote_src" "$runtime_dir"
runtime_promoted=true
runtime_stage_sibling=""
if [[ -n "$runtime_backup" && -e "$runtime_backup" ]]; then
  rm -rf "$runtime_backup"
  runtime_backup=""
fi

if [[ "$channel" == "preview-3.3.0-fex" && -n "$dll_staging_dir" ]]; then
  dll_target_parent="$(dirname "$dll_staging_dir")"
  mkdir -p "$dll_target_parent"
  dll_dev="$(device_id "$dll_target_parent")"
  if [[ "$dll_dev" == "$work_dev" && -n "$dll_dev" ]]; then
    dll_promote_src="$staged_dlls"
  else
    dll_stage_sibling="$(mktemp -d "$dll_target_parent/.dll-promote.XXXXXX")"
    rm -rf "$dll_stage_sibling"
    copy_preserving_links "$staged_dlls" "$dll_stage_sibling"
    dll_promote_src="$dll_stage_sibling"
  fi
  if [[ -e "$dll_staging_dir" || -L "$dll_staging_dir" ]]; then
    dll_backup="$dll_target_parent/.dll-backup.$$"
    rm -rf "$dll_backup"
    mv "$dll_staging_dir" "$dll_backup"
  fi
  mv "$dll_promote_src" "$dll_staging_dir"
  dll_promoted=true
  dll_stage_sibling=""
  if [[ -n "$dll_backup" && -e "$dll_backup" ]]; then
    rm -rf "$dll_backup"
    dll_backup=""
  fi
fi

promote_seconds=$(( $(date +%s) - t0 ))
result_status="ok"
echo "Restored $channel ($release_tag, cache_status=$cache_status) at $runtime_dir"
