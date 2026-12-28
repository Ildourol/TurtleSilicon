import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from standard_payload import verify, verify_inventory


class StandardPayloadTests(unittest.TestCase):
    def test_isolation(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "standard-runtime").write_bytes(b"preview-3.3.0-fex\n")
            (root / "Wine/bin").mkdir(parents=True)
            (root / "Wine/bin/wine").touch()
            verify(root)
            locks = root / "Wine/share/wowsilicon"
            locks.mkdir(parents=True)
            (locks / "arm64-runtime-lock.json").write_bytes(b'{"files":{}}')
            with self.assertRaises(ValueError):
                verify_inventory(root / "Wine")
            for name in ["other/bin/wine", "old.DMG", "Patching/winerosetta", "Patching/d9vk"]:
                item = root / name
                item.parent.mkdir(parents=True, exist_ok=True)
                item.touch()
                with self.assertRaises(ValueError):
                    verify(root)
                item.unlink()
