"""Tests for evaluation accounting, independent of DSP implementation."""
import unittest
from pathlib import Path
from compare_praat import distribution, number, summarize, validate_fixture_paths


class EvaluationTests(unittest.TestCase):
    def fixture(self, forms=True):
        return {"name": "explicit-test", "stable_interval_seconds": [0.25, 1.75],
                "formants_expected": forms, "expected_f0_hz": 120 if forms else None,
                "resonator_centres_hz": [700, 1100, 2500] if forms else None}

    def row(self, time, forms=None, pitch=120):
        return {"timestamp_s": f"{time:.6f}", "f0_hz": str(pitch),
                **{f"f{i + 1}_hz": str(v) for i, v in enumerate(forms or ["", "", ""])}}

    def test_undefined_and_p95_do_not_fabricate_values(self):
        for value in ("", "--undefined--", "nan", "inf", "0", "-1", None):
            self.assertIsNone(number(value))
        self.assertEqual(distribution([])["median"], None)
        self.assertEqual(distribution(list(range(1, 21)))["p95"], 19)

    def test_missing_not_in_error_denominator_and_no_jump_across_gap(self):
        native = [self.row(.25, [710, 1080, 2500]), self.row(.27), self.row(.29, [910, 1080, 2500])]
        reference = [self.row(.25, [700, 1100, 2500]), self.row(.27, [700, 1100, 2500]), self.row(.29, [700, 1100, 2500])]
        report = summarize(self.fixture(), native, reference)
        self.assertAlmostEqual(report["native_missing_triple_rate"], 1 / 3)
        errors = report["formants"]["f1_hz"]["native_minus_praat_abs_hz"]
        self.assertEqual(errors["n"], 2)
        self.assertEqual(errors["median"], 110)
        self.assertEqual(report["formants"]["f1_hz"]["native_adjacent_jump_hz"]["n"], 0)

    def test_false_valid_uses_all_eligible_frames_and_excludes_transients(self):
        native = [self.row(.01, [710, 1080, 2500]), self.row(.25), self.row(.27, [710, 1080, 2500])]
        report = summarize(self.fixture(forms=False), native, native)
        self.assertEqual(report["stable_frames"], 2)
        self.assertEqual(report["false_valid_triple_rate"], .5)
        self.assertIsNone(report["formants"]["f1_hz"]["native_minus_centres_abs_hz"])

    def test_alignment_mismatch_and_duplicates_fail(self):
        for reference in ([self.row(.26)], [self.row(.25), self.row(.25)]):
            with self.assertRaises(ValueError):
                summarize(self.fixture(), [self.row(.25)], reference)
        native = {**self.row(.25), 'lpc_timestamp_s': '0.249944'}
        reference = {**self.row(.25), 'lpc_timestamp_s': '0.250000'}
        with self.assertRaises(ValueError):
            summarize(self.fixture(), [native], [reference])

    def test_manifest_paths_and_output_stems_cannot_escape_or_collide(self):
        root = Path("/tmp/voice-lab-fixtures").resolve()
        good = {"name": "synthetic_a_120", "file": "synthetic_a_120.wav"}
        validate_fixture_paths({"fixtures": [good]}, root)
        for fixtures in ([good, good], [{**good, "name": "../../outside"}],
                         [{**good, "file": "../outside.wav"}]):
            with self.assertRaises(ValueError):
                validate_fixture_paths({"fixtures": fixtures}, root)


if __name__ == "__main__":
    unittest.main()
