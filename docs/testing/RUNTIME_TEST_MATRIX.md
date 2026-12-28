# Runtime Test Matrix

**Purpose:** Track required tests for the universal on-demand runtime architecture and record evidence without over-claiming.
**Status language:** Every case starts as **Not run** unless an executed command/record is cited. Windows/Linux offline checks never count as macOS compilation, Swift test execution, runtime launch, Apple GPU rendering, or in-game verification.

## 1. Evidence layers

| Layer | Where | Counts toward |
|---|---|---|
| Offline documentation/static checks | Windows T3 Code / Linux (Python 3.9+, Git) | Documentation links/whitespace, static script analysis |
| Offline archive inspection | Windows (no execution) | Archive hash/size, symlink inventory, Mach-O headers/minos, license inventory |
| macOS CI compilation & generated unit tests | GitHub Actions macOS runner (approval required) | `swift build`, `swift test`, synthetic installer tests, packaged/mounted DMG checks |
| M4 hardware end testing | Owner's M4 MacBook Air (disposable copies) | Launch/shutdown, rendering, input, battery/thermal, in-game behavior |

Commands for offline checks (run from repo root; only when appropriate):

```sh
python scripts/check-migration-docs.py
python scripts/check-linux-static.py
python -B -m unittest discover -s scripts/ci/tests
git diff --check
```

macOS commands are **not runnable on Windows/Linux** and require explicit approval:

```sh
swift build
swift test
make bundle
```

Note: `STANDARD-STATUS.md` reports 27 new runtime cases as **pending approval** for native build/macOS tests; installer mocks do not establish end-to-end activation. Do not mark any case below passed until the run log exists.

## 2. Manifest and schema tests

| ID | Case | Expected | Layer | Status |
|---|---|---|---|---|
| MAN-01 | Decode both `Packaging/RuntimeManifests/*.json` as `RuntimeReleaseManifest` | Valid schemaVersion 2; IDs match descriptors | macOS CI | Not run |
| MAN-02 | Reject manifest with mismatched `id` | `loadManifest` returns nil | macOS CI | Not run |
| MAN-03 | Reject manifest containing unknown/script fields or malformed JSON | Decode fails | macOS CI | Not run |
| MAN-04 | Archive size mismatch (expected vs actual) | Typed size error; no extraction | macOS CI synthetic | Not run |
| MAN-05 | Archive SHA-256 mismatch | Typed checksum error; no promotion | macOS CI synthetic | Not run |
| MAN-06 | Required file missing / wrong hash / wrong size | Verification fails closed | macOS CI synthetic | Not run |
| MAN-07 | Wrong Mach-O architecture (e.g. x86_64 where arm64 expected) | Architecture mismatch error | macOS CI synthetic | Not run |
| MAN-08 | Required directory missing/empty | Missing component error | macOS CI synthetic | Not run |
| MAN-09 | Forbidden patching entries present (`winerosetta`/`d9vk`/`rosettax87`/`x87sidecar` under FEX; `DllLoader` under Rosetta) | Verification fails | macOS CI synthetic | Not run |
| MAN-10 | Relative symlink allowed only where flagged; absolute/escaping/extra symlink rejected | Verifier outcome matches rules | macOS CI synthetic | Not run |
| MAN-11 | Required executable lacks executable bit | Failure | macOS CI synthetic | Not run |
| MAN-12 | `RuntimeLaunchContext.validate()` cross-engine cases (FEX with MoltenVK/x87/preview hash mismatch/rosetta bottle; Rosetta with FEX hash/fex bottle) | Typed unexpected-component error | macOS CI | Not run |

## 3. Provider and host compatibility tests

