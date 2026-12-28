# `wow_turbo` DLL Compatibility Matrix

**Priority rule:** **`VanillaHelpers.dll` is NEVER automatically disabled or altered.**
All 13 binaries below were inspected read-only from `<client-root>` (PE32 `i386`). No game binaries are stored in Git.

## Installed Client DLLs & Loaders (Active `dlls.txt` Order Shown)

| # | Binary | Bytes | SHA-256 (prefix) | PE Info / Version | Upstream `wow_turbo` Overlap & Policy | Status |
|---:|---|---:|---|---|---|---|
| 1 | `nampower.dll` | 829,952 | `b869f3a3…` | i386, export `Load` | Recognized in `getname.rs` (`+0x72990`, prologue `83 EC 08 53 55 56`). Must load **before** `wow_turbo`. | `pending` (load-first) |
| 2 | `SuperWoWhook.dll` | 1,000,448 | `bd214b32…` | i386, export `DllMain` (`Hook.dll`) | Recognized in `getname.rs` (`+0x3da0`/`0x36a0`). Selection circle stays delegate. Must load **before** `wow_turbo`. | `pending` (load-first) |
| 3 | `UnitXP_SP3.dll` | 200,192 | `5d4a85bd…` | i386, 0 exports | **Direct overlap:** `wow_turbo` serves `Script_UnitXP` natively (`unitxp.rs`). **Blocking conflict** in `WowTurboService`. | `blocked` (overlap) |
| 4 | `VanillaHelpers.dll` | 254,976 | `1e74ddf6…` | i386, 0 exports | **Zero references in `athei/wow-mods` source.** Coexistence unverified. **Always preserved; never auto-disabled.** | `warning` (priority preserve) |
| 5 | `comfyatmos.dll` | 1,794,048 | `b451ba46…` | i386, export `ComfyHotDetach` | D3D9 / render-prep / camera / fog / water interactions unverified on 1.18.1. | `warning` (unverified) |
| 6 | `transmogfix.dll` | 12,800 | `cd9e4c6c…` | i386, exports `WeirdUtils_*` (11) | **Direct overlap:** `transmog.rs` coalescing + 2 disk-lookup byte patches + `IntegrityScan` blanking. **Blocking conflict.** | `blocked` (overlap) |
| 7 | `twow-voice-bridge.dll` | 1,056,256 | `6703de2d…` | i386, 4 `TwowVoice_Bridge*` exports | Audio/FMOD/Lua coexistence (plus unpacked `fmod.dll` hooks) unverified. | `warning` (unverified) |
| 8 | `ClassicAPI.dll` | 4,877,312 | `aaa1ae19…` | i386, v`1.26.1.0` (GPLv3), export `Load` | No explicit conflict observed in source; preserve load order, test in stack. | `pending` |
| 9 | `TortoiseCamera.dll` | 216,064 | `2c1a43f1…` | i386, exports `Load`, `TC_GetVersion`, `TC_IsActive` | Camera/UnitXP interaction with `wow_turbo` unverified. | `warning` (unverified) |
| — | `VanillaFixes.exe` | 88,576 | `228d7bb5…` | i386 EXE | Launcher/wrapper; preserve untouched. | `pending` |
| — | `VfPatcher.dll` | 72,704 | `f283b6b5…` | i386, 41 exports (`MH_*`, `Loader*`, `CalibrateTSC`) | Loader/hook provider; preserve untouched. | `pending` |
| — | `twloader.dll` | 189,984 | `fc4adbde…` | i386, export `func1` | Companion loader; preserve untouched. | `pending` |
| — | `DivxDecoder.dll` | 413,696 | `ed34d37b…` | i386, 4 `Divx*` exports | Client video/loader hook anchor; preserve untouched. | `pending` |

## Additional Referenced DLLs (NOT Present in Inspected Client)

| Binary | Policy | Status |
|---|---|---|
| `libSiliconPatch.dll` | **Blocking conflict:** overlapping x87-to-SSE hooks (`WowTurboService` blocks simultaneous enable). | `absent` / `blocked` if active |
| `weirdperformance.dll` | **Blocking conflict:** upstream advises unloading alongside `wow_turbo`. | `absent` / `blocked` if active |
| `VanillaMultiMonitorFix.dll` | Informational; preserve load order and test in isolation. | `absent` / `pending` |
| `Lexara.dll` | Informational; preserve load order and test in isolation. | `absent` / `pending` |
