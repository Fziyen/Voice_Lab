"""Explicit, offline vowel corpus validation. Never downloads or records audio.
Human inputs require local licence/consent evidence and reviewed intervals.
Praat and the frozen candidate gate are comparisons, never ground truth or a
baseline-unlock mechanism. Synthetic tests are a separately labelled workflow.
"""
import argparse
import json
import math
from pathlib import Path
import re
import statistics
import subprocess
import wave
from compare_praat import ROOT, default_dart, distribution, file_sha256, number, read_rows, run


def stem(value):
    if not isinstance(value, str) or not re.fullmatch(r'[A-Za-z0-9_-]{1,80}', value):
        raise ValueError('Identifiers must be simple pseudonymous stems')
    return value


def local_path(root, name):
    if not isinstance(name, str) or Path(name).is_absolute():
        raise ValueError('Input/evidence paths must be relative to the manifest')
    path = (root / name).resolve()
    if not path.is_relative_to(root) or not path.is_file():
        raise ValueError('Input/evidence path missing or escapes manifest directory')
    return path


def finite(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)


def load_corpus(path, allow_synthetic=False):
    root = path.resolve().parent
    data = json.loads(path.read_text())
    if data.get('schema_version') != 1 or data.get('kind') not in ('human', 'synthetic-test'):
        raise ValueError('Unsupported corpus schema/kind')
    if data['kind'] == 'synthetic-test' and not allow_synthetic:
        raise ValueError('Synthetic workflow requires --allow-synthetic-test')
    stem(data['corpus_id'])
    sources = {}
    for source in data['sources']:
        key = stem(source['id'])
        if key in sources:
            raise ValueError('Duplicate source')
        for field in ('origin', 'license', 'consent_basis'):
            if not isinstance(source.get(field), str) or not source[field].strip():
                raise ValueError('Missing licence/consent provenance')
        if source.get('local_analysis_allowed') is not True or source.get('derived_export_allowed') is not True:
            raise ValueError('Explicit local analysis and derived export permission required')
        evidence = local_path(root, source['evidence_file'])
        if file_sha256(evidence) != source['evidence_sha256']:
            raise ValueError('Evidence hash mismatch')
        if data['kind'] == 'human' and source['consent_basis'] not in ('participant-opt-in', 'published-participant-consent'):
            raise ValueError('Human corpus needs an explicit participant consent basis')
        sources[key] = source
    ids, hashes, splits = set(), set(), {}
    recordings = data['recordings']
    if not recordings or len(recordings) > 5000:
        raise ValueError('Corpus must contain 1..5000 recordings')
    for recording in recordings:
        key = stem(recording['id'])
        if key in ids:
            raise ValueError('Duplicate recording ID')
        ids.add(key)
        source = recording['source_id']
        if source not in sources:
            raise ValueError('Unknown recording source')
        speaker, session = stem(recording['speaker_id']), stem(recording['session_id'])
        split = recording['split']
        if split not in ('development', 'evaluation'):
            raise ValueError('Split must be development or evaluation')
        subject = (source, speaker)
        if subject in splits and splits[subject] != split:
            raise ValueError('Speaker leakage across development/evaluation splits')
        splits[subject] = split
        wav = local_path(root, recording['file'])
        digest = file_sha256(wav)
        if digest != recording['sha256'] or digest in hashes:
            raise ValueError('Audio hash mismatch or duplicate input')
        hashes.add(digest)
        with wave.open(str(wav), 'rb') as audio:
            if audio.getsampwidth() != 2 or audio.getcomptype() != 'NONE' or not 1 <= audio.getnchannels() <= 8:
                raise ValueError('Need uncompressed PCM16 WAV, 1..8 channels')
            rate = audio.getframerate()
            duration = audio.getnframes() / rate
        if not 16000 <= rate <= 96000 or not 0 < duration <= 600:
            raise ValueError('Unsupported sample rate/duration')
        ceiling = recording['ceiling_hz']
        if not finite(ceiling) or not 4000 <= ceiling <= min(8000, rate / 2):
            raise ValueError('Invalid predeclared formant ceiling')
        previous_end = -1
        if not recording['intervals']:
            raise ValueError('Need manually reviewed stable/rejection intervals')
        for interval in recording['intervals']:
            start, end = interval['start_s'], interval['end_s']
            if not finite(start) or not finite(end) or not 0 <= start < end <= duration or end - start < 2.2 or start < previous_end:
                raise ValueError('Intervals must be ordered, nonoverlapping, >=2.2 s and inside audio')
            previous_end = end
            if interval['vowel'] not in ('a', 'i', 'u') or interval['quality_label'] not in ('accept', 'reject') or interval.get('reviewed') is not True:
                raise ValueError('Need reviewed vowel and explicit accept/reject signal label')
            stem(interval['reviewer_id'])
            if not isinstance(interval.get('review_notes'), str) or not interval['review_notes'].strip():
                raise ValueError('Review notes required, including uncertainty/settings')
            forms = interval.get('reference_formants_hz')
            if interval['quality_label'] == 'accept' and forms is None:
                raise ValueError('Accepted human windows need reviewed formant reference medians')
            if forms is not None and (len(forms) != 3 or not all(finite(v) for v in forms) or not 0 < forms[0] < forms[1] < forms[2] < ceiling):
                raise ValueError('Reference medians must be three finite ordered frequencies below ceiling')
    return data


