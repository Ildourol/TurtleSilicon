import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from compare_benchmark import compare, IDENTITY, CONDITIONS, LIMITS


class BenchmarkTests(unittest.TestCase):
    def setUp(self):
        self.rows = [dict(dict.fromkeys(IDENTITY + CONDITIONS, "matched"),
                          **dict.fromkeys(LIMITS, "100"), variant=v, run_index=str(i))
                     for v in ("base", "new") for i in range(1, 4)]

    def test_medians_thresholds_and_missing(self):
        for row in self.rows[3:]:
            row.update(avg_fps="96", p99_ms="105", battery_pct_per_hour="TBD")
        self.rows[-1]["avg_fps"] = "190"
        metrics = compare(self.rows, "base", "new")["metrics"]
        self.assertTrue(metrics["avg_fps"]["investigate"])
        self.assertFalse(metrics["p99_ms"]["investigate"])
        self.assertIsNone(metrics["battery_pct_per_hour"])

    def test_unmatched_and_invalid(self):
        for key, value in (("cache_state", "cold"), ("commit_sha", "HEAD"),
                           ("run_index", "2"), ("game_cpu_pct", "nan")):
            with self.subTest(key=key), self.assertRaises(ValueError):
                compare(self.rows[:-1] + [{**self.rows[-1], key: value}], "base", "new")
        with self.assertRaises(ValueError):
            compare(self.rows[1:], "base", "new")
