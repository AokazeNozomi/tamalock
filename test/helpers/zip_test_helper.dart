import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Builds a minimal valid Stored or Deflate ZIP archive in memory for unit tests
/// without external package dependencies.
Uint8List buildMinimalTestZip(
  Map<String, Uint8List> files, {
  bool deflate = false,
}) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  var entryCount = 0;

  for (final entry in files.entries) {
    final nameBytes = utf8.encode(entry.key);
    final raw = entry.value;
    final payload = deflate
        ? Uint8List.fromList(ZLibEncoder(raw: true).convert(raw))
        : raw;
    final method = deflate ? 8 : 0;
    final localOffset = out.length;

    final lh = ByteData(30);
    lh.setUint32(0, 0x04034b50, Endian.little);
    lh.setUint16(4, 20, Endian.little);
    lh.setUint16(8, method, Endian.little);
    lh.setUint32(18, payload.length, Endian.little);
    lh.setUint32(22, raw.length, Endian.little);
    lh.setUint16(26, nameBytes.length, Endian.little);
    out.add(lh.buffer.asUint8List());
    out.add(nameBytes);
    out.add(payload);

    final ch = ByteData(46);
    ch.setUint32(0, 0x02014b50, Endian.little);
    ch.setUint16(4, 20, Endian.little);
    ch.setUint16(6, 20, Endian.little);
    ch.setUint16(10, method, Endian.little);
    ch.setUint32(20, payload.length, Endian.little);
    ch.setUint32(24, raw.length, Endian.little);
    ch.setUint16(28, nameBytes.length, Endian.little);
    ch.setUint32(42, localOffset, Endian.little);
    central.add(ch.buffer.asUint8List());
    central.add(nameBytes);
    entryCount++;
  }

  final cdOffset = out.length;
  final cdBytes = central.toBytes();
  out.add(cdBytes);

  final eocd = ByteData(22);
  eocd.setUint32(0, 0x06054b50, Endian.little);
  eocd.setUint16(8, entryCount, Endian.little);
  eocd.setUint16(10, entryCount, Endian.little);
  eocd.setUint32(12, cdBytes.length, Endian.little);
  eocd.setUint32(16, cdOffset, Endian.little);
  out.add(eocd.buffer.asUint8List());

  return out.toBytes();
}
