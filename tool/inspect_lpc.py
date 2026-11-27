"""Synthetic-only independent LPC order/window inspection; no recording.
Requires NumPy and matplotlib. Writes derived diagnostics/plots to a NEW folder.
Pole frequencies are diagnostic fitted roots, not newly accepted formants.
"""
import argparse
import json
import math
import platform
from pathlib import Path

import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

from compare_praat import (ROOT, default_dart, file_sha256, number, read_rows,
                           run, summarize, validate_fixture_paths)


def poles(coefficients, rate):
    """A(z)*z^p = z^p + a1*z^(p-1) + ... + ap. Positive-imaginary roots.
    r=exp(-pi*bandwidth/rate); unstable roots retain radius, no valid bandwidth.
    """
    a = np.asarray(coefficients, dtype=float)
    if a.size == 0:
        return []
    if a.ndim != 1 or not 2 <= a.size <= 19 or not np.isfinite(a).all() or a[0] != 1 or not math.isfinite(rate) or rate <= 0:
        raise ValueError("Malformed LPC polynomial/rate")
    roots = np.roots(a)
    result = []
    for root in roots:
        if root.imag <= 1e-8:
            continue
        radius = float(abs(root))
        result.append({"frequency_hz": float(np.angle(root) * rate / (2 * np.pi)),
                       "radius": radius, "stable": 0 < radius < 1,
                       "bandwidth_hz": float(-rate / np.pi * np.log(radius)) if 0 < radius < 1 else None,
                       "polynomial_residual": float(abs(np.polyval(a, root)))})
    return sorted(result, key=lambda p: p["frequency_hz"])


def diagnostic_rows(path, frames):
    rows = [json.loads(line) for line in path.read_text().splitlines()]
    if len(rows) != len(frames):
        raise ValueError("Diagnostic/frame row count mismatch")
    for row, frame in zip(rows, frames):
        if f"{row['timestamp_s']:.6f}" != frame["lpc_timestamp_s"]:
            raise ValueError("Diagnostic LPC centre mismatch")
        coefficients = row["coefficients"]
        if coefficients and len(coefficients) != row["lpc_order"] + 1:
            raise ValueError("Diagnostic order/count mismatch")
        if coefficients:
            poles(coefficients, row["analysis_rate"])
        if not all(math.isfinite(v) for v in row["envelope_db"]):
            raise ValueError("Nonfinite diagnostic envelope")
    return rows


