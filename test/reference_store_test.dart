import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/core/audio/audio_capture_service.dart';
import 'package:voice_trainer/core/models/local_audio_agreement.dart';
import 'package:voice_trainer/features/reference_samples/reference_sample_store.dart';
import 'package:voice_trainer/features/reference_samples/reference_take.dart';
import 'package:voice_trainer/features/reference_samples/reference_setup.dart';
import 'package:voice_trainer/core/security/recording_vault.dart';
import 'package:voice_trainer/core/security/sealed_storage.dart';
import 'package:voice_trainer/features/reference_samples/reference_files.dart'
    show referenceFileNames;
import 'package:voice_vault/voice_vault.dart' show looksSealed;

// All files in this suite are explicitly synthetic, temporary test artifacts.
ReferenceTake syntheticTake({
  CaptureDiagnostics? diagnostics,
  ReferenceSetup setup = const ReferenceSetup(),
  bool firstRunConsent = false,
}) {
  final pcm = Uint8List(16000 * 4 * 3);
  ByteData.sublistView(pcm).setInt16(0, 16384, Endian.little);
  return ReferenceTake(
    pcm: pcm,
    format: CaptureFormat(
      16000,
      2,
      'SYNTHETIC TEST ONLY',
      diagnostics: diagnostics,
    ),
    vowel: 'u',
    participant: 'test-participant',
    session: 'test-session',
    consentAt: DateTime.utc(2026),
    recordedAt: DateTime.utc(2026, 1, 2),
    summary: summarizePcm(pcm, 2),
    setup: setup,
    firstRunConsent: firstRunConsent,
  );
}

