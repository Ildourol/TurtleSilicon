"""Compare one matched scene in the five-way benchmark CSV. No game access."""
import argparse
import csv
import json
import math
from statistics import median

CONDITIONS = """hardware_model chip ram_gb macos_version power_source thermal_start_state
physical_pixels retina_mode window_mode msaa vsync fps_cap cache_state scene_id
client_sha256 dll_set duration_min""".split()
IDENTITY = """config_id commit_sha runtime_id wine_version mtld3d_version
dxvk_or_d3d9_sha256 x87_backend profile_mode""".split()
# Direction and relative change that warrants review. None means report only.
LIMITS = {"avg_fps": -3, "one_pct_low_fps": -5, "p99_ms": 5,
          "ram_footprint_mb": 10, "startup_s": 10, "launcher_cpu_pct": None,
          "game_cpu_pct": None, "battery_pct_per_hour": None, "p95_ms": None}


def compare(rows, baseline, candidate):
    if baseline == candidate:
        raise ValueError("Choose distinct variants")
    groups = {baseline: {}, candidate: {}}
    conditions = None
    identities = {}
    for row in rows:
        key = row["variant"]
        if key not in groups:
            continue
        if None in row or any(not row[k] or row[k].strip().lower() in {"", "tbd", "head"}
                              for k in CONDITIONS + IDENTITY):
            raise ValueError("Incomplete run metadata or malformed CSV")
        values = tuple(row[k] for k in CONDITIONS)
        if conditions is not None and conditions != values:
            raise ValueError("Use one matched scene, hardware, cache and settings per file")
        conditions = values
        identity = tuple(row[k] for k in IDENTITY)
        if identities.setdefault(key, identity) != identity:
            raise ValueError("Build or runtime changed within variant")
        index = int(row["run_index"])
        if index < 1 or index in groups[key]:
            raise ValueError("Invalid or duplicate run index")
        groups[key][index] = row
    if len(groups[baseline]) < 3 or groups[baseline].keys() != groups[candidate].keys():
        raise ValueError("Require at least three matching run indices per variant")
    result = {"baseline": baseline, "candidate": candidate, "pairs": len(groups[baseline]), "metrics": {}}
    for metric, limit in LIMITS.items():
        samples = [[r[metric] for r in group.values()] for group in groups.values()]
        if any(v is None or v.strip().lower() in {"", "tbd", "unavailable", "n/a"}
               for group in samples for v in group):
            result["metrics"][metric] = None
            continue
        numbers = [list(map(float, group)) for group in samples]
        if any(not math.isfinite(v) or v < 0 for group in numbers for v in group):
            raise ValueError("Invalid measurement for " + metric)
        before, after = map(median, numbers)
        change = 100 * (after - before) / before if before else None
        review = None if change is None or limit is None else (
            change < limit if limit < 0 else change > limit)
        result["metrics"][metric] = dict(before=before, after=after, change_pct=change, investigate=review)
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("csv_file", "baseline", "candidate"):
        parser.add_argument(name)
    args = parser.parse_args()
    with open(args.csv_file, newline="", encoding="utf-8-sig") as file:
        print(json.dumps(compare(csv.DictReader(file), args.baseline, args.candidate), indent=2))
