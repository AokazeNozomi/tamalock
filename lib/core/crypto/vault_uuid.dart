import 'dart:math';
import 'dart:typed_data';

import 'pq_crypto.dart';

/// Canonical UUID v4 generation, binary conversion, and strict filesystem-safe
/// identifier validation (preventing path traversal when interpolating IDs into
/// `.tamalock` bundle paths).
abstract final class VaultUuid {
  static final Random _csprng = Random.secure();
  static final RegExp _safeIdPattern = RegExp(r'^[a-z0-9][a-z0-9\-_]{0,63}$');

  /// Generates a canonical lowercase RFC 4122 UUID v4 string.
  static String generateV4() {
    final b = Uint8List(16);
    for (var i = 0; i < 16; i++) {
      b[i] = _csprng.nextInt(256);
    }
    b[6] = (b[6] & 0x0F) | 0x40;
    b[8] = (b[8] & 0x3F) | 0x80;
    return fromBytes(b);
  }

  /// Validates and canonicalizes a bundle/item/device identifier for safe
  /// single-segment path interpolation (blocks `/`, `\`, `..`, NUL, and spaces).
  static String requireSafeId(String raw, {String fieldName = 'id'}) {
    final canonical = raw.trim().toLowerCase();
    if (!_safeIdPattern.hasMatch(canonical)) {
      throw VaultCryptoException(
        'invalid_identifier',
        'Unsafe or malformed $fieldName: "$raw".',
      );
    }
    return canonical;
  }

  /// Converts a canonical UUID string into its 16 raw bytes.
  static Uint8List toBytes(String uuid) {
    final hex = uuid.replaceAll('-', '').toLowerCase();
    if (hex.length != 32) {
      throw VaultCryptoException('invalid_uuid', 'Invalid UUID string: $uuid');
    }
    final out = Uint8List(16);
    for (var i = 0; i < 16; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  /// Formats 16 raw bytes as a canonical lowercase UUID string.
  static String fromBytes(Uint8List bytes) {
    if (bytes.length != 16) {
      throw VaultCryptoException(
        'invalid_uuid',
        'Expected 16 UUID bytes, got ${bytes.length}.',
      );
    }
    String hex(int start, int end) {
      final sb = StringBuffer();
      for (var i = start; i < end; i++) {
        sb.write(bytes[i].toRadixString(16).padLeft(2, '0'));
      }
      return sb.toString();
    }

    return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
  }
}
