"""Deterministic SYNTHETIC ONLY acoustic regression, using the real WAV/FFI/C path.
Creates a NEW output; no microphone, human recordings, network or fake live data.
Python stdlib + Flutter's Dart SDK. Unit regressions are not human validation.
"""
import argparse
import csv
import json
import math
from pathlib import Path
import platform
import random
import struct
import subprocess
import wave

from compare_praat import default_dart, distribution, number, file_sha256

ROOT = Path(__file__).resolve().parents[1]
DURATION = 1.2
RATES = (16000, 44100, 48000)
FREQUENCIES = (65, 66, 70, 80, 100, 180, 240, 350, 500, 590, 599, 600)
VOWELS = {"a": (700, 1100, 2500), "i": (300, 2300, 3000), "u": (350, 800, 2200)}


def harmonic(rate, frequency, amplitudes=(.3, 0, 0)):
    return [sum(a * math.sin(2 * math.pi * frequency * (h + 1) * i / rate)
                for h, a in enumerate(amplitudes)) for i in range(round(rate * DURATION))]


def noise(rate, pink=False):
    rng = random.Random(20261011)
    white = [rng.uniform(-1, 1) for _ in range(round(rate * DURATION))]
    if not pink:
        return [v * .2 for v in white]
    # Log-spaced one-pole low-passes summed: approximate colored noise, not a
    # certified 1/f generator. Filter definition/seed are recorded and deterministic.
    states = [0.0] * 6
    coefficients = [math.exp(-2 * math.pi * f / rate) for f in (20, 60, 180, 540, 1620, 4860)]
    output = []
    for v in white:
        for k, a in enumerate(coefficients):
            states[k] = a * states[k] + (1 - a) * v
        output.append(sum(states))
    peak = max(map(abs, output))
    return [v / peak * .35 for v in output]


def mixed_noise(signal, background, snr_db):
    power = lambda data: sum(v * v for v in data) / len(data)
    gain = math.sqrt(power(signal) / power(background)) / 10 ** (snr_db / 20)
    output = [s + gain * n for s, n in zip(signal, background)]
    # Uniform scaling retains SNR without accidental clipping.
    peak = max(map(abs, output))
    return [v * min(1, .8 / peak) for v in output]


def vowel(rate, frequencies, f0):
    previous = [[0.0, 0.0] for _ in frequencies]
    radius = math.exp(-math.pi * 90 / rate)
    coefficients = [2 * radius * math.cos(2 * math.pi * f / rate) for f in frequencies]
    output = []
    for i in range(round(rate * DURATION)):
        v = 1.0 if (i * f0) % rate < f0 else 0.0
        for k, a in enumerate(coefficients):
            old, older = previous[k]
            v = v + a * old - radius * radius * older
            previous[k] = [v, old]
        output.append(v)
    peak = max(map(abs, output))
    return [v / peak * .7 for v in output]


