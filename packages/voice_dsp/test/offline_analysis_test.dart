import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';
import 'package:voice_dsp/offline_analysis.dart';

Uint8List waveBytes(
  List<int> interleaved, {
  int rate = 44100,
  int channels = 2,
  int bits = 16,
  bool metadata = false,
}) {
  final pcm = ByteData(interleaved.length * 2);
  for (var i = 0; i < interleaved.length; i++) {
    pcm.setInt16(i * 2, interleaved[i], Endian.little);
  }
  final fmt = ByteData(16)
    ..setUint16(0, 1, Endian.little)
    ..setUint16(2, channels, Endian.little)
    ..setUint32(4, rate, Endian.little)
    ..setUint32(8, rate * channels * 2, Endian.little)
    ..setUint16(12, channels * 2, Endian.little)
    ..setUint16(14, bits, Endian.little);
  Uint8List chunk(String tag, Uint8List bytes) {
    final size = ByteData(4)..setUint32(0, bytes.length, Endian.little);
    return Uint8List.fromList([
      ...ascii.encode(tag),
      ...size.buffer.asUint8List(),
      ...bytes,
      if (bytes.length.isOdd) 0,
    ]);
  }

  final payload = [
    ...ascii.encode('WAVE'),
    if (metadata) ...chunk('JUNK', Uint8List.fromList([1, 2, 3])),
    ...chunk('fmt ', fmt.buffer.asUint8List()),
    ...chunk('data', pcm.buffer.asUint8List()),
  ];
  final size = ByteData(4)..setUint32(0, payload.length, Endian.little);
  return Uint8List.fromList([
    ...ascii.encode('RIFF'),
    ...size.buffer.asUint8List(),
    ...payload,
  ]);
}

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('voice-dsp-offline-'));
  tearDown(() => temp.deleteSync(recursive: true));
  File input(Uint8List bytes) =>
      File('${temp.path}/input.wav')..writeAsBytesSync(bytes);

  test(
    'PCM metadata, odd chunk padding, bounded reads and channel average',
    () {
      final wav = PcmWaveReader.open(
        input(waveBytes([-32768, 32767, 16384, 16384], metadata: true)).path,
      );
      try {
        expect(wav.sampleRate, 44100);
        expect(wav.channels, 2);
        expect(wav.frameCount, 2);
        expect(wav.readMono(1).single, closeTo(-1 / 65536, 1e-8));
        expect(wav.readMono(8192).single, 0.5);
        expect(wav.readMono(1), isEmpty);
        expect(() => wav.readMono(8193), throwsArgumentError);
      } finally {
        wav.close();
      }
      wav.close();
      expect(() => wav.readMono(1), throwsStateError);
    },
  );

  test(
    'reject malformed, truncated and unsupported WAV instead of relabeling',
    () {
      final valid = waveBytes([1, 2]);
      for (final bytes in [
        valid.sublist(0, 10),
        valid.sublist(0, valid.length - 1),
        waveBytes([1, 2], bits: 24),
        waveBytes([1], channels: 2),
        waveBytes([1, 2], rate: 0),
        waveBytes([1, 2], channels: 9),
        Uint8List.fromList(valid)..[0] = 0,
      ]) {
        expect(
          () => PcmWaveReader.open(input(Uint8List.fromList(bytes)).path),
          throwsFormatException,
        );
      }
      // fmt byte rate contradicts the declared PCM frame format.
      final wrongRate = waveBytes([1, 2]);
      ByteData.sublistView(wrongRate).setUint32(28, 1, Endian.little);
      expect(
        () => PcmWaveReader.open(input(wrongRate).path),
        throwsFormatException,
      );
      // Duplicate data chunk, within an otherwise correctly sized container.
      final duplicate = Uint8List.fromList([
        ...valid,
        ...ascii.encode('data'),
        0,
        0,
        0,
        0,
      ]);
      ByteData.sublistView(
        duplicate,
      ).setUint32(4, duplicate.length - 8, Endian.little);
      expect(
        () => PcmWaveReader.open(input(duplicate).path),
        throwsFormatException,
      );
    },
  );

  test(
    'offline stereo FFI export preserves every hop, gaps, metadata and spectrum',
    () async {
      const rate = 44100;
      final samples = <int>[];
      for (var i = 0; i < rate; i++) {
        final v = i < rate ~/ 2
            ? (0.4 * 32767 * sin(2 * pi * 180 * i / rate)).round()
            : 0;
        samples.addAll([v, v]);
      }
      final source = input(waveBytes(samples, metadata: true));
      final output = '${temp.path}/result';
      final manifest = await analyzeWave(
        inputPath: source.path,
        outputDirectory: output,
        exportSpectrum: true,
      );
      expect(manifest['complete'], isTrue);
      expect(manifest['source_sample_rate'], rate);
      expect(manifest['source_channels'], 2);
      expect(
        manifest['input_sha256'],
        sha256.convert(source.readAsBytesSync()).toString(),
      );
      final rows = File(
        '$output/frames.csv',
      ).readAsLinesSync().skip(1).map((r) => r.split(',')).toList();
      expect(
        rows.length,
        48,
      ); // 50 ms initial window then 20 ms hops, no padded tail.
      for (var i = 1; i < rows.length; i++) {
        expect(
          double.parse(rows[i][0]) - double.parse(rows[i - 1][0]),
          closeTo(0.020, 0.000003),
        );
      }
      final stable = rows.where(
        (r) => double.parse(r[0]) > 0.2 && double.parse(r[0]) < 0.4,
      );
      expect(stable, isNotEmpty);
      for (final r in stable) {
        expect(double.parse(r[1]), closeTo(180, 5));
        expect(r.sublist(2, 5), ['', '', '']);
      }
      expect(rows.last.sublist(1, 5), ['', '', '', '']);
      expect(int.parse(rows.last[5]) & 1, 1);
      final spectra = File('$output/spectrum.csv').readAsLinesSync();
      expect(spectra.length, rows.length + 1);
      expect(spectra.first.split(','), hasLength(514));
      expect(
        spectra.last
            .split(',')
            .skip(1)
            .map(double.parse)
            .every((v) => v.isFinite),
        isTrue,
      );
      final saved =
          jsonDecode(File('$output/manifest.json').readAsStringSync()) as Map;
      expect(saved, manifest);
      await expectLater(
        analyzeWave(inputPath: source.path, outputDirectory: output),
        throwsA(isA<FileSystemException>()),
      );
      expect(
        File('$output/frames.csv').readAsLinesSync().length,
        rows.length + 1,
      );
    },
  );

  test(
    'invalid ceiling fails before creating output and empty WAV fabricates no frames',
    () async {
      final source = input(waveBytes([], rate: 8000, channels: 1));
      final output = '${temp.path}/invalid';
      await expectLater(
        analyzeWave(inputPath: source.path, outputDirectory: output),
        throwsArgumentError,
      );
      expect(Directory(output).existsSync(), isFalse);
      final manifest = await analyzeWave(
        inputPath: source.path,
        outputDirectory: '${temp.path}/empty',
        formantCeiling: 4000,
      );
      expect(manifest['exported_frames'], 0);
      expect(
        File('${temp.path}/empty/frames.csv').readAsLinesSync(),
        hasLength(1),
      );
    },
  );
  test(
    'data before format is supported without reading past the data chunk',
    () {
      final bytes = waveBytes([16384, 16384]);
      final reordered = Uint8List.fromList([
        ...bytes.sublist(0, 12),
        ...bytes.sublist(36),
        ...bytes.sublist(12, 36),
      ]);
      final wav = PcmWaveReader.open(input(reordered).path);
      try {
        expect(wav.readMono(8192).single, 0.5);
        expect(wav.readMono(1), isEmpty);
      } finally {
        wav.close();
      }
    },
  );

  test('concurrent exporters cannot overwrite each other', () async {
    final source = input(waveBytes([], rate: 8000, channels: 1));
    final output = '${temp.path}/concurrent';
    Future<Object> attempt() async {
      try {
        return await analyzeWave(
          inputPath: source.path,
          outputDirectory: output,
          formantCeiling: 4000,
        );
      } catch (error) {
        return error;
      }
    }

    final outcomes = await Future.wait([attempt(), attempt()]);
    expect(outcomes.whereType<Map<String, Object?>>(), hasLength(1));
    expect(outcomes.whereType<FileSystemException>(), hasLength(1));
    final manifest =
        jsonDecode(File('$output/manifest.json').readAsStringSync()) as Map;
    expect(manifest['complete'], isTrue);
    expect(File('$output/frames.csv').readAsLinesSync(), hasLength(1));
  });
  test(
    'short LPC window exports its actual centre and no silent coefficients',
    () async {
      final source = input(
        waveBytes(List.filled(48000, 0), rate: 48000, channels: 1),
      );
      final output = '${temp.path}/diagnostics';
      final manifest = await analyzeWave(
        inputPath: source.path,
        outputDirectory: output,
        formantCeiling: 4500,
        lpcOrder: 6,
        lpcWindowMs: 25,
        exportDiagnostics: true,
      );
      expect(manifest['lpc_order'], 6);
      expect(manifest['lpc_window_samples'], 225);
      expect(
        manifest['lpc_centre_offset_us'],
        -56,
      ); // Odd parity: half of a 9kHz sample.
      final rows = File(
        '$output/frames.csv',
      ).readAsLinesSync().skip(1).map((r) => r.split(',')).toList();
      final detail = File(
        '$output/diagnostics.jsonl',
      ).readAsLinesSync().map((r) => jsonDecode(r) as Map).toList();
      expect(detail, hasLength(rows.length));
      expect(detail, isNotEmpty);
      for (var i = 0; i < rows.length; i++) {
        expect(
          (detail[i]['timestamp_s'] as num).toStringAsFixed(6),
          rows[i].last,
        );
        expect(
          double.parse(rows[i].last) - double.parse(rows[i][0]),
          closeTo(-.000056, .000001),
        );
        expect(detail[i]['coefficients'], isEmpty);
        expect(detail[i]['envelope_db'], isEmpty);
        expect(detail[i]['residual_ratio'], isNull);
      }
    },
  );
}
