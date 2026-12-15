import 'dart:typed_data';

extension Bytes64 on ByteData {
  int readInt64(int offset, [Endian endian = Endian.big]) =>
      getInt64(offset, endian);

  int readUint64(int offset, [Endian endian = Endian.big]) =>
      getUint64(offset, endian);

  void writeInt64(int offset, int value, [Endian endian = Endian.big]) =>
      setInt64(offset, value, endian);

  void writeUint64(int offset, int value, [Endian endian = Endian.big]) =>
      setUint64(offset, value, endian);
}
