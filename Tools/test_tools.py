"""Deterministic checks for the counters and failure conditions. No capture or translation."""

import unittest

from metrics import Sample, summary
from workloads import validate


def row(at, cpu, mib):
    return Sample(at, cpu, cpu, mib, mib, 0, 0, 0, 0)


class ToolsTest(unittest.TestCase):
    def test_cpu_and_weighting(self):
        values = [row(0, 0, 10), row(0.5, 0.25, 14), row(1.5, 0.25, 14)]
        result = summary(values)
        self.assertAlmostEqual(result["cpu_mean_pct"], 16.6667)
        self.assertEqual(result["cpu_peak_1s_pct"], 25)
        self.assertAlmostEqual(result["memory_mean_mib"], 13.333)

    def test_last_window_is_included(self):
        values = [row(0, 0, 10), row(1.01, 0, 11), row(2, 0.33, 9)]
        self.assertEqual(summary(values)["cpu_peak_1s_pct"], 33)

    def test_gap_does_not_claim_a_peak(self):
        self.assertIsNone(summary([row(0, 0, 0), row(3, 1, 1)])["cpu_peak_1s_pct"])

    def test_bad_data_cannot_pass(self):
        with self.assertRaises(RuntimeError):
            summary([row(0, 2, 10), row(1, 1, 11)])
        with self.assertRaises(RuntimeError):
            summary([row(0, 0, 10)])

    def test_leaks_retained_images_and_leftover_helpers(self):
        phases = ["base", "cancel1", "cancelIdle", "translate1", "translateIdle", "cancelInFlight", "final"]
        checks = [dict(phase=p, leak_blocks=0, leaked_bytes=0, helpers=int(p == "translate1"))
                  for p in phases]
        counts = [1, 1, 1, 24]
        validate("Stress", 1, checks, counts)
        with self.assertRaises(RuntimeError):
            validate("Stress", 1, checks[:-1], counts)
        for field in ("leak_blocks", "leaked_bytes", "held_source", "held_crop", "held_frame", "helpers"):
            with self.subTest(field=field), self.assertRaises(RuntimeError):
                validate("Stress", 1, checks[:-1] + [dict(checks[-1], **{field: 1})], counts)

    def test_interrupted_worker_must_exit(self):
        phases = ["base", "24", "48", "72", "96", "final"]
        checks = [dict(phase=p, leak_blocks=0, leaked_bytes=0, helpers=0) for p in phases]
        counts = [96, 80, 16, 576]
        validate("Interrupt", 0, checks, counts)
        checks[1]["helpers"] = 1
        with self.assertRaises(RuntimeError):
            validate("Interrupt", 0, checks, counts)


if __name__ == "__main__":
    unittest.main()
