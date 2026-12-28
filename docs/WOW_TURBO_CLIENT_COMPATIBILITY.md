# `wow_turbo` Client Compatibility Matrix

**Evidence boundary:** Static read-only PE and signature inspection on Windows only. **No macOS execution, Rosetta/FEX launch, or in-game verification has been performed.**

## Target Client Inspection (`<client-root>\WoW.exe`)

| Field | Measured Value |
|---|---|
| File size | `4,907,008` bytes |
| SHA-256 | `4cbd65ebf2f3f88dc1e52f76af783639b9dc17dda7314650d0ac3440a6b71ff1` |
| Machine / Magic | `0x014c` (`I386`) / `0x010b` (PE32) |
| ImageBase / SizeOfImage | `0x00400000` / `0x00926000` |
| EntryPoint | RVA `0x00001000` / VA `0x00401000` |
| Characteristics | `0x012f` (`RELOCS_STRIPPED`, `EXECUTABLE_IMAGE`, `LARGE_ADDRESS_AWARE`, `32BIT_MACHINE`) |
| DllCharacteristics | `0x0000` (no `DYNAMIC_BASE`, `NX_COMPAT`, `GUARD_CF`) |
| Sections | 6 (`.text`, `.rdata`, `.data`, `.sxdata`, `.rsrc`, `.tdata`) |
| Version resource | Still reports `1.12.1.5875` (`Blizzard Entertainment`) |
| Embedded ASCII strings | `0x40a364`: `WoW [Release] Build 5875`; `0x437bfc`: `7272`; `0x437c04`: `1.18.1`; `0x434798`: `Mar 20 2026`; `0x45ccd8`: `*.turtlecraft.gg` |
| Literal `"7979"` string | **Not present** in ASCII or UTF-16LE (profile/folder label only) |

## Static Signature Match vs `athei/wow-mods` `v1.13.3`

| Check Set | Checked | Matched | Mismatched | Notes |
|---|---:|---:|---:|---|
| `windows/turbo/symbols.toml` | 384 | **384** | 0 | All `.text` RVAs; 104 wildcard entries; 4 multi-sig entries |
| `build.rs` helper/hierarchy/slot checks | 8 | **8** | 0 | `0x2876b0`, `0x28df40`, `0x64870`, `0x286c20`, `0x312ef0`, `0x312f30`, `0x193840`, `0x194010` |
| `portrait/api.rs` + `portrait.rs` | 45 | **45** | 0 | Includes `0x525b10` and `0x599900` |
| `stocktext.rs` | 1 | **1** | 0 | `0x6c86a0` |
| `transmog.rs` guard patches | 2 | **2** | 0 | `0x254b5c` (`74 25`), `0x254b6a` (`75 17`) |
| `translate/unit_xp_addrs.rs` | 4 | **4** | 0 | `0x517350`, `0x6f3070`, `0x6f3690`, `0x6f3890` |
| **Total assertions** | **444** | **444** | **0** | **100.00% static signature match** |

> **Why this profile stays fail-closed (`signature_matched_pending_runtime`):**
> 1. `fmod.dll` (`162,816` B, `1e08da16…`) is **packed on disk** — unpacked RVAs (`0x21ed4`, `0x348e0`, `0x1d890`, `0x17f60`, `0x1db00`) cannot be statically verified offline.
> 2. Static entry-byte matches do not prove global data layouts, struct offsets, ABI edge cases, numerical equivalence, or multi-DLL runtime safety.
> 3. `4cbd65eb…` is identified strictly by size + SHA-256, never by the stale `1.12.1.5875` PE version resource.

## Registered Profiles in `WowTurboService`

| Profile ID | Size | SHA-256 | Status | Manual Enable |
|---|---:|---|---|---|
| `turtle-1.18.1-7979-4cbd65eb` | `4,907,008` | `4cbd65eb…` | `signature_matched_pending_runtime` | **Blocked** (fail-closed) |
| `turtle-1.18.1-7272-23c3aa49` | `4,907,008` | `23c3aa49…` | `unverified` | **Blocked** (fail-closed) |
| Any other executable | any | any | `unsupported` | **Blocked** (fail-closed) |
