# Hardware Validation (M4 MacBook Air)

**Status:** Protocol only — **pending M4 hardware/in-game verification**. No launch, renderer, performance, battery, thermal, or in-game result has been recorded for this architecture. Never fabricate FPS, DMG size, memory, or timing numbers.
**Target:** Owner's M4 MacBook Air, using **CI-built unsigned test DMGs only** for final end testing. Open design, compilation, and debugging stay in this repo; do not ask the owner to maintain local Xcode/Swift toolchains.

## 1. Preconditions and safety

1. Native build / DMG packaging requires explicit owner approval and must come from the reviewed feature SHA (non-publishing workflow; `.github/workflows/release.yml` stays disabled).
2. Verify the downloaded DMG against the CI-published SHA-256 and `build-manifest.json` before mounting; mount read-only and verify inventory gates.
3. **Never test against a live game folder or legacy paths:** no `~/WoWSilicon`, `~/.wine`, `~/Library/Application Support/WoWSilicon`, or legacy `TurtleSilicon`. Use only a disposable Turtle WoW `1.18.1` build `7272` copy (and `7979` for fingerprint/universal checks where appropriate).
4. Use isolated app state under `~/Library/Application Support/TortoiseSiliconMod/` and separate bottles/clients per runtime.
5. **Close Wine and the game before switching engines or repairing graphics.** Runtime management refuses while a managed bottle has processes; never force-quit unrelated Wine apps.
6. `VanillaHelpers.dll` stays **disabled by default** (reported FEX launch blocker). `ComfyAtmosphere` and advanced MSAA remain deferred until Stage 5.
7. Record every run; a skipped check is documented, not silently passed.

## 2. Run record template

Copy per session (fields mirror [hardware-test.md](../migration/templates/hardware-test.md) plus runtime-specific evidence):

| Field | Value |
|---|---|
| Date / tester | |
| Mac model / chip / RAM | M4 MacBook Air … |
| macOS version / build | e.g. `26.x (… )` — exact |
| Test DMG filename / CI run ID | |
| DMG SHA-256 / build manifest | |
| Launcher build SHA | |
| Runtime under test | `fex-preview-3.3.0-r18` or `rosetta-v3.2.2-r17` |
| Runtime verification result | `StandardRuntime.verifyInstalled` / UI status |
| Bottle path | `.../Bottles/<runtime-id>` |
| Client path / fingerprint | Disposable copy or `Clients/rosetta-v3.2.2-r17/<hash>`; `WoW.exe` size `4,907,008` B + SHA-256 for build 7272/7979 |
| Graphics backend | `d9vk` (DXVK + Vulkan driver) or `mtld3d` |
| Vulkan driver / ICD | KosmicKrisp or MoltenVK; actual manifest path |
| Loaded `d3d9.dll` path + SHA-256 | Measure on Mac (must match active runtime pin) |
| `dlls.txt` snapshot / loader | List + backup reference; no live edits |
| Resolution / display mode | |
| Scene / duration | |
| Login / world entry / restart / shutdown | Pass / fail + notes |
| Frame pacing / performance observations | Methodology + raw log; no invented FPS |
| Memory / energy / thermal observations | Instruments/measurements; no invented numbers |
| Disk usage | Runtimes, bottle, client, caches, backups |
| Skipped checks / blockers | |
| Conclusion | Verified / failed / blocked |

## 3. Phase A — Install, verification, and host gates

### FEX host
- [ ] Confirm Apple Silicon + macOS **26.5+**. On lower macOS, UI/diagnostics must refuse FEX with a clear macOS 26.5 requirement (do not rely on `.macOS(.v14)` target).
- [ ] Verify runtime manifest/inventory and that installed tree is under `Runtimes/fex-preview-3.3.0-r18/current/` with `Wine/` and `Patching/`.
- [ ] Confirm `bin/wine` is the 240-byte bash wrapper and inner `lib/wine/aarch64-unix/wine.app/Contents/MacOS/wine` is arm64; no wine installed via Rosetta fallback.

### Rosetta host
- [ ] Confirm macOS **26.2+** minimum and Apple Rosetta 2 separate system dependency.
- [ ] Missing Apple Rosetta 2 → clear prompt; explicit Terminal install via Apple `softwareupdate`; no automatic license agreement. Re-probe succeeds afterward.
- [ ] On macOS 26.2–26.4, confirm KosmicKrisp is flagged as requiring 26.5 and choose MoltenVK or MTLD3D.
- [ ] Rosetta install: valid size/SHA-256; staged extraction; read-only DMG mount; clean detach; atomic activation.
- [ ] Failure paths on disposable state: interrupted download/retry, low disk space, invalid hash, symlink/unsafe archive rejection, failed detach, activation failure rollback.

### Lightweight packaging
- [ ] DMG contains both compiled providers + manifests + `universal-runtime` marker; **no** complete Wine runtime, runtime archive, runtime-specific Patching payloads, or upstream app bundle.
- [ ] Measure actual lightweight DMG size (compare against preliminary 10–40 MB estimate) and record.

## 4. Phase B — FEX runtime on M4

