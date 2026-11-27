"""Corpus provenance and evaluation accounting tests. No human audio."""
import copy
import json
from pathlib import Path
import tempfile
import subprocess
import sys
import unittest
import wave
from validate_vowel_corpus import load_corpus, summarize_interval
from compare_praat import file_sha256

class CorpusTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        (self.root / 'receipt.txt').write_text('SYNTHETIC TEST ONLY; generated zeros, no person.')
        with wave.open(str(self.root / 'test.wav'), 'wb') as wav:
            wav.setparams((1, 2, 16000, 0, 'NONE', ''))
            wav.writeframes(bytes(16000 * 2 * 4))
        self.manifest = {
            'schema_version': 1, 'kind': 'synthetic-test', 'corpus_id': 'test',
            'sources': [{'id': 'synth', 'origin': 'unit test', 'license': 'project-generated',
                         'consent_basis': 'synthetic-generated', 'local_analysis_allowed': True,
                         'derived_export_allowed': True, 'evidence_file': 'receipt.txt',
                         'evidence_sha256': file_sha256(self.root / 'receipt.txt')}],
            'recordings': [{'id': 'test', 'source_id': 'synth', 'speaker_id': 'test-speaker',
                            'session_id': 'one', 'split': 'development', 'file': 'test.wav',
                            'sha256': file_sha256(self.root / 'test.wav'), 'ceiling_hz': 5000,
                            'intervals': [self.interval()]}]}
    def interval(self):
        return {'start_s': .25, 'end_s': 3.75, 'vowel': 'a', 'quality_label': 'reject',
                'reviewed': True, 'reviewer_id': 'test-reviewer',
                'review_notes': 'Generated silence; no accuracy claim.', 'reference_formants_hz': None}
    def load(self, data=None, allow=True):
        path = self.root / 'manifest.json'
        path.write_text(json.dumps(data or self.manifest))
        return load_corpus(path, allow)
    def test_requires_explicit_synthetic_mode_and_human_consent(self):
        self.assertEqual(self.load()['kind'], 'synthetic-test')
        with self.assertRaises(ValueError): self.load(allow=False)
        human = copy.deepcopy(self.manifest)
        human['kind'] = 'human'
        with self.assertRaises(ValueError): self.load(human)
        for field in ('local_analysis_allowed', 'derived_export_allowed'):
            data = copy.deepcopy(self.manifest)
            data['sources'][0][field] = False
            with self.assertRaises(ValueError): self.load(data)
    def test_rejects_hash_changes_missing_evidence_and_path_escape(self):
        for key, value in [('sha256', 'bad'), ('file', '../test.wav'), ('file', '/tmp/test.wav')]:
            data = copy.deepcopy(self.manifest)
            data['recordings'][0][key] = value
            with self.assertRaises(ValueError): self.load(data)
        (self.root / 'receipt.txt').write_text('changed')
        with self.assertRaises(ValueError): self.load()
    def test_rejects_subject_leakage_duplicates_and_unreviewed_intervals(self):
        with wave.open(str(self.root / 'other.wav'), 'wb') as wav:
            wav.setparams((1, 2, 16000, 0, 'NONE', ''))
            wav.writeframes(b'\x01\x00' * 16000 * 4)
        data = copy.deepcopy(self.manifest)
        second = copy.deepcopy(data['recordings'][0])
        second.update(id='other', file='other.wav', sha256=file_sha256(self.root / 'other.wav'), split='evaluation')
        data['recordings'].append(second)
        with self.assertRaises(ValueError): self.load(data)
        second['speaker_id'] = 'another-speaker'
        self.assertEqual(len(self.load(data)['recordings']), 2)
        second['file'] = 'test.wav'
        second['sha256'] = self.manifest['recordings'][0]['sha256']
        with self.assertRaises(ValueError): self.load(data)
        for update in ({'reviewed': False}, {'end_s': 10}, {'end_s': 1},
                       {'reference_formants_hz': [700, 600, 2500]}, {'quality_label': 'accept'}):
            data = copy.deepcopy(self.manifest)
            data['recordings'][0]['intervals'][0].update(update)
            with self.assertRaises(ValueError): self.load(data)
    def test_missingness_candidate_denominators_and_interval_support(self):
        def row(time, forms):
            return {'timestamp_s': f'{time:.6f}', 'lpc_timestamp_s': f'{time:.6f}',
                    'f0_hz': '120', **{f'f{i+1}_hz': str(v) for i, v in enumerate(forms)}}
        native = [row(.28, [700, 1100, 2500]), row(.30, ['', '', ''])]
        reference = [row(.28, [710, 1100, 2500]), row(.30, [710, 1100, 2500])]
        gate = [{'timestamp_s': .5, 'span_ms': 0, 'state': 'candidate', 'candidate_medians_hz': [700, 1100, 2500]},
                {'timestamp_s': 2.31, 'span_ms': 2100, 'state': 'candidate', 'candidate_medians_hz': [700, 1100, 2500]},
                {'timestamp_s': 2.35, 'span_ms': 2000, 'state': 'candidate', 'candidate_medians_hz': [700, 1100, 2500]},
                {'timestamp_s': 2.41, 'span_ms': 0, 'state': 'unavailable', 'candidate_medians_hz': None}]
        result = summarize_interval(self.interval(), native, reference, gate)
        self.assertEqual(result['native_missing_triple_rate'], .5)
        self.assertEqual(result['candidate_rate'], .5)
        self.assertEqual(result['candidate_on_rejected_signal_count'], 1)
        self.assertEqual(result['fully_supported_gate_snapshots'], 2)
        self.assertEqual(result['formants']['f1_hz']['native_minus_praat_abs_hz']['n'], 1)
        reference[0]['lpc_timestamp_s'] = '0.29'
        with self.assertRaises(ValueError): summarize_interval(self.interval(), native, reference, gate)
    def test_failed_reference_startup_leaves_incomplete_report(self):
        self.load()
        output = self.root / 'output'
        result = subprocess.run([sys.executable, str(Path(__file__).with_name('validate_vowel_corpus.py')),
            '--manifest', str(self.root / 'manifest.json'), '--output', str(output),
            '--praat', str(self.root / 'missing-praat'), '--allow-synthetic-test'],
            capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        report = json.loads((output / 'report.json').read_text())
        self.assertFalse(report['complete'])
        self.assertFalse(report['human_validated_gate'])
        self.assertEqual(report['error_type'], 'FileNotFoundError')

if __name__ == '__main__': unittest.main()