| ID | Case | Expected | Layer | Status |
|---|---|---|---|---|
| PRV-01 | FEX compatibility on arm64 macOS 26.5 | Supported, recommended, no missing deps | macOS CI | Not run |
| PRV-02 | FEX on macOS < 26.5 or non-arm64 | Unsupported with reason; launch refused | macOS CI | Not run |
| PRV-03 | Rosetta compatibility on arm64 macOS 26.2 with Apple Rosetta present | Supported; minimum 26.2; note KosmicKrisp needs 26.5 | macOS CI | Not run |
| PRV-04 | Rosetta on macOS < 26.2 | Unsupported; installer error mentions 26.2 | macOS CI | Not run |
| PRV-05 | Rosetta on macOS 26.2–26.4 without Apple Rosetta | `missingSystemDependencies` includes `apple-rosetta-2`; verify fails | macOS CI | Not run |
| PRV-06 | FEX never requires Apple Rosetta | `requiredSystemDependencies` empty; no fallback | macOS CI | Not run |
| PRV-07 | Saved MoltenVK preference under FEX resolves to KosmicKrisp without mutating saved prefs | Effective `.kosmicKrisp`; saved value intact | macOS CI | Not run |
| PRV-08 | Saved x87 backend under FEX resolves to disabled without mutating saved prefs | Effective `.disabled`; saved value intact | macOS CI | Not run |
| PRV-09 | Rosetta extra launch environment | `MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS=1`, `DXVK_ASYNC=1` | macOS CI | Not run |
| PRV-10 | Rosetta preserves saved Vulkan driver and x87 backend | Effective equals saved | macOS CI | Not run |

## 4. Lifecycle and installer tests

| ID | Case | Expected | Layer | Status |
|---|---|---|---|---|
| LIF-01 | `RuntimeLifecycleState.canTransition` blocks unverified→active and permits valid paths | Pure transition table holds | macOS CI | Not run |
| LIF-02 | Rosetta install with Apple Rosetta unavailable | `appleRosettaMissing`; no silent install | macOS CI mock | Not run |
| LIF-03 | Rosetta install interrupted download / retry | Retries up to 3; staging cleaned; retry succeeds | macOS CI mock | Not run |
| LIF-04 | Rosetta low disk space | `insufficientDiskSpace` before extraction; last runtime usable | macOS CI mock | Not run |
| LIF-05 | Rosetta disallowed URL/redirect | Refused before download | macOS CI mock | Not run |
| LIF-06 | Rosetta mount failure / failed detach | Error surfaced; detach attempted; no activation | macOS CI mock | Not run |
| LIF-07 | Rosetta unsafe archive entry/symlink escape | Rejected with `unsafeArchiveEntry` | macOS CI mock | Not run |
| LIF-08 | Activation failure | Previous `current/` restored; typed error | macOS CI | Not run |
| LIF-09 | Rollback to `previous/` | Swaps current/previous; refusal if none | macOS CI | Not run |
| LIF-10 | Uninstall removes managed runtime + rollback; keeps clients/bottles | Retained user data verified | macOS CI synthetic | Not run |
| LIF-11 | Busy launch (Wine process in either bottle) | `ensureIdle` refuses; no process stopped | macOS CI mock | Not run |
| LIF-12 | FEX ↔ Rosetta switch round trip | Bottles separate; profile swap; saved state restored | macOS CI mock + M4 | Not run |
| LIF-13 | Offline download/import failure | Clear error; no partial state; last runtime intact | macOS CI mock | Not run |
| LIF-14 | Local archive/import positive + tampered cases | Only pinned content accepted; source unmodified | macOS CI | Not run |
| LIF-15 | `versions.json` preserved on runtime repair/switch; backup restore | Atomic save; manual restore documented | macOS CI synthetic | Not run |

## 5. Client isolation and graphics tests

