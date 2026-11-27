// Developer replay: same candidate gate as Guided Vowels, no baseline saving.
import 'dart:convert';
import 'dart:io';
import 'package:voice_trainer/core/models/analysis_frame.dart';
import 'package:voice_trainer/core/models/baseline_quality_gate.dart';

Future<void> main(List<String> args) async {
  try {
    if (args.length != 3) {
      throw const FormatException(
        'Usage: evaluate_baseline_gate.dart frames.csv NEW.json analysis-key',
      );
    }
    final gate = BaselineQualityGate();
    var lastUs = -1000000;
    int? lastSourceUs;
    List<String>? header;
    final results = <Map<String, Object?>>[];
    await for (final line in File(
      args[0],
    ).openRead().transform(utf8.decoder).transform(const LineSplitter())) {
      if (header == null) {
        header = line.split(',');
        continue;
      }
      if (line.isEmpty) continue;
      final cells = line.split(',');
      if (cells.length != header.length) {
        throw const FormatException('Malformed native CSV row');
      }
      final row = Map.fromIterables(header, cells);
      double? value(String key) {
        final v = double.tryParse(row[key] ?? '');
        return v != null && v.isFinite ? v : null;
      }

      int integer(String key) => int.parse(row[key]!);
      final time = value('timestamp_s');
      if (time == null) throw const FormatException('Invalid timestamp');
      final timeUs = (time * 1000000).round();
      // A deterministic surrogate for display publication, NOT native-hop gating.
      // First available native snapshot >=50 ms after the previous selection.
      if (lastSourceUs != null && timeUs <= lastSourceUs) {
        throw const FormatException('Backwards or duplicate CSV time');
      }
      lastSourceUs = timeUs;
      if (timeUs - lastUs < 50000) continue;
      lastUs = timeUs;
      final forms = [value('f1_hz'), value('f2_hz'), value('f3_hz')];
      gate.add(
        AnalysisFrame(
          timestampUs: timeUs,
          sampleRate: integer('sample_rate'),
          analysisRate: integer('analysis_rate'),
          frameSize: integer('frame_size'),
          hopSize: integer('hop_size'),
          fftSize: integer('fft_size'),
          flags: integer('flags'),
          rmsDb: value('rms_dbfs') ?? double.nan,
          periodicity: value('periodicity') ?? double.nan,
          f0: value('f0_hz'),
          formants: forms.any((v) => v == null) ? null : forms.cast<double>(),
          spectrumDb: const [],
        ),
        analysisKey: args[2],
      );
      results.add({
        'timestamp_s': time,
        'state': gate.state.name,
        'span_ms': gate.spanMs,
        'snapshots': gate.snapshots,
        'candidate_medians_hz': gate.candidateMedians,
        'can_save': gate.canSave,
      });
    }
    final output = File(args[1])..createSync(exclusive: true);
    output.writeAsStringSync(
      jsonEncode({
        'gate_version': BaselineQualityGate.version,
        'human_validated': false,
        'sampling': 'first native row at least 50 ms after previous selection',
        'thresholds': {
          'periodicity_min': BaselineQualityGate.minimumPeriodicity,
          'rms_dbfs_min': BaselineQualityGate.minimumRmsDb,
          'rms_dbfs_max': BaselineQualityGate.maximumRmsDb,
          'f1_f0_min': BaselineQualityGate.minimumF1PitchRatio,
          'window_ms': 2000,
          'minimum_snapshots': 30,
          'maximum_gap_ms': 150,
          'formant_span_hz': 'max(30, median*0.05)',
        },
        'results': results,
      }),
    );
    stdout.writeln(
      'Replayed ${results.length} display snapshots; baseline saving remains disabled.',
    );
  } catch (error) {
    stderr.writeln('Gate replay failed: $error');
    exitCode = 1;
  }
}
