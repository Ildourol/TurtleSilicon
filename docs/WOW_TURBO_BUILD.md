# `wow_turbo` Build & Architecture Notes

## Windows workstation build

Authoritative `wow_turbo` (`athei/wow-mods` `v1.13.3` / `fa1274f2…`) is a **Rust `cdylib` (`wow-turbo-dll`)**, not C/C++. The upstream cross-build configuration specifies:

- **Rust `1.98.1+`** (`windows/Cargo.toml:7`)
- Target **`i686-pc-windows-msvc`** (32-bit x86 matching `WoW.exe`, NOT ARM64)
- Cross-compilation SDK **`xwin`** (`/opt/xwin/crt`, `/opt/xwin/sdk`), **`lld-link`**, and **`llvm-lib`** (`windows/.cargo/config.toml`)
- `wow-shared` crate from `../unix/shared` (independent of `wow_translate` and `winebuild`)

The Windows host now has isolated Rust and Cargo 1.98.1 with the i686 MSVC target under %LOCALAPPDATA%\TurtleSilicon\WowTurboTools. The existing VS 2022 Build Tools 14.44.35207 x86 linker and Windows SDK 10.0.26100.0 replace the cross-build SDK. No global PATH changes.

From PowerShell on this host use the local build helper. It checks the clean upstream checkout at fa1274f23f2033d5f83f9ccbc790bd6d533b2043 and runs Cargo from outside the Unix-specific configuration directory.

```powershell
powershell.exe -NoProfile -File "$env:LOCALAPPDATA\TurtleSilicon\WowTurboTools\Build-WowTurbo.ps1"
```

Exit 0. Production DLL 2,272,256 bytes, SHA-256 80d29cd45ca3c99abcffc6f517bf7d0250721eedcf3a3af3ee9e9fddb761bb5f. MSVC dumpbin /headers /exports /dependents confirmed PE32 x86, .reloc and DllMain. The build targets Nehalem. A full ISA audit and execution are pending. This is a local upstream build. Its hash differs from the official artifact and it is not approved for installation. Keep the launcher verification pins unchanged.

## Required ISA Baseline (Critical for ARM64 Wine / `xtajit`)

- **Use `target-cpu=nehalem` (SSE4.2, NO BMI1 / BMI2 / LZCNT)!**
- Per upstream `windows/.cargo/config.toml:6-17`, ARM64 Wine's `xtajit` does not implement BMI1 or BMI2 and aborts with `STATUS_ILLEGAL_INSTRUCTION` (`0xc000001d`) if `mulx`/`andn` execute during `DllMain`.
- Do **NOT** use `.cargo/avx.toml` (`haswell` AVX2+FMA+BMI) under Rosetta or FEX.

## Official Reference Artifact (Verified Read-Only in Scratch Only)

- Archive: `wow_turbo-v1.13.3-sse.zip` (`852,025` B, GitHub digest `sha256:1410c36439c82caf4b7fcb8549092d618f98c6f81258376b084fb904a1858afb` — **matched**)
- Extracted DLL: `wow_turbo.dll` (`2,304,512` B, SHA-256 `1a3ca6006f65ec59680825776dedda448cc5f6e4fcb4903fca770bb5f805645a`)
- PE32 header verified: `IMAGE_FILE_MACHINE_I386` (`0x014c`), magic `0x010b` (PE32), `DYNAMIC_BASE | NX_COMPAT` (`0x0140`), `.reloc` present (`128,936` B), **1 export: `DllMain`**, 12 imports (`KERNEL32`, `USER32`, `ntdll`, `api-ms-win-core-synch-l1-2-0`, `ADVAPI32`, `VCRUNTIME140`, 6 UCRT DLLs).
- **Not copied into this repository or into any client directory.**

## Repeatable Custom Build Commands (When Toolchain Is Provisioned)

```sh
# From an authorized checkout of athei/wow-mods at fa1274f23f2033d5f83f9ccbc790bd6d533b2043
# Builds ONLY wow_turbo (no wow_translate, no winebuild):
cd windows
cargo build -p wow-turbo-dll --profile production --target i686-pc-windows-msvc
```

Verify the resulting DLL is PE32 `i386` with `.reloc` and compute SHA-256 before passing to `WowTurboService.installDisabled`.
