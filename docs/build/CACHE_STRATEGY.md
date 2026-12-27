# Wine Runtime Cache Strategy

This document describes the archive-first caching design for Tortoise Silicon Mod CI builds using [runtime-cache-key.py](../../scripts/ci/runtime-cache-key.py) and [restore-runtime.sh](../../scripts/ci/restore-runtime.sh).

## Archive-First vs. Extracted-Tree Caching

Measured artifact sizes from local inspection and pinned lock files:

| Channel | Compressed Archive | Extracted `Wine/` Tree | Ratio | Files / Symlinks |
|---|---:|---:|---:|---|
| `preview-3.3.0-fex` (`Preview3.3.0`, r18) | `199,199,827` B (~199.2 MB) | `569,826,716` B (~569.8 MB) | ~2.86x | `1,836` regular files, `14` symlinks |
| `r17-rosetta` (`wine-runtime-r17`, r17) | `63,744,856` B (~63.7 MB) | Not measured locally (no extracted r17 copy in workspace) | — | — |

Why CI caches the **original verified archive** instead of the extracted `Wine/` directory:

1. **Smaller cache payload (~2.86x smaller for Preview3.3.0).** Uploading and restoring a single `199.2 MB` ZIP is much cheaper on `actions/cache` storage quota and runner I/O than archiving `569.8 MB` across `1,836` files.
2. **Single integrity boundary.** A single SHA-256 and exact byte-size check validates the entire cached artifact before any file is extracted.
3. **Preservation of macOS metadata, permissions, and symlinks.** Re-tarring an extracted `.app` / `Wine/` tree through generic cache tooling risks dropping executable bits, altering symlinks (`bin/* -> wine`, `lib/wine/aarch64-unix/wine -> wine.app/Contents/MacOS/wine`), or losing macOS bundle structure. Extracting freshly from the original ZIP with `ditto -x -k` (macOS) or `.tar.xz` with `tar -xJf` keeps layout consistent on every run.
4. **Atomic staging & isolation.** DLLs (`libDllLdr.dll`, `d3d9.dll`, `libSiliconPatch.dll`) are verified and staged from the same cached ZIP into `--dll-staging-dir` without mutating tracked `Sources/`.

## Deterministic Cache Key & Schema Invalidation

[runtime-cache-key.py](../../scripts/ci/runtime-cache-key.py) produces an `actions/cache`-safe key with format:

```text
wine-runtime-v<schema>-<channel>-<arch>-r<rev>-<archiveSha8>-<digest16>
```

Inputs included in `<digest16>`:

- Cache schema version (`--schema-version`, default `1`)
- Runtime channel (`preview-3.3.0-fex` or `r17-rosetta`)
- Release tag and runtime revision
- Expected archive name, exact `sizeBytes`, and `sha256`
- Runtime architecture (`arm64` for `preview-3.3.0-fex`, `x86_64` for `r17-rosetta`)
- Component versions (`fex.sourceCommit`, `mtld3d.version`, `dxvk.version`, `kosmickrisp.sdk`, `kosmickrisp.driver`)
- Canonical JSON SHA-256 of `dllResources` (`preview-3.3.0-fex`) or `overlays` (`r17-rosetta`)
- LF-normalized SHA-256 of `scripts/ci/restore-runtime.sh` (or `"absent"`)
- LF-normalized SHA-256 of the channel's lock JSON file(s)

Normalizing `\r\n` to `\n` before hashing text inputs keeps cache keys identical across Windows, Linux, and macOS runners.

### Detecting Stale Keys

Use `--check-key` to classify a previously recorded cache key:

| Exit Code | Status | Meaning |
|---:|---|---|
| `0` | `fresh` | Exact match with current schema and inputs |
| `2` | `stale-schema` | Key format valid, but schema integer changed |
| `3` | `stale-inputs` | Schema matches, but lock/component/script hash changed |
| `4` | `invalid-key` | Key does not match the `wine-runtime-v...` schema format |

## Corruption, Truncation, and Offline Fallback

[restore-runtime.sh](../../scripts/ci/restore-runtime.sh) never trusts a cache hit on filename alone. Before extracting, it verifies:

