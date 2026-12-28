import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:tamalock_native_ffi/tamalock_native_ffi.dart';

/// Ensures decrypted image bytes can be decoded cleanly by Flutter's image
/// pipeline across all 6 platforms.
///
/// - On iOS, macOS, and Android (API 29+): HEIC / HEIF / AVIF are decoded
///   natively by OS codecs, so bytes pass through untouched at zero cost.
/// - On Windows & Linux: detects ISO BMFF HEIC/HEIF containers (`ftyp heic` /
///   `mif1` / etc.) and transcodes them strictly in RAM via `libheif` FFI
///   inside a background [Isolate] so iPhone photos render seamlessly.
abstract final class CrossPlatformImageDecoder {
  static const bool _isWeb = bool.fromEnvironment('dart.library.js_util');

  static bool get _needsHeifFallback =>
      !_isWeb && (Platform.isWindows || Platform.isLinux);

  static Future<Uint8List> normalizeForFlutter(Uint8List rawBytes) async {
    if (!_needsHeifFallback || !TamalockHeifFfi.isHeifContainer(rawBytes)) {
      return rawBytes;
    }
    if (!TamalockHeifFfi.isAvailable) return rawBytes;
    final copy = Uint8List.fromList(rawBytes);
    final png = await Isolate.run<Uint8List?>(() {
      try {
        final heif = TamalockHeifFfi.tryLoad();
        final decoded = heif?.decodeToRgba(copy);
        if (decoded == null) return null;
        try {
          return decoded.encodePng();
        } finally {
          decoded.rgbaBytes.fillRange(0, decoded.rgbaBytes.length, 0);
        }
      } finally {
        copy.fillRange(0, copy.length, 0);
      }
    });
    return png ?? rawBytes;
  }
}