def generate(directory):
    directory.mkdir()
    fixtures = []

    def write(name, rate, samples, expected=None, acceptance="clean", **extra):
        channels = extra.pop("channels", 1)
        pcm = bytearray()
        for value in samples:
            values = value if isinstance(value, tuple) else (value,)
            if len(values) != channels or any(not math.isfinite(v) or abs(v) > 1 for v in values):
                raise ValueError("Invalid synthetic channel frame")
            pcm.extend(struct.pack("<" + "h" * channels, *[round(v * 32767) for v in values]))
        filename = name + ".wav"
        with wave.open(str(directory / filename), "wb") as wav:
            wav.setparams((channels, 2, rate, 0, "NONE", "not compressed"))
            wav.writeframes(pcm)
        fixtures.append({"name": name, "file": filename, "sample_rate": rate,
                         "channels": channels, "expected_f0_hz": expected,
                         "acceptance": acceptance, "stable_interval_s": [.25, .95],
                         "sha256": file_sha256(directory / filename), **extra})

    for rate in RATES:
        for f in FREQUENCIES:
            for label, amps in (("sine", (.3, 0, 0)), ("harmonic", (.22, .13, .08)),
                                ("weak_fundamental", (.02, .4, .08))):
                write(f"{label}_{f}_{rate}", rate, harmonic(rate, f, amps), f,
                      amplitudes=amps, kind=label)
        for f in (100, 180, 240):
            write(f"missing_fundamental_{f}_{rate}", rate, harmonic(rate, f, (0, .3, .15)), f,
                  amplitudes=[0, .3, .15], kind="second and third harmonics only")
        write(f"second_harmonic_only_{rate}", rate, harmonic(rate, 360), 360,
              kind="360 Hz sine; no evidence of 180 Hz period")
        for frequency in (64, 610):
            write(f"outside_range_{frequency}_{rate}", rate, harmonic(rate, frequency),
                  acceptance="rejection", kind="outside nominal pitch range")
        for pink in (False, True):
            label = "pink_approx" if pink else "white"
            background = noise(rate, pink)
            write(f"{label}_noise_{rate}", rate, background, acceptance="rejection", kind=label)
            for snr in (30, 20, 10, 0):
                clean = harmonic(rate, 180, (.22, .13, .08))
                write(f"{label}_snr{snr}_{rate}", rate, mixed_noise(clean, background, snr), 180,
                      acceptance="clean" if snr >= 20 else "exploratory", snr_db=snr, kind=label)
        write(f"silence_{rate}", rate, [0.0] * round(rate * DURATION), acceptance="rejection")
        write(f"quiet_{rate}", rate, harmonic(rate, 180, (.005, 0, 0)), 180, kind="low amplitude")
        write(f"below_signal_gate_{rate}", rate, harmonic(rate, 180, (.0004, 0, 0)),
              acceptance="rejection", kind="below level gate")
        clipped = [max(-1, min(1, v)) for v in harmonic(rate, 180, (2, 0, 0))]
        write(f"clipped_{rate}", rate, clipped, acceptance="rejection")
        chirp = [.3 * math.sin(2 * math.pi * (100 * i / rate + 140 / (2 * DURATION) * (i / rate)**2))
                 for i in range(round(rate * DURATION))]
        write(f"chirp_{rate}", rate, chirp, 100, expected_slope_hz_s=140 / DURATION)
        transition = [.3 * math.sin(2 * math.pi * (180 * i / rate if i / rate < .6
                       else 180 * .6 + 240 * (i / rate - .6))) for i in range(round(rate * DURATION))]
        write(f"transition_{rate}", rate, transition, 180, kind="transition", transition_s=.6,
              next_f0_hz=240, stable_intervals_s=[[.25, .5], [.75, 1.0]])
        for label, centres in VOWELS.items():
            for f0 in (120, 240, 400):
                write(f"vowel_{label}_{f0}_{rate}", rate, vowel(rate, centres, f0), f0,
                      kind="ideal source-filter", resonator_centres_hz=centres,
                      formant_bandwidth_hz=90, formant_regression=f0 == 120)
        coherent = 102 * 10000 / 1024
        write(f"spectral_tone_{rate}", rate, harmonic(rate, coherent, (.25, 0, 0)),
              acceptance="spectral", spectrum=True, spectral_frequency_hz=coherent,
              expected_peak_dbfs=20 * math.log10(.25))
        write(f"antialias_{rate}", rate, harmonic(rate, 6500, (.5, 0, 0)),
              acceptance="antialias", spectrum=True)
        mono = harmonic(rate, 180)
        write(f"stereo_same_{rate}", rate, [(v, v) for v in mono], 180, channels=2)
        write(f"stereo_cancel_{rate}", rate, [(v, -v) for v in mono], channels=2,
              acceptance="rejection", kind="arithmetic channel cancellation")
    manifest = {"schema_version": 1, "synthetic_only": True, "human_recordings": 0,
                "duration_s": DURATION, "seed": 20261011,
                "pink_definition": "six log-spaced one-pole filters; approximate colored noise",
                "fixtures": fixtures}
    (directory / "metadata.json").write_text(json.dumps(manifest, indent=2) + "\n")
    return manifest


def expected_pitch(fixture, time):
    value = fixture["expected_f0_hz"]
    if value is None:
        return None
    if time >= fixture.get("transition_s", math.inf):
        return fixture["next_f0_hz"]
    return value + fixture.get("expected_slope_hz_s", 0) * time