- [ ] First FEX launch on a fresh disposable 7272 client copy and fresh `Bottles/fex-preview-3.3.0-r18`.
- [ ] `.d9vk` + KosmicKrisp: record loaded `d3d9.dll` path and SHA-256 (expected `2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab`), Vulkan ICD path, module load trace, login, world entry, restart, clean exit.
- [ ] Verify `lib/wine/aarch64-unix/libvulkan.1.dylib` resolves to `lib/external/libvulkan.1.dylib` (1,555,360 B, `2f2bacd1…`) on macOS; record resolved symlink.
- [ ] **DXVK 1.10.3 `VK_KHR_surface` regression check:** confirm no `VK_KHR_surface` error under the corrected build; if it reproduces, capture actual loaded DLL path/hash, module trace, driver/ICD environment, and `WineOutputClassifier` output. Test **MTLD3D** separately (with confirmation, `d3d9=b`); no automatic retry. Never assume the log identifies DLL provenance.
- [ ] With FEX selected, run Repair Graphics only on a disposable client when testing; verify `d3d9.dll.backup-UUID` created when original differs, installed hash matches Preview pin, and backup restores manually with matching runtime.
- [ ] Shutdown: game exits, no stray managed processes; app quit behavior recorded.
- [ ] Record disk usage for runtime, bottle, cache, client.

## 5. Phase C — Rosetta runtime on M4

- [ ] First Rosetta selection with valid recognized `WoW.exe` (7272 and/or 7979) and link-free source; confirm private overlay under `Clients/rosetta-v3.2.2-r17/<sha256(profileID)>/` and original client unchanged.
- [ ] Source with symlink/special file is refused; occupied overlay target refused; original profile retained on failure.
- [ ] `.d9vk` + MoltenVK: record loaded `d3d9.dll` path/SHA-256 (expected `033cef34…`), ICD path, login, world entry, restart, clean exit.
- [ ] On macOS 26.5+ test KosmicKrisp separately where selected: record `d3d9.dll` hash (expected `61fb0493…`), ICD, rendering, exit.
- [ ] Test MTLD3D separately (`d3d9=b`, `mtld3d v0.7.0`).
- [ ] Test x87 strategies separately (`disabled`, `rosettax87`, `x87sidecar`) and record which is selected/active; Apple Rosetta 2 remains required.
- [ ] Record disk usage for runtime, bottle, overlay, cache.

## 6. Phase D — Switching and profile round trips

- [ ] FEX → Rosetta → FEX switch with Wine closed: profiles retained/swapped, separate bottles untouched, expected reopen prompt, versions.json consistent.
- [ ] Attempt switch/management while Wine running: refused with clear message, no processes stopped.
- [ ] Bottle rotation/restore (`.previous`) with matching engine selected.
- [ ] Runtime rollback (`previous/` → `current/`) when available; repair/reinstall r17 path; uninstall removes managed runtime + rollback but retains clients/bottles.
- [ ] Manual recovery drill on disposable state: quit launcher, archive current `versions.json`, copy matching `versions.json.*.backup` into place, retain orphaned private client untouched, confirm recovery.
- [ ] Confirm saves/addons/settings are not expected to synchronize between copies; document observed differences.

## 7. Phase E — Custom DLLs and mods

- [ ] Confirm FEX blocks active Rosetta helpers (`winerosetta`), `rosettax87`/`x87sidecar`, `VanillaHelpers.dll`, and unprepared FEX loader list.
- [ ] Nine-DLL trial on each runtime separately, disposable already-patched client: review relative order from [dlls-nine.example.txt](../migration/dlls-nine.example.txt), prepare trial, verify backup snapshot text only, run cold start/world entry/reload/quit for each runtime. Do not change renderer during trial.
- [ ] Verify actual behavior in the same session: nampower log, SuperWoW addon events, UnitXP queries, Helpers functionality, atmosphere rendering, transmog, voice, ClassicAPI calls, camera movement. Failure of any one fails the trial; never silently drop a mod.
- [ ] Check `libSiliconPatch` conflicts, actual loader loaded, UnitXP/Camera offset overlap; inspect copied `dlls.txt` and companions before gameplay.
- [ ] Restore loader snapshot on explicit request; crash must not silently remove entries.

## 8. Phase F — Rendering, stability, and power

- [ ] On each runtime with its verified backend: cold start, world entry, reload/UI reload, exit; repeat for stability soak.
- [ ] Record Metal behavior (validation if used), artifact/cursor/input observations, resolution/display mode, and any crash/exit log (`Errors/*.txt`, launcher logs).
- [ ] Measure frame pacing/CPU/GPU/memory/energy/thermal on M4 using a documented method; keep raw results; do not quote estimates as measured FPS.
- [ ] Battery/thermal soak per owner protocol; note ambient conditions and duration.
- [ ] Confirm no stable-release/performance claim is made until all gates pass.

## 9. Evidence checklist

- [ ] Exact DMG SHA-256 and build manifest
- [ ] `swift test` / CI logs for 27 runtime cases and mounted DMG checks (from CI, not M4)
- [ ] Loaded D3D9 path + hash per runtime/backend
- [ ] Runtime verification output and actual module path trace
- [ ] Failure-path outcomes on disposable state
- [ ] Disk usage, switching, rollback, recovery logs
- [ ] Nine-DLL trial evidence per runtime
- [ ] No live client/legacy path touched

Related: [Runtime Test Matrix](RUNTIME_TEST_MATRIX.md) · [Universal Runtime Architecture](../architecture/UNIVERSAL_RUNTIME_ARCHITECTURE.md) · [FEX](../runtime/FEX.md) · [Rosetta](../runtime/ROSETTA.md) · [Client Isolation](../architecture/CLIENT_ISOLATION.md) · [STANDARD-STATUS](../build/STANDARD-STATUS.md) · [CURRENT-STATE](../migration/CURRENT-STATE.md)
