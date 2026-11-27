"""Accounting tests only, not speech accuracy or native algorithm validation."""
import unittest
from acoustic_regression import expected_pitch, summarize, noise


def row(time=.3, f0="180", formants=("", "", "")):
    return {"timestamp_s": str(time), "f0_hz": f0, "f1_hz": formants[0],
            "f2_hz": formants[1], "f3_hz": formants[2], "flags": "0" if f0 else "2",
            "sample_rate": "48000", "analysis_rate": "10000", "fft_size": "1024",
            "frame_size": "500", "hop_size": "200", "rms_dbfs": "-20", "periodicity": ".99"}


def fixture(**extra):
    return {"name": "accounting_fixture", "sample_rate": 48000, "expected_f0_hz": 180,
            "acceptance": "exploratory", "stable_interval_s": [.25, .95], **extra}


class AccountingTest(unittest.TestCase):
    def test_missing_errors_are_not_zero_error_observations(self):
        result = summarize(fixture(), [row(.3, "181"), row(.32, "")])
        self.assertEqual(result['eligible_frames'], 2)
        self.assertEqual(result['valid_pitch_coverage'], .5)
        self.assertEqual(result['absolute_pitch_error_hz']['n'], 1)
        self.assertEqual(result['absolute_pitch_error_hz']['median'], 1)
        self.assertEqual(result['missing_formant_rate'], 1)

    def test_octave_error_and_false_voicing_keep_denominators(self):
        result = summarize(fixture(), [row(.3, "360"), row(.32, "")])
        self.assertEqual(result['octave_errors'], 1)
        self.assertEqual(result['octave_error_rate_among_available'], 1)
        result = summarize(fixture(expected_f0_hz=None, acceptance='rejection'), [row()])
        self.assertFalse(result['regression_pass'])
        self.assertEqual(result['absolute_pitch_error_hz']['n'], 0)

    def test_sweep_and_transition_use_actual_window_centres(self):
        self.assertEqual(expected_pitch(fixture(expected_slope_hz_s=100), .3), 210)
        definition = fixture(transition_s=.6, next_f0_hz=240)
        self.assertEqual(expected_pitch(definition, .59), 180)
        self.assertEqual(expected_pitch(definition, .6), 240)

    def test_invalid_formant_partial_order_and_nonfinite_are_rejected(self):
        for values in [("700", "", "2500"), ("1100", "700", "2500"), ("nan", "1100", "2500"), ("nan", "nan", "nan")]:
            with self.assertRaises(ValueError):
                summarize(fixture(), [row(formants=values)])

    def test_metadata_flags_and_duplicate_timestamps_are_rejected(self):
        for values in [{"flags": "1"}, {"sample_rate": "44100"}, {"analysis_rate": "48000"}, {"f0_hz": "-180"}, {"f0_hz": "nan"}, {"f0_hz": "620"}]:
            with self.assertRaises(ValueError):
                summarize(fixture(), [dict(row(), **values)])
        with self.assertRaises(ValueError):
            summarize(fixture(), [row(), row()])
        with self.assertRaises(ValueError):
            summarize(fixture(), [dict(row(formants=("700", "1100", "2500")), flags="8")])

    def test_colored_and_white_noise_are_deterministic(self):
        for pink in (True, False):
            self.assertEqual(noise(16000, pink), noise(16000, pink))


if __name__ == '__main__':
    unittest.main()
