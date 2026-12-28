# `wow_turbo` Testing & M4 MacBook Air Validation Checklist

## Offline Verification Status (Windows)

- `Tests/WoWSiliconSwiftTests/WowTurboServiceTests.swift` created and AST-parsed (`tree_sitter_swift`). **Swift execution pending macOS CI.**
- Python registry & static checks verify `OPT-DLL-005` remains `disabled` and `requires_hardware_benchmarking`.
- **Rosetta r17 tested:** `pending`
- **FEX r18 tested:** `pending`
- **Benchmarked on M4:** `pending` (no FPS numbers claimed)

## Required Isolated Test Sequence (Disposable Client Copy Only)

Always test on a **disposable copy** of build `4cbd65eb…` with original `WoW.exe` and live bottles untouched.

1. **Baseline (no `wow_turbo`):** Launch clean client under Rosetta r17 and separately under FEX r18; record FPS, 1% low, p95/p99 frame time, CPU, GPU, RAM, startup time, and exit cleanliness.
2. **Solo `wow_turbo` + `VanillaHelpers.dll` preserved:** Verify `Logs/wow_turbo/wow_turbo-*.log` shows `sse` ISA, zero `STATUS_ILLEGAL_INSTRUCTION`, zero signature mismatches, and confirm `fmod.dll` unpacked hooks (verify or skip with `WOW_TURBO_SKIP=fmod`).
3. **Add `SuperWoWhook.dll` + `nampower.dll` before `wow_turbo`:** Confirm `GetName` delegation logs and addon APIs work identically.
4. **Conflict tests:** Verify `UnitXP_SP3.dll`, `transmogfix.dll`, `libSiliconPatch.dll`, and `weirdperformance.dll` remain blocked while `wow_turbo` is enabled, and test user-chosen alternatives explicitly.
5. **Companion stack tests:** Add `comfyatmos.dll`, `twow-voice-bridge.dll`, `ClassicAPI.dll`, `TortoiseCamera.dll` one at a time and check rendering, fog/water, voice playback, camera, and Lua errors.
6. **Rollback test:** Disable `wow_turbo`, call `WowTurboService.rollback`, confirm `dlls.txt` is byte-identical to pre-install state and `VanillaHelpers.dll` is untouched.
7. **Matched A/B sustained fanless M4 Air test:** Compare **off vs on** at **5, 15, 30, and 60 minutes** on both Rosetta r17 and FEX r18 separately, alternating run order, recording power source, thermal state, macOS version, resolution (physical pixels), VSync, and cache state (cold vs warm). Investigate any reproducible >5% regression.
