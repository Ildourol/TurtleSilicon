"""Check graphics pins without loading a Windows DLL or starting Wine."""
import hashlib
import json
from pathlib import Path
import struct
import unittest

ROOT = Path(__file__).resolve().parents[3]
APP = ROOT / "Sources/WoWSiliconSwift"


class GraphicsPins(unittest.TestCase):
    def test_preview_and_rosetta_pins_are_distinct(self):
        lock = json.loads((ROOT / "Packaging/WineRuntime/preview-runtime-lock.json").read_text())
        pins = [item["sha256"] for item in lock["dllResources"] if item["relativePath"].endswith("d3d9.dll")]
        self.assertEqual(len(pins), 1)
        for folder in ("d9vk", "dxvk-kosmickrisp"):
            data = (APP / "Resources/Patching" / folder / "d3d9.dll").read_bytes()
            pe = struct.unpack_from("<I", data, 60)[0]
            self.assertEqual(data[pe:pe+6], b"PE\0\0\x4c\x01")
            pins.append(hashlib.sha256(data).hexdigest())
            self.assertEqual(b"1.10.3-20230507" in data, folder == "d9vk")
        self.assertEqual(len(set(pins)), 3)
        policy = (APP / "Services/GraphicsRuntime.swift").read_text(encoding="utf-8")
        for digest in pins:
            self.assertIn(digest, policy)
