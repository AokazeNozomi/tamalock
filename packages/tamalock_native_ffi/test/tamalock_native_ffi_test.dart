import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:tamalock_native_ffi/tamalock_native_ffi.dart';
import 'package:test/test.dart';

Uint8List _hexToBytes(String hex) {
  final clean = hex.replaceAll(RegExp(r'\s+'), '');
  final out = Uint8List(clean.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

String _bytesToHex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  group('tamalock_native_ffi', () {
    test('Native C11 Argon2id matches golden pq_vault_vectors.json byte-for-byte', () async {
      expect(
        TamalockNativeArgon2id.isAvailable,
        isTrue,
        reason: 'Native C11 Argon2id library must compile via hook/build.dart',
      );

      final vectorsFile = File('../../test/vectors/pq_vault_vectors.json');
      final jsonMap =
          jsonDecode(await vectorsFile.readAsString()) as Map<String, dynamic>;
      final argon = jsonMap['argon2id'] as Map<String, dynamic>;
      final password = Uint8List.fromList(
        utf8.encode(argon['password'] as String),
      );
      final salt = _hexToBytes(argon['saltHex'] as String);
      final cases = (argon['cases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(cases, isNotEmpty);

      for (final v in cases) {
        final out = await TamalockNativeArgon2id.deriveKey(
          password: password,
          salt: salt,
          memoryKiB: (v['memoryKiB'] as num).toInt(),
          iterations: (v['iterations'] as num).toInt(),
          parallelism: (v['parallelism'] as num).toInt(),
          hashLength: 32,
        );
        expect(out, isNotNull);
        expect(
          _bytesToHex(out!),
          v['expectedHex'],
          reason:
              'm=${v['memoryKiB']} t=${v['iterations']} p=${v['parallelism']}',
        );
      }
    });

    test(
      'Native C11 Argon2id production preset (64 MiB, t=3, p=4) runs quickly',
      () async {
        final sw = Stopwatch()..start();
        final out = await TamalockNativeArgon2id.deriveKey(
          password: Uint8List.fromList(
            utf8.encode('correct-horse-battery-staple'),
          ),
          salt: Uint8List(32),
          memoryKiB: 65536,
          iterations: 3,
          parallelism: 4,
          hashLength: 32,
        );
        sw.stop();
        expect(out, isNotNull);
        expect(out!.length, 32);
        // Production 64 MiB native C Argon2id should complete well under 1.5s.
        expect(sw.elapsedMilliseconds, lessThan(1500));
      },
    );

    test(
      'HEIF container sniffer & pure-Dart RGBA->PNG encoder work cleanly',
      () {
        final fakeHeic = Uint8List.fromList([
          0, 0, 0, 24,
          0x66, 0x74, 0x79, 0x70, // ftyp
          0x68, 0x65, 0x69, 0x63, // heic
        ]);
        expect(TamalockHeifFfi.isHeifContainer(fakeHeic), isTrue);
        expect(
          TamalockHeifFfi.isHeifContainer(
            Uint8List.fromList([
              0x89,
              0x50,
              0x4E,
              0x47,
              0,
              0,
              0,
              0,
              0,
              0,
              0,
              0,
            ]),
          ),
          isFalse,
        );

        final rgba = Uint8List.fromList([
          255, 0, 0, 255, // red
          0, 255, 0, 255, // green
          0, 0, 255, 255, // blue
          255, 255, 255, 255, // white
        ]);
        final png = encodeRgbaToPng(width: 2, height: 2, rgba: rgba);
        expect(png.sublist(0, 8), const [
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
        ]);
        expect(png.length, greaterThan(40));

        final fastPng = encodeRgbaToPng(
          width: 2,
          height: 2,
          rgba: rgba,
          compressionLevel: 1,
        );
        expect(fastPng.sublist(0, 8), const [
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
        ]);
        expect(fastPng.length, greaterThan(40));
      },
    );

    test('TamalockArchiveFfi handles Shift-JIS/CP932 filenames & streaming coverOnly', () {
      final ffiArchive = TamalockArchiveFfi.tryLoad();
      if (ffiArchive == null) return;

      // Build an in-memory POSIX USTAR TAR containing:
      // 1) A non-UTF8 Shift-JIS/CP932 filename ("あ_10.jpg": 0x82 0xA0)
      // 2) "page_10.jpg"
      // 3) "page_2.jpg" (naturally smallest among ASCII pages)
      // 4) "page_100.jpg" (larger payload that must be drained, not buffered, in coverOnly)
      final shiftJisName = Uint8List.fromList([
        0x82, 0xA0, // Shift-JIS 'あ' (invalid UTF-8 sequence)
        ...utf8.encode('_10.jpg'),
      ]);
      final tarBytes = _buildUstarTar([
        (
          nameBytes: utf8.encode('page_10.jpg'),
          data: Uint8List.fromList([10, 10, 10]),
        ),
        (nameBytes: shiftJisName, data: Uint8List.fromList([0xAA, 0xBB])),
        (
          nameBytes: utf8.encode('page_2.jpg'),
          data: Uint8List.fromList([2, 2, 2, 2]),
        ),
        (
          nameBytes: utf8.encode('page_100.jpg'),
          data: Uint8List(4096)..fillRange(0, 4096, 0x77),
        ),
      ]);

      final allPages = ffiArchive.extractImagePages(tarBytes);
      expect(allPages.length, 4);
      expect(allPages.first.name, 'page_2.jpg');
      expect(allPages.first.bytes, Uint8List.fromList([2, 2, 2, 2]));

      final coverOnly = ffiArchive.extractImagePages(tarBytes, coverOnly: true);
      expect(coverOnly.length, 1);
      expect(coverOnly.first.name, 'page_2.jpg');
      expect(coverOnly.first.bytes, Uint8List.fromList([2, 2, 2, 2]));

      // Truncated TAR entry header must fail loudly instead of silently returning partial pages.
      final truncatedTar = Uint8List.fromList(tarBytes.sublist(0, 600));
      expect(
        () => ffiArchive.extractImagePages(truncatedTar),
        throwsA(isA<StateError>()),
      );
    });
  });
}

Uint8List _buildUstarTar(
  List<({List<int> nameBytes, Uint8List data})> entries,
) {
  final out = BytesBuilder(copy: false);
  for (final entry in entries) {
    final header = Uint8List(512);
    header.setRange(0, entry.nameBytes.length, entry.nameBytes);
    header.setRange(100, 108, utf8.encode('0000644\x00'));
    header.setRange(108, 116, utf8.encode('0000000\x00'));
    header.setRange(116, 124, utf8.encode('0000000\x00'));
    final sizeOct = entry.data.length.toRadixString(8).padLeft(11, '0');
    header.setRange(124, 136, utf8.encode('$sizeOct\x00'));
    header.setRange(136, 148, utf8.encode('00000000000\x00'));
    header.fillRange(148, 156, 0x20); // checksum placeholder spaces
    header[156] = 0x30; // regular file '0'
    header.setRange(257, 263, utf8.encode('ustar\x00'));
    header.setRange(263, 265, utf8.encode('00'));

    var sum = 0;
    for (final b in header) {
      sum += b;
    }
    final chkOct = sum.toRadixString(8).padLeft(6, '0');
    header.setRange(148, 156, utf8.encode('$chkOct\x00 '));

    out.add(header);
    out.add(entry.data);
    final pad = (512 - (entry.data.length % 512)) % 512;
    if (pad > 0) out.add(Uint8List(pad));
  }
  out.add(Uint8List(1024)); // EOF marker (two 512-byte zero blocks)
  return out.takeBytes();
}
