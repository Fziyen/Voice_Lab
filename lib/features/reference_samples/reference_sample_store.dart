import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:voice_dsp/voice_dsp.dart' show dspEngineVersion;
import '../../core/models/local_audio_agreement.dart';
import '../../core/security/recording_vault.dart';
import '../../core/security/sealed_storage.dart';
import 'reference_take.dart';
import 'reference_files.dart';

const referenceConsentText =
    'I consent to recording my own voice for private local acoustic validation. '
    'Save keeps a WAV, receipt, selected microphone details and optional setup notes on this device for local analysis and derived reports. '
    'The app does not upload or share them. OS backups may include saved files. I can delete saved samples here. '
    'Samples are unreviewed and do not enable a voice baseline.';

class ReferenceSaveCancelled implements Exception {}

class SavedReferenceSample {
  const SavedReferenceSample(
    this.id,
    this.vowel,
    this.seconds,
    this.createdAt,
    this.directory, {
    this.incomplete = false,
  });
  final String id, vowel, createdAt;
  final double seconds;
  final String directory;
  final bool incomplete;
}

abstract interface class ReferenceSampleStore {
  Future<SavedReferenceSample> save(
    ReferenceTake take, {
    required bool Function() cancelled,
  });
  Future<List<SavedReferenceSample>> list();
  Future<void> delete(String id);
  Future<ReferenceFiles> readFiles(String id);
}

/// Explicit Save only. Transaction staging is not exposed as a finished sample.
/// root injection keeps tests in temporary folders; no audio in preferences.
class LocalReferenceSampleStore implements ReferenceSampleStore {
  LocalReferenceSampleStore({Future<Directory> Function()? directory})
    : _directory = directory ?? _defaultDirectory;
  final Future<Directory> Function() _directory;
  static Future<Directory> _defaultDirectory() async {
    final support = await getApplicationSupportDirectory();
    return Directory('${support.path}/voice_lab_reference_samples');
  }

  static final _id = RegExp(r'^ref_[0-9a-f]{32}$');
  static final _pendingId = RegExp(r'^\.pending_[A-Za-z0-9]+$');
  static bool validIdentity(String value) =>
      RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(value);
  @override
  Future<SavedReferenceSample> save(
    ReferenceTake take, {
    required bool Function() cancelled,
  }) async {
    await RecordingVault.load();
    take.setup.validate();
    if (!validIdentity(take.participant) ||
        !validIdentity(take.session) ||
        !['a', 'i', 'u'].contains(take.vowel) ||
        take.seconds < 2.2 ||
        take.seconds > 6) {
      throw const FormatException('Invalid reference identity/vowel/duration');
    }
    final random = Random.secure();
    final id =
        'ref_${List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
    final root = await _directory();
    await root.create(recursive: true);
    final staging = await root.createTemp('.pending_');
    final destination = Directory('${root.path}/$id');
    // Never remove or replace anything we did not exclusively claim.
    var committed = false;
    try {
      if (destination.existsSync()) throw StateError('Reference ID collision');
      if (cancelled()) throw ReferenceSaveCancelled();
      final wave = pcmWave(take.pcm, take.format);
      final audioHash = await Isolate.run(
        () => sha256.convert(wave).toString(),
      );
      if (cancelled()) throw ReferenceSaveCancelled();
      await writeSealed('${staging.path}/sample.wav', RecordingVault.key, wave);
      final receipt = <String, Object?>{
        'schema_version': 1,
        'consent_text_version': take.firstRunConsent
            ? localAudioAgreementId
            : 'self-local-reference-v2',
        'consent_text': take.firstRunConsent
            ? localAudioAgreementText
            : referenceConsentText,
        'affirmative_action': take.firstRunConsent
            ? 'first-run local audio agreement accepted, then Record vowel and Save sample'
            : 'explicit per-reference agreement, then Save sample',
        'reference_storage_details':
            'Save keeps a WAV, receipt, selected microphone details and optional setup notes. Samples are unreviewed and do not enable a voice baseline.',
        'participant_id': take.participant,
        'session_id': take.session,
        'consent_at_utc': take.consentAt.toUtc().toIso8601String(),
        'saved_at_utc': DateTime.now().toUtc().toIso8601String(),
        'local_analysis_allowed': true,
        'derived_export_allowed': true,
        'redistribution_allowed': false,
        'retention': 'until user deletion; private local files',
        'withdrawal':
            'delete this sample folder, local copies and associated derived reports',
        'recording_id': id,
        'audio_sha256': audioHash,
      };
      final receiptBytes = utf8.encode('${jsonEncode(receipt)}\n');
      await writeSealed(
        '${staging.path}/consent.json',
        RecordingVault.key,
        receiptBytes,
      );
      final metadata = <String, Object?>{
        'id': id,
        'vowel': take.vowel,
        'duration_seconds': take.seconds,
        'recorded_at_utc': take.recordedAt.toUtc().toIso8601String(),
        'sample_rate': take.format.sampleRate,
        'channels': take.format.channels,
        'pcm_provenance': take.format.provenance,
        'engine_version': dspEngineVersion,
        'platform': Platform.operatingSystem,
        'os_version': Platform.operatingSystemVersion,
        'capture_processing':
            'Requested settings only; OS processing not verified',
        'capture_diagnostics': take.format.diagnostics?.toJson(),
        'reference_setup': take.setup.toJson(),
        'input_route': 'not measured',
        'reviewed': false,
        'baseline_eligible': false,
      };
      await writeSealed(
        '${staging.path}/sample.json',
        RecordingVault.key,
        utf8.encode(jsonEncode(metadata)),
      );
      // Deliberately empty intervals. Runner must reject until independent review.
      final draft = {
        'schema_version': 1,
        'kind': 'human',
        'corpus_id': id,
        'sources': [
          {
            'id': 'self-opt-in',
            'origin': 'Explicit local self-recording',
            'license': 'Private local analysis only; no redistribution',
            'consent_basis': 'participant-opt-in',
            'local_analysis_allowed': true,
            'derived_export_allowed': true,
            'evidence_file': 'consent.json',
            'evidence_sha256': sha256.convert(receiptBytes).toString(),
          },
        ],
        'recordings': [
          {
            'id': id,
            'source_id': 'self-opt-in',
            'speaker_id': take.participant,
            'session_id': take.session,
            'split': 'development',
            'file': 'sample.wav',
            'sha256': audioHash,
            'ceiling_hz': 5000,
            'intervals': <Object>[],
          },
        ],
      };
      await writeSealed(
        '${staging.path}/corpus.draft.json',
        RecordingVault.key,
        utf8.encode(jsonEncode(draft)),
      );
      // Check + rename are synchronous together; lifecycle revocation cannot
      // interleave between this last check and the commit on the same isolate.
      if (cancelled()) throw ReferenceSaveCancelled();
      staging.renameSync(destination.path);
      committed = true;
      return SavedReferenceSample(
        id,
        take.vowel,
        take.seconds,
        take.recordedAt.toUtc().toIso8601String(),
        destination.path,
      );
    } finally {
      if (!committed && staging.existsSync()) {
        await staging.delete(recursive: true);
      }
    }
  }

