import 'dart:ffi' as ffi;
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart' as pkg_ffi;

import 'argon2id_bindings.dart' as bindings;

/// High-speed native C11 RFC 9106 Argon2id KDF executed inside a background
/// [Isolate] so 64 MiB password derivation never drops UI frames.
abstract final class TamalockNativeArgon2id {
  static bool? _available;

  /// Probes whether the native C11 Argon2id asset is linked in this process.
  static bool get isAvailable {
    final cached = _available;
    if (cached != null) return cached;
    try {
      final res = _deriveSync(
        password: Uint8List.fromList(const [0x61]),
        salt: Uint8List(16),
        memoryKiB: 16,
        iterations: 1,
        parallelism: 1,
        hashLength: 32,
      );
      _available = res.length == 32;
    } catch (_) {
      _available = false;
    }
    return _available!;
  }

  /// Derives a raw RFC 9106 Argon2id key off the UI isolate, returning `null`
  /// if the native asset is unavailable so callers can fall back to pure Dart.
  static Future<Uint8List?> deriveKey({
    required Uint8List password,
    required Uint8List salt,
    required int memoryKiB,
    required int iterations,
    required int parallelism,
    int hashLength = 32,
  }) async {
    if (!isAvailable) return null;
    final pwCopy = Uint8List.fromList(password);
    final saltCopy = Uint8List.fromList(salt);
    try {
      return await Isolate.run(
        () => _deriveSync(
          password: pwCopy,
          salt: saltCopy,
          memoryKiB: memoryKiB,
          iterations: iterations,
          parallelism: parallelism,
          hashLength: hashLength,
        ),
      );
    } catch (_) {
      return null;
    } finally {
      pwCopy.fillRange(0, pwCopy.length, 0);
    }
  }

  static Uint8List _deriveSync({
    required Uint8List password,
    required Uint8List salt,
    required int memoryKiB,
    required int iterations,
    required int parallelism,
    required int hashLength,
  }) {
    final pwdLen = password.length;
    final saltLen = salt.length;
    final pwdPtr = pkg_ffi.calloc<ffi.Uint8>(pwdLen == 0 ? 1 : pwdLen);
    final saltPtr = pkg_ffi.calloc<ffi.Uint8>(saltLen == 0 ? 1 : saltLen);
    final outPtr = pkg_ffi.calloc<ffi.Uint8>(hashLength);
    try {
      if (pwdLen > 0) {
        pwdPtr.asTypedList(pwdLen).setAll(0, password);
      }
      if (saltLen > 0) {
        saltPtr.asTypedList(saltLen).setAll(0, salt);
      }
      final rc = bindings.tamalockArgon2idHashRaw(
        iterations,
        memoryKiB,
        parallelism,
        pwdPtr,
        pwdLen,
        saltPtr,
        saltLen,
        outPtr,
        hashLength,
      );
      if (rc != 0) {
        throw StateError('tamalock_argon2id_hash_raw failed with code $rc');
      }
      return Uint8List.fromList(outPtr.asTypedList(hashLength));
    } finally {
      password.fillRange(0, password.length, 0);
      if (pwdLen > 0) {
        pwdPtr.asTypedList(pwdLen).fillRange(0, pwdLen, 0);
      }
      outPtr.asTypedList(hashLength).fillRange(0, hashLength, 0);
      pkg_ffi.calloc.free(pwdPtr);
      pkg_ffi.calloc.free(saltPtr);
      pkg_ffi.calloc.free(outPtr);
    }
  }
}