void main() {
  late Directory root;
  late LocalReferenceSampleStore store;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('voice-reference-test-only-');
    store = LocalReferenceSampleStore(directory: () async => root);
  });
  tearDown(() async {
    await root.delete(recursive: true);
  });
  test(
    'WAV matches actual stereo format and hashed consent/draft chain',
    () async {
      final take = syntheticTake();
      final saved = await store.save(take, cancelled: () => false);
      // Every file is stored encrypted; the app reads them decrypted.
      for (final name in referenceFileNames) {
        expect(
          looksSealed(await File('${saved.directory}/$name').readAsBytes()),
          isTrue,
          reason: name,
        );
      }
      Future<Uint8List> plain(String name) =>
          readStoredBytes('${saved.directory}/$name', RecordingVault.key);
      final wave = await plain('sample.wav');
      final (rate, channels, frames) = wavInfo(wave);
      expect([rate, channels, frames], [16000, 2, 48000]);
      final first = ByteData.sublistView(wave, 44);
      expect(
        (first.getInt16(0, Endian.little) + first.getInt16(2, Endian.little)) /
            (2 * 32768),
        .25,
      );
      final receiptBytes = await plain('consent.json');
      final receipt = jsonDecode(utf8.decode(receiptBytes)) as Map;
      final draft =
          jsonDecode(utf8.decode(await plain('corpus.draft.json'))) as Map;
      expect(receipt['audio_sha256'], sha256.convert(wave).toString());
      expect(receipt['redistribution_allowed'], false);
      expect(
        draft['sources'][0]['evidence_sha256'],
        sha256.convert(receiptBytes).toString(),
      );
      expect(draft['recordings'][0]['intervals'], isEmpty);
      expect((await store.list()).single.id, saved.id);
      await store.delete(saved.id);
      expect(await store.list(), isEmpty);
    },
  );
  test('cancellation before and after writes leaves no staged audio', () async {
    var checks = 0;
    await expectLater(
      store.save(syntheticTake(), cancelled: () => ++checks >= 3),
      throwsA(isA<ReferenceSaveCancelled>()),
    );
    expect(await root.list().toList(), isEmpty);
    await expectLater(
      store.save(syntheticTake(), cancelled: () => true),
      throwsA(isA<ReferenceSaveCancelled>()),
    );
    expect(await root.list().toList(), isEmpty);
  });
  test(
    'new reference receipts identify the actual first-run agreement',
    () async {
      final take = syntheticTake(firstRunConsent: true);
      final saved = await store.save(take, cancelled: () => false);
      final files = await store.readFiles(saved.id);
      final receipt =
          jsonDecode(utf8.decode(files.bytes['consent.json']!)) as Map;
      expect(receipt['consent_text_version'], localAudioAgreementId);
      expect(receipt['consent_text'], localAudioAgreementText);
      expect(receipt['consent_at_utc'], take.consentAt.toIso8601String());
      expect(receipt['affirmative_action'], contains('first-run'));
      expect(receipt['affirmative_action'], isNot(contains('checkbox')));
      expect(receipt['redistribution_allowed'], false);
      final draft =
          jsonDecode(utf8.decode(files.bytes['corpus.draft.json']!)) as Map;
      expect(draft['recordings'][0]['intervals'], isEmpty);
      expect(
        draft['sources'][0]['evidence_sha256'],
        sha256.convert(files.bytes['consent.json']!).toString(),
      );
    },
  );
  test(
    'explicit Save preserves declared setup and honest requested-route metadata',
    () async {
      final saved = await store.save(
        syntheticTake(
          diagnostics: const CaptureDiagnostics(
            adapter: 'SYNTHETIC TEST ONLY',
            requestedInput: CaptureInput('fixture-id', 'Fixture microphone'),
            autoGainRequested: false,
          ),
          setup: const ReferenceSetup(
            microphone: 'Test setup',
            distanceCm: 20,
            environment: 'Synthetic fixture only',
          ),
        ),
        cancelled: () => false,
      );
      final files = await store.readFiles(saved.id);
      final metadata =
          jsonDecode(utf8.decode(files.bytes['sample.json']!)) as Map;
      expect(metadata['reference_setup']['distance_cm'], 20);
      expect(
        metadata['reference_setup']['source'],
        'user-declared; not measured',
      );
      expect(
        metadata['capture_diagnostics']['requested_input']['id'],
        'fixture-id',
      );
      expect(metadata['capture_diagnostics']['actual_input'], isNull);
      expect(metadata['capture_diagnostics']['hardware_sample_rate'], isNull);
      expect(metadata['capture_diagnostics']['os_processing_verified'], false);
      expect(metadata['input_route'], 'not measured');
      expect(metadata['baseline_eligible'], false);
      final receipt =
          jsonDecode(utf8.decode(files.bytes['consent.json']!)) as Map;
      expect(receipt['consent_text_version'], 'self-local-reference-v2');
      expect(receipt['consent_text'], contains('optional setup notes'));
      expect(ZipDecoder().decodeBytes(await files.zip()).files, hasLength(4));
    },
  );
  test(
    'legacy metadata without setup remains readable; malformed setup cannot be saved',
    () async {
      final sample = await store.save(syntheticTake(), cancelled: () => false);
      final file = File('${sample.directory}/sample.json');
      final metadata =
          jsonDecode(
                utf8.decode(
                  await readStoredBytes(file.path, RecordingVault.key),
                ),
              )
              as Map<String, dynamic>;
      metadata.remove('reference_setup');
      metadata.remove('capture_diagnostics');
      await writeSealed(
        file.path,
        RecordingVault.key,
        utf8.encode(jsonEncode(metadata)),
      );
      expect(
        (await store.readFiles(sample.id)).wavePath,
        endsWith('sample.wav'),
      );
      await expectLater(
        store.save(
          syntheticTake(setup: const ReferenceSetup(distanceCm: double.nan)),
          cancelled: () => false,
        ),
        throwsFormatException,
      );
      expect(await root.list().toList(), hasLength(1));
    },
  );
  test('IDs confine deletion and symlinks are not followed', () async {
    final untouched = File('${root.path}/keep.txt')..writeAsStringSync('keep');
    await expectLater(store.delete('../keep.txt'), throwsArgumentError);
    final outside = await Directory.systemTemp.createTemp(
      'reference-outside-test-only-',
    );
    try {
      File('${outside.path}/keep.txt').writeAsStringSync('keep');
      final id = 'ref_${List.filled(32, 'a').join()}';
      await Link('${root.path}/$id').create(outside.path);
      expect(await store.list(), isEmpty);
      await expectLater(store.delete(id), throwsStateError);
      expect(File('${outside.path}/keep.txt').existsSync(), true);
      expect(untouched.existsSync(), true);
    } finally {
      await outside.delete(recursive: true);
    }
  });
  test(
    'interrupted Save remains visible and explicitly deletable after restart',
    () async {
      final staging = await root.createTemp('.pending_');
      await File(
        '${staging.path}/sample.wav',
      ).writeAsBytes(pcmWave(syntheticTake().pcm, syntheticTake().format));
      final sample = (await store.list()).single;
      expect(sample.incomplete, true);
      await store.delete(sample.id);
      expect(await store.list(), isEmpty);
    },
  );
  test('unreviewed draft is rejected by the real corpus input validator', () async {
    final saved = await store.save(syntheticTake(), cancelled: () => false);
    // Synthetic bytes plus a fixture receipt are NOT real human evidence. This
    // test only ensures that the app's empty draft cannot bypass manual review.
    // The validator reads plain corpora: give it the decrypted files, as an
    // export would.
    final exported = await root.createTemp('exported_');
    final files = await store.readFiles(saved.id);
    for (final entry in files.bytes.entries) {
      await File('${exported.path}/${entry.key}').writeAsBytes(entry.value);
    }
    final plain = File('${exported.path}/corpus.draft.json');
    final process = await Process.run('python3', [
      '-c',
      'import sys; from pathlib import Path; sys.path.insert(0, "tool"); '
          'from validate_vowel_corpus import load_corpus; load_corpus(Path(sys.argv[1]))',
      plain.path,
    ]);
    expect(process.exitCode, isNot(0));
    expect(
      process.stderr,
      contains('Need manually reviewed stable/rejection intervals'),
    );
  });
  test(
    'corrupt metadata stays visible and deletable without asserting a valid take',
    () async {
      final sample = await store.save(syntheticTake(), cancelled: () => false);
      final metadata = File('${sample.directory}/sample.json');
      await metadata.writeAsString('{}');
      expect((await store.list()).single.incomplete, true);
      expect(File('${sample.directory}/sample.wav').existsSync(), true);
      await store.delete(sample.id);
    },
  );
  test('take owns immutable PCM and summaries reject malformed layout', () {
    final source = Uint8List.fromList([0, 64, 0, 64]);
    final take = ReferenceTake(
      pcm: source,
      format: const CaptureFormat(16000, 1, 'Test only'),
      vowel: 'a',
      participant: 'test',
      session: 'test',
      consentAt: DateTime.utc(2026),
      recordedAt: DateTime.utc(2026),
      summary: summarizePcm(source, 1),
    );
    source[1] = 0;
    expect(take.pcm[1], 64);
    expect(() => take.pcm[0] = 1, throwsUnsupportedError);
    expect(take.summary.rmsDb, closeTo(-6.0206, .0001));
    expect(() => summarizePcm(Uint8List(3), 1), throwsFormatException);
    expect(() => summarizePcm(Uint8List(4), 0), throwsFormatException);
    expect(() => pcmWave(Uint8List(3), take.format), throwsFormatException);
  });
  test(
    'ZIP preserves four verified files exactly and remains unreviewed',
    () async {
      final saved = await store.save(syntheticTake(), cancelled: () => false);
      final files = await store.readFiles(saved.id);
      final zip = ZipDecoder().decodeBytes(await files.zip());
      expect(zip.files.map((f) => f.name).toSet(), files.bytes.keys.toSet());
      for (final file in zip.files) {
        expect(file.content, files.bytes[file.name]);
        expect(file.name.contains('/'), false);
      }
      final metadata =
          jsonDecode(utf8.decode(files.bytes['sample.json']!)) as Map;
      expect(metadata['reviewed'], false);
      expect(metadata['baseline_eligible'], false);
      final draft =
          jsonDecode(utf8.decode(files.bytes['corpus.draft.json']!)) as Map;
      expect(draft['recordings'][0]['intervals'], isEmpty);
    },
  );
  test(
    'WAV or consent tampering rejects playback/export verification',
    () async {
      for (final filename in ['sample.wav', 'consent.json']) {
        final saved = await store.save(syntheticTake(), cancelled: () => false);
        final file = File('${saved.directory}/$filename');
        final bytes = await file.readAsBytes();
        bytes[bytes.length - 2] ^= 1;
        await file.writeAsBytes(bytes);
        await expectLater(store.readFiles(saved.id), throwsA(anything));
      }
    },
  );
  test(
    'missing, oversized, symlink files and traversal IDs are rejected',
    () async {
      await expectLater(store.readFiles('../sample'), throwsArgumentError);
      final missing = await store.save(syntheticTake(), cancelled: () => false);
      await File('${missing.directory}/consent.json').delete();
      await expectLater(store.readFiles(missing.id), throwsFormatException);
      final big = await store.save(syntheticTake(), cancelled: () => false);
      await File('${big.directory}/sample.json').writeAsBytes(Uint8List(65537));
      await expectLater(store.readFiles(big.id), throwsFormatException);
      final linked = await store.save(syntheticTake(), cancelled: () => false);
      final path = '${linked.directory}/sample.json';
      await File(path).delete();
      await Link(path).create('${big.directory}/sample.json');
      await expectLater(store.readFiles(linked.id), throwsFormatException);
    },
  );
}