  @override
  Future<List<SavedReferenceSample>> list() async {
    await RecordingVault.load();
    final root = await _directory();
    if (!await root.exists()) return const [];
    final samples = <SavedReferenceSample>[];
    await for (final entity in root.list(followLinks: false)) {
      final id = entity.uri.pathSegments.where((p) => p.isNotEmpty).last;
      if (entity is! Directory) continue;
      if (_pendingId.hasMatch(id)) {
        // A process termination can interrupt explicit Save. Expose its owned
        // directory for deletion; never silently promote it to a reviewed take.
        samples.add(
          SavedReferenceSample(
            id,
            '?',
            0,
            (await entity.stat()).modified.toUtc().toIso8601String(),
            entity.path,
            incomplete: true,
          ),
        );
        continue;
      }
      if (!_id.hasMatch(id)) continue;
      try {
        final metadataFile = File('${entity.path}/sample.json');
        if (await FileSystemEntity.type(
                  metadataFile.path,
                  followLinks: false,
                ) !=
                FileSystemEntityType.file ||
            await metadataFile.length() > 65536) {
          throw const FormatException('Unreadable reference metadata');
        }
        final metadata =
            jsonDecode(
                  utf8.decode(
                    await readStoredBytes(
                      metadataFile.path,
                      RecordingVault.key,
                    ),
                  ),
                )
                as Map<String, dynamic>;
        if (metadata['id'] != id ||
            !['a', 'i', 'u'].contains(metadata['vowel']) ||
            metadata['duration_seconds'] is! num ||
            !(metadata['duration_seconds'] as num).isFinite ||
            (metadata['duration_seconds'] as num) < 2.2 ||
            (metadata['duration_seconds'] as num) > 6 ||
            metadata['recorded_at_utc'] is! String ||
            DateTime.tryParse(metadata['recorded_at_utc'] as String) == null ||
            metadata['reviewed'] != false ||
            metadata['baseline_eligible'] != false) {
          throw const FormatException('Unsupported saved reference metadata');
        }
        samples.add(
          SavedReferenceSample(
            id,
            metadata['vowel'] as String,
            (metadata['duration_seconds'] as num).toDouble(),
            metadata['recorded_at_utc'] as String,
            entity.path,
          ),
        );
      } catch (error) {
        if (error is! FormatException &&
            error is! FileSystemException &&
            error is! TypeError) {
          rethrow;
        }
        // Broken metadata must not prevent consent withdrawal/deletion of the
        // owned audio folder or hide otherwise readable saved samples.
        samples.add(
          SavedReferenceSample(
            id,
            '?',
            0,
            (await entity.stat()).modified.toUtc().toIso8601String(),
            entity.path,
            incomplete: true,
          ),
        );
      }
    }
    samples.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return samples;
  }

  @override
  Future<ReferenceFiles> readFiles(String id) async {
    await RecordingVault.load();
    if (!_id.hasMatch(id)) throw ArgumentError('Invalid reference ID');
    final root = await _directory();
    final path = '${root.path}/$id';
    if (await FileSystemEntity.type(path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw StateError('Sample is absent or is not an owned directory');
    }
    return readReferenceFiles(path, id);
  }

  @override
  Future<void> delete(String id) async {
    if (!_id.hasMatch(id) && !_pendingId.hasMatch(id)) {
      throw ArgumentError('Invalid reference ID');
    }
    final root = await _directory();
    final path = '${root.path}/$id';
    if (await FileSystemEntity.type(path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw StateError('Sample is absent or is not an owned directory');
    }
    await Directory(path).delete(recursive: true);
  }
}