| ID | Case | Expected | Layer | Status |
|---|---|---|---|---|
| ISO-01 | Rosetta source contains symlink or special file | `rejectLinkedFiles` fails; original untouched | macOS CI synthetic | Not run |
| ISO-02 | Rosetta first selection with valid 7272/7979 `WoW.exe` | Private overlay created; `.original-<UUID>` backup; source hash unchanged | macOS CI synthetic | Not run |
| ISO-03 | Rosetta overlay target already occupied | Refused; existing client preserved | macOS CI synthetic | Not run |
| ISO-04 | FEX active Rosetta helper or `VanillaHelpers.dll` or unprepared list | Launch blocked with diagnostic | macOS CI | Not run |
| ISO-05 | `dlls.txt` comment/order/CRLF/BOM/duplicate/traversal handling | Preserved/rejected per existing tests | macOS CI | Not run |
| ISO-06 | Nine-DLL companion trial prepare/restore/lock | Snapshot text only; explicit restore; no silent drop | macOS CI synthetic | Not run |
| ISO-07 | Repair Graphics creates `d3d9.dll.backup-UUID`, installs pinned hash only | FEX `2a8f5f76…`; Rosetta hashes distinct | macOS CI synthetic | Not run |
| ISO-08 | `VK_KHR_surface` failure classifier | Diagnostic recognized (`WineOutputClassifier`) | macOS CI | Not run |
| ISO-09 | Storage layout roots/staging/rollback/uninstall retention | Paths under `TortoiseSiliconMod`; no symlink escape | macOS CI synthetic | Not run |

## 6. Packaging and distribution tests

| ID | Case | Expected | Layer | Status |
|---|---|---|---|---|
| PKG-01 | Default lightweight DMG contains no complete runtime | No `Wine/`, runtime archives, runtime-specific `Patching/`, legacy bundled app marker | macOS CI (approval required) | Not run |
| PKG-02 | Lightweight app includes both providers + manifests + `universal-runtime` marker | Present; mounted read-only DMG verified | macOS CI | Not run |
| PKG-03 | Legacy Standard/fex/r17 channels (if run) | Pinned ARM inventory verified pre/post-sign and mounted | macOS CI | Not run |
| PKG-04 | Preliminary lightweight DMG size ~10–40 MB | Measure and record actual artifact size | macOS CI | Not run (estimate only) |

## 7. M4 hardware and in-game cases

Detailed protocol lives in [Hardware Validation](HARDWARE_VALIDATION.md). Cases include:

| ID | Case | Status |
|---|---|---|
| HW-01 | FEX launch, world entry, restart, shutdown on macOS 26.5+ | Not run |
| HW-02 | FEX DXVK 3.1.1 / KosmicKrisp actual loaded path/hash and rendering | Not run |
| HW-03 | FEX MTLD3D v0.13.0 tested separately | Not run |
| HW-04 | Rosetta Apple Rosetta 2 install prompt, launch, rendering (MoltenVK/KosmicKrisp where supported) | Not run |
| HW-05 | Rosetta x87 strategies tested separately | Not run |
| HW-06 | Nine mods together on each runtime; VanillaHelpers disabled | Not run |
| HW-07 | Switching round trips, manual versions.json restore, disk/battery/thermal | Not run |

## 8. Reporting rules

- Record exact commands, exit codes, platform, artifact SHA-256, CI run ID, and any skipped checks with reasons.
- A case is **Passed** only with an executed log; **Blocked** needs the blocker; otherwise **Not run**.
- Never fabricate DMG size, FPS, memory, battery, or thermal numbers.
- Keep synthetic/installer-mock results distinct from end-to-end activation and hardware results.

Related: [Universal Runtime Architecture](../architecture/UNIVERSAL_RUNTIME_ARCHITECTURE.md) · [Runtime Lifecycle](../runtime/RUNTIME_LIFECYCLE.md) · [Runtime Supply Chain](../security/RUNTIME_SUPPLY_CHAIN.md) · [Hardware Validation](HARDWARE_VALIDATION.md) · [STANDARD-STATUS](../build/STANDARD-STATUS.md) · [CURRENT-STATE](../migration/CURRENT-STATE.md)
