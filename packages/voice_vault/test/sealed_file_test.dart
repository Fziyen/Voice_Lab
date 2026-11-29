import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:voice_vault/voice_vault.dart';

Uint8List bytes(int n, [int seed = 1]) {
  final r = Random(seed);
  return Uint8List.fromList(List.generate(n, (_) => r.nextInt(256)));
}

void main() {
  late Directory dir;
  final key = VaultKey.random();
  setUp(() => dir = Directory.systemTemp.createTempSync('vault-'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('round trips every size around chunk boundaries', () {
    for (final n in [0, 1, 63, 64, 65, 127, 128, 129, 1000, 4096]) {
      final plain = bytes(n, n);
      final sealed = sealBytes(key, plain, chunkBytes: 64);
      expect(looksSealed(sealed), isTrue);
      expect(openBytes(key, sealed), plain, reason: '$n bytes');
      final path = '${dir.path}/f$n';
      final w = SealedFileWriter(path, key, chunkBytes: 64);
      // Uneven writes.
      for (var i = 0; i < n; i += 37) {
        w.add(plain.sublist(i, min(n, i + 37)));
      }
      w.close();
      final r = SealedFileReader.open(path, key);
      expect(r.length, n);
      expect(r.readAll(), plain);
      r.close();
    }
  });

  test('ciphertext reveals nothing obvious and differs per file', () {
    final plain = Uint8List(4096); // All zeros, like silence.
    final a = sealBytes(key, plain), b = sealBytes(key, plain);
    expect(a, isNot(b)); // Fresh salt per file.
    final body = a.sublist(sealedHeaderBytes);
    expect(body.where((v) => v == 0).length, lessThan(body.length ~/ 50));
  });

  test('random access reads any range', () {
    final plain = bytes(10000);
    final path = '${dir.path}/r';
    final w = SealedFileWriter(path, key, chunkBytes: 256)..add(plain);
    w.close();
    final r = SealedFileReader.open(path, key);
    final random = Random(3);
    for (var i = 0; i < 200; i++) {
      final at = random.nextInt(10000), n = random.nextInt(900);
      expect(r.read(at, n), plain.sublist(at, min(10000, at + n)));
    }
    expect(r.read(9990, 100), plain.sublist(9990));
    expect(r.read(20000, 5), isEmpty);
    r.close();
  });

  test('wrong key, tampering, truncation and reordering are rejected', () {
    final plain = bytes(1000);
    final sealed = sealBytes(key, plain, chunkBytes: 128);
    expect(
      () => openBytes(VaultKey.random(), sealed),
      throwsA(isA<SealedFileException>()),
    );
    for (final at in [3, 20, 60, sealedHeaderBytes + 5, sealed.length - 3]) {
      final bad = Uint8List.fromList(sealed)..[at] ^= 1;
      expect(
        () => openBytes(key, bad),
        throwsA(isA<Object>()),
        reason: 'flipped byte $at',
      );
    }
    for (final cut in [1, 10, 24, 144, 200]) {
      expect(
        () => openBytes(key, sealed.sublist(0, sealed.length - cut)),
        throwsA(isA<Object>()),
        reason: 'cut $cut',
      );
    }
    // Swap the first two data chunks.
    const stride = 128 + sealedTagBytes;
    final swapped = Uint8List.fromList(sealed);
    swapped.setRange(
      sealedHeaderBytes,
      sealedHeaderBytes + stride,
      sealed,
      sealedHeaderBytes + stride,
    );
    swapped.setRange(
      sealedHeaderBytes + stride,
      sealedHeaderBytes + 2 * stride,
      sealed,
      sealedHeaderBytes,
    );
    expect(() => openBytes(key, swapped), throwsA(isA<SealedFileException>()));
    // A chunk from another file with the same key.
    final other = sealBytes(key, bytes(1000, 9), chunkBytes: 128);
    final spliced = Uint8List.fromList(sealed)
      ..setRange(
        sealedHeaderBytes,
        sealedHeaderBytes + stride,
        other,
        sealedHeaderBytes,
      );
    expect(() => openBytes(key, spliced), throwsA(isA<SealedFileException>()));
  });

  test('an interrupted file recovers every complete chunk', () {
    final plain = bytes(1000);
    final path = '${dir.path}/crash';
    final w = SealedFileWriter(path, key, chunkBytes: 128)..add(plain);
    // The app dies: 7 full chunks were written, the rest only buffered.
    w.abandon();
    expect(
      () => SealedFileReader.open(path, key),
      throwsA(isA<SealedFileException>()),
    );
    // A torn half chunk at the end, as a crash mid-write leaves.
    File(path).writeAsBytesSync(bytes(70, 5), mode: FileMode.append);
    expect(recoverSealedFile(path, key), 7 * 128);
    final r = SealedFileReader.open(path, key);
    expect(r.readAll(), plain.sublist(0, 7 * 128));
    r.close();
    // Recovering again changes nothing.
    final before = File(path).readAsBytesSync();
    expect(recoverSealedFile(path, key), 7 * 128);
    expect(File(path).readAsBytesSync(), before);
  });

  test('recovery never truncates a file it cannot authenticate', () {
    final path = '${dir.path}/other-key';
    final w = SealedFileWriter(path, key, chunkBytes: 128)..add(bytes(1000));
    w.close();
    final before = File(path).readAsBytesSync();
    expect(
      () => recoverSealedFile(path, VaultKey.random()),
      throwsA(isA<SealedFileException>()),
    );
    expect(File(path).readAsBytesSync(), before);
    final empty = '${dir.path}/empty';
    SealedFileWriter(empty, key).close();
    expect(
      () => recoverSealedFile(empty, VaultKey.random()),
      throwsA(isA<SealedFileException>()),
    );
  });

  test('plain files are not mistaken for sealed ones', () {
    final path = '${dir.path}/plain.wav';
    File(path).writeAsBytesSync([...'RIFF'.codeUnits, ...bytes(100)]);
    expect(isSealedFile(path), isFalse);
    expect(isSealedFile('${dir.path}/missing'), isFalse);
    expect(
      () => SealedFileReader.open(path, key),
      throwsA(isA<SealedFileException>()),
    );
  });

  test('ten minutes of audio seals and opens quickly', () {
    final minute = bytes(96000 * 60); // 48 kHz mono PCM16.
    final path = '${dir.path}/long';
    final watch = Stopwatch()..start();
    final w = SealedFileWriter(path, key);
    for (var i = 0; i < 10; i++) {
      w.add(minute);
    }
    w.close();
    final sealMs = watch.elapsedMilliseconds;
    watch.reset();
    final r = SealedFileReader.open(path, key);
    for (var at = 0; at < r.length; at += 1 << 20) {
      r.read(at, 1 << 20);
    }
    r.close();
    final openMs = watch.elapsedMilliseconds;
    // ignore: avoid_print
    print('10 min (57.6 MB): seal $sealMs ms, open $openMs ms');
    expect(sealMs + openMs, lessThan(8000));
  });
}
