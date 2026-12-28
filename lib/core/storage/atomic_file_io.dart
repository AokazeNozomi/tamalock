import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'export_filename_sanitizer.dart';
import 'native_file_handles.dart';

export 'native_file_handles.dart'
    show
        BoundedFileReadException,
        BoundedReadErrorKind,
        ExclusivePrivateFileWriter,
        RegularFileReader;

/// Cross-platform atomic file replacement, path normalization, export filename
/// sanitization, and private filesystem permission helpers.
///
/// - On Windows: calls Win32 `MoveFileExW` with
///   `MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH` so manifest and CRDT
///   log updates remain crash-atomic (no delete-before-rename data-loss window).
/// - On POSIX (macOS, iOS, Android, Linux): POSIX `rename(2)` is atomic; also
///   exposes best-effort `chmod(0700 / 0600)` for private staging files.
abstract final class AtomicFileIo {
  /// Win32 `CreateFileW` share mode (`0`: exclusive, no read/write/delete).
  static const int win32ExclusiveShareMode =
      NativeFileHandles.win32ExclusiveShareMode;

  /// Win32 `CreateFileW` creation disposition (`CREATE_NEW = 1`).
  static const int win32ExclusiveCreateDisposition =
      NativeFileHandles.win32ExclusiveCreateDisposition;

  /// Win32 `CreateFileW` flags (`FILE_ATTRIBUTE_NORMAL |
  /// FILE_FLAG_OPEN_REPARSE_POINT`).
  static const int win32ExclusiveCreateFlags =
      NativeFileHandles.win32ExclusiveCreateFlags;

  /// Win32 `CreateFileW` read access (`GENERIC_READ`).
  static const int win32ReadDesiredAccess =
      NativeFileHandles.win32ReadDesiredAccess;

  /// Win32 `CreateFileW` read share mode (`FILE_SHARE_READ | FILE_SHARE_DELETE`).
  static const int win32ReadShareMode = NativeFileHandles.win32ReadShareMode;

  /// Win32 `CreateFileW` read creation disposition (`OPEN_EXISTING`).
  static const int win32ReadCreateDisposition =
      NativeFileHandles.win32ReadCreateDisposition;

  /// Win32 `CreateFileW` read flags (`FILE_FLAG_OPEN_REPARSE_POINT`).
  static const int win32ReadCreateFlags =
      NativeFileHandles.win32ReadCreateFlags;

  /// Win32 `GetFileType` constant for disk files (`FILE_TYPE_DISK`).
  static const int win32FileTypeDisk = NativeFileHandles.win32FileTypeDisk;

  /// Win32 `BY_HANDLE_FILE_INFORMATION.dwFileAttributes` flags rejected on
  /// regular file reads (`DIRECTORY | REPARSE_POINT | DEVICE`).
  static const int win32BlockedFileAttributes =
      NativeFileHandles.win32BlockedFileAttributes;

  /// Returns the libc `errno` accessor symbol for the target POSIX platform.
  static String posixErrnoSymbolForPlatform({
    required bool isApple,
    required bool isAndroid,
  }) => NativeFileHandles.posixErrnoSymbolForPlatform(
    isApple: isApple,
    isAndroid: isAndroid,
  );

  /// Returns `'lseek64'` on 32-bit Android/Linux ABIs where libc `lseek` takes
  /// a 32-bit `off_t`, and `'lseek'` on Darwin and 64-bit POSIX ABIs.
  static String posixLseekSymbolForAbi(ffi.Abi abi) =>
      NativeFileHandles.posixLseekSymbolForAbi(abi);

  /// Returns `O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC` for [abi].
  static int posixReadOnlyNoFollowFlagsForAbi(ffi.Abi abi) =>
      NativeFileHandles.posixReadOnlyNoFollowFlagsForAbi(abi);

  /// Atomically creates a new private regular file (`0600` on POSIX via
  /// `open(O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600)`, or on Windows via
  /// `CreateFileW(CREATE_NEW, shareMode=0, FILE_FLAG_OPEN_REPARSE_POINT)`) and
  /// immediately closes it. Prefer [openExclusivePrivateFile] when writing
  /// decrypted bytes.
  static void createExclusivePrivateFile(String path) =>
      NativeFileHandles.createExclusivePrivateFile(path);

  /// Atomically opens a new private regular file (`0600` on POSIX, or
  /// `CREATE_NEW` with exclusive share mode and `FILE_FLAG_OPEN_REPARSE_POINT`
  /// on Windows) and keeps the verified handle open for TOCTOU-free writing via
  /// [ExclusivePrivateFileWriter].
  static Future<ExclusivePrivateFileWriter> openExclusivePrivateFile(
    String path,
  ) => NativeFileHandles.openExclusivePrivateFile(path);

  /// Cross-platform export filename sanitizer shared by `shareItems` and
  /// `VaultExternalDragExporter`.
  static String sanitizeExportFilename(
    String raw, {
    String fallback = 'item',
    int maxUtf8Bytes = 180,
  }) => ExportFilenameSanitizer.sanitizeExportFilename(
    raw,
    fallback: fallback,
    maxUtf8Bytes: maxUtf8Bytes,
  );

