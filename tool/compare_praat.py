"""Offline synthetic-only comparison. Python stdlib; explicit Praat executable.
Never records/plays audio, enables baselines, or interprets formants as gender.
Outputs CSV + JSON in a NEW directory. Undefined/missing values stay missing.
"""
import argparse
import csv
import hashlib
import json
import math
import platform
from pathlib import Path
import re
import shutil
import statistics
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def default_dart():
    # Match Flutter's Dart SDK when Flutter is installed. Mixing a Homebrew
    # Dart with Flutter's cached hook kernels can fail with kernel-version errors.
    flutter = shutil.which("flutter")
    if flutter:
        executable = "dart.exe" if platform.system() == "Windows" else "dart"
        dart = Path(flutter).resolve().parent / "cache/dart-sdk/bin" / executable
        if dart.is_file():
            return str(dart)
    return shutil.which("dart")


def file_sha256(path):
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def validate_fixture_paths(metadata, directory):
    """Untrusted manifest names must never escape the explicit output folder."""
    names = set()
    for fixture in metadata["fixtures"]:
        name = fixture["name"]
        if not isinstance(name, str) or not re.fullmatch(r"[A-Za-z0-9_-]+", name) or name in names:
            raise ValueError("Fixture names must be unique simple filename stems")
        names.add(name)
        if not (directory / fixture["file"]).resolve().is_relative_to(directory):
            raise ValueError("Fixture path escapes manifest directory")


def number(value):
    try:
        result = float(value)
        return result if math.isfinite(result) and result > 0 else None
    except (ValueError, TypeError):
        return None


def distribution(values):
    if not values:
        return {"n": 0, "median": None, "p95": None, "max": None}
    values = sorted(values)
    # Nearest-rank p95: no interpolation hides the observed tail.
    return {"n": len(values), "median": statistics.median(values),
            "p95": values[math.ceil(len(values) * .95) - 1], "max": values[-1]}


def read_rows(path):
    with path.open(encoding="utf-8-sig", newline="") as file:
        return list(csv.DictReader(file))


def summarize(fixture, native, reference):
    start, end = fixture["stable_interval_seconds"]
    # Match exact window-centre timestamps, never nearest-neighbour mismatches.
    native_by_time = {r["timestamp_s"]: r for r in native}
    reference_by_time = {r["timestamp_s"]: r for r in reference}
    if len(native_by_time) != len(native) or len(reference_by_time) != len(reference):
        raise ValueError("Duplicate timestamp")
    for time, row in native_by_time.items():
        reference_row = reference_by_time.get(time, {})
        if "lpc_timestamp_s" in row and row["lpc_timestamp_s"] != reference_row.get("lpc_timestamp_s"):
            raise ValueError("LPC window-centre timestamp mismatch")
    if native_by_time.keys() != reference_by_time.keys():
        raise ValueError("Praat/native timestamp sets differ")
    rows = [(r, reference_by_time[r["timestamp_s"]]) for r in native
            if start <= float(r["timestamp_s"]) <= end]
    if not rows:
        raise ValueError("No stable comparison frames")
    available = lambda row: all(number(row[f"f{i}_hz"]) is not None for i in (1, 2, 3))
    count = len(rows)
    supported = sum(available(n) for n, _ in rows)
    result = {
        "fixture": fixture["name"], "stable_frames": count,
        "native_missing_triple_rate": 1 - supported / count,
        "praat_missing_triple_rate": sum(not available(p) for _, p in rows) / count,
        "false_valid_triple_rate": supported / count if not fixture["formants_expected"] else None,
        "native_f0_missing_rate": sum(number(n["f0_hz"]) is None for n, _ in rows) / count,
        "praat_f0_missing_rate": sum(number(p["f0_hz"]) is None for _, p in rows) / count,
        "native_false_voiced_rate": sum(number(n["f0_hz"]) is not None for n, _ in rows) / count
        if fixture["expected_f0_hz"] is None else None,
        "formants": {},
    }
    pitch = fixture["expected_f0_hz"]
    result["native_minus_praat_f0_abs_hz"] = distribution([
        abs(number(n["f0_hz"]) - number(p["f0_hz"])) for n, p in rows
        if number(n["f0_hz"]) is not None and number(p["f0_hz"]) is not None])
    if pitch is not None:
        voiced = [number(n["f0_hz"]) for n, _ in rows if number(n["f0_hz"]) is not None]
        result["native_f0_error_hz"] = distribution([abs(v - pitch) for v in voiced])
        result["native_f0_octave_error_rate_among_available"] = (
            sum(abs(math.log2(v / pitch)) >= .5 for v in voiced) / len(voiced) if voiced else None)
    for i in (1, 2, 3):
        key = f"f{i}_hz"
        pairs = [(number(n[key]), number(p[key])) for n, p in rows]
        matched = [(n, p) for n, p in pairs if n is not None and p is not None]
        centres = fixture["resonator_centres_hz"]
        adjacent = [(number(rows[j - 1][0][key]), number(rows[j][0][key]))
                    for j in range(1, count)
                    if abs(float(rows[j][0]["timestamp_s"]) - float(rows[j - 1][0]["timestamp_s"]) - .02) < .000003]
        jumps = [abs(a - b) for a, b in adjacent if a is not None and b is not None]
        result["formants"][key] = {
            "native_frequency_hz": distribution([n for n, _ in pairs if n is not None]),
            "praat_frequency_hz": distribution([p for _, p in pairs if p is not None]),
            "native_minus_praat_abs_hz": distribution([abs(n - p) for n, p in matched]),
            "native_minus_praat_abs_percent": distribution([100 * abs(n - p) / p for n, p in matched]),
            "native_minus_centres_abs_hz": distribution([abs(n - centres[i - 1]) for n, _ in pairs if n is not None]) if centres else None,
            "praat_minus_centres_abs_hz": distribution([abs(p - centres[i - 1]) for _, p in pairs if p is not None]) if centres else None,
            "native_adjacent_jump_hz": distribution(jumps),
            "native_jump_over_200hz_count": sum(v > 200 for v in jumps),
        }
    return result


