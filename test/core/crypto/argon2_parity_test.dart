import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock_native_ffi/tamalock_native_ffi.dart';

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

String _normalizeCBody(String source, String expectedInclude) {
  final lines = source.replaceAll('\r\n', '\n').split('\n');
  final includeIndex = lines.indexOf(expectedInclude);
  expect(
    includeIndex,
    greaterThanOrEqualTo(0),
    reason: 'Expected include directive `$expectedInclude` not found.',
  );
  lines[includeIndex] = '#include "<CANONICAL_HEADER>"';
  return lines.join('\n');
}

String _normalizeHeader(String source, String guardName) {
  return source
      .replaceAll('\r\n', '\n')
      .replaceAll(guardName, '<CANONICAL_GUARD>');
}

void main() {
  const ffiSourcePath =
      'packages/tamalock_native_ffi/native/tamalock_argon2id.c';
  const ffiHeaderPath =
      'packages/tamalock_native_ffi/native/tamalock_argon2id.h';
  const swiftSourcePath =
      'ios/Packages/TamalockCore/Sources/CArgon2/tamalock_argon2.c';
  const swiftHeaderPath =
      'ios/Packages/TamalockCore/Sources/CArgon2/include/tamalock_argon2.h';

  group('Canonical C11 Argon2id parity', () {
    test('FFI and SwiftPM C source bodies are byte-identical', () {
      final ffiSource = File(ffiSourcePath).readAsStringSync();
      final swiftSource = File(swiftSourcePath).readAsStringSync();

      final normalizedFfi = _normalizeCBody(
        ffiSource,
        '#include "tamalock_argon2id.h"',
      );
      final normalizedSwift = _normalizeCBody(
        swiftSource,
        '#include "tamalock_argon2.h"',
      );

      expect(
        normalizedSwift,
        normalizedFfi,
        reason:
            'Keep $swiftSourcePath and $ffiSourcePath byte-identical except for the header #include line.',
      );
    });

    test('FFI and SwiftPM C headers declare identical ABI', () {
      final ffiHeader = File(ffiHeaderPath).readAsStringSync();
      final swiftHeader = File(swiftHeaderPath).readAsStringSync();

      expect(
        _normalizeHeader(swiftHeader, 'TAMALOCK_ARGON2_H'),
        _normalizeHeader(ffiHeader, 'TAMALOCK_ARGON2ID_H'),
      );
      expect(ffiHeader, contains('TAMALOCK_EXPORT'));
      expect(ffiHeader, contains('int32_t tamalock_argon2id_hash_raw('));
      expect(ffiHeader, contains('void tamalock_secure_zero('));
    });

    test('native C11 Argon2id matches golden pq_vault_vectors.json', () async {
      final vectorsFile = File('test/vectors/pq_vault_vectors.json');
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

      for (final c in cases) {
        final out = await TamalockNativeArgon2id.deriveKey(
          password: password,
          salt: salt,
          memoryKiB: (c['memoryKiB'] as num).toInt(),
          iterations: (c['iterations'] as num).toInt(),
          parallelism: (c['parallelism'] as num).toInt(),
          hashLength: 32,
        );
        expect(out, isNotNull);
        expect(
          _bytesToHex(out!),
          c['expectedHex'],
          reason:
              'm=${c['memoryKiB']} t=${c['iterations']} p=${c['parallelism']}',
        );
      }
    });
  });
}