  /// Sanitizes [raw] and guarantees case-insensitive uniqueness within
  /// [usedNames].
  static String uniqueSanitizedExportFilename(
    String raw,
    Set<String> usedNames, {
    String fallback = 'item',
    int maxUtf8Bytes = 180,
    Map<String, int>? nextSuffixByStem,
  }) => ExportFilenameSanitizer.uniqueSanitizedExportFilename(
    raw,
    usedNames,
    fallback: fallback,
    maxUtf8Bytes: maxUtf8Bytes,
    nextSuffixByStem: nextSuffixByStem,
  );

  /// Atomically replaces [target] with [tempFile].
  static Future<void> replaceAtomically(File tempFile, File target) =>
      NativeFileHandles.replaceAtomically(tempFile, target);

  /// Atomically opens [file] read-only without following symlinks or reparse
  /// points and verifies it is a regular disk file strictly on the opened
  /// descriptor/handle before returning.
  static Future<RegularFileReader> openRegularFileReadOnly(File file) =>
      NativeFileHandles.openRegularFileReadOnly(file);

  /// Reads a regular non-symlink file from a single verified
  /// [RegularFileReader] handle in a background isolate, enforcing [maxBytes]
  /// both before reading and per chunk so at most `maxBytes + 1` bytes can ever
  /// be read or buffered.
  static Future<Uint8List> readBoundedRegularFile(
    File file, {
    required int maxBytes,
  }) {
    final path = file.path;
    return Isolate.run(
      () => _readBoundedRegularFileImpl(File(path), maxBytes: maxBytes),
    );
  }

  static Future<Uint8List> _readBoundedRegularFileImpl(
    File file, {
    required int maxBytes,
  }) async {
    if (maxBytes < 0) {
      throw const BoundedFileReadException(
        BoundedReadErrorKind.tooLarge,
        'Negative maxBytes limit.',
      );
    }
    final reader = await openRegularFileReadOnly(file);
    try {
      final length = await reader.length();
      if (length > maxBytes) {
        throw BoundedFileReadException(
          BoundedReadErrorKind.tooLarge,
          'File length ($length bytes) exceeds limit ($maxBytes bytes).',
        );
      }
      const chunkBytes = 64 * 1024;
      final chunks = <Uint8List>[];
      var total = 0;
      try {
        while (true) {
          final remainingAllowance = (maxBytes - total) + 1;
          final toRead = remainingAllowance < chunkBytes
              ? remainingAllowance
              : chunkBytes;
          final chunk = await reader.read(toRead);
          if (chunk.isEmpty) break;
          total += chunk.length;
          if (total > maxBytes) {
            chunk.fillRange(0, chunk.length, 0);
            throw BoundedFileReadException(
              BoundedReadErrorKind.tooLarge,
              'File grew past limit ($maxBytes bytes) during read.',
            );
          }
          chunks.add(chunk);
        }
        return consolidateByteChunksAndZeroize(chunks, total);
      } catch (_) {
        zeroizeByteChunks(chunks);
        rethrow;
      }
    } finally {
      await reader.close();
    }
  }

  /// Streams [source] to [destination] in a background isolate using a single
  /// verified `O_NOFOLLOW | O_NONBLOCK` read handle and an exclusive `0600`
  /// writer, zeroizing each chunk buffer before releasing it.
  static Future<void> copyRegularFilePrivate(File source, File destination) {
    final srcPath = source.path;
    final dstPath = destination.path;
    return Isolate.run(
      () => _copyRegularFilePrivateImpl(File(srcPath), File(dstPath)),
    );
  }

  static Future<void> _copyRegularFilePrivateImpl(
    File source,
    File destination,
  ) async {
    final reader = await openRegularFileReadOnly(source);
    ExclusivePrivateFileWriter? writer;
    var createdDestination = false;
    var committed = false;
    try {
      writer = await openExclusivePrivateFile(destination.path);
      createdDestination = true;
      const chunkBytes = 256 * 1024;
      while (true) {
        final chunk = await reader.read(chunkBytes);
        if (chunk.isEmpty) break;
        try {
          await writer.writeFrom(chunk);
        } finally {
          chunk.fillRange(0, chunk.length, 0);
        }
      }
      await writer.flush();
      await writer.close();
      writer = null;
      committed = true;
    } finally {
      try {
        await reader.close();
      } catch (_) {}
      if (!committed) {
        try {
          await writer?.close();
        } catch (_) {}
        if (createdDestination) {
          try {
            if (!await FileSystemEntity.isLink(destination.path) &&
                await destination.exists()) {
              await destination.delete();
            }
          } catch (_) {}
        }
      }
    }
  }

  /// Best-effort POSIX `chmod` (`0700` for dirs, `0600` for files). No-op on Windows.
  static void setPrivatePermissions(String path, {bool isDirectory = false}) =>
      NativeFileHandles.setPrivatePermissions(path, isDirectory: isDirectory);

  /// Normalizes a filesystem path for cross-platform prefix comparison
  /// (handles Windows backslashes and case-insensitive drive letters).
  static String normalizeForCompare(String rawPath) =>
      ExportFilenameSanitizer.normalizeForCompare(rawPath);

  static bool isPathInsideRoot(String childPath, String rootPath) =>
      ExportFilenameSanitizer.isPathInsideRoot(childPath, rootPath);
}
