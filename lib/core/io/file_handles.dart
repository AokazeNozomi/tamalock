import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'io_worker.dart';
import 'posix_file_handles.dart';
import 'win32_file_handles.dart';

enum BoundedReadErrorKind { notFound, notRegularFile, tooLarge }

/// Typed failure thrown when reading a regular file fails because it is
/// missing, is a symlink/non-regular file, or exceeds `maxBytes`.
class BoundedFileReadException implements Exception {
  const BoundedFileReadException(this.kind, this.message);

  final BoundedReadErrorKind kind;
  final String message;

  @override
  String toString() => 'BoundedFileReadException($kind): $message';
}

/// TOCTOU-free file writer bound directly to an exclusive POSIX `O_CREAT |
/// O_EXCL | O_NOFOLLOW` file descriptor (`0600`) or a Win32 `CREATE_NEW |
/// FILE_FLAG_OPEN_REPARSE_POINT` handle (share mode `0`) so decrypted bytes
/// are written to the verified file object without closing and reopening by
/// path.
abstract class ExclusivePrivateFileWriter {
  const ExclusivePrivateFileWriter({required this.path});

  final String path;

  Future<void> writeFrom(Uint8List bytes);
  Future<void> flush();
  Future<void> close();
}

/// TOCTOU-free read-only handle bound to a single POSIX
/// `open(O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)` regular-file
/// descriptor or a verified Win32 `CreateFileW(OPEN_EXISTING,
/// FILE_FLAG_OPEN_REPARSE_POINT)` disk regular-file handle.
abstract class RegularFileReader {
  const RegularFileReader({required this.path});

  final String path;

  Future<int> length();
  Future<void> setPosition(int position);
  Future<Uint8List> read(int count);
  Future<void> close();
}

void zeroizeByteChunks(List<Uint8List> chunks) {
  for (final chunk in chunks) {
    chunk.fillRange(0, chunk.length, 0);
  }
  chunks.clear();
}

Uint8List consolidateByteChunksAndZeroize(List<Uint8List> chunks, int total) {
  if (chunks.isEmpty) return Uint8List(0);
  if (chunks.length == 1) {
    final single = chunks.first;
    chunks.clear();
    return single;
  }
  final out = Uint8List(total);
  var offset = 0;
  for (final chunk in chunks) {
    out.setRange(offset, offset + chunk.length, chunk);
    offset += chunk.length;
    chunk.fillRange(0, chunk.length, 0);
  }
  chunks.clear();
  return out;
}

/// Platform-native file descriptor/handle operations, bounded regular-file
/// reads, private stream copies, and atomic file replacement.
abstract final class NativeFileHandles {
  /// Win32 `CreateFileW` share mode (`0`: exclusive, no read/write/delete).
  static const int win32ExclusiveShareMode =
      Win32FileHandles.exclusiveShareMode;

  /// Win32 `CreateFileW` creation disposition (`CREATE_NEW = 1`).
  static const int win32ExclusiveCreateDisposition =
      Win32FileHandles.exclusiveCreateDisposition;

  /// Win32 `CreateFileW` flags (`FILE_ATTRIBUTE_NORMAL |
  /// FILE_FLAG_OPEN_REPARSE_POINT`).
  static const int win32ExclusiveCreateFlags =
      Win32FileHandles.exclusiveCreateFlags;

  /// Win32 `CreateFileW` read access (`GENERIC_READ`).
  static const int win32ReadDesiredAccess = Win32FileHandles.readDesiredAccess;

  /// Win32 `CreateFileW` read share mode (`FILE_SHARE_READ | FILE_SHARE_DELETE`).
  static const int win32ReadShareMode = Win32FileHandles.readShareMode;

  /// Win32 `CreateFileW` read creation disposition (`OPEN_EXISTING`).
  static const int win32ReadCreateDisposition =
      Win32FileHandles.readCreateDisposition;

  /// Win32 `CreateFileW` read flags (`FILE_FLAG_OPEN_REPARSE_POINT`).
  static const int win32ReadCreateFlags = Win32FileHandles.readCreateFlags;

  /// Win32 `GetFileType` constant for disk files (`FILE_TYPE_DISK`).
  static const int win32FileTypeDisk = Win32FileHandles.fileTypeDisk;

  /// Win32 `BY_HANDLE_FILE_INFORMATION.dwFileAttributes` flags rejected on
  /// regular file reads (`DIRECTORY | REPARSE_POINT | DEVICE`).
  static const int win32BlockedFileAttributes =
      Win32FileHandles.blockedFileAttributes;

  /// Returns the libc `errno` accessor symbol for the target POSIX platform.
  static String posixErrnoSymbolForPlatform({
    required bool isApple,
    required bool isAndroid,
  }) => PosixFileHandles.errnoSymbolForPlatform(
    isApple: isApple,
    isAndroid: isAndroid,
  );

  /// Returns `'lseek64'` on 32-bit Android/Linux ABIs where libc `lseek` takes
  /// a 32-bit `off_t`, and `'lseek'` on Darwin and 64-bit POSIX ABIs.
  static String posixLseekSymbolForAbi(ffi.Abi abi) =>
      PosixFileHandles.lseekSymbolForAbi(abi);

  /// Returns `O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC` for [abi].
  static int posixReadOnlyNoFollowFlagsForAbi(ffi.Abi abi) =>
      PosixFileHandles.readOnlyNoFollowFlagsForAbi(abi);

  static Future<ExclusivePrivateFileWriter> openExclusivePrivateFile(
    String path,
  ) => Platform.isWindows
      ? Win32FileHandles.openExclusivePrivateFile(path)
      : PosixFileHandles.openExclusivePrivateFile(path);

  static Future<void> replaceAtomically(File tempFile, File target) =>
      Platform.isWindows
      ? Win32FileHandles.replaceAtomically(tempFile, target)
      : tempFile.rename(target.path);

  static Future<RegularFileReader> openRegularFileReadOnly(File file) =>
      Platform.isWindows
      ? Win32FileHandles.openRegularFileReadOnly(file)
      : PosixFileHandles.openRegularFileReadOnly(file);

  static void setPrivatePermissions(String path, {bool isDirectory = false}) {
    if (Platform.isWindows) return;
    PosixFileHandles.setPrivatePermissions(path, isDirectory: isDirectory);
  }

  /// Reads a regular non-symlink file from a single verified
  /// [RegularFileReader] handle in the reusable background [IoWorker] isolate,
  /// enforcing [maxBytes] both before reading and per chunk so at most
  /// `maxBytes + 1` bytes can ever be read or buffered.
  static Future<Uint8List> readBoundedRegularFile(
    File file, {
    required int maxBytes,
  }) => IoWorker.instance.readBoundedRegularFile(file.path, maxBytes: maxBytes);

  /// Streams [source] to [destination] in the reusable background [IoWorker]
  /// isolate using a single verified `O_NOFOLLOW | O_NONBLOCK` read handle and
  /// an exclusive `0600` writer, zeroizing each chunk buffer before releasing it.
  static Future<void> copyRegularFilePrivate(File source, File destination) =>
      IoWorker.instance.copyRegularFilePrivate(source.path, destination.path);

  /// In-isolate implementation of bounded regular-file read used by [IoWorker].
  static Future<Uint8List> readBoundedRegularFileLocal(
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

  /// In-isolate implementation of private streaming copy used by [IoWorker].
  static Future<void> copyRegularFilePrivateLocal(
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
}
