# `wow_turbo` Upstream Synchronization Workflow

Follow [`.agents/skills/upstream-sync/SKILL.md`](../.agents/skills/upstream-sync/SKILL.md) before updating the pinned `athei/wow-mods` reference (`v1.13.3` / `fa1274f23f2033d5f83f9ccbc790bd6d533b2043`).

## Procedure

1. **Fetch metadata only** (never auto-deploy or merge untested releases); record new tag, commit SHA, release date, and GitHub-published `sha256` digest for `wow_turbo-<tag>-sse.zip`.
2. **Diff `windows/turbo/`** (excluding `wow_translate/`): check `symbols.toml` entry count, `armed_only` entries, `fmod.rs` unpacked RVAs, `transmog.rs` byte patches, `getname.rs` recognized offsets (`SuperWoW`/`nampower`), `unitxp.rs` APIs, `WowClient__IntegrityScan` handling, and `windows/.cargo/config.toml` ISA baseline (MUST remain `nehalem` without BMI).
3. **Check license notices:** confirm MIT notice plus third-party crates (track `libdeflate-sys` notice gap until resolved upstream).
4. **Re-run read-only signature gate** against target `WoW.exe` SHA-256 (`4cbd65eb…` and `23c3aa49…`).
5. **Re-audit DLL conflicts** (`VanillaHelpers.dll` priority preserved; `UnitXP_SP3`, `libSiliconPatch`, `transmogfix`, `weirdperformance`, `comfyatmos`, `twow-voice-bridge`, `TortoiseCamera`, `ClassicAPI`).
6. **Update `WowTurboService.swift`**, `config/performance/optimization-registry.json` (`OPT-DLL-005`), and `docs/upstream/OPTIMIZATION_CHANGE_HISTORY.md`.
7. **Keep disabled by default** until Rosetta r17 and FEX r18 M4 validation passes. Retain prior working backup records for instant rollback.
