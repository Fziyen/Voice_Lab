"""Reproducible SYNTHETIC audio only; no microphone or human recordings.
Run: python3 tool/generate_fixtures.py (output: ignored build/fixtures).
Filters are idealized vowel-like resonators, not human vowel exemplars.
"""
import json
import math
from pathlib import Path
import random
import struct
import wave

RATE = 48000
OUTPUT = Path(__file__).resolve().parents[1] / "build" / "fixtures"
VOWELS = {"a": [700, 1100, 2500], "i": [300, 2300, 3000], "u": [350, 800, 2200]}


def normalized(samples):
    peak = max(map(abs, samples), default=0) or 1
    return [v / peak * 0.7 for v in samples]


def vowel(frequencies, pitch, duration_seconds=2):
    previous = [[0.0, 0.0] for _ in frequencies]
    radius = math.exp(-math.pi * 90 / RATE)
    coefficients = [2 * radius * math.cos(2 * math.pi * f / RATE) for f in frequencies]
    samples = []
    for i in range(round(RATE * duration_seconds)):
        value = 1.0 if (i * pitch) % RATE < pitch else 0.0
        for k, coefficient in enumerate(coefficients):
            old, older = previous[k]
            filtered = value + coefficient * old - radius * radius * older
            previous[k] = [filtered, old]
            value = filtered
        samples.append(value)
    return normalized(samples)


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    fixtures = []

    def write(name, samples, pitch=None, centres=None, **extra):
        pcm = b"".join(struct.pack("<h", round(max(-1, min(1, v)) * 32767)) for v in samples)
        with wave.open(str(OUTPUT / f"{name}.wav"), "wb") as wav:
            wav.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
            wav.writeframes(pcm)
        fixtures.append({
            "name": name, "file": f"{name}.wav", "expected_f0_hz": pitch,
            "resonator_centres_hz": centres,
            "formants_expected": centres is not None,
            "stable_interval_seconds": [0.25, 1.75], **extra,
        })

    for pitch in (100, 180, 240):
        write(f"sine_{pitch}", [0.7 * math.sin(2 * math.pi * pitch * i / RATE)
                               for i in range(RATE * 2)], pitch, kind="pure tone")
    for name, frequencies in VOWELS.items():
        for pitch in (120, 240, 400):
            write(f"synthetic_{name}_{pitch}", vowel(frequencies, pitch), pitch,
                  frequencies, kind="ideal stationary source-filter", vowel_label=name)
        clean = vowel(frequencies, 120)
        rng = random.Random(20261010)
        noise = [rng.gauss(0, 1) for _ in clean]
        rms = lambda values: math.sqrt(sum(v * v for v in values) / len(values))
        gain = rms(clean) / (10 ** (10 / 20) * rms(noise))
        noisy = [v + n * gain for v, n in zip(clean, noise)]
        write(f"synthetic_{name}_120_snr10", noisy, 120, frequencies,
              kind="source-filter with seeded white noise", snr_db_before_quantization=10,
              vowel_label=name)
    write("silence", [0.0] * (RATE * 2), kind="silence")
    rng = random.Random(20261010)
    write("white_noise", [rng.uniform(-0.4, 0.4) for _ in range(RATE * 2)], kind="seeded white noise")
    write("clipped_180", [max(-1, min(1, 1.6 * math.sin(2 * math.pi * 180 * i / RATE)))
                          for i in range(RATE * 2)], kind="deliberately clipped tone")
    # Stable comparison interval is AFTER voice, testing suppression of stale values.
    samples = [0.5 * math.sin(2 * math.pi * 180 * i / RATE) if i < RATE // 2 else 0.0
               for i in range(RATE * 2)]
    write("voice_to_silence", samples, kind="tone then silence",
          stable_interval_seconds=[0.75, 1.75])
    (OUTPUT / "metadata.json").write_text(json.dumps({
        "schema_version": 2, "synthetic_only": True, "sample_rate": RATE,
        "resonator_bandwidth_hz": 90, "resonances_hz": VOWELS,
        "noise_seed": 20261010,
        "method": "Periodic impulses, 3 cascaded second-order all-pole filters; peak normalized to 0.7 before optional noise",
        "limitations": "Ideal filters are not human speech; pole centres need not equal LPC estimates; no speech accuracy criterion",
        "fixtures": fixtures,
    }, indent=2) + "\n")
    print(f"Generated {len(fixtures)} synthetic-only fixtures in {OUTPUT}")


if __name__ == "__main__":
    main()