def plot_case(directory, fixture, manifest, native, reference, diagnostics):
    # Representative measured frame near 1 s; no temporal smoothing or matching.
    selected = min(range(len(native)), key=lambda i: abs(float(native[i]["timestamp_s"]) - 1))
    detail, ref = diagnostics[selected], reference[selected]
    fitted = poles(detail["coefficients"], detail["analysis_rate"])
    spectra = read_rows(directory / "spectrum.csv")
    if [r["timestamp_s"] for r in spectra] != [r["timestamp_s"] for r in native]:
        raise ValueError("Spectrum/frame alignment mismatch")
    magnitude = np.array([[float(r[f"bin_{i}_dbfs"]) for i in range(513)] for r in spectra])
    time = np.array([float(r["timestamp_s"]) for r in native])
    frequency = np.arange(513) * manifest["spectral_bin_hz"]
    fig, axes = plt.subplots(3, 1, figsize=(11, 11), layout="constrained")
    image = axes[0].pcolormesh(time, frequency, magnitude.T, shading="nearest", vmin=-90, vmax=-15, cmap="magma")
    fig.colorbar(image, ax=axes[0], label="STFT amplitude per bin (dBFS)")
    for index in (1, 2, 3):
        for rows, colour, style, label in ((native, "#ffd166", "-", "Native accepted envelope peaks"),
                                          (reference, "#67e8a5", "--", "Praat indexed F1–F3 (ungated)")):
            values = [number(row[f"f{index}_hz"]) or np.nan for row in rows]
            axes[0].plot(time, values, style, color=colour, lw=1.2, label=label if index == 1 else None)
    axes[0].axvline(time[selected], color="white", lw=.8)
    axes[0].set(xlabel="50 ms STFT window centre (s)", ylabel="Frequency (Hz)", ylim=(0, manifest["formant_ceiling_hz"]))
    axes[0].legend(loc="upper right", fontsize=8)
    axes[0].set_title(f"SYNTHETIC {fixture['name']} • LPC order {detail['lpc_order']}, window {manifest['lpc_window_ms']:g} ms")
    axes[1].plot(frequency, magnitude[selected] - magnitude[selected].max(), label="Hann STFT, peak-normalized")
    if detail["envelope_db"]:
        envelope = np.array(detail["envelope_db"])
        axes[1].plot(np.arange(len(envelope)) * detail["envelope_grid_hz"], envelope - envelope.max(), label="Pre-emphasized Hamming LPC envelope, peak-normalized")
    axes[1].set(xlabel="Frequency (Hz)", ylabel="Relative magnitude (dB; NOT dBFS)",
                xlim=(0, manifest["formant_ceiling_hz"]), ylim=(-80, 5),
                title=f"Actual LPC centre {detail['timestamp_s']:.6f} s • {detail['status_label']}")
    axes[1].legend(fontsize=8)
    for pole in fitted:
        if pole["bandwidth_hz"] is not None:
            axes[2].scatter(pole["frequency_hz"], pole["bandwidth_hz"], marker="o", color="#9867d6")
    reference_poles = []
    for index in range(1, 10):
        f, b = number(ref[f"f{index}_hz"]), number(ref[f"b{index}_hz"])
        if f is not None and b is not None:
            reference_poles.append({"index": index, "frequency_hz": f, "bandwidth_hz": b})
            axes[2].scatter(f, b, marker="x", color="#148349")
            axes[2].annotate(f"P{index}", (f, b), xytext=(4, 5), textcoords="offset points", fontsize=8)
    axes[2].scatter([], [], marker="o", color="#9867d6", label="Native positive-imaginary roots (all)")
    axes[2].scatter([], [], marker="x", color="#148349", label="Praat indexed poles/bandwidths (all available)")
    for index, centre in enumerate(fixture["resonator_centres_hz"]):
        axes[2].axvline(centre, color="grey", ls=":", lw=1, label="Known synthesis centres" if index == 0 else None)
    axes[2].axhline(90, color="grey", ls="--", lw=1, label="Synthesis pole bandwidth 90 Hz")
    axes[2].set(xlabel="Pole frequency (Hz)", ylabel="Fitted pole bandwidth (Hz)", xlim=(0, manifest["formant_ceiling_hz"]), ylim=(0, None), title="Pole width is distinct from the native envelope grid width")
    axes[2].legend(loc="upper center", bbox_to_anchor=(.5, -.22), ncol=2, fontsize=8)
    for ax in axes:
        ax.grid(alpha=.15)
    fig.savefig(directory / "inspection.png", dpi=150)
    fig.savefig(directory / "inspection.svg")
    plt.close(fig)
    return {"frame_timestamp_s": float(native[selected]["timestamp_s"]), "lpc_timestamp_s": detail["timestamp_s"],
            "status": detail["status_label"], "native_roots": fitted, "praat_indexed_poles": reference_poles,
            "native_envelope_peaks": detail["peaks"], "accepted_formants_hz": [number(native[selected][f"f{i}_hz"]) for i in (1, 2, 3)]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--praat", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--fixtures", type=Path, default=ROOT / "build/fixtures")
    parser.add_argument("--dart", default=default_dart())
    options = parser.parse_args()
    if not options.dart:
        parser.error("Flutter-bundled Dart is required")
    fixtures = options.fixtures.resolve()
    metadata = json.loads((fixtures / "metadata.json").read_text())
    if metadata.get("synthetic_only") is not True:
        parser.error("Only explicitly synthetic manifests accepted")
    validate_fixture_paths(metadata, fixtures)
    names = {"synthetic_a_120", "synthetic_i_120", "synthetic_u_120", "synthetic_a_120_snr10"}
    selected = [f for f in metadata["fixtures"] if f["name"] in names]
    if len(selected) != len(names):
        parser.error("Generate the four required fixtures first")
    output = options.output.resolve()
    output.mkdir(parents=True, exist_ok=False)
    praat = str(options.praat.resolve())
    flags = ["--no-pref-files", "--no-plugins", "--utf8"]
    report = {"complete": False, "synthetic_only": True, "schema_version": 1,
              "numpy_version": np.__version__, "matplotlib_version": matplotlib.__version__,
              "python_version": platform.python_version(), "dart_version": run([options.dart, "--version"]),
              "praat_version": run([praat, *flags, "--version"]), "praat_executable_sha256": file_sha256(Path(praat)),
              "sources_sha256": {str(p.relative_to(ROOT)): file_sha256(p) for p in
                                  (ROOT / "packages/voice_dsp/src/voice_dsp.c", ROOT / "packages/voice_dsp/src/voice_dsp.h", Path(__file__), ROOT / "tool/praat_reference.praat")},
              "fixture_definitions": metadata, "ceiling_hz": 5000,
              "settings": "Native order 6/10/12 independently crossed with window 25/50 ms. Praat maximum=order/2, step 20 ms, Gaussian effective half native support, preemphasis 50 Hz. Native autocorrelation vs Praat Burg; windows and resamplers differ.",
              "limitations": "No human recordings or held-out accuracy. Indexed Praat poles retained without relabelling. Steadiness is not accuracy. No default DSP/gates changed.", "results": []}
    try:
        for fixture in selected:
            for order in (6, 10, 12):
                for window in (25, 50):
                    name = f"{fixture['name']}_order{order}_window{window}"
                    directory = output / name
                    wav = (fixtures / fixture["file"]).resolve()
                    print(name, flush=True)
                    run([options.dart, "run", "tool/analyze_wav.dart", "--input", str(wav), "--output", str(directory),
                         "--ceiling", "5000", "--lpc-order", str(order), "--lpc-window-ms", str(window),
                         "--spectrum", "--diagnostics"], cwd=ROOT / "packages/voice_dsp")
                    manifest = json.loads((directory / "manifest.json").read_text())
                    if not manifest["complete"]:
                        raise ValueError("Incomplete native export")
                    native = read_rows(directory / "frames.csv")
                    reference_path = directory / "praat.csv"
                    reference_path.write_text(run([praat, "--run", *flags, str(ROOT / "tool/praat_reference.praat"), str(wav),
                                                   str(directory / "frames.csv"), "5000", str(order / 2), str(manifest["lpc_window_ms"])]) + "\n")
                    reference = read_rows(reference_path)
                    diagnostics = diagnostic_rows(directory / "diagnostics.jsonl", native)
                    result = summarize(fixture, native, reference)
                    result.update({"directory": name, "native_version": manifest["engine"], "input_sha256": manifest["input_sha256"],
                                   "lpc_order": order, "lpc_window_ms": manifest["lpc_window_ms"], "praat_maximum_formants": order / 2,
                                   "inspection": plot_case(directory, fixture, manifest, native, reference, diagnostics)})
                    report["results"].append(result)
                    (output / "report.json").write_text(json.dumps(report, indent=2, allow_nan=False) + "\n")
        report["complete"] = True
    except Exception as error:
        report["error_type"] = type(error).__name__
        if hasattr(error, "stderr"):
            print(error.stderr, flush=True)
        raise
    finally:
        (output / "report.json").write_text(json.dumps(report, indent=2, allow_nan=False) + "\n")
    print(f"Completed {len(report['results'])} independently configured inspections: {output / 'report.json'}")


if __name__ == "__main__":
    main()