def run(command, cwd=None):
    return subprocess.run(command, cwd=cwd, check=True, capture_output=True, text=True).stdout.strip()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--praat", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--fixtures", type=Path, default=ROOT / "build/fixtures")
    parser.add_argument("--ceilings", default="4500,5000,5500,6000")
    parser.add_argument("--max-formants", default="5,6")
    parser.add_argument("--lpc-order", type=int, default=0)
    parser.add_argument("--lpc-window-ms", type=float, default=50)
    parser.add_argument("--dart", default=default_dart())
    options = parser.parse_args()
    fixtures = options.fixtures.resolve()
    metadata = json.loads((fixtures / "metadata.json").read_text())
    if metadata.get("synthetic_only") is not True:
        parser.error("Only explicitly synthetic fixture manifests are accepted; human corpus needs a separate consented workflow")
    validate_fixture_paths(metadata, fixtures)
    ceilings = [float(v) for v in options.ceilings.split(",")]
    maxima = [float(v) for v in options.max_formants.split(",")]
    if not options.dart or not ceilings or not maxima or any(not math.isfinite(v) or v < 4000 or v > 8000 for v in ceilings) or any(v not in (5, 6) for v in maxima):
        parser.error("Need Dart, finite ceilings 4000..8000, maximum formants 5 and/or 6")
    if len(set(ceilings)) != len(ceilings) or len(set(maxima)) != len(maxima):
        parser.error("Duplicate settings would duplicate evaluation denominators")
    if options.lpc_order != 0 and (options.lpc_order < 6 or options.lpc_order > 18 or options.lpc_order % 2):
        parser.error("LPC order must be 0 or even 6..18")
    if not math.isfinite(options.lpc_window_ms) or not 20 <= options.lpc_window_ms <= 50:
        parser.error("LPC window must be 20..50 ms")
    output = options.output.resolve()
    output.mkdir(parents=True, exist_ok=False)
    praat = str(options.praat.resolve())
    praat_options = ["--no-pref-files", "--no-plugins", "--utf8"]
    report = {
        "schema_version": 1, "synthetic_only": True, "complete": False,
        "praat_version": run([praat, *praat_options, "--version"]),
        "praat_executable_sha256": file_sha256(Path(praat)),
        "dart_version": run([options.dart, "--version"]),
        "host": platform.platform(),
        "native_source_sha256": {str(path.relative_to(ROOT)): hashlib.sha256(path.read_bytes()).hexdigest()
                                 for path in (ROOT / "packages/voice_dsp/src/voice_dsp.c", ROOT / "packages/voice_dsp/src/voice_dsp.h")},
        "praat_settings": {"formant_time_step_s": .02, "effective_gaussian_window_s": options.lpc_window_ms / 2000,
                           "preemphasis_hz": 50, "pitch_method": "raw autocorrelation",
                           "pitch_floor_hz": 65, "pitch_ceiling_hz": 600,
                           "pitch_candidates": 15, "pitch_very_accurate": False,
                           "pitch_silence_threshold": .03, "pitch_voicing_threshold": .45,
                           "pitch_octave_cost": .01, "pitch_octave_jump_cost": .35,
                           "pitch_voiced_unvoiced_cost": .14},
        "native_version": None,
        "requested_lpc_order": options.lpc_order,
        "requested_lpc_window_ms": options.lpc_window_ms,
        "fixture_definitions": metadata,
        "p95_definition": "nearest rank of available errors only",
        "discontinuity_definition": "absolute >200 Hz between adjacent available native frames exactly one 20 ms hop apart; diagnostic, not a validated gate",
        "limits": "Synthetic all-pole fixtures only; Praat is an independent estimate, not unquestionable ground truth; no human accuracy or baseline eligibility claim",
        "results": [],
    }
    report_path = output / "report.json"
    try:
        for fixture in metadata["fixtures"]:
            wav = (fixtures / fixture["file"]).resolve()
            if not wav.is_relative_to(fixtures):
                raise ValueError("Fixture path escapes manifest directory")
            for ceiling in ceilings:
                native_output = output / f"{fixture['name']}_ceiling{ceiling:g}"
                print(f"Analyzing {fixture['name']} ceiling={ceiling:g}", flush=True)
                run([options.dart, "run", "tool/analyze_wav.dart", "--input", str(wav),
                     "--output", str(native_output), "--ceiling", str(ceiling),
                     "--lpc-order", str(options.lpc_order), "--lpc-window-ms", str(options.lpc_window_ms)], cwd=ROOT / "packages/voice_dsp")
                native_manifest = json.loads((native_output / "manifest.json").read_text())
                if not native_manifest["complete"]:
                    raise ValueError("Incomplete native export")
                report["native_version"] = native_manifest["engine"]
                native_rows = read_rows(native_output / "frames.csv")
                for maximum in maxima:
                    reference = native_output / f"praat_max{maximum:g}.csv"
                    reference_csv = run([praat, "--run", *praat_options, str(ROOT / "tool/praat_reference.praat"),
                         str(wav), str(native_output / "frames.csv"), str(ceiling), str(maximum), str(native_manifest["lpc_window_ms"])])
                    reference.write_text(reference_csv + "\n", encoding="utf-8")
                    result = summarize(fixture, native_rows, read_rows(reference))
                    result.update({"ceiling_hz": ceiling, "praat_maximum_formants": maximum,
                                   "input_sha256": native_manifest["input_sha256"],
                                   "native_lpc_order": native_manifest.get("lpc_order"),
                                   "native_lpc_window_ms": native_manifest.get("lpc_window_ms"),
                                   "native_analysis_rate": native_manifest.get("analysis_rate")})
                    report["results"].append(result)
            report_path.write_text(json.dumps(report, indent=2, allow_nan=False) + "\n")
        report["complete"] = True
    except Exception as error:
        report["error_type"] = type(error).__name__
        if isinstance(error, subprocess.CalledProcessError):
            print(error.stderr, flush=True)
        raise
    finally:
        report_path.write_text(json.dumps(report, indent=2, allow_nan=False) + "\n")
    print(f"Completed {len(report['results'])} comparisons: {report_path}")


if __name__ == "__main__":
    main()
