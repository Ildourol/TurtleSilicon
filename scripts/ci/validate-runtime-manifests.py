#!/usr/bin/env python3
"""Fail-closed validator for declarative runtime manifests (schemaVersion 2).

Validates every *.json manifest under Packaging/RuntimeManifests/, requires the
pinned FEX Preview 3.3.0 r18 and Rosetta v3.2.2 r17 manifests, rejects
shell/script execution fields recursively, and cross-checks pinned sizes and
SHA-256 hashes against StandardRuntime.swift when that file is present.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import re
import sys
from typing import Any, Dict, List, Optional, Tuple
from urllib.parse import urlsplit


MANIFEST_DIR_REL = Path("Packaging") / "RuntimeManifests"
REQUIRED_MANIFESTS = (
    "fex-preview-3.3.0-r18.json",
    "rosetta-v3.2.2-r17.json",
)
REQUIRED_MANIFEST_IDS = {
    "fex-preview-3.3.0-r18.json": "fex-preview-3.3.0-r18",
    "rosetta-v3.2.2-r17.json": "rosetta-v3.2.2-r17",
}
EXPECTED_FAMILY_BY_ID = {
    "fex-preview-3.3.0-r18": "fex",
    "rosetta-v3.2.2-r17": "rosetta",
}

FORBIDDEN_KEYS = {
    "command",
    "shell",
    "script",
    "exec",
    "installscript",
    "postinstall",
    "preinstall",
    "hooks",
}

SHA256_RE = re.compile(r"^[0-9a-f]{64}$")
COMMIT_RE = re.compile(r"^[0-9a-f]{40}$")
VERSION_RE = re.compile(r"^\d+(?:\.\d+){1,2}$")

URL_PREFIX = "/WoWSilicon/WoWSilicon/releases/download/"
ARCHIVE_FORMATS = {"zip", "dmg"}

FEX_ARCHIVE_BYTES = 199199827
FEX_ARCHIVE_SHA256 = (
    "b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a"
)
FEX_MIN_MACOS = "26.5"
FEX_DXVK_HASH = (
    "2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab"
)
ROSETTA_ARCHIVE_BYTES = 160097681
ROSETTA_ARCHIVE_SHA256 = (
    "53771ef7595371cdd31db1a1269df481750c4e33f479ad862bb94376427d894c"
)
ROSETTA_MIN_MACOS = "26.2"
ROSETTA_MEASURED_MIN_OS = {
    "bin/wine": "26.2.0",
    "lib/external/libvulkan_kosmickrisp.dylib": "26.5.0",
}

# Verified per-file pins for the two required external runtime packages. These
# are intentionally duplicated here so a mutated manifest pin cannot validate
# itself against its own altered contents.
EXPECTED_PIN_SHA256: Dict[str, Dict[str, str]] = {
    "fex-preview-3.3.0-r18": {
        "bin/wine": "5df1faeee98b8b8cd1a8ca01c683466c352387c87e15aa4e79b13616865b0427",
        "lib/wine/aarch64-unix/wine.app/Contents/MacOS/wine": "e17ca748b1b8bf717d558b864d8b57068341c2f7195cc73067f48656ff372dad",
        "bin/wineserver": "a9eb4580aa43eb2a7b35caee8bbd012ca13fe5daf49c3d73efcf021e4dd69f64",
        "bin/wowsilicon-launch": "d8f509d0d346adfa66e5b308ca99712cba96f3c5d232831b6d816857d5265afc",
        "share/wowsilicon/runtime-lock.json": "3f1a063abd52c16a0c098e3e40ea6c50773bc287d1ef4e5a62eab2439e1b03b6",
        "share/wowsilicon/arm64-runtime-lock.json": "4b47fbc1d15730e6df73f8726e7731558610e1695cb0d7f115e056c3598219ca",
        "share/wowsilicon/arm64-components.json": "6b1aa88ab40d231faded1038b877228f0f707d2dbb148882e7295ec6cd6aba8b",
        "share/wowsilicon/arm64-pe-layout.json": "9c50648be1299e4afb4b227be6b12640e08f777823acb312d7a35b1122d663e3",
        "lib/mtld3d.conf": "fdced27bd37d600669f07a33f642ad8a1d91c3c5a3dcb29e88f56c05947c59d5",
        "lib/wine/i386-windows/d3d9.dll": "d9c04787c9e7d1bddd25b340d363074f4d3071e5bac3735267bacde5ed7412a7",
        "lib/wine/i386-windows/mtld3d.dll": "ccbf14ed363442f0fb8dedb811b851b6e6e70d54d5c0aca2b5ec7977087581a3",
        "lib/wine/aarch64-unix/mtld3d.so": "f255e4cb6cf135419c0972296bfe344bd8a45799b4c08f4dbccaa2dc8bce9e70",
        "lib/wine/aarch64-unix/libarm64ecfex_macos.so": "d586926ec93509f785212430185d7250bd8d383fe633b42b86516db1bb693f2e",
        "lib/wine/aarch64-unix/libwow64fex_macos.so": "fe7ff2399a0d44c6209bba1ccb2db7c882153b025cc4a857219fd6f2edd1c424",
        "lib/vulkan/icd.d/KosmicKrisp_icd.json": "1013f83cd326ae1570ef244d1bfb4c147287bd3f633a94ecdec1d064c9e79d7f",
        "lib/wine/aarch64-unix/libvulkan.1.dylib": "2f2bacd1f5d3dcc3b7103801bd9371b5b40fbe0cf68869ed419dc77ab380233c",
        "lib/external/libvulkan.1.dylib": "2f2bacd1f5d3dcc3b7103801bd9371b5b40fbe0cf68869ed419dc77ab380233c",
        "lib/external/libvulkan_kosmickrisp.dylib": "52d7b68364e19d744882533d663d69b898bfd294f4248b3313785ad801e23e58",
        "lib/aarch64/libSDL2-2.0.0.dylib": "f0266a223087f736ed95c723a5b4cbcf6b8d310e5d800f21758862411321f8b9",
        "lib/aarch64/libfreetype.6.dylib": "375c531879dbacd2cf0426b29b5d3f8277c2a48ca80cec2fe4a4864ca05a649b",
        "lib/aarch64/libgmp.10.dylib": "2c80c0a5b0458556e2816fffb9c669bfdf48d89ed511c11f25f2ecd1b94b1492",
        "lib/aarch64/libgnutls.30.dylib": "195a685517d5900725e72f45f61a7a92c391794b6fe9f6354646e8d3943afdcd",
        "lib/aarch64/libinotify.0.dylib": "0b91f2b25942aedccdddefe6120aa40bc2aa0198ed9f4040f005ff7dbb4cb68d",
        "DllLoader/libDllLdr.dll": "f7ac6193767e092bd6c972cd6203a08bd969275a5c19df3e243b76a7c6007acd",
        "dxvk-kosmickrisp/d3d9.dll": "2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab",
        "libSiliconPatch/vanilla/libSiliconPatch.dll": "1ec2b165160b43249f5c1376eaf79f877f9ca11cc9854f1b830ae4dc20248592",
    },
    "rosetta-v3.2.2-r17": {
        "share/wowsilicon/runtime-lock.json": "b6762c1917f0d66421e3120e12ee6c79a3d9b1be6c6d8134d082e974c75d9c23",
        "lib/vulkan/icd.d/MoltenVK_icd.json": "2ae0bb2cf23ac9da9128dd2ffc159858bec3176c16ec286bd91db679126efc86",
        "lib/vulkan/icd.d/KosmicKrisp_icd.json": "d8ffd12d0310f38a07ab1a6dfe643889d62852a1707ff29668d2aac25bb4d94c",
        "lib/external/libvulkan_kosmickrisp.dylib": "240fa2709c71c65b54d86bd794d3f9077bf25864e71ea83f70925f01bc04c415",
        "lib/external/libvulkan.1.dylib": "028ae4b064efa4bef93ff421905fa1a30d6d994ec0d0a662459042201b72244f",
        "bin/wine": "40a46b7eb1f2474c35ebff23c07fb00b282eda543c483a209c0023742978c007",
        "bin/wineserver": "eedd70702f29e5fa24fad647a045d1880768bab92ad10527b27c99302efc8aaa",
        "lib/wine/x86_64-unix/secur32.so": "d40df0e7b66094738d9f6dfb3163ca06656289675bc2a5ebfd650c382af85422",
        "lib/mtld3d.conf": "7d6292a82cecd8ee190f53aac444157f98822aa264d08329ba3344b57cf16917",
        "lib/wine/i386-windows/d3d9.dll": "daeb5f40f07ccf901a07947b44f5caac6206adeb8022058c7b90257e6d6bf4fd",
        "lib/wine/i386-windows/mtld3d.dll": "19ae5c0a90dba32c8faf1543c80e521737677b3401499282a090e26af27d24cd",
        "lib/wine/x86_64-unix/mtld3d.so": "6f7ec6e4d000c25000ac114c80d90dae86a75aeef3057c0d43590ee6c51de982",
        "lib/external/libMoltenVK.dylib": "db1a839363fd92d0ca002b2c229469710fff105583594f03066e30a9b21926b7",
        "lib/external/libSDL2-2.0.0.dylib": "443e677dccb485b427b5a2252461ca81aebaaf00f6ef3594b32acff5982913f4",
        "lib/external/libfreetype.6.dylib": "2980d8899432e746602f6990bc57981d747ea5180bd7dc32e7221f1b46ee627f",
        "lib/external/libgmp.10.dylib": "1c996fa58eac75de4022c1a324e36c7fb3d04e39012cdaa0210185a87b0a4377",
        "lib/external/libgnutls.30.dylib": "ebf3fb20fe9ff0731c724e57710b891710d32fee521e6a52db8f2deb6e9cb2a5",
        "lib/external/libhogweed.6.dylib": "0fc8f19aea5b6a1352ead2a000a4f89f5cb4f93c3ae5c7e4a86f637a8992a327",
        "lib/external/libidn2.0.dylib": "8d588802b401059cc8d64d4845ca154806f98447990c5d6c1214decb0b3deb9a",
        "lib/external/libintl.8.dylib": "8915ffc68ff111a56ac3c0da138823bf2fb898af09329c300447d8ecaf57efcf",
        "lib/external/libnettle.8.dylib": "a34914a2829a6e7ac0aa64f4d908adc50428d6f76b997ada335b5a7f8627c703",
        "lib/external/libp11-kit.0.dylib": "4ba447ce08b3287249c935ffbde40daf55af82c3bed5edfa5d58cf9334dc3f55",
        "lib/external/libpng16.16.dylib": "130da76cce17abc7b75b73df49a3f433bb9fe731a5248305bf839ed8620b5ed2",
        "lib/external/libtasn1.6.dylib": "f4afa379a06a14277e6496a15e423220dde7422460ad928f5ec9e6e2f3826e6c",
        "lib/external/libunistring.5.dylib": "1c6ad5ca707d27a1a87e0dd351898366bff69a43b4cb86e1c41d66299fc29f40",
        "lib/wine/x86_64-unix/libvulkan.1.dylib": "028ae4b064efa4bef93ff421905fa1a30d6d994ec0d0a662459042201b72244f",
        "vanilla-tweaks/vanilla-tweaks.exe": "263126914eba9d921305173c0b512823611c71fb3d4a5d2c93a142a2bfcb7721",
        "d9vk/d3d9.dll": "033cef34aafc409075c764684cd97751903f5850b4f8b9d9c09eb5b6e882045e",
        "dxvk-kosmickrisp/d3d9.dll": "61fb0493fff3ece22496a905c7cf56e4b0ee8b04cb145b487aea51866068a7aa",
        "winerosetta/libDllLdr.dll": "ff9955bdd994c27afcca4d319d6a41c6a5bac6091eacae5fd86a58148a1492c3",
        "winerosetta/winerosetta.dll": "6178fac1e7b00ce67b3fa9868b577789bb8d2911d97836b2bd06168cb1b6ec29",
        "libSiliconPatch/vanilla/libSiliconPatch.dll": "1ec2b165160b43249f5c1376eaf79f877f9ca11cc9854f1b830ae4dc20248592",
        "rosettax87/rosettax87": "67cbdd70e2edb0866f9e8356c257eb3cad826205cbb729e59f8964b1858cd790",
        "rosettax87/libRuntimeRosettax87": "d5f065eb9c25481e060631d5681ed068db39d5365a4ad8fb1f9872839ea98cd2",
        "x87sidecar/x87sidecar": "30c151a7f5b583ca2a2b51f57b1b52d5ad3a3ede7b87d782c27c950486e9a10f",
    },
}

TOP_LEVEL_REQUIRED = (
    "schemaVersion",
    "id",
    "family",
    "displayName",
    "channel",
    "upstreamRepository",
    "upstreamTag",
    "upstreamCommitSHA",
    "runtimeRevision",
    "wineVersion",
    "wineCommitSHA",
    "fexCommitSHA",
    "downloadURL",
    "archiveFormat",
    "archiveFilename",
    "expectedArchiveBytes",
    "archiveSHA256",
    "extractedWineBytes",
    "extractionLayout",
    "supportedHostArchitectures",
    "minimumMacOSVersion",
    "requiredSystemComponents",
    "graphicsCapabilities",
    "supportedX87Strategies",
    "dllLoaderMetadata",
    "libSiliconPatchMetadata",
    "requiredWineDirectories",
    "requiredWineFiles",
    "requiredPatchingFiles",
    "forbiddenPatchingEntries",
    "supportedGameProfiles",
    "compatibilityStatus",
    "minimumLauncherVersion",
    "maximumLauncherVersion",
    "licenseAttribution",
)

EXTRACTION_LAYOUT_REQUIRED = (
    "archiveRootApp",
    "wineSourceRelativePath",
    "patchingSourceRelativePath",
    "stagedWineDirectory",
    "stagedPatchingDirectory",
    "optionalX87SourceRelativePath",
)

GRAPHICS_REQUIRED = (
    "availableBackends",
    "availableVulkanDrivers",
    "defaultBackend",
    "defaultVulkanDriver",
    "mtld3dVersion",
    "dxvkVersion",
    "kosmicKrispVersion",
    "kosmicKrispMinimumMacOSVersion",
    "dxvkD3D9SHA256",
)

COMPONENT_METADATA_REQUIRED = ("relativePath", "sha256", "bytes")
LICENSE_REQUIRED = ("upstream", "components", "sourceAvailabilityNote")
FILE_PIN_REQUIRED = (
    "relativePath",
    "sha256",
    "bytes",
    "isExecutable",
    "requiredArch",
    "allowRelativeSymlink",
)


def _is_int(value: Any) -> bool:
    return type(value) is int


def _is_bool(value: Any) -> bool:
    return type(value) is bool


def _is_positive_int(value: Any) -> bool:
    return _is_int(value) and value > 0


def _is_nonempty_str(value: Any) -> bool:
    return isinstance(value, str) and bool(value.strip())


def _is_str_list(value: Any) -> bool:
    return isinstance(value, list) and all(isinstance(item, str) for item in value)


def _is_sha256(value: Any) -> bool:
    return isinstance(value, str) and SHA256_RE.fullmatch(value) is not None


def _is_commit(value: Any) -> bool:
    return isinstance(value, str) and COMMIT_RE.fullmatch(value) is not None


def _is_version_string(value: Any) -> bool:
    return isinstance(value, str) and VERSION_RE.fullmatch(value) is not None


def _is_arch_or_none(value: Any) -> bool:
    return value in ("arm64", "x86_64")


def _is_safe_relative_path(value: Any) -> bool:
    if not isinstance(value, str) or not value:
        return False
    if value.startswith("/") or value.endswith("/"):
        return False
    if "\\" in value or ":" in value or "\0" in value or ".." in value:
        return False
    parts = value.split("/")
    return all(part not in ("", ".") for part in parts)


def _require_keys(
    obj: Any,
    keys: Tuple[str, ...],
    context: str,
    prefix: str,
    errors: List[str],
) -> bool:
    if not isinstance(obj, dict):
        errors.append(f"{prefix}: {context} must be an object")
        return False
    for key in keys:
        if key not in obj:
            errors.append(f"{prefix}: missing required key {context}.{key}")
    return True


def _check(
    obj: Any,
    key: str,
    predicate: Any,
    description: str,
    context: str,
    prefix: str,
    errors: List[str],
    allow_none: bool = False,
) -> Any:
    if not isinstance(obj, dict) or key not in obj:
        return None
    value = obj[key]
    if value is None and allow_none:
        return None
    if not predicate(value):
        errors.append(f"{prefix}: {context}.{key} must be {description}")
        return None
    return value


def _check_sha(
    obj: Any,
    key: str,
    context: str,
    prefix: str,
    errors: List[str],
    allow_none: bool = False,
) -> Any:
    return _check(
        obj,
        key,
        _is_sha256,
        "a 64-character lowercase hex SHA-256",
        context,
        prefix,
        errors,
        allow_none=allow_none,
    )


def _check_forbidden_keys(
    value: Any,
    path: str,
    prefix: str,
    errors: List[str],
) -> None:
    if isinstance(value, dict):
        for key, child in value.items():
            if isinstance(key, str) and key.lower() in FORBIDDEN_KEYS:
                errors.append(
                    f"{prefix}: forbidden shell/script key {key!r} at {path}"
                )
            child_path = f"{path}.{key}" if isinstance(key, str) else path
            _check_forbidden_keys(child, child_path, prefix, errors)
    elif isinstance(value, list):
        for index, child in enumerate(value):
            _check_forbidden_keys(child, f"{path}[{index}]", prefix, errors)


def _validate_download_url(
    url: Any,
    archive_format: Any,
    archive_filename: Any,
    prefix: str,
    errors: List[str],
) -> None:
    if not isinstance(url, str):
        return
    if not url or any(ch.isspace() for ch in url) or any(ord(ch) < 0x20 for ch in url):
        errors.append(f"{prefix}: downloadURL contains whitespace or control characters")
        return
    try:
        parsed = urlsplit(url)
    except ValueError as exc:
        errors.append(f"{prefix}: downloadURL is malformed: {exc}")
        return

    if parsed.scheme.lower() != "https":
        errors.append(f"{prefix}: downloadURL must use https (got {parsed.scheme!r})")
    if (
        parsed.username is not None
        or parsed.password is not None
        or "@" in parsed.netloc
    ):
        errors.append(f"{prefix}: downloadURL must not embed credentials")
    if (parsed.hostname or "").lower() != "github.com":
        errors.append(
            f"{prefix}: downloadURL host must be github.com (got {parsed.hostname!r})"
        )
    try:
        port = parsed.port
    except ValueError as exc:
        errors.append(f"{prefix}: downloadURL has an invalid port: {exc}")
        port = None
    if port not in (None, 443):
        errors.append(f"{prefix}: downloadURL must use the default HTTPS port")
    if parsed.query or parsed.fragment:
        errors.append(f"{prefix}: downloadURL must not include a query or fragment")
    if not parsed.path.startswith(URL_PREFIX):
        errors.append(
            f"{prefix}: downloadURL path must start with {URL_PREFIX!r}"
        )
    elif len(parsed.path) <= len(URL_PREFIX):
        errors.append(f"{prefix}: downloadURL is missing a release asset filename")

    if archive_format in ARCHIVE_FORMATS:
        if not parsed.path.lower().endswith("." + archive_format):
            errors.append(
                f"{prefix}: downloadURL extension must match archiveFormat "
                f"'.{archive_format}'"
            )
    if isinstance(archive_filename, str) and archive_filename:
        basename = parsed.path.rsplit("/", 1)[-1]
        if basename != archive_filename:
            errors.append(
                f"{prefix}: archiveFilename {archive_filename!r} does not match "
                f"downloadURL basename {basename!r}"
            )
        if archive_format in ARCHIVE_FORMATS and not archive_filename.lower().endswith(
            "." + archive_format
        ):
            errors.append(
                f"{prefix}: archiveFilename extension must match archiveFormat "
                f"'.{archive_format}'"
            )


def _validate_component_metadata(
    manifest: Dict[str, Any],
    key: str,
    prefix: str,
    errors: List[str],
    expected_pins: Optional[Dict[str, str]] = None,
) -> None:
    meta = manifest.get(key)
    context = f"$.{key}"
    if not _require_keys(meta, COMPONENT_METADATA_REQUIRED, context, prefix, errors):
        return
    rel = _check(meta, "relativePath", _is_nonempty_str, "a non-empty string", context, prefix, errors)
    if isinstance(rel, str) and not _is_safe_relative_path(rel):
        errors.append(f"{prefix}: {context}.relativePath is unsafe: {rel!r}")
    _check_sha(meta, "sha256", context, prefix, errors)
    _check(meta, "bytes", _is_positive_int, "a positive integer", context, prefix, errors)
    if isinstance(meta, dict) and "requiresWineRosetta" in meta:
        _check(meta, "requiresWineRosetta", _is_bool, "a boolean", context, prefix, errors)

    if expected_pins and isinstance(meta, dict):
        sha = meta.get("sha256")
        rel_value = meta.get("relativePath")
        if isinstance(rel_value, str) and isinstance(sha, str):
            pin_path = rel_value
            if pin_path.startswith("Patching/"):
                pin_path = pin_path[len("Patching/"):]
            expected = expected_pins.get(pin_path)
            if expected is not None and sha != expected:
                errors.append(
                    f"{prefix}: {context}.sha256 does not match verified pin for "
                    f"{rel_value!r}"
                )


def _validate_pin_list(
    manifest: Dict[str, Any],
    key: str,
    prefix: str,
    errors: List[str],
    expected_pins: Optional[Dict[str, str]] = None,
) -> None:
    raw = manifest.get(key)
    context = f"$.{key}"
    if key not in manifest:
        return
    if not isinstance(raw, list):
        errors.append(f"{prefix}: {context} must be a list")
        return
    for index, pin in enumerate(raw):
        pin_context = f"{context}[{index}]"
        if not _require_keys(pin, FILE_PIN_REQUIRED, pin_context, prefix, errors):
            continue
        rel = _check(
            pin,
            "relativePath",
            _is_nonempty_str,
            "a non-empty string",
            pin_context,
            prefix,
            errors,
        )
        if isinstance(rel, str) and not _is_safe_relative_path(rel):
            errors.append(
                f"{prefix}: {pin_context}.relativePath is unsafe: {rel!r}"
            )
        _check_sha(pin, "sha256", pin_context, prefix, errors)
        _check(
            pin,
            "bytes",
            _is_positive_int,
            "a positive integer or null",
            pin_context,
            prefix,
            errors,
            allow_none=True,
        )
        _check(pin, "isExecutable", _is_bool, "a boolean", pin_context, prefix, errors)
        _check(
            pin,
            "requiredArch",
            _is_arch_or_none,
            "'arm64', 'x86_64', or null",
            pin_context,
            prefix,
            errors,
            allow_none=True,
        )
        _check(
            pin,
            "allowRelativeSymlink",
            _is_bool,
            "a boolean",
            pin_context,
            prefix,
            errors,
        )

        if expected_pins and isinstance(rel, str) and isinstance(pin, dict):
            sha = pin.get("sha256")
            expected = expected_pins.get(rel)
            if expected is not None and isinstance(sha, str) and sha != expected:
                errors.append(
                    f"{prefix}: {pin_context}.sha256 does not match verified pin "
                    f"for {rel!r}"
                )


def _find_pin(
    manifest: Dict[str, Any],
    list_key: str,
    relative_path: str,
) -> Optional[Dict[str, Any]]:
    raw = manifest.get(list_key)
    if not isinstance(raw, list):
        return None
    for pin in raw:
        if isinstance(pin, dict) and pin.get("relativePath") == relative_path:
            return pin
    return None


def _check_fex_exact_pins(
    manifest: Dict[str, Any],
    prefix: str,
    errors: List[str],
) -> None:
    if manifest.get("expectedArchiveBytes") != FEX_ARCHIVE_BYTES:
        errors.append(
            f"{prefix}: fex expectedArchiveBytes must be {FEX_ARCHIVE_BYTES}"
        )
    if manifest.get("archiveSHA256") != FEX_ARCHIVE_SHA256:
        errors.append(f"{prefix}: fex archiveSHA256 does not match verified pin")
    if manifest.get("minimumMacOSVersion") != FEX_MIN_MACOS:
        errors.append(
            f"{prefix}: fex minimumMacOSVersion must be {FEX_MIN_MACOS!r}"
        )

    bin_wine = _find_pin(manifest, "requiredWineFiles", "bin/wine")
    if bin_wine is None:
        errors.append(f"{prefix}: fex requiredWineFiles must pin bin/wine")
    elif bin_wine.get("requiredArch") is not None:
        errors.append(
            f"{prefix}: fex bin/wine requiredArch must be null "
            "(240-byte bash wrapper)"
        )

    wine_macho = _find_pin(
        manifest,
        "requiredWineFiles",
        "lib/wine/aarch64-unix/wine.app/Contents/MacOS/wine",
    )
    if wine_macho is None:
        errors.append(
            f"{prefix}: fex requiredWineFiles must pin "
            "lib/wine/aarch64-unix/wine.app/Contents/MacOS/wine"
        )
    elif wine_macho.get("requiredArch") != "arm64":
        errors.append(
            f"{prefix}: fex wine.app/Contents/MacOS/wine requiredArch must be 'arm64'"
        )

    graphics = manifest.get("graphicsCapabilities")
    if not isinstance(graphics, dict) or graphics.get("dxvkD3D9SHA256") != FEX_DXVK_HASH:
        errors.append(
            f"{prefix}: fex graphicsCapabilities.dxvkD3D9SHA256 must be "
            f"{FEX_DXVK_HASH}"
        )
    dxvk_pin = _find_pin(
        manifest,
        "requiredPatchingFiles",
        "dxvk-kosmickrisp/d3d9.dll",
    )
    if dxvk_pin is None:
        errors.append(
            f"{prefix}: fex requiredPatchingFiles must pin "
            "dxvk-kosmickrisp/d3d9.dll"
        )
    elif dxvk_pin.get("sha256") != FEX_DXVK_HASH:
        errors.append(
            f"{prefix}: fex dxvk-kosmickrisp/d3d9.dll sha256 must be "
            f"{FEX_DXVK_HASH}"
        )


def _check_rosetta_exact_pins(
    manifest: Dict[str, Any],
    prefix: str,
    errors: List[str],
) -> None:
    if manifest.get("expectedArchiveBytes") != ROSETTA_ARCHIVE_BYTES:
        errors.append(
            f"{prefix}: rosetta expectedArchiveBytes must be {ROSETTA_ARCHIVE_BYTES}"
        )
    if manifest.get("archiveSHA256") != ROSETTA_ARCHIVE_SHA256:
        errors.append(f"{prefix}: rosetta archiveSHA256 does not match verified pin")

    minimum = manifest.get("minimumMacOSVersion")
    if minimum == "14.0":
        errors.append(
            f"{prefix}: rosetta minimumMacOSVersion must be {ROSETTA_MIN_MACOS!r} "
            "(conservative measured Mach-O minOS), not launcher target '14.0'"
        )
    elif minimum != ROSETTA_MIN_MACOS:
        errors.append(
            f"{prefix}: rosetta minimumMacOSVersion must be {ROSETTA_MIN_MACOS!r}"
        )

    measured = manifest.get("measuredBinaryMinOS")
    if not isinstance(measured, dict):
        errors.append(f"{prefix}: rosetta measuredBinaryMinOS must be an object")
    else:
        for path, expected in ROSETTA_MEASURED_MIN_OS.items():
            if measured.get(path) != expected:
                errors.append(
                    f"{prefix}: rosetta measuredBinaryMinOS[{path!r}] must be "
                    f"{expected!r}"
                )


def validate_manifest(
    manifest: Any,
    filename: str = "<manifest>",
) -> List[str]:
    """Return all validation errors for one decoded manifest object."""
    errors: List[str] = []
    prefix = filename
    if not isinstance(manifest, dict):
        return [f"{prefix}: manifest root must be a JSON object"]

    _check_forbidden_keys(manifest, "$", prefix, errors)
    _require_keys(manifest, TOP_LEVEL_REQUIRED, "$", prefix, errors)

    schema = _check(
        manifest,
        "schemaVersion",
        _is_int,
        "an integer",
        "$",
        prefix,
        errors,
    )
    if _is_int(schema) and schema != 2:
        errors.append(f"{prefix}: schemaVersion must be 2, got {schema}")

    manifest_id = _check(
        manifest, "id", _is_nonempty_str, "a non-empty string", "$", prefix, errors
    )
    family = _check(
        manifest, "family", _is_nonempty_str, "a non-empty string", "$", prefix, errors
    )
    if (
        isinstance(manifest_id, str)
        and manifest_id in EXPECTED_FAMILY_BY_ID
        and isinstance(family, str)
        and family != EXPECTED_FAMILY_BY_ID[manifest_id]
    ):
        errors.append(
            f"{prefix}: family must be {EXPECTED_FAMILY_BY_ID[manifest_id]!r} "
            f"for manifest id {manifest_id!r}"
        )

    for key in ("displayName", "channel", "upstreamRepository", "upstreamTag"):
        _check(manifest, key, _is_nonempty_str, "a non-empty string", "$", prefix, errors)
    for key in ("upstreamCommitSHA", "wineCommitSHA"):
        _check(
            manifest,
            key,
            _is_commit,
            "a 40-character lowercase hex commit SHA",
            "$",
            prefix,
            errors,
        )
    _check(
        manifest,
        "fexCommitSHA",
        _is_commit,
        "a 40-character lowercase hex commit SHA or null",
        "$",
        prefix,
        errors,
        allow_none=True,
    )
    _check(
        manifest,
        "runtimeRevision",
        _is_positive_int,
        "a positive integer",
        "$",
        prefix,
        errors,
    )
    _check(manifest, "wineVersion", _is_nonempty_str, "a non-empty string", "$", prefix, errors)

    archive_format = _check(
        manifest,
        "archiveFormat",
        lambda value: isinstance(value, str) and value in ARCHIVE_FORMATS,
        "'zip' or 'dmg'",
        "$",
        prefix,
        errors,
    )
    archive_filename = _check(
        manifest,
        "archiveFilename",
        _is_nonempty_str,
        "a non-empty string",
        "$",
        prefix,
        errors,
    )
    url = _check(manifest, "downloadURL", _is_nonempty_str, "a non-empty string", "$", prefix, errors)
    _validate_download_url(url, archive_format, archive_filename, prefix, errors)
    _check(
        manifest,
        "expectedArchiveBytes",
        _is_positive_int,
        "a positive integer",
        "$",
        prefix,
        errors,
    )
    _check_sha(manifest, "archiveSHA256", "$", prefix, errors)
    _check(
        manifest,
        "extractedWineBytes",
        _is_positive_int,
        "a positive integer",
        "$",
        prefix,
        errors,
    )
    _check(
        manifest,
        "minimumMacOSVersion",
        _is_version_string,
        "a dotted macOS version string such as '26.2'",
        "$",
        prefix,
        errors,
    )

    layout = manifest.get("extractionLayout")
    layout_context = "$.extractionLayout"
    if _require_keys(layout, EXTRACTION_LAYOUT_REQUIRED, layout_context, prefix, errors):
        for key in (
            "archiveRootApp",
            "wineSourceRelativePath",
            "patchingSourceRelativePath",
            "stagedWineDirectory",
            "stagedPatchingDirectory",
        ):
            _check(layout, key, _is_nonempty_str, "a non-empty string", layout_context, prefix, errors)
        opt_x87 = _check(
            layout,
            "optionalX87SourceRelativePath",
            _is_nonempty_str,
            "a non-empty string or null",
            layout_context,
            prefix,
            errors,
            allow_none=True,
        )
        for key in ("wineSourceRelativePath", "patchingSourceRelativePath"):
            value = layout.get(key) if isinstance(layout, dict) else None
            if isinstance(value, str) and not _is_safe_relative_path(value):
                errors.append(f"{prefix}: {layout_context}.{key} is unsafe: {value!r}")
        if isinstance(opt_x87, str) and not _is_safe_relative_path(opt_x87):
            errors.append(
                f"{prefix}: {layout_context}.optionalX87SourceRelativePath is unsafe: "
                f"{opt_x87!r}"
            )

    _check(
        manifest,
        "supportedHostArchitectures",
        lambda value: isinstance(value, list)
        and bool(value)
        and all(item in ("arm64", "x86_64") for item in value),
        "a non-empty list of 'arm64'/'x86_64'",
        "$",
        prefix,
        errors,
    )
    _check(
        manifest,
        "measuredBinaryMinOS",
        lambda value: isinstance(value, dict)
        and all(isinstance(k, str) and isinstance(v, str) for k, v in value.items()),
        "an object mapping relative paths to version strings",
        "$",
        prefix,
        errors,
    ) if "measuredBinaryMinOS" in manifest else None

    for key in ("requiredSystemComponents", "supportedX87Strategies", "supportedGameProfiles"):
        _check(manifest, key, _is_str_list, "a list of strings", "$", prefix, errors)

    graphics = manifest.get("graphicsCapabilities")
    graphics_context = "$.graphicsCapabilities"
    if _require_keys(graphics, GRAPHICS_REQUIRED, graphics_context, prefix, errors):
        for key in ("availableBackends", "availableVulkanDrivers"):
            _check(graphics, key, _is_str_list, "a list of strings", graphics_context, prefix, errors)
        for key in (
            "defaultBackend",
            "defaultVulkanDriver",
            "mtld3dVersion",
            "dxvkVersion",
            "kosmicKrispVersion",
        ):
            _check(graphics, key, _is_nonempty_str, "a non-empty string", graphics_context, prefix, errors)
        _check(
            graphics,
            "kosmicKrispMinimumMacOSVersion",
            _is_version_string,
            "a dotted macOS version string",
            graphics_context,
            prefix,
            errors,
        )
        _check_sha(graphics, "dxvkD3D9SHA256", graphics_context, prefix, errors)
        _check_sha(
            graphics,
            "kosmicKrispD3D9SHA256",
            graphics_context,
            prefix,
            errors,
            allow_none=True,
        ) if isinstance(graphics, dict) and "kosmicKrispD3D9SHA256" in graphics else None

    dirs = manifest.get("requiredWineDirectories")
    if "requiredWineDirectories" in manifest:
        if not isinstance(dirs, list):
            errors.append(f"{prefix}: $.requiredWineDirectories must be a list")
        else:
            for index, directory in enumerate(dirs):
                item_context = f"$.requiredWineDirectories[{index}]"
                if not isinstance(directory, str):
                    errors.append(f"{prefix}: {item_context} must be a string")
                elif not _is_safe_relative_path(directory):
                    errors.append(f"{prefix}: {item_context} is unsafe: {directory!r}")

    forbidden = manifest.get("forbiddenPatchingEntries")
    if "forbiddenPatchingEntries" in manifest:
        if not _is_str_list(forbidden):
            errors.append(f"{prefix}: $.forbiddenPatchingEntries must be a list of strings")
        else:
            for index, entry in enumerate(forbidden):
                if not _is_safe_relative_path(entry):
                    errors.append(
                        f"{prefix}: $.forbiddenPatchingEntries[{index}] is unsafe: "
                        f"{entry!r}"
                    )

    license_info = manifest.get("licenseAttribution")
    license_context = "$.licenseAttribution"
    if _require_keys(license_info, LICENSE_REQUIRED, license_context, prefix, errors):
        _check(license_info, "upstream", _is_nonempty_str, "a non-empty string", license_context, prefix, errors)
        _check(license_info, "components", _is_str_list, "a list of strings", license_context, prefix, errors)
        _check(
            license_info,
            "sourceAvailabilityNote",
            _is_nonempty_str,
            "a non-empty string",
            license_context,
            prefix,
            errors,
        )

    for key in ("compatibilityStatus", "minimumLauncherVersion"):
        _check(manifest, key, _is_nonempty_str, "a non-empty string", "$", prefix, errors)
    _check(
        manifest,
        "maximumLauncherVersion",
        _is_nonempty_str,
        "a non-empty string or null",
        "$",
        prefix,
        errors,
        allow_none=True,
    )

    expected_pins: Optional[Dict[str, str]] = None
    if isinstance(manifest_id, str):
        expected_pins = EXPECTED_PIN_SHA256.get(manifest_id)

    _validate_pin_list(manifest, "requiredWineFiles", prefix, errors, expected_pins)
    _validate_pin_list(manifest, "requiredPatchingFiles", prefix, errors, expected_pins)
    _validate_component_metadata(manifest, "dllLoaderMetadata", prefix, errors, expected_pins)
    _validate_component_metadata(
        manifest,
        "libSiliconPatchMetadata",
        prefix,
        errors,
        expected_pins,
    )

    # Optional V3.0 version-lock inventory fields.
    if "guestArchitectures" in manifest:
        _check(
            manifest,
            "guestArchitectures",
            lambda value: isinstance(value, list)
            and bool(value)
            and all(item in ("i386", "x86_64", "arm64") for item in value),
            "a non-empty list of 'i386'/'x86_64'/'arm64'",
            "$",
            prefix,
            errors,
        )
    for size_key in (
        "extractedWineRegularBytes",
        "extractedWineSymlinkBytes",
        "extractedPatchingBytes",
    ):
        if size_key in manifest:
            _check(
                manifest,
                size_key,
                lambda value: _is_int(value) and value >= 0,
                "a non-negative integer",
                "$",
                prefix,
                errors,
            )
    if "signingRequirement" in manifest:
        _check(
            manifest,
            "signingRequirement",
            _is_nonempty_str,
            "a non-empty string",
            "$",
            prefix,
            errors,
        )
    if "requiredLicenseEntries" in manifest:
        lic_entries = manifest.get("requiredLicenseEntries")
        if not _is_str_list(lic_entries):
            errors.append(f"{prefix}: $.requiredLicenseEntries must be a list of strings")
        else:
            for index, lic_path in enumerate(lic_entries):
                if not _is_safe_relative_path(lic_path):
                    errors.append(
                        f"{prefix}: $.requiredLicenseEntries[{index}] is unsafe: {lic_path!r}"
                    )
    if "pinnedSymlinkTargets" in manifest:
        symlinks = manifest.get("pinnedSymlinkTargets")
        if not isinstance(symlinks, dict) or not symlinks:
            errors.append(f"{prefix}: $.pinnedSymlinkTargets must be a non-empty object")
        else:
            for link_path, link_target in symlinks.items():
                if not isinstance(link_path, str) or not _is_safe_relative_path(link_path):
                    errors.append(
                        f"{prefix}: $.pinnedSymlinkTargets key is unsafe: {link_path!r}"
                    )
                    continue
                if not isinstance(link_target, str) or not link_target or link_target.startswith("/") or "\\" in link_target or "\x00" in link_target:
                    errors.append(
                        f"{prefix}: $.pinnedSymlinkTargets[{link_path!r}] must be a safe relative target"
                    )
                    continue
                # Verify target stays inside the runtime root (no escaping '..').
                parent_parts = link_path.split("/")[:-1]
                resolved_parts = list(parent_parts)
                escaped = False
                for seg in link_target.split("/"):
                    if seg in ("", "."):
                        continue
                    if seg == "..":
                        if not resolved_parts:
                            escaped = True
                            break
                        resolved_parts.pop()
                    else:
                        resolved_parts.append(seg)
                if escaped or not resolved_parts:
                    errors.append(
                        f"{prefix}: $.pinnedSymlinkTargets[{link_path!r}] escapes or resolves to runtime root: {link_target!r}"
                    )
    if "recoverySources" in manifest:
        recovery = manifest.get("recoverySources")
        if not isinstance(recovery, list) or not recovery:
            errors.append(f"{prefix}: $.recoverySources must be a non-empty list")
        else:
            for index, src in enumerate(recovery):
                ctx = f"$.recoverySources[{index}]"
                if not isinstance(src, dict):
                    errors.append(f"{prefix}: {ctx} must be an object")
                    continue
                kind = src.get("kind")
                if kind not in ("official_release_archive", "local_archive", "approved_supplement"):
                    errors.append(f"{prefix}: {ctx}.kind is invalid: {kind!r}")
                _check(src, "expectedBytes", _is_positive_int, "a positive integer", ctx, prefix, errors)
                _check_sha(src, "sha256", ctx, prefix, errors)
                _check(src, "requiresApproval", _is_bool, "a boolean", ctx, prefix, errors)
                src_url = src.get("url")
                if kind == "official_release_archive":
                    _validate_download_url(src_url, archive_format, archive_filename, prefix, errors)
                elif src_url is not None and not _is_nonempty_str(src_url):
                    errors.append(f"{prefix}: {ctx}.url must be null or a non-empty string")
                elif isinstance(src_url, str) and not src_url.startswith("https://"):
                    errors.append(f"{prefix}: {ctx}.url must use https://")

    if manifest_id == "fex-preview-3.3.0-r18":
        _check_fex_exact_pins(manifest, prefix, errors)
    elif manifest_id == "rosetta-v3.2.2-r17":
        _check_rosetta_exact_pins(manifest, prefix, errors)

    return errors


_DESCRIPTOR_RE = re.compile(
    r"static\s+let\s+(\w+)\s*=\s*RuntimeDescriptor\((.*?)\n    \)",
    re.DOTALL,
)
_FILE_PIN_RE = re.compile(
    r'FilePin\(\s*relativePath:\s*"([^"]+)"\s*,\s*sha256:\s*"([0-9a-fA-F]{64})"',
)


def _parse_standard_runtime_descriptors(
    text: str,
) -> Dict[str, Dict[str, Any]]:
    descriptors: Dict[str, Dict[str, Any]] = {}
    for match in _DESCRIPTOR_RE.finditer(text):
        block = match.group(2)
        id_match = re.search(r'id:\s*"([^"]+)"', block)
        if not id_match:
            continue
        descriptor_id = id_match.group(1)
        sha_match = re.search(r'sha256:\s*"([0-9a-fA-F]{64})"', block)
        bytes_match = re.search(r"bytes:\s*([0-9][0-9_]*)", block)
        rev_match = re.search(r"runtimeRevision:\s*(\d+)", block)
        url_match = re.search(r'URL\(string:\s*"([^"]+)"\)', block)
        wine_commit_match = re.search(r'wineCommit:\s*"([0-9a-fA-F]{40})"', block)
        fex_commit_match = re.search(r'fexCommit:\s*(?:"([0-9a-fA-F]{40})"|nil)', block)
        fmt_match = re.search(r'archiveFormat:\s*\.(\w+)', block)
        min_match = re.search(r'minimumMacOSVersion:\s*"([^"]+)"', block)
        min_wine_match = re.search(
            r'minimumWineMacOSVersion\s*=\s*"([^"]+)"', block
        )
        wine_pins_block = re.search(r"requiredWineFiles:\s*\[(.*?)\]", block, re.DOTALL)
        patch_pins_block = re.search(r"requiredPatchingFiles:\s*\[(.*?)\]", block, re.DOTALL)
        x87_pins_block = re.search(r"optionalX87Files:\s*\[(.*?)\]", block, re.DOTALL)
        forbidden_block = re.search(r"forbiddenPatchingEntries:\s*\[(.*?)\]", block, re.DOTALL)
        symlink_block = re.search(r"pinnedSymlinkTargets:\s*\[(.*?)\]", block, re.DOTALL)
        symlink_targets = {
            m.group(1): m.group(2)
            for m in re.finditer(r'"([^"]+)"\s*:\s*"([^"]+)"', symlink_block.group(1) if symlink_block else "")
        }

        wine_pins = {
            m.group(1): m.group(2).lower()
            for m in _FILE_PIN_RE.finditer(wine_pins_block.group(1) if wine_pins_block else "")
        }
        patch_pins = {
            m.group(1): m.group(2).lower()
            for m in _FILE_PIN_RE.finditer(patch_pins_block.group(1) if patch_pins_block else "")
        }
        x87_pins = {
            m.group(1): m.group(2).lower()
            for m in _FILE_PIN_RE.finditer(x87_pins_block.group(1) if x87_pins_block else "")
        }
        forbidden_entries = re.findall(r'"([^"]+)"', forbidden_block.group(1)) if forbidden_block else []

        descriptors[descriptor_id] = {
            "sha256": sha_match.group(1).lower() if sha_match else None,
            "bytes": int(bytes_match.group(1).replace("_", ""))
            if bytes_match
            else None,
            "runtimeRevision": int(rev_match.group(1)) if rev_match else None,
            "url": url_match.group(1) if url_match else None,
            "wineCommit": wine_commit_match.group(1).lower() if wine_commit_match else None,
            "fexCommit": fex_commit_match.group(1).lower() if (fex_commit_match and fex_commit_match.group(1)) else None,
            "archiveFormat": fmt_match.group(1) if fmt_match else None,
            "minimumMacOSVersion": min_match.group(1) if min_match else None,
            "minimumWineMacOSVersion": min_wine_match.group(1)
            if min_wine_match
            else None,
            "requiredWineFiles": wine_pins,
            "requiredPatchingFiles": patch_pins,
            "optionalX87Files": x87_pins,
            "forbiddenPatchingEntries": forbidden_entries,
            "pinnedSymlinkTargets": symlink_targets,
        }
    return descriptors


def _cross_check_standard_runtime(
    repo_root: Path,
    manifests: List[Tuple[str, Dict[str, Any]]],
    errors: List[str],
) -> None:
    swift_path = (
        repo_root
        / "Sources"
        / "WoWSiliconSwift"
        / "Services"
        / "StandardRuntime.swift"
    )
    if not swift_path.is_file():
        return
    try:
        text = swift_path.read_text(encoding="utf-8")
    except OSError as exc:
        errors.append(f"StandardRuntime.swift: cannot read file: {exc}")
        return

    descriptors = _parse_standard_runtime_descriptors(text)
    if not descriptors:
        errors.append(
            "StandardRuntime.swift: could not locate RuntimeDescriptor definitions"
        )
        return

    for filename, manifest in manifests:
        manifest_id = manifest.get("id")
        if not isinstance(manifest_id, str):
            continue
        descriptor = descriptors.get(manifest_id)
        if descriptor is None:
            continue

        manifest_sha = manifest.get("archiveSHA256")
        descriptor_sha = descriptor.get("sha256")
        if descriptor_sha is None:
            errors.append(
                f"StandardRuntime.swift: descriptor {manifest_id} missing sha256 literal"
            )
        elif isinstance(manifest_sha, str) and descriptor_sha != manifest_sha.lower():
            errors.append(
                f"StandardRuntime.swift: descriptor {manifest_id} sha256 "
                f"{descriptor_sha} does not match manifest {manifest_sha}"
            )

        manifest_bytes = manifest.get("expectedArchiveBytes")
        descriptor_bytes = descriptor.get("bytes")
        if descriptor_bytes is None:
            errors.append(
                f"StandardRuntime.swift: descriptor {manifest_id} missing bytes literal"
            )
        elif _is_int(manifest_bytes) and descriptor_bytes != manifest_bytes:
            errors.append(
                f"StandardRuntime.swift: descriptor {manifest_id} bytes "
                f"{descriptor_bytes} does not match manifest {manifest_bytes}"
            )

        manifest_min = manifest.get("minimumMacOSVersion")
        descriptor_min = descriptor.get("minimumMacOSVersion")
        if descriptor_min is None:
            errors.append(
                f"StandardRuntime.swift: descriptor {manifest_id} missing "
                "minimumMacOSVersion literal"
            )
        elif (
            isinstance(manifest_min, str)
            and descriptor_min != manifest_min
        ):
            errors.append(
                f"StandardRuntime.swift: descriptor {manifest_id} "
                f"minimumMacOSVersion {descriptor_min!r} does not match manifest "
                f"{manifest_min!r}"
            )

        if descriptor.get("runtimeRevision") != manifest.get("runtimeRevision"):
            errors.append(
                f"StandardRuntime.swift: descriptor {manifest_id} runtimeRevision "
                f"{descriptor.get('runtimeRevision')!r} does not match manifest "
                f"{manifest.get('runtimeRevision')!r}"
            )
        if descriptor.get("url") != manifest.get("downloadURL"):
            errors.append(
                f"StandardRuntime.swift: descriptor {manifest_id} url "
                f"{descriptor.get('url')!r} does not match manifest "
                f"{manifest.get('downloadURL')!r}"
            )
        if descriptor.get("wineCommit") != manifest.get("wineCommitSHA"):
            errors.append(
                f"StandardRuntime.swift: descriptor {manifest_id} wineCommit "
                f"{descriptor.get('wineCommit')!r} does not match manifest "
                f"{manifest.get('wineCommitSHA')!r}"
            )
        if descriptor.get("fexCommit") != manifest.get("fexCommitSHA"):
            errors.append(
                f"StandardRuntime.swift: descriptor {manifest_id} fexCommit "
                f"{descriptor.get('fexCommit')!r} does not match manifest "
                f"{manifest.get('fexCommitSHA')!r}"
            )
        if descriptor.get("archiveFormat") != manifest.get("archiveFormat"):
            errors.append(
                f"StandardRuntime.swift: descriptor {manifest_id} archiveFormat "
                f"{descriptor.get('archiveFormat')!r} does not match manifest "
                f"{manifest.get('archiveFormat')!r}"
            )

        # Cross-check per-file Wine and Patching pins 1:1 (including Rosetta optionalX87Files).
        manifest_wine = {
            item["relativePath"]: item["sha256"].lower()
            for item in manifest.get("requiredWineFiles", [])
            if isinstance(item, dict) and isinstance(item.get("relativePath"), str) and isinstance(item.get("sha256"), str)
        }
        desc_wine = descriptor.get("requiredWineFiles", {})
        if desc_wine and manifest_wine != desc_wine:
            only_manifest = sorted(set(manifest_wine) - set(desc_wine))
            only_desc = sorted(set(desc_wine) - set(manifest_wine))
            mismatched = sorted(k for k in set(manifest_wine) & set(desc_wine) if manifest_wine[k] != desc_wine[k])
            errors.append(
                f"StandardRuntime.swift: descriptor {manifest_id} requiredWineFiles drift "
                f"(only_manifest={only_manifest}, only_descriptor={only_desc}, mismatched={mismatched})"
            )

        manifest_patch = {
            item["relativePath"]: item["sha256"].lower()
            for item in manifest.get("requiredPatchingFiles", [])
            if isinstance(item, dict) and isinstance(item.get("relativePath"), str) and isinstance(item.get("sha256"), str)
        }
        desc_patch = dict(descriptor.get("requiredPatchingFiles", {}))
        desc_patch.update(descriptor.get("optionalX87Files", {}))
        if desc_patch and manifest_patch != desc_patch:
            only_manifest = sorted(set(manifest_patch) - set(desc_patch))
            only_desc = sorted(set(desc_patch) - set(manifest_patch))
            mismatched = sorted(k for k in set(manifest_patch) & set(desc_patch) if manifest_patch[k] != desc_patch[k])
            errors.append(
                f"StandardRuntime.swift: descriptor {manifest_id} requiredPatchingFiles drift "
                f"(only_manifest={only_manifest}, only_descriptor={only_desc}, mismatched={mismatched})"
            )

        manifest_forbidden = manifest.get("forbiddenPatchingEntries", [])
        desc_forbidden = descriptor.get("forbiddenPatchingEntries", [])
        if desc_forbidden and set(manifest_forbidden) != set(desc_forbidden):
            errors.append(
                f"StandardRuntime.swift: descriptor {manifest_id} forbiddenPatchingEntries "
                f"{desc_forbidden!r} does not match manifest {manifest_forbidden!r}"
            )

        manifest_symlinks = manifest.get("pinnedSymlinkTargets")
        desc_symlinks = descriptor.get("pinnedSymlinkTargets", {})
        if isinstance(manifest_symlinks, dict) and desc_symlinks != manifest_symlinks:
            errors.append(
                f"StandardRuntime.swift: descriptor {manifest_id} pinnedSymlinkTargets "
                "does not match manifest"
            )


def validate_repo(repo_root: Any) -> List[str]:
    """Validate all runtime manifests under repo_root and return error strings."""
    root = Path(repo_root).resolve()
    manifest_dir = root / MANIFEST_DIR_REL
    errors: List[str] = []

    if not manifest_dir.is_dir():
        return [f"Runtime manifest directory is missing: {manifest_dir}"]

    discovered = sorted(manifest_dir.glob("*.json"))
    files_by_name = {path.name: path for path in discovered}

    for required_name in REQUIRED_MANIFESTS:
        if required_name not in files_by_name:
            errors.append(f"Missing required runtime manifest: {required_name}")

    parsed_manifests: List[Tuple[str, Dict[str, Any]]] = []
    for path in discovered:
        display_name = path.name
        if path.is_symlink():
            errors.append(f"{display_name}: manifest must be a regular non-symlink file")
            continue
        if not path.is_file():
            errors.append(f"{display_name}: manifest is not a regular file")
            continue
        try:
            raw_text = path.read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError) as exc:
            errors.append(f"{display_name}: cannot read manifest: {exc}")
            continue
        try:
            data = json.loads(raw_text)
        except json.JSONDecodeError as exc:
            errors.append(f"{display_name}: invalid JSON: {exc}")
            continue
        if not isinstance(data, dict):
            errors.append(f"{display_name}: manifest root must be a JSON object")
            continue

        errors.extend(validate_manifest(data, display_name))

        expected_id = REQUIRED_MANIFEST_IDS.get(display_name)
        if expected_id is not None and data.get("id") != expected_id:
            errors.append(
                f"{display_name}: id must be {expected_id!r} to match required "
                "manifest filename"
            )
        parsed_manifests.append((display_name, data))

    _cross_check_standard_runtime(root, parsed_manifests, errors)
    return errors


def collect_errors(repo_root: Any) -> List[str]:
    return validate_repo(repo_root)


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description="Validate TurtleSilicon declarative runtime manifests."
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=Path(__file__).resolve().parents[2],
        help="Repository root containing Packaging/RuntimeManifests (default: repo root)",
    )
    parser.add_argument(
        "--json-out",
        type=Path,
        help="Write a structured JSON validation report to this path",
    )
    args = parser.parse_args(argv)

    root = args.repo_root.resolve()
    manifest_dir = root / MANIFEST_DIR_REL
    errors = validate_repo(root)
    discovered = (
        sorted(path.name for path in manifest_dir.glob("*.json"))
        if manifest_dir.is_dir()
        else []
    )

    report = {
        "ok": not errors,
        "repoRoot": str(root),
        "manifestDirectory": str(manifest_dir),
        "manifestCount": len(discovered),
        "manifests": discovered,
        "errorCount": len(errors),
        "errors": errors,
    }

    if args.json_out is not None:
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        args.json_out.write_text(
            json.dumps(report, indent=2, sort_keys=True) + "\n",
            encoding="utf-8",
        )

    if errors:
        for error in errors:
            print(f"ERROR: {error}", file=sys.stderr)
        print(
            f"Runtime manifest validation FAILED with {len(errors)} error(s).",
            file=sys.stderr,
        )
        return 1

    print(
        f"Runtime manifest validation passed: {len(discovered)} manifest(s) in "
        f"{manifest_dir}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
