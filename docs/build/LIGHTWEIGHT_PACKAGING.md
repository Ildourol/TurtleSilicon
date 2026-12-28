# Lightweight DMG Packaging

The default `lightweight` packaging channel produces a runtime-independent **Tortoise WoW.app** DMG containing both compiled runtime providers (`FEXRuntimeProvider` and `RosettaRuntimeProvider`), declarative runtime manifests, and shared installation/verification services — **without bundling either complete Wine runtime**.

## What Is Included

- `Contents/MacOS/WoWSilicon` (arm64 launcher binary with FEX + Rosetta providers compiled in)
- `Contents/Frameworks/Sparkle.framework` (updater disabled in `Info.plist`)
- `Contents/Resources/universal-runtime` (exact marker: `universal-on-demand\n`)
- `Contents/Resources/RuntimeManifests/fex-preview-3.3.0-r18.json`
- `Contents/Resources/RuntimeManifests/rosetta-v3.2.2-r17.json`
- `Contents/Resources/Audio/wowsilicon-audio.exe`
- `Contents/Resources/turtle.icns`
- Shared application resources and notices (excluding runtime-specific `Patching/` payloads)

## What Is Excluded (Verified Fail-Closed)

`scripts/ci/lightweight_payload.py` runs pre-sign, post-sign, and on the mounted read-only DMG and fails closed if any of these appear:

- `Wine/` directory or `bin/wine` / `bin/wineserver`
- `.dmg`, `.zip`, `.tar`, `.tar.gz`, `.tar.xz` archives
- Runtime-specific `Patching/` subdirectories: `d9vk`, `dxvk-kosmickrisp`, `winerosetta`, `DllLoader`, `rosettax87`, `x87sidecar`, `libSiliconPatch`
- Embedded `WoWSilicon.app` bundle or legacy `standard-runtime` marker
- Temporary staging folders (`staging`, `.activating-*`, `.replaced-*`)
- Escaping symlinks

## Size Impact (Estimates vs Measured)

| Artifact | Status | Size |
|---|---|---:|
| Previous FEX Preview 3.3.0 ZIP (`WoWSilicon_3.3.0_Preview.zip`) | Measured official asset | 199,199,827 bytes (~199.2 MB) |
| Rosetta v3.2.2 DMG (`WoWSilicon-3.2.2.dmg`) | Measured official asset | 160,097,681 bytes (~160.1 MB) |
| Extracted Preview 3.3.0 `Wine/` | Measured from official ZIP | 569,826,843 bytes (~569.8 MB) |
| New lightweight universal DMG (`TortoiseWoW-Lightweight-test.dmg`) | **Estimate — pending macOS build measurement** | ~10–40 MB |

Do not remove required application resources to chase an arbitrary size target.

## Invoking on macOS (On-Demand Approval Required)

```sh
bash scripts/ci/package-dmg.sh \
  --channel lightweight \
  --output-dir .build/release-archives \
  --codesign-identity "-" \
  --metrics-json .build/ci-timings/package-metrics.json \
  --manifest-json .build/release-archives/build-manifest.json
```

Legacy opt-in integration channels (`preview-3.3.0-fex`, `r17-rosetta`) remain available in `scripts/ci/package-dmg.sh` for targeted runtime verification.
