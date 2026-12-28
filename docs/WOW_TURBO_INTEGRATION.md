# `wow_turbo` Source Integration (Fail-Closed, Experimental)

**Status:** Implemented at source level (disabled by default, **fail-closed** pending macOS Rosetta r17 & FEX r18 runtime validation).
**Excluded:** `wow_translate` (zero code, addon, bridge, or Unix helper integrated).
**Protected runtime files touched:** **Zero.** Wine, Rosetta, FEX, x87sidecar, rosettax87, MTLd3D, DXVK, MoltenVK, KosmicKrisp, `LaunchService`, `BundledWineRuntime`, `RuntimeProvider`, `RuntimeSession`, and runtime locks/manifests remain byte-identical to `0111c1665b03ea60e21498d940cb85651a32248e`.

## Upstream Provenance

| Field | Value |
|---|---|
| Upstream repository | `https://github.com/athei/wow-mods` |
| Tag / Release | `v1.13.3` (published `2026-09-25T06:19:10Z`) |
| Exact commit SHA | `fa1274f23f2033d5f83f9ccbc790bd6d533b2043` |
| License | MIT (Copyright © 2026 Alexander Theißen) |
| Official SSE archive (reference only) | `wow_turbo-v1.13.3-sse.zip` (`852,025` B, GitHub-published SHA-256 `1410c36439c82caf4b7fcb8549092d618f98c6f81258376b084fb904a1858afb`) |
| Official SSE DLL (reference only) | `wow_turbo.dll` (`2,304,512` B, SHA-256 `1a3ca6006f65ec59680825776dedda448cc5f6e4fcb4903fca770bb5f805645a`, PE32 `i386`, `DYNAMIC_BASE | NX_COMPAT`, `.reloc` present, 1 export: `DllMain`) |
| Notice gap noted | `libdeflate-sys` (`1.26`) lacks a dedicated notice section in upstream `THIRD-PARTY-LICENSES.md` |

> **Integration strategy chosen:** Pinned reference + narrowly scoped Swift integration service (`WowTurboService.swift`) rather than vendoring the full Rust workspace (see [native Windows build](WOW_TURBO_BUILD.md)).

## Actual Upstream Hook Inventory (Not "~330")

Verified directly from `windows/turbo/symbols.toml` (5,358 lines), `windows/turbo/src/win/fmod.rs`, and `windows/turbo/src/win/transmog.rs`:

- **384** `[functions.*]` manifest entries (`378` compiled in default build; `6` `armed_only` PERF-only entries dropped without `WOW_TURBO_PERF=1`).
- **5** non-manifest `fmod.dll` detours (`_FSOUND_Init@12` at attach, plus 4 post-init DSP/mixer detours: `mixer_fpu` `0x348e0`, `iii_antialias` `0x1d890`, `dct64` `0x17f60`, `dct36` `0x1db00`).
- **2** direct two-byte patches (`transmog.rs:538-557`: `0x254b5c` `74 25`→`90 90`, `0x254b6a` `75 17`→`90 90`).
- **Totals:** **383 MinHook detours + 2 byte patches** (default build); **389 detours + 2 byte patches** max (PERF build).
- **124** entries carry `[diff]` annotations; **4** accept alternative multi-signatures (`Script_GetName`, `Script_UnitXP`, `CGxDeviceD3d__ISceneEnd`, `CGxDeviceD3d__IReleaseD3dResources`).
- **ABI distribution (384 manifest entries):** 196 `thiscall`, 152 `fastcall`, 23 `stdcall`, 9 `cdecl`, 2 `tap`, 1 `x87st0`, 1 `x87pow`.
- **Important security note:** `WowClient__IntegrityScan__42a320` is blanked (immediate return) in upstream `hooks.rs:46995`.

## Implemented Components

- [`Sources/WoWSiliconSwift/Services/WowTurboService.swift`](../Sources/WoWSiliconSwift/Services/WowTurboService.swift): provenance pins, PE32 `i386` DLL validator, fail-closed `ClientProfile` table, DLL conflict & load-order checker (preserving `VanillaHelpers.dll`), strictly read-only `inspect`, transactional `installDisabled` / `enable` / `disable` / `rollback` with byte-preserving `dlls.txt` edits and backups under `Backups/WowTurbo/`.
- [`Sources/WoWSiliconSwift/Services/ModService.swift`](../Sources/WoWSiliconSwift/Services/ModService.swift): refuses generic `wow_turbo.dll` installs (callers must invoke `WowTurboService.installDisabled`), routes `setMod` toggles through `WowTurboService.enable`/`disable`, and supplies accurate description text.
- [`Tests/WoWSiliconSwiftTests/WowTurboServiceTests.swift`](../Tests/WoWSiliconSwiftTests/WowTurboServiceTests.swift): unit tests covering fail-closed profiles, PE32 validation, conflict matrix, `VanillaHelpers.dll` protection, byte-preserving `dlls.txt` round-trips, rollback safety, and `ModService` routing.

## Known Limitation

Because `LaunchService.swift` is protected under the scope freeze, manually editing `dlls.txt` outside the launcher to load an unverified `wow_turbo.dll` is not blocked at launch time in this slice. Closing that requires a separately approved hook in launch validation. Also, `wow_turbo` terminates the process on DLL detach after patching rather than unloading in-process — enable/disable takes effect on the next launch.
