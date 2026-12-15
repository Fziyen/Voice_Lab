import 'dart:typed_data';

/// Whether ints are JavaScript numbers (dart2js), not 64-bit (dart2wasm).
const _jsNumbers = identical(1, 1.0);
const _half = 0x100000000;

extension Bytes64 on ByteData {
  int readInt64(int offset, [Endian endian = Endian.big]) {
    if (!_jsNumbers) return getInt64(offset, endian);
    final (high, low) = _halves(offset, endian);
    return getInt32(high, endian) * _half + getUint32(low, endian);
  }

  int readUint64(int offset, [Endian endian = Endian.big]) {
    if (!_jsNumbers) return getUint64(offset, endian);
    final (high, low) = _halves(offset, endian);
    return getUint32(high, endian) * _half + getUint32(low, endian);
  }

  void writeInt64(int offset, int value, [Endian endian = Endian.big]) {
    if (!_jsNumbers) return setInt64(offset, value, endian);
    final (high, low) = _halves(offset, endian);
    final rest = value % _half;
    setInt32(high, (value - rest) ~/ _half, endian);
    setUint32(low, rest, endian);
  }

  void writeUint64(int offset, int value, [Endian endian = Endian.big]) {
    if (!_jsNumbers) return setUint64(offset, value, endian);
    final (high, low) = _halves(offset, endian);
    final rest = value % _half;
    setUint32(high, (value - rest) ~/ _half, endian);
    setUint32(low, rest, endian);
  }

  (int, int) _halves(int offset, Endian endian) =>
      endian == Endian.little ? (offset + 4, offset) : (offset, offset + 4);
}
