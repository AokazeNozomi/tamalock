import 'dart:io';
import 'dart:typed_data';

/// Minimal standards-compliant PNG encoder (8-bit RGBA, zlib compressed) with
/// zero external package dependencies.
Uint8List encodeRgbaToPng({
  required int width,
  required int height,
  required Uint8List rgba,
  int compressionLevel = ZLibOption.defaultLevel,
}) {
  final rawScanlines = Uint8List(height * (1 + width * 4));
  final Uint8List idatData;
  try {
    final rowBytes = width * 4;
    for (var y = 0; y < height; y++) {
      final dstOff = y * (1 + rowBytes);
      rawScanlines[dstOff] = 0; // filter type None
      rawScanlines.setRange(
        dstOff + 1,
        dstOff + 1 + rowBytes,
        rgba,
        y * rowBytes,
      );
    }
    idatData = Uint8List.fromList(
      ZLibEncoder(level: compressionLevel).convert(rawScanlines),
    );
  } finally {
    rawScanlines.fillRange(0, rawScanlines.length, 0);
  }

  final ihdr = Uint8List(13);
  final ihdrBd = ByteData.sublistView(ihdr);
  ihdrBd.setUint32(0, width, Endian.big);
  ihdrBd.setUint32(4, height, Endian.big);
  ihdr[8] = 8; // bit depth
  ihdr[9] = 6; // color type RGBA
  ihdr[10] = 0; // compression
  ihdr[11] = 0; // filter
  ihdr[12] = 0; // interlace

  final out = BytesBuilder(copy: false);
  out.add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  _writePngChunk(out, const [0x49, 0x48, 0x44, 0x52], ihdr); // IHDR
  _writePngChunk(out, const [0x49, 0x44, 0x41, 0x54], idatData); // IDAT
  _writePngChunk(out, const [0x49, 0x45, 0x4E, 0x44], Uint8List(0)); // IEND
  return out.takeBytes();
}

void _writePngChunk(BytesBuilder out, List<int> type, Uint8List data) {
  final lenBytes = Uint8List(4);
  ByteData.sublistView(lenBytes).setUint32(0, data.length, Endian.big);
  out.add(lenBytes);
  out.add(type);
  if (data.isNotEmpty) out.add(data);
  final crc = _crc32(type, data);
  final crcBytes = Uint8List(4);
  ByteData.sublistView(crcBytes).setUint32(0, crc, Endian.big);
  out.add(crcBytes);
}

final List<int> _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
  }
  return c;
});

int _crc32(List<int> type, Uint8List data) {
  var c = 0xFFFFFFFF;
  for (final b in type) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >>> 8);
  }
  for (final b in data) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >>> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}