1. Cached archive path is **not a symlink** and **is a regular file**.
2. Exact byte size (`sizeBytes`).
3. Exact SHA-256 (`sha256`).

Failure handling:

- **Online mode (default):** Logs `WARNING: cache_status=corrupt-fallback` (or `cache_status=miss`), downloads to a temporary file inside `--staging-dir` via `curl -fL --retry 3 --retry-all-errors`, verifies `sizeBytes` + `sha256`, and atomically replaces the cached archive (`mv -f`, staging via a sibling temp file first if `--staging-dir` and `--cache-dir` are on different filesystems).
- **Offline mode (`--offline`):** Fails closed (exit `1`) with `cache_status=corrupt-offline-fail` or `cache_status=miss-offline-fail` without touching `--runtime-dir`.
- **Verify-only mode (`--verify-only`):** Validates cached archive (and `--runtime-dir` if present) without downloading or modifying any runtime files.
- **Dry-run mode (`--dry-run`):** Prints the resolved restore plan and performs zero network calls, extractions, or writes.

## Disk Space Preflight & Atomic Promotion

- Before extraction, `restore-runtime.sh` runs a best-effort portable `df -Pk` check on both `--staging-dir` and the parent of `--runtime-dir`:
  - `preview-3.3.0-fex`: requires `1,500,000` KiB (~1.5 GB) free for ZIP unpack + `Wine/` verification + promotion.
  - `r17-rosetta`: requires `500,000` KiB (~500 MB) free.
- If `df -Pk` reports insufficient space, restoration fails closed before extracting.
- Extraction and all validation checks happen in a temporary work directory under `--staging-dir`. Promotion to `--runtime-dir` (and optional `--dll-staging-dir`) uses a sibling backup and `EXIT` trap rollback so an interrupted or failed restore never leaves a broken runtime tree behind.

## Metrics Output (`--metrics-json`)

When `--metrics-json <path>` is supplied (and `--dry-run` is not set), `restore-runtime.sh` writes a JSON report on both success and failure containing:

- `schemaVersion`, `channel`, `releaseTag`, `runtimeRevision`, `runtimeArch`
- `archiveName`, `archiveSizeBytes`, `archiveSha256`
- `cacheStatus`, `offline`, `verifyOnly`, `result` (`"ok"` or `"error"`)
- `downloadSeconds`, `verifySeconds`, `extractSeconds`, `promoteSeconds`, `totalSeconds`
- `runtimeDir`, `dllStagingDir`

## Proposed GitHub Actions Integration Snippet

> Note: `.github/workflows/*` is maintained separately; this snippet is proposed documentation only.

```yaml
- name: Compute runtime cache key
  id: runtime-key
  env:
    RUNTIME_CHANNEL: ${{ inputs.runtime_channel || 'preview-3.3.0-fex' }}
  run: echo "cache_key=$(python3 scripts/ci/runtime-cache-key.py --channel "$RUNTIME_CHANNEL")" >> "$GITHUB_OUTPUT"

- name: Restore pinned Wine runtime archive cache
  id: runtime-cache
  uses: actions/cache/restore@v4
  with:
    path: .cache/wine-runtime
    key: ${{ steps.runtime-key.outputs.cache_key }}

- name: Restore and verify Wine runtime
  id: runtime-restore
  env:
    RUNTIME_CHANNEL: ${{ inputs.runtime_channel || 'preview-3.3.0-fex' }}
  run: |
    bash scripts/ci/restore-runtime.sh \
      --channel "$RUNTIME_CHANNEL" \
      --cache-dir "$PWD/.cache/wine-runtime" \
      --staging-dir "$PWD/.build/runtime-staging" \
      --runtime-dir "$PWD/.wine-runtime" \
      --dll-staging-dir "$PWD/.build/runtime-dlls" \
      --metrics-json "$PWD/.build/ci-timings/runtime-restore-metrics.json"

- name: Save pinned Wine runtime archive cache
  if: steps.runtime-cache.outputs.cache-hit != 'true' && steps.runtime-restore.outcome == 'success'
  uses: actions/cache/save@v4
  with:
    path: .cache/wine-runtime
    key: ${{ steps.runtime-key.outputs.cache_key }}
```