def summarize_interval(interval, native, praat, snapshots):
    start, end = interval['start_s'], interval['end_s']
    n_times = {r['timestamp_s']: r for r in native}
    p_times = {r['timestamp_s']: r for r in praat}
    if len(n_times) != len(native) or len(p_times) != len(praat) or n_times.keys() != p_times.keys():
        raise ValueError('Native/reference timestamp sets differ or duplicate')
    if any(r['lpc_timestamp_s'] != p_times[t]['lpc_timestamp_s'] for t, r in n_times.items()):
        raise ValueError('LPC centre mismatch')
    # Exclude 25 ms edge support for 50 ms windows; the actual LPC centre is used.
    pairs = [(r, p_times[t]) for t, r in n_times.items()
             if start + .025 <= float(r['lpc_timestamp_s']) <= end - .025
             and start + .025 <= float(t) <= end - .025]
    if not pairs:
        raise ValueError('No supported interval frames')
    available = lambda r: all(number(r[f'f{i}_hz']) is not None for i in (1, 2, 3))
    # Candidate history must fit wholly inside the reviewed interval.
    gate = [r for r in snapshots if start + 2.05 <= r['timestamp_s'] <= end - .025
            and r['timestamp_s'] - r['span_ms'] / 1000 >= start + .026]
    if not gate:
        raise ValueError('No candidate windows fully inside interval')
    candidates = [r for r in gate if r['state'] == 'candidate']
    out = {'vowel': interval['vowel'], 'quality_label': interval['quality_label'],
           'reviewer_id': interval['reviewer_id'], 'interval_s': [start, end],
           'native_frames': len(pairs), 'native_missing_triple_rate': sum(not available(n) for n, _ in pairs) / len(pairs),
           'praat_missing_triple_rate': sum(not available(p) for _, p in pairs) / len(pairs),
           'fully_supported_gate_snapshots': len(gate), 'candidate_count': len(candidates),
           'candidate_rate': len(candidates) / len(gate),
           'candidate_on_rejected_signal_count': len(candidates) if interval['quality_label'] == 'reject' else None,
           'gate_state_counts': {state: sum(r['state'] == state for r in gate) for state in sorted({r['state'] for r in gate})},
           'formants': {}}
    for i in (1, 2, 3):
        key = f'f{i}_hz'
        native_values = [number(n[key]) for n, _ in pairs if number(n[key]) is not None]
        ref = interval.get('reference_formants_hz')
        out['formants'][key] = {
            'native_hz': distribution(native_values),
            'native_minus_praat_abs_hz': distribution([abs(number(n[key]) - number(p[key])) for n, p in pairs if number(n[key]) is not None and number(p[key]) is not None]),
            # Interval median reference: not a fabricated per-frame truth series.
            'native_median_minus_reviewed_hz': statistics.median(native_values) - ref[i-1] if ref and native_values else None,
            'candidate_median_minus_reviewed_abs_hz': distribution([abs(r['candidate_medians_hz'][i-1] - ref[i-1]) for r in candidates]) if ref else None}
    out['native_minus_praat_f0_abs_hz'] = distribution([abs(number(n['f0_hz']) - number(p['f0_hz'])) for n, p in pairs if number(n['f0_hz']) is not None and number(p['f0_hz']) is not None])
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--manifest', required=True, type=Path)
    parser.add_argument('--output', required=True, type=Path)
    parser.add_argument('--praat', required=True, type=Path)
    parser.add_argument('--dart', default=default_dart())
    parser.add_argument('--allow-synthetic-test', action='store_true')
    args = parser.parse_args()
    # Validate every receipt, input hash, split and annotation BEFORE any export.
    corpus = load_corpus(args.manifest, args.allow_synthetic_test)
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=False)
    report = {'schema_version': 1, 'kind': corpus['kind'], 'corpus_id': corpus['corpus_id'],
              'manifest_sha256': file_sha256(args.manifest), 'complete': False,
              'human_validated_gate': False, 'baseline_saving_enabled': False,
              'human_recording_count': len(corpus['recordings']) if corpus['kind'] == 'human' else 0,
              'native_source_sha256': file_sha256(ROOT / 'packages/voice_dsp/src/voice_dsp.c'),
              'gate_source_sha256': {name: file_sha256(ROOT / 'lib/core/models' / name) for name in ('baseline_quality_gate.dart', 'formant_window_gate.dart')},
              'reference_method': 'Praat Burg max5/max6 sensitivity; 50 ms total Gaussian support, 50 Hz preemphasis, 20 ms hop; raw autocorrelation pitch 65..600 Hz. Reviewed formant medians are interval summaries, not exact per-frame truth.',
              'limits': 'Candidate thresholds are provisional and frozen, not tuned here. Exact centre alignment; missing estimates excluded from paired errors but reported separately. Human review/held-out coverage and baseline suitability require independent judgement. No automatic validation/unlock.',
              'results': []}
    try:
        report['praat_version'] = run([str(args.praat.resolve()), '--version'])
        report['praat_executable_sha256'] = file_sha256(args.praat)
        report['dart_version'] = run([args.dart, '--version'])
        for rec in corpus['recordings']:
            wav = local_path(args.manifest.resolve().parent, rec['file'])
            dest = output / rec['id']
            run([args.dart, 'run', 'tool/analyze_wav.dart', '--input', str(wav), '--output', str(dest), '--ceiling', str(rec['ceiling_hz'])], cwd=ROOT / 'packages/voice_dsp')
            native = read_rows(dest / 'frames.csv')
            native_manifest = json.loads((dest / 'manifest.json').read_text())
            if not native_manifest['complete'] or native_manifest['input_sha256'] != rec['sha256']:
                raise ValueError('Incomplete export or changed input')
            run([args.dart, 'run', 'tool/evaluate_baseline_gate.dart', str(dest / 'frames.csv'), str(dest / 'gate.json'), f"{native_manifest['engine']}/ceiling{rec['ceiling_hz']}/order0/window50/{rec['id']}"], cwd=ROOT)
            gate = json.loads((dest / 'gate.json').read_text())
            report['gate_version'] = gate['gate_version']
            report['gate_thresholds'] = gate['thresholds']
            report['native_version'] = native_manifest['engine']
            for maximum in (5, 6):
                csv_path = dest / f'praat_max{maximum}.csv'
                csv_path.write_text(run([str(args.praat.resolve()), '--run', '--no-pref-files', '--no-plugins', '--utf8', str(ROOT / 'tool/praat_reference.praat'), str(wav), str(dest / 'frames.csv'), str(rec['ceiling_hz']), str(maximum), '50']) + '\n')
                for interval in rec['intervals']:
                    result = summarize_interval(interval, native, read_rows(csv_path), gate['results'])
                    result.update({'recording_id': rec['id'], 'speaker_id': rec['speaker_id'], 'session_id': rec['session_id'], 'source_id': rec['source_id'], 'split': rec['split'], 'input_sha256': rec['sha256'], 'ceiling_hz': rec['ceiling_hz'], 'praat_maximum_formants': maximum})
                    report['results'].append(result)
            if file_sha256(wav) != rec['sha256']:
                raise ValueError('Input changed during evaluation; results incomplete')
            print(f"Completed {rec['id']}; no baseline saving enabled.", flush=True)
        # Preserve each recording/split/settings result; do not pool max5/max6
        # or turn correlated snapshots into an independent-sample confidence.
        report['complete'] = True
    except Exception as error:
        report['error_type'] = type(error).__name__
        if isinstance(error, subprocess.CalledProcessError):
            print(error.stderr, flush=True)
        raise
    finally:
        (output / 'report.json').write_text(json.dumps(report, indent=2, allow_nan=False) + '\n')
    print(f"{output / 'report.json'}; human validated = false")


if __name__ == '__main__':
    main()