def summarize(fixture, rows, spectra=()):
    intervals = fixture.get("stable_intervals_s", [fixture["stable_interval_s"]])
    selected = [r for r in rows if any(a <= float(r["timestamp_s"]) <= b for a, b in intervals)]
    if not selected:
        raise ValueError("No eligible central frames")
    errors, relative, octaves, voiced, triples, failure = [], [], 0, 0, 0, []
    previous = None
    jumps = []
    for row in rows:
        time = float(row["timestamp_s"])
        if previous is not None and time <= previous:
            raise ValueError("Nonmonotonic native timestamps")
        previous = time
        if int(row['sample_rate']) != fixture['sample_rate']:
            raise ValueError('Incorrect native source sample rate')
        if (int(row['analysis_rate']), int(row['fft_size']), int(row['frame_size']), int(row['hop_size'])) != (10000, 1024, 500, 200):
            raise ValueError('Unexpected default STFT metadata')
        if any(not math.isfinite(float(row[k])) for k in ('rms_dbfs', 'periodicity')):
            raise ValueError('Non-finite signal statistic')
        for key in ('f0_hz', 'f1_hz', 'f2_hz', 'f3_hz'):
            if row[key] and number(row[key]) is None:
                raise ValueError('Invalid numeric cell; unavailable must be empty')
        f0 = number(row['f0_hz'])
        if f0 is not None and not 64.5 <= f0 <= 601:
            raise ValueError('Pitch outside interpolation edge tolerance')
        if f0 is not None and int(row['flags']) & (1 | 2 | 4):
            raise ValueError('Pitch contradicts validity flags')
        raw = [number(row[f'f{i}_hz']) for i in (1, 2, 3)]
        if any(v is not None for v in raw) and int(row['flags']) & 8:
            raise ValueError('Formants contradict validity flag')
        if any(v is not None for v in raw) and (any(v is None for v in raw) or not 0 < raw[0] < raw[1] < raw[2] <= 5000):
            raise ValueError('Invalid partial/unordered formant triple')
    for row in selected:
        actual = number(row['f0_hz'])
        expected = expected_pitch(fixture, float(row['timestamp_s']))
        voiced += actual is not None
        triples += number(row['f1_hz']) is not None
        if actual is not None and expected is not None:
            error = abs(actual - expected)
            errors.append(error)
            relative.append(error / expected * 100)
            octaves += abs(math.log2(actual / expected)) >= .5
    for a, b in zip(rows, rows[1:]):
        if abs(float(b['timestamp_s']) - float(a['timestamp_s']) - .02) < .000003:
            jumps += [abs(float(b[k]) - float(a[k])) for k in ('f1_hz', 'f2_hz', 'f3_hz') if number(a[k]) is not None and number(b[k]) is not None]
    coverage = voiced / len(selected)
    acceptance = fixture['acceptance']
    if acceptance == 'clean' and (coverage < .99 or not errors or max(errors) > 5 or octaves):
        failure.append('clean pitch: coverage >=99%, max absolute error <=5 Hz, no octave errors')
    if acceptance in ('rejection', 'antialias') and (voiced or triples):
        failure.append('rejection control emitted pitch/formants')
    if fixture.get('formant_regression'):
        if triples != len(selected):
            failure.append('stationary 120 Hz all-pole fixture missing triple')
        elif any(abs(float(r[f'f{i}_hz']) - fixture['resonator_centres_hz'][i - 1]) > 220 for r in selected for i in (1, 2, 3)):
            failure.append('stationary synthetic centre regression exceeds broad 220 Hz band')
    spectral = None
    if spectra:
        measurements = []
        for row in spectra:
            if not any(a <= float(row['timestamp_s']) <= b for a, b in intervals):
                continue
            bins = [float(row[f'bin_{i}_dbfs']) for i in range(513)]
            if any(not math.isfinite(v) for v in bins):
                raise ValueError('Non-finite spectrum')
            peak = max(range(513), key=bins.__getitem__)
            measurements.append((peak * 10000 / 1024, bins[peak]))
        if not measurements:
            raise ValueError('No eligible spectrum')
        spectral = {'peak_hz': distribution([f for f, _ in measurements]),
                    'peak_dbfs': distribution([db for _, db in measurements])}
        if acceptance == 'spectral' and any(abs(f - fixture['spectral_frequency_hz']) > 10000 / 1024 / 2 or abs(db - fixture['expected_peak_dbfs']) > 1 for f, db in measurements):
            failure.append('FFT bin/amplitude regression')
        if acceptance == 'antialias' and max(db for _, db in measurements) > -45:
            failure.append('resampler rejection weaker than -45 dBFS')
    transition = None
    if fixture.get('transition_s'):
        matching = [float(r['timestamp_s']) for r in rows if float(r['timestamp_s']) >= fixture['transition_s'] and number(r['f0_hz']) is not None and abs(float(r['f0_hz']) - fixture['next_f0_hz']) <= 5]
        transition = (matching[0] - fixture['transition_s']) * 1000 if matching else None
    formants = {f'f{i}': {'frequency_hz': distribution([float(r[f'f{i}_hz']) for r in selected if number(r[f'f{i}_hz']) is not None]),
                         'minus_known_centre_abs_hz': distribution([abs(float(r[f'f{i}_hz']) - fixture['resonator_centres_hz'][i-1]) for r in selected if number(r[f'f{i}_hz']) is not None]) if fixture.get('resonator_centres_hz') else None}
                for i in (1, 2, 3)}
    return {'fixture': fixture['name'], 'eligible_frames': len(selected), 'voiced_frames': voiced,
            'valid_pitch_coverage': coverage, 'absolute_pitch_error_hz': distribution(errors),
            'relative_pitch_error_percent': distribution(relative), 'octave_errors': octaves,
            'octave_error_rate_among_available': octaves / voiced if voiced and fixture['expected_f0_hz'] else None,
            'formant_triple_frames': triples, 'missing_formant_rate': 1 - triples / len(selected),
            'formants': formants, 'largest_adjacent_formant_jump_hz': max(jumps, default=None),
            'spectral': spectral, 'transition_first_correct_centre_delay_ms': transition,
            'regression_pass': not failure, 'failures': failure}


