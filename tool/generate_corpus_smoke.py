"""Generate separately labelled synthetic-test corpus for runner smoke checks.
No consented person, human reference recording, expert annotation or accuracy
claim is represented by this corpus. Ideal pole centres are test metadata only.
"""
import argparse
import json
from pathlib import Path
import random
import struct
import wave
from compare_praat import file_sha256
from generate_fixtures import RATE, VOWELS, vowel


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=False)
    receipt = out / 'synthetic-provenance.txt'
    receipt.write_text('SYNTHETIC TEST ONLY. No human participants or microphone audio.\nGenerated ideal periodic source/filter and seeded noise. Project-generated fixtures.\n')
    source = {'id': 'synthetic', 'origin': 'tool/generate_corpus_smoke.py',
              'license': 'project-generated synthetic diagnostics',
              'consent_basis': 'synthetic-generated', 'local_analysis_allowed': True,
              'derived_export_allowed': True, 'evidence_file': receipt.name,
              'evidence_sha256': file_sha256(receipt)}
    recordings = []
    def write(name, samples, vowel_label, label, forms, split):
        wav_path = out / f'{name}.wav'
        with wave.open(str(wav_path), 'wb') as wav:
            wav.setparams((1, 2, RATE, 0, 'NONE', ''))
            wav.writeframes(b''.join(struct.pack('<h', round(max(-1, min(1, v)) * 32767)) for v in samples))
        recordings.append({'id': name, 'source_id': 'synthetic', 'speaker_id': name,
            'session_id': 'synthetic-session', 'split': split, 'file': wav_path.name,
            'sha256': file_sha256(wav_path), 'ceiling_hz': 5000,
            'intervals': [{'start_s': .25, 'end_s': 3.75, 'vowel': vowel_label,
                'quality_label': label, 'reviewed': True, 'reviewer_id': 'synthetic-generator',
                'review_notes': 'Generated test label; pole centres only, not human review. No scientific accuracy/eligibility claim.',
                'reference_formants_hz': forms}]})
    for name, centres in VOWELS.items():
        write(f'synthetic_{name}_120', vowel(centres, 120, 4), name, 'accept', centres, 'development')
    write('synthetic_a_400', vowel(VOWELS['a'], 400, 4), 'a', 'reject', None, 'evaluation')
    write('synthetic_silence', [0.0] * (RATE * 4), 'a', 'reject', None, 'evaluation')
    rng = random.Random(20261011)
    write('synthetic_noise', [rng.uniform(-.4, .4) for _ in range(RATE * 4)], 'a', 'reject', None, 'evaluation')
    (out / 'corpus.json').write_text(json.dumps({'schema_version': 1, 'kind': 'synthetic-test',
        'corpus_id': 'synthetic-smoke-20261011', 'sources': [source],
        'recordings': recordings}, indent=2) + '\n')
    print(out / 'corpus.json')


if __name__ == '__main__': main()
