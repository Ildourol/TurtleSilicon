"""Standard contains one bundled FEX engine. Rosetta is an optional download."""
from pathlib import Path
import sys
import hashlib
import json

EXCLUDED = {"winerosetta", "d9vk", "rosettax87", "x87sidecar"}


def verify_inventory(wine):
    lock = wine / "share/wowsilicon/arm64-runtime-lock.json"
    data = lock.read_bytes()
    if hashlib.sha256(data).hexdigest() != "4b47fbc1d15730e6df73f8726e7731558610e1695cb0d7f115e056c3598219ca":
        raise ValueError("Unexpected Preview inventory")
    for name, digest in json.loads(data)["files"].items():
        target = (wine / name).resolve(strict=True)
        target.relative_to(wine.resolve())
        if hashlib.sha256(target.read_bytes()).hexdigest() != digest:
            raise ValueError(f"Changed Preview file: {name}")


def verify(root):
    if (root / "standard-runtime").read_bytes() != b"preview-3.3.0-fex\n":
        raise ValueError("Invalid Standard runtime marker")
    wine = root / "Wine/bin/wine"
    if not wine.is_file() or wine.is_symlink():
        raise ValueError("Missing or linked Wine executable")
    for item in root.rglob("*"):
        if (item.name.lower() in EXCLUDED or item.suffix.lower() in {".dmg", ".zip"}
                or (item.name.lower() == "wine" and item.parent.name.lower() == "bin" and item != wine)):
            raise ValueError(f"Unexpected Standard payload: {item}")


if __name__ == "__main__":
    verify(Path(sys.argv[1]))
    verify_inventory(Path(sys.argv[1]) / 'Wine')