def read_csv(path):
    with path.open(newline='') as file:
        return list(csv.DictReader(file))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--dart', default=default_dart())
    options = parser.parse_args()
    if not options.dart:
        parser.error('Use Flutter-bundled --dart')
    output = options.output.resolve()
    output.mkdir(parents=True, exist_ok=False)
    report = {'schema_version': 1, 'synthetic_only': True, 'human_recordings': 0,
              'complete': False, 'host': platform.platform(), 'results': [],
              'limits': 'Engineering regressions only. No human speech, baseline quality or physical latency validation.',
              'p95': 'nearest rank on available measurements only; missingness separate',
              'source_sha256': {str(p.relative_to(ROOT)): file_sha256(p) for p in (ROOT / 'packages/voice_dsp/src/voice_dsp.c', ROOT / 'packages/voice_dsp/src/voice_dsp.h')}}
    report['harness_sha256'] = {str(p.relative_to(ROOT)): file_sha256(p) for p in
                              (Path(__file__), ROOT / 'packages/voice_dsp/tool/analyze_synthetic_suite.dart',
                               ROOT / 'packages/voice_dsp/lib/offline_analysis.dart', ROOT / 'tool/compare_praat.py')}
    path = output / 'report.json'
    try:
        manifest = generate(output / 'fixtures')
        report['fixture_definitions'] = manifest
        path.write_text(json.dumps(report, indent=2) + '\n')
        command = [options.dart, 'run', 'tool/analyze_synthetic_suite.dart',
                   str(output / 'fixtures/metadata.json'), str(output / 'native')]
        completed = subprocess.run(command, cwd=ROOT / 'packages/voice_dsp', text=True, capture_output=True, check=True)
        (output / 'native-run.log').write_text(completed.stdout + completed.stderr)
        for fixture in manifest['fixtures']:
            native = output / 'native' / fixture['name']
            metadata = json.loads((native / 'manifest.json').read_text())
            if not metadata['complete'] or metadata['source_sample_rate'] != fixture['sample_rate'] or metadata['source_channels'] != fixture['channels'] or metadata['input_sha256'] != fixture['sha256']:
                raise ValueError('Incorrect/incomplete native WAV export')
            report['engine'] = metadata['engine']
            result = summarize(fixture, read_csv(native / 'frames.csv'),
                               read_csv(native / 'spectrum.csv') if fixture.get('spectrum') else ())
            report['results'].append(result)
        if any(file_sha256(ROOT / p) != digest for p, digest in report['source_sha256'].items()):
            raise ValueError('Native sources changed during run')
        report['complete'] = True
        report['regression_pass'] = all(r['regression_pass'] for r in report['results'])
        report['failed_fixtures'] = [r['fixture'] for r in report['results'] if not r['regression_pass']]
    except Exception as error:
        report['error_type'] = type(error).__name__
        raise
    finally:
        path.write_text(json.dumps(report, indent=2, allow_nan=False) + '\n')
    print(f"Synthetic regression: {len(report['results'])} fixtures; {len(report['failed_fixtures'])} failed; human=0")
    return 0 if report['regression_pass'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
