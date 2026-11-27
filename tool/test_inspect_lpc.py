"""Independent math and timestamp accounting for diagnostic plots."""
import json
import math
from pathlib import Path
import tempfile
import unittest
import numpy as np
from inspect_lpc import poles, diagnostic_rows


class InspectionTests(unittest.TestCase):
    def test_known_resonator_polynomial(self):
        rate = 10000
        a = np.array([1.])
        for frequency in (700, 1100, 2500):
            radius = math.exp(-math.pi * 90 / rate)
            a = np.convolve(a, [1, -2 * radius * math.cos(2 * math.pi * frequency / rate), radius ** 2])
        actual = poles(a, rate)
        self.assertEqual(len(actual), 3)
        for pole, expected in zip(actual, (700, 1100, 2500)):
            self.assertAlmostEqual(pole['frequency_hz'], expected, places=7)
            self.assertAlmostEqual(pole['bandwidth_hz'], 90, places=7)
            self.assertLess(pole['polynomial_residual'], 1e-10)

    def test_missing_unstable_and_malformed(self):
        self.assertEqual(poles([], 10000), [])
        unstable = poles([1, -1, 1.21], 10000)
        self.assertFalse(unstable[0]['stable'])
        self.assertIsNone(unstable[0]['bandwidth_hz'])
        for coefficients in ([0, 1], [1, float('nan')], [[1, 1]], [1]):
            with self.assertRaises(ValueError):
                poles(coefficients, 10000)

    def test_exact_short_window_alignment_and_counts(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'diagnostics.jsonl'
            row = {'timestamp_s': .0249, 'coefficients': [], 'lpc_order': 6, 'envelope_db': []}
            path.write_text(json.dumps(row) + '\n')
            frames = [{'timestamp_s': '.024956', 'lpc_timestamp_s': '0.024900'}]
            self.assertEqual(diagnostic_rows(path, frames), [row])
            frames[0]['lpc_timestamp_s'] = '0.024956'
            with self.assertRaises(ValueError):
                diagnostic_rows(path, frames)
            with self.assertRaises(ValueError):
                diagnostic_rows(path, [])


if __name__ == '__main__':
    unittest.main()
