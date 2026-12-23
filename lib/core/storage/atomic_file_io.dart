import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:ffi/ffi.dart' as pkg_ffi;

typedef _MoveFileExWNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Uint16> lpExistingFileName,
      ffi.Pointer<ffi.Uint16> lpNewFileName,
      ffi.Uint32 dwFlags,
    );
typedef _MoveFileExWDart =
    int Function(
      ffi.Pointer<ffi.Uint16> lpExistingFileName,
      ffi.Pointer<ffi.Uint16> lpNewFileName,
      int dwFlags,
    );

typedef _PosixChmodNative =
    ffi.Int32 Function(ffi.Pointer<ffi.Int8> path, ffi.Uint32 mode);
typedef _PosixChmodDart = int Function(ffi.Pointer<ffi.Int8> path, int mode);

/// Cross-platform atomic file replacement, path normalization, and private
/// filesystem permission helpers.
///
/// - On Windows: calls Win32 `MoveFileExW` with
///   `MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH` so manifest and CRDT
///   log updates remain crash-atomic (no delete-before-rename data-loss window).
/// - On POSIX (macOS, iOS, Android, Linux): POSIX `rename(2)` is atomic; also
///   exposes best-effort `chmod(0700 / 0600)` for private staging files.
abstract final class AtomicFileIo {
  static const int _moveFileReplaceExisting = 0x00000001;
  static const int _moveFileWriteThrough = 0x00000008;

  static _MoveFileExWDart? _moveFileExW;
  static bool _moveFileResolved = false;

  static _PosixChmodDart? _posixChmod;
  static bool _chmodResolved = false;

  static _MoveFileExWDart? _resolveMoveFileExW() {
    if (_moveFileResolved) return _moveFileExW;
    _moveFileResolved = true;
    if (!Platform.isWindows) return null;
    try {
      final kernel32 = ffi.DynamicLibrary.open('kernel32.dll');
      _moveFileExW = kernel32
          .lookupFunction<_MoveFileExWNative, _MoveFileExWDart>('MoveFileExW');
    } catch (_) {
      _moveFileExW = null;
    }
    return _moveFileExW;
  }

  static _PosixChmodDart? _resolvePosixChmod() {
    if (_chmodResolved) return _posixChmod;
    _chmodResolved = true;
    if (Platform.isWindows) return null;
    try {
      final libc = ffi.DynamicLibrary.process();
      _posixChmod = libc.lookupFunction<_PosixChmodNative, _PosixChmodDart>(
        'chmod',
      );
    } catch (_) {
      _posixChmod = null;
    }
    return _posixChmod;
  }

  /// Atomically replaces [target] with [tempFile].
  static Future<void> replaceAtomically(File tempFile, File target) async {
    if (Platform.isWindows) {
      final moveFn = _resolveMoveFileExW();
      if (moveFn != null) {
        final srcPtr = _toUtf16(tempFile.path);
        final dstPtr = _toUtf16(target.path);
        try {
          const maxAttempts = 3;
          for (var attempt = 0; attempt < maxAttempts; attempt++) {
            final okWriteThrough = moveFn(
              srcPtr,
              dstPtr,
              _moveFileReplaceExisting | _moveFileWriteThrough,
            );
            if (okWriteThrough != 0) return;

            final okReplace = moveFn(
              srcPtr,
              dstPtr,
              _moveFileReplaceExisting,
            );
            if (okReplace != 0) return;

            if (attempt + 1 < maxAttempts) {
              await Future<void>.delayed(const Duration(milliseconds: 15));
            }
          }
        } finally {
          pkg_ffi.calloc.free(srcPtr);
          pkg_ffi.calloc.free(dstPtr);
        }
        throw FileSystemException(
          'MoveFileExW failed to replace target atomically',
          target.path,
        );
      }
      // Fallback only if Win32 lookup failed.
      if (await target.exists()) {
        await target.delete();
      }
      await tempFile.rename(target.path);
      return;
    }
    await tempFile.rename(target.path);
  }

  /// Best-effort POSIX `chmod` (`0700` for dirs, `0600` for files). No-op on Windows.
  static void setPrivatePermissions(String path, {bool isDirectory = false}) {
    if (Platform.isWindows) return;
    final chmod = _resolvePosixChmod();
    if (chmod == null) return;
    final mode = isDirectory ? 0x1C0 /* 0700 */ : 0x180 /* 0600 */;
    final ptr = path.toNativeUtf8().cast<ffi.Int8>();
    try {
      chmod(ptr, mode);
    } finally {
      pkg_ffi.calloc.free(ptr);
    }
  }

  /// Normalizes a filesystem path for cross-platform prefix comparison
  /// (handles Windows backslashes and case-insensitive drive letters).
  static String normalizeForCompare(String rawPath) {
    var p = rawPath.replaceAll('\\', '/');
    while (p.length > 1 && p.endsWith('/')) {
      p = p.substring(0, p.length - 1);
    }
    if (Platform.isWindows) {
      p = p.toLowerCase();
    }
    return p;
  }

  static bool isPathInsideRoot(String childPath, String rootPath) {
    final child = normalizeForCompare(childPath);
    final root = normalizeForCompare(rootPath);
    if (child == root) return true;
    return child.startsWith('$root/');
  }

  static ffi.Pointer<ffi.Uint16> _toUtf16(String value) {
    final units = value.codeUnits;
    final ptr = pkg_ffi.calloc<ffi.Uint16>(units.length + 1);
    final list = ptr.asTypedList(units.length + 1);
    for (var i = 0; i < units.length; i++) {
      list[i] = units[i];
    }
    list[units.length] = 0;
    return ptr;
  }
}
