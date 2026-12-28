import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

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

typedef _Win32CreateFileWNative =
    ffi.IntPtr Function(
      ffi.Pointer<ffi.Uint16> lpFileName,
      ffi.Uint32 dwDesiredAccess,
      ffi.Uint32 dwShareMode,
      ffi.Pointer<ffi.Void> lpSecurityAttributes,
      ffi.Uint32 dwCreationDisposition,
      ffi.Uint32 dwFlagsAndAttributes,
      ffi.IntPtr hTemplateFile,
    );
typedef _Win32CreateFileWDart =
    int Function(
      ffi.Pointer<ffi.Uint16> lpFileName,
      int dwDesiredAccess,
      int dwShareMode,
      ffi.Pointer<ffi.Void> lpSecurityAttributes,
      int dwCreationDisposition,
      int dwFlagsAndAttributes,
      int hTemplateFile,
    );

typedef _Win32WriteFileNative =
    ffi.Int32 Function(
      ffi.IntPtr hFile,
      ffi.Pointer<ffi.Uint8> lpBuffer,
      ffi.Uint32 nNumberOfBytesToWrite,
      ffi.Pointer<ffi.Uint32> lpNumberOfBytesWritten,
      ffi.Pointer<ffi.Void> lpOverlapped,
    );
typedef _Win32WriteFileDart =
    int Function(
      int hFile,
      ffi.Pointer<ffi.Uint8> lpBuffer,
      int nNumberOfBytesToWrite,
      ffi.Pointer<ffi.Uint32> lpNumberOfBytesWritten,
      ffi.Pointer<ffi.Void> lpOverlapped,
    );

typedef _Win32FlushFileBuffersNative = ffi.Int32 Function(ffi.IntPtr hFile);
typedef _Win32FlushFileBuffersDart = int Function(int hFile);

typedef _Win32CloseHandleNative = ffi.Int32 Function(ffi.IntPtr hObject);
typedef _Win32CloseHandleDart = int Function(int hObject);

typedef _Win32ReadFileNative =
    ffi.Int32 Function(
      ffi.IntPtr hFile,
      ffi.Pointer<ffi.Uint8> lpBuffer,
      ffi.Uint32 nNumberOfBytesToRead,
      ffi.Pointer<ffi.Uint32> lpNumberOfBytesRead,
      ffi.Pointer<ffi.Void> lpOverlapped,
    );
typedef _Win32ReadFileDart =
    int Function(
      int hFile,
      ffi.Pointer<ffi.Uint8> lpBuffer,
      int nNumberOfBytesToRead,
      ffi.Pointer<ffi.Uint32> lpNumberOfBytesRead,
      ffi.Pointer<ffi.Void> lpOverlapped,
    );

typedef _Win32GetFileTypeNative = ffi.Uint32 Function(ffi.IntPtr hFile);
typedef _Win32GetFileTypeDart = int Function(int hFile);

typedef _Win32GetFileInformationByHandleNative =
    ffi.Int32 Function(
      ffi.IntPtr hFile,
      ffi.Pointer<ffi.Void> lpFileInformation,
    );
typedef _Win32GetFileInformationByHandleDart =
    int Function(int hFile, ffi.Pointer<ffi.Void> lpFileInformation);

typedef _Win32GetFileSizeExNative =
    ffi.Int32 Function(ffi.IntPtr hFile, ffi.Pointer<ffi.Int64> lpFileSize);
typedef _Win32GetFileSizeExDart =
    int Function(int hFile, ffi.Pointer<ffi.Int64> lpFileSize);

typedef _Win32SetFilePointerExNative =
    ffi.Int32 Function(
      ffi.IntPtr hFile,
      ffi.Int64 liDistanceToMove,
      ffi.Pointer<ffi.Int64> lpNewFilePointer,
      ffi.Uint32 dwMoveMethod,
    );
typedef _Win32SetFilePointerExDart =
    int Function(
      int hFile,
      int liDistanceToMove,
      ffi.Pointer<ffi.Int64> lpNewFilePointer,
      int dwMoveMethod,
    );

typedef _Win32GetLastErrorNative = ffi.Uint32 Function();
typedef _Win32GetLastErrorDart = int Function();

void _zeroizeChunks(List<Uint8List> chunks) {
  for (final chunk in chunks) {
    chunk.fillRange(0, chunk.length, 0);
  }
  chunks.clear();
}

Uint8List _consolidateChunksAndZeroize(List<Uint8List> chunks, int total) {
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

typedef _PosixChmodNative =
    ffi.Int32 Function(ffi.Pointer<ffi.Int8> path, ffi.Uint32 mode);
typedef _PosixChmodDart = int Function(ffi.Pointer<ffi.Int8> path, int mode);

typedef _PosixOpenNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Int8> path,
      ffi.Int32 oflag,
      ffi.VarArgs<(ffi.Uint32,)>,
    );
typedef _PosixOpenDart =
    int Function(ffi.Pointer<ffi.Int8> path, int oflag, int mode);

typedef _PosixCloseNative = ffi.Int32 Function(ffi.Int32 fd);
typedef _PosixCloseDart = int Function(int fd);

typedef _PosixWriteNative =
    ffi.IntPtr Function(
      ffi.Int32 fd,
      ffi.Pointer<ffi.Uint8> buf,
      ffi.Size count,
    );
typedef _PosixWriteDart =
    int Function(int fd, ffi.Pointer<ffi.Uint8> buf, int count);

typedef _PosixFsyncNative = ffi.Int32 Function(ffi.Int32 fd);
typedef _PosixFsyncDart = int Function(int fd);

typedef _PosixReadNative =
    ffi.IntPtr Function(
      ffi.Int32 fd,
      ffi.Pointer<ffi.Uint8> buf,
      ffi.Size count,
    );
typedef _PosixReadDart =
    int Function(int fd, ffi.Pointer<ffi.Uint8> buf, int count);

typedef _PosixLseekNative =
    ffi.Int64 Function(ffi.Int32 fd, ffi.Int64 offset, ffi.Int32 whence);
typedef _PosixLseek32Native =
    ffi.Int32 Function(ffi.Int32 fd, ffi.Int32 offset, ffi.Int32 whence);
typedef _PosixLseek32Dart = int Function(int fd, int offset, int whence);
typedef _PosixLseekDart = int Function(int fd, int offset, int whence);

typedef _PosixErrnoNative = ffi.Pointer<ffi.Int32> Function();
typedef _PosixErrnoDart = ffi.Pointer<ffi.Int32> Function();

/// TOCTOU-free file writer bound directly to an exclusive POSIX `O_CREAT |
/// O_EXCL | O_NOFOLLOW` file descriptor (`0600`) or a Win32 `CREATE_NEW |
/// FILE_FLAG_OPEN_REPARSE_POINT` handle (share mode `0`) so decrypted bytes
/// are written to the verified file object without closing and reopening by
/// path.
final class ExclusivePrivateFileWriter {
  ExclusivePrivateFileWriter._posix(
    this._fd,
    this._writeFn,
    this._fsyncFn,
    this._closeFn,
    this._errnoFn, {
    required this.path,
  }) : _win32Handle = -1,
       _win32WriteFn = null,
       _win32FlushFn = null,
       _win32CloseFn = null,
       _win32GetLastErrorFn = null;

  ExclusivePrivateFileWriter._win32(
    this._win32Handle,
    this._win32WriteFn,
    this._win32FlushFn,
    this._win32CloseFn,
    this._win32GetLastErrorFn, {
    required this.path,
  }) : _fd = -1,
       _writeFn = null,
       _fsyncFn = null,
       _closeFn = null,
       _errnoFn = null;

  static const int _maxNativeChunkBytes = 256 * 1024;
  static const int _eintr = 4;

  final String path;
  int _fd;
  final _PosixWriteDart? _writeFn;
  final _PosixFsyncDart? _fsyncFn;
  final _PosixCloseDart? _closeFn;
  final _PosixErrnoDart? _errnoFn;
  int _win32Handle;
  final _Win32WriteFileDart? _win32WriteFn;
  final _Win32FlushFileBuffersDart? _win32FlushFn;
  final _Win32CloseHandleDart? _win32CloseFn;
  final _Win32GetLastErrorDart? _win32GetLastErrorFn;

  Future<void> writeFrom(Uint8List bytes) async {
    if (bytes.isEmpty) return;
    final win32WriteFn = _win32WriteFn;
    if (win32WriteFn != null) {
      if (_win32Handle == -1 || _win32Handle == 0) {
        throw FileSystemException('Private file writer is closed.', path);
      }
      final chunkSize = bytes.length < _maxNativeChunkBytes
          ? bytes.length
          : _maxNativeChunkBytes;
      final nativeBuf = pkg_ffi.calloc<ffi.Uint8>(chunkSize);
      final nativeView = nativeBuf.asTypedList(chunkSize);
      ffi.Pointer<ffi.Uint32>? writtenPtr;
      try {
        writtenPtr = pkg_ffi.calloc<ffi.Uint32>(1);
        var sourceOffset = 0;
        while (sourceOffset < bytes.length) {
          final remaining = bytes.length - sourceOffset;
          final batchLen = remaining < chunkSize ? remaining : chunkSize;
          nativeView.setRange(0, batchLen, bytes, sourceOffset);
          var writtenInBatch = 0;
          while (writtenInBatch < batchLen) {
            writtenPtr.value = 0;
            final ptr = ffi.Pointer<ffi.Uint8>.fromAddress(
              nativeBuf.address + writtenInBatch,
            );
            final ok = win32WriteFn(
              _win32Handle,
              ptr,
              batchLen - writtenInBatch,
              writtenPtr,
              ffi.nullptr,
            );
            final written = writtenPtr.value;
            if (ok == 0 || written == 0) {
              final err = _win32GetLastErrorFn?.call() ?? -1;
              throw FileSystemException(
                'Failed to write private temp file (win32Error=$err).',
                path,
              );
            }
            writtenInBatch += written;
          }
          sourceOffset += batchLen;
        }
      } finally {
        nativeView.fillRange(0, chunkSize, 0);
        pkg_ffi.calloc.free(nativeBuf);
        if (writtenPtr != null) {
          writtenPtr.value = 0;
          pkg_ffi.calloc.free(writtenPtr);
        }
      }
      return;
    }
    if (_fd < 0 || _writeFn == null) {
      throw FileSystemException('Private file writer is closed.', path);
    }
    final chunkSize = bytes.length < _maxNativeChunkBytes
        ? bytes.length
        : _maxNativeChunkBytes;
    final nativeBuf = pkg_ffi.calloc<ffi.Uint8>(chunkSize);
    final nativeView = nativeBuf.asTypedList(chunkSize);
    try {
      var sourceOffset = 0;
      while (sourceOffset < bytes.length) {
        final remaining = bytes.length - sourceOffset;
        final batchLen = remaining < chunkSize ? remaining : chunkSize;
        nativeView.setRange(0, batchLen, bytes, sourceOffset);
        var writtenInBatch = 0;
        while (writtenInBatch < batchLen) {
          final ptr = ffi.Pointer<ffi.Uint8>.fromAddress(
            nativeBuf.address + writtenInBatch,
          );
          final n = _writeFn(_fd, ptr, batchLen - writtenInBatch);
          if (n > 0) {
            writtenInBatch += n;
          } else if (n < 0 && _errnoFn != null && _errnoFn().value == _eintr) {
            continue;
          } else {
            final err = _errnoFn != null ? _errnoFn().value : -1;
            throw FileSystemException(
              'Failed to write private temp file (errno=$err).',
              path,
            );
          }
        }
        sourceOffset += batchLen;
      }
    } finally {
      nativeView.fillRange(0, chunkSize, 0);
      pkg_ffi.calloc.free(nativeBuf);
    }
  }

  Future<void> flush() async {
    final win32FlushFn = _win32FlushFn;
    if (win32FlushFn != null) {
      if (_win32Handle == -1 || _win32Handle == 0) {
        throw FileSystemException('Private file writer is closed.', path);
      }
      if (win32FlushFn(_win32Handle) == 0) {
        final err = _win32GetLastErrorFn?.call() ?? -1;
        throw FileSystemException(
          'Failed to flush private temp file (win32Error=$err).',
          path,
        );
      }
      return;
    }
    if (_fd < 0 || _fsyncFn == null) {
      throw FileSystemException('Private file writer is closed.', path);
    }
    int rc;
    do {
      rc = _fsyncFn(_fd);
    } while (rc < 0 && _errnoFn != null && _errnoFn().value == _eintr);
    if (rc < 0) {
      final err = _errnoFn != null ? _errnoFn().value : -1;
      throw FileSystemException(
        'Failed to fsync private temp file (errno=$err).',
        path,
      );
    }
  }

  Future<void> close() async {
    if (_win32Handle != -1 && _win32Handle != 0) {
      final handle = _win32Handle;
      _win32Handle = -1;
      _win32CloseFn?.call(handle);
      return;
    }
    if (_fd >= 0) {
      final fd = _fd;
      _fd = -1;
      _closeFn?.call(fd);
    }
  }
}

/// TOCTOU-free read-only handle bound to a single POSIX
/// `open(O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)` regular-file
/// descriptor or a verified Win32 `CreateFileW(OPEN_EXISTING,
/// FILE_FLAG_OPEN_REPARSE_POINT)` disk regular-file handle.
final class RegularFileReader {
  RegularFileReader._posix(
    this._fd,
    this._readFn,
    this._lseekFn,
    this._closeFn,
    this._errnoFn, {
    required this.path,
  }) : _win32Handle = -1,
       _win32ReadFn = null,
       _win32GetFileSizeExFn = null,
       _win32SetFilePointerExFn = null,
       _win32CloseFn = null,
       _win32GetLastErrorFn = null;

  RegularFileReader._win32(
    this._win32Handle,
    this._win32ReadFn,
    this._win32GetFileSizeExFn,
    this._win32SetFilePointerExFn,
    this._win32CloseFn,
    this._win32GetLastErrorFn, {
    required this.path,
  }) : _fd = -1,
       _readFn = null,
       _lseekFn = null,
       _closeFn = null,
       _errnoFn = null;

  static const int _maxNativeChunkBytes = 256 * 1024;
  static const int _eintr = 4;
  static const int _seekSet = 0;
  static const int _seekCur = 1;
  static const int _seekEnd = 2;

  final String path;
  int _fd;
  final _PosixReadDart? _readFn;
  final _PosixLseekDart? _lseekFn;
  final _PosixCloseDart? _closeFn;
  final _PosixErrnoDart? _errnoFn;
  int _win32Handle;
  final _Win32ReadFileDart? _win32ReadFn;
  final _Win32GetFileSizeExDart? _win32GetFileSizeExFn;
  final _Win32SetFilePointerExDart? _win32SetFilePointerExFn;
  final _Win32CloseHandleDart? _win32CloseFn;
  final _Win32GetLastErrorDart? _win32GetLastErrorFn;

  Future<int> length() async {
    final getFileSizeExFn = _win32GetFileSizeExFn;
    if (getFileSizeExFn != null) {
      if (_win32Handle == -1 || _win32Handle == 0) {
        throw FileSystemException('Regular file reader is closed.', path);
      }
      final sizePtr = pkg_ffi.calloc<ffi.Int64>(1);
      try {
        if (getFileSizeExFn(_win32Handle, sizePtr) == 0) {
          final err = _win32GetLastErrorFn?.call() ?? -1;
          throw FileSystemException(
            'Failed to query regular file length (win32Error=$err).',
            path,
          );
        }
        final size = sizePtr.value;
        if (size < 0) {
          throw FileSystemException('Invalid negative file length.', path);
        }
        return size;
      } finally {
        sizePtr.value = 0;
        pkg_ffi.calloc.free(sizePtr);
      }
    }
    if (_fd < 0 || _lseekFn == null) {
      throw FileSystemException('Regular file reader is closed.', path);
    }
    final current = _lseekFn(_fd, 0, _seekCur);
    if (current < 0) {
      throw FileSystemException('Failed to query file offset.', path);
    }
    final end = _lseekFn(_fd, 0, _seekEnd);
    if (end < 0) {
      throw FileSystemException('Failed to query file length.', path);
    }
    if (_lseekFn(_fd, current, _seekSet) < 0) {
      throw FileSystemException('Failed to restore file offset.', path);
    }
    return end;
  }

  Future<void> setPosition(int position) async {
    final setFilePointerExFn = _win32SetFilePointerExFn;
    if (setFilePointerExFn != null) {
      if (_win32Handle == -1 || _win32Handle == 0) {
        throw FileSystemException('Regular file reader is closed.', path);
      }
      if (position < 0 ||
          setFilePointerExFn(_win32Handle, position, ffi.nullptr, 0) == 0) {
        final err = _win32GetLastErrorFn?.call() ?? -1;
        throw FileSystemException(
          'Failed to seek regular file (win32Error=$err).',
          path,
        );
      }
      return;
    }
    if (_fd < 0 || _lseekFn == null) {
      throw FileSystemException('Regular file reader is closed.', path);
    }
    if (position < 0 || _lseekFn(_fd, position, _seekSet) < 0) {
      throw FileSystemException('Failed to seek regular file.', path);
    }
  }

  Future<Uint8List> read(int count) async {
    if (count <= 0) return Uint8List(0);
    final win32ReadFn = _win32ReadFn;
    if (win32ReadFn != null) {
      if (_win32Handle == -1 || _win32Handle == 0) {
        throw FileSystemException('Regular file reader is closed.', path);
      }
      final chunkSize = count < _maxNativeChunkBytes
          ? count
          : _maxNativeChunkBytes;
      final nativeBuf = pkg_ffi.calloc<ffi.Uint8>(chunkSize);
      final nativeView = nativeBuf.asTypedList(chunkSize);
      ffi.Pointer<ffi.Uint32>? readPtr;
      final chunks = <Uint8List>[];
      var total = 0;
      try {
        readPtr = pkg_ffi.calloc<ffi.Uint32>(1);
        while (total < count) {
          final remaining = count - total;
          final batch = remaining < chunkSize ? remaining : chunkSize;
          readPtr.value = 0;
          final ok = win32ReadFn(
            _win32Handle,
            nativeBuf,
            batch,
            readPtr,
            ffi.nullptr,
          );
          if (ok == 0) {
            final err = _win32GetLastErrorFn?.call() ?? -1;
            throw FileSystemException(
              'Failed to read regular file (win32Error=$err).',
              path,
            );
          }
          final n = readPtr.value;
          if (n == 0) break;
          if (n > batch) {
            throw FileSystemException(
              'Win32 ReadFile returned invalid byte count ($n > $batch).',
              path,
            );
          }
          final chunk = Uint8List(n)..setRange(0, n, nativeView);
          chunks.add(chunk);
          total += n;
        }
        return _consolidateChunksAndZeroize(chunks, total);
      } catch (_) {
        _zeroizeChunks(chunks);
        rethrow;
      } finally {
        nativeView.fillRange(0, chunkSize, 0);
        pkg_ffi.calloc.free(nativeBuf);
        if (readPtr != null) {
          readPtr.value = 0;
          pkg_ffi.calloc.free(readPtr);
        }
      }
    }
    if (_fd < 0 || _readFn == null) {
      throw FileSystemException('Regular file reader is closed.', path);
    }
    final chunkSize = count < _maxNativeChunkBytes
        ? count
        : _maxNativeChunkBytes;
    final nativeBuf = pkg_ffi.calloc<ffi.Uint8>(chunkSize);
    final nativeView = nativeBuf.asTypedList(chunkSize);
    final chunks = <Uint8List>[];
    var total = 0;
    try {
      while (total < count) {
        final remaining = count - total;
        final batch = remaining < chunkSize ? remaining : chunkSize;
        int n;
        do {
          n = _readFn(_fd, nativeBuf, batch);
        } while (n < 0 && _errnoFn != null && _errnoFn().value == _eintr);
        if (n == 0) break;
        if (n < 0) {
          final err = _errnoFn != null ? _errnoFn().value : -1;
          throw FileSystemException(
            'Failed to read regular file (errno=$err).',
            path,
          );
        }
        final chunk = Uint8List(n)..setRange(0, n, nativeView);
        chunks.add(chunk);
        total += n;
      }
      return _consolidateChunksAndZeroize(chunks, total);
    } catch (_) {
      _zeroizeChunks(chunks);
      rethrow;
    } finally {
      nativeView.fillRange(0, chunkSize, 0);
      pkg_ffi.calloc.free(nativeBuf);
    }
  }

  Future<void> close() async {
    if (_win32Handle != -1 && _win32Handle != 0) {
      final handle = _win32Handle;
      _win32Handle = -1;
      _win32CloseFn?.call(handle);
      return;
    }
    if (_fd >= 0) {
      final fd = _fd;
      _fd = -1;
      _closeFn?.call(fd);
    }
  }
}

enum BoundedReadErrorKind { notFound, notRegularFile, tooLarge }

/// Typed failure thrown by [AtomicFileIo.readBoundedRegularFile] when a file
/// is missing, is a symlink/non-regular file, or exceeds `maxBytes`.
class BoundedFileReadException implements Exception {
  const BoundedFileReadException(this.kind, this.message);

  final BoundedReadErrorKind kind;
  final String message;

  @override
  String toString() => 'BoundedFileReadException($kind): $message';
}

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
  static const int _win32GenericWrite = 0x40000000;
  static const int _win32FileAttributeNormal = 0x00000080;
  static const int _win32FileFlagOpenReparsePoint = 0x00200000;

  /// Win32 `CreateFileW` share mode (`0`: exclusive, no read/write/delete).
  static const int win32ExclusiveShareMode = 0;

  /// Win32 `CreateFileW` creation disposition (`CREATE_NEW = 1`).
  static const int win32ExclusiveCreateDisposition = 1;

  /// Win32 `CreateFileW` flags (`FILE_ATTRIBUTE_NORMAL |
  /// FILE_FLAG_OPEN_REPARSE_POINT`).
  static const int win32ExclusiveCreateFlags =
      _win32FileAttributeNormal | _win32FileFlagOpenReparsePoint;

  /// Win32 `CreateFileW` read access (`GENERIC_READ`).
  static const int win32ReadDesiredAccess = 0x80000000;

  /// Win32 `CreateFileW` read share mode (`FILE_SHARE_READ | FILE_SHARE_DELETE`).
  static const int win32ReadShareMode = 0x00000005;

  /// Win32 `CreateFileW` read creation disposition (`OPEN_EXISTING`).
  static const int win32ReadCreateDisposition = 3;

  /// Win32 `CreateFileW` read flags (`FILE_FLAG_OPEN_REPARSE_POINT`).
  static const int win32ReadCreateFlags = _win32FileFlagOpenReparsePoint;

  /// Win32 `GetFileType` constant for disk files (`FILE_TYPE_DISK`).
  static const int win32FileTypeDisk = 0x0001;

  /// Win32 `BY_HANDLE_FILE_INFORMATION.dwFileAttributes` flags rejected on
  /// regular file reads (`DIRECTORY | REPARSE_POINT | DEVICE`).
  static const int win32BlockedFileAttributes =
      0x00000010 | 0x00000400 | 0x00000040;

  static _MoveFileExWDart? _moveFileExW;
  static bool _moveFileResolved = false;

  static _Win32CreateFileWDart? _win32CreateFileW;
  static _Win32WriteFileDart? _win32WriteFile;
  static _Win32FlushFileBuffersDart? _win32FlushFileBuffers;
  static _Win32CloseHandleDart? _win32CloseHandle;
  static _Win32GetLastErrorDart? _win32GetLastError;
  static bool _win32ExclusiveIoResolved = false;

  static _Win32CreateFileWDart? _win32ReadCreateFileW;
  static _Win32ReadFileDart? _win32ReadFile;
  static _Win32GetFileTypeDart? _win32GetFileType;
  static _Win32GetFileInformationByHandleDart? _win32GetFileInfo;
  static _Win32GetFileSizeExDart? _win32GetFileSizeEx;
  static _Win32SetFilePointerExDart? _win32SetFilePointerEx;
  static _Win32CloseHandleDart? _win32ReadCloseHandle;
  static _Win32GetLastErrorDart? _win32ReadGetLastError;
  static bool _win32ReadIoResolved = false;

  static _PosixChmodDart? _posixChmod;
  static bool _chmodResolved = false;

  static _PosixOpenDart? _posixOpen;
  static _PosixCloseDart? _posixClose;
  static _PosixWriteDart? _posixWrite;
  static _PosixReadDart? _posixRead;
  static _PosixLseekDart? _posixLseek;
  static _PosixFsyncDart? _posixFsync;
  static _PosixErrnoDart? _posixErrno;
  static bool _openResolved = false;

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

  static (
    _Win32CreateFileWDart?,
    _Win32WriteFileDart?,
    _Win32FlushFileBuffersDart?,
    _Win32CloseHandleDart?,
    _Win32GetLastErrorDart?,
  ) _resolveWin32ExclusiveIo() {
    if (_win32ExclusiveIoResolved) {
      return (
        _win32CreateFileW,
        _win32WriteFile,
        _win32FlushFileBuffers,
        _win32CloseHandle,
        _win32GetLastError,
      );
    }
    _win32ExclusiveIoResolved = true;
    if (!Platform.isWindows) return (null, null, null, null, null);
    try {
      final kernel32 = ffi.DynamicLibrary.open('kernel32.dll');
      _win32CreateFileW = kernel32
          .lookupFunction<_Win32CreateFileWNative, _Win32CreateFileWDart>(
            'CreateFileW',
          );
      _win32WriteFile = kernel32
          .lookupFunction<_Win32WriteFileNative, _Win32WriteFileDart>(
            'WriteFile',
          );
      _win32FlushFileBuffers = kernel32
          .lookupFunction<
            _Win32FlushFileBuffersNative,
            _Win32FlushFileBuffersDart
          >('FlushFileBuffers');
      _win32CloseHandle = kernel32
          .lookupFunction<_Win32CloseHandleNative, _Win32CloseHandleDart>(
            'CloseHandle',
          );
      try {
        _win32GetLastError = kernel32
            .lookupFunction<_Win32GetLastErrorNative, _Win32GetLastErrorDart>(
              'GetLastError',
            );
      } catch (_) {
        _win32GetLastError = null;
      }
    } catch (_) {
      _win32CreateFileW = null;
      _win32WriteFile = null;
      _win32FlushFileBuffers = null;
      _win32CloseHandle = null;
      _win32GetLastError = null;
    }
    return (
      _win32CreateFileW,
      _win32WriteFile,
      _win32FlushFileBuffers,
      _win32CloseHandle,
      _win32GetLastError,
    );
  }

  static int _openExclusiveWin32Handle(String path) {
    final (createFn, _, _, closeFn, getLastErrorFn) =
        _resolveWin32ExclusiveIo();
    if (createFn == null || closeFn == null) {
      throw FileSystemException(
        'Win32 CreateFileW/CloseHandle unavailable for private temp file creation.',
        path,
      );
    }
    final pathPtr = _toUtf16(path);
    try {
      final handle = createFn(
        pathPtr,
        _win32GenericWrite,
        win32ExclusiveShareMode,
        ffi.nullptr,
        win32ExclusiveCreateDisposition,
        win32ExclusiveCreateFlags,
        0,
      );
      if (handle == -1 || handle == 0) {
        final err = getLastErrorFn?.call() ?? -1;
        throw FileSystemException(
          'Refusing to create non-exclusive or reparse-point private temp file (win32Error=$err).',
          path,
        );
      }
      return handle;
    } finally {
      pkg_ffi.calloc.free(pathPtr);
    }
  }

  static (
    _Win32CreateFileWDart?,
    _Win32ReadFileDart?,
    _Win32GetFileTypeDart?,
    _Win32GetFileInformationByHandleDart?,
    _Win32GetFileSizeExDart?,
    _Win32SetFilePointerExDart?,
    _Win32CloseHandleDart?,
    _Win32GetLastErrorDart?,
  ) _resolveWin32ReadIo() {
    if (_win32ReadIoResolved) {
      return (
        _win32ReadCreateFileW,
        _win32ReadFile,
        _win32GetFileType,
        _win32GetFileInfo,
        _win32GetFileSizeEx,
        _win32SetFilePointerEx,
        _win32ReadCloseHandle,
        _win32ReadGetLastError,
      );
    }
    _win32ReadIoResolved = true;
    if (!Platform.isWindows) {
      return (null, null, null, null, null, null, null, null);
    }
    try {
      final kernel32 = ffi.DynamicLibrary.open('kernel32.dll');
      _win32ReadCreateFileW = kernel32
          .lookupFunction<_Win32CreateFileWNative, _Win32CreateFileWDart>(
            'CreateFileW',
          );
      _win32ReadFile = kernel32
          .lookupFunction<_Win32ReadFileNative, _Win32ReadFileDart>('ReadFile');
      _win32GetFileType = kernel32
          .lookupFunction<_Win32GetFileTypeNative, _Win32GetFileTypeDart>(
            'GetFileType',
          );
      _win32GetFileInfo = kernel32
          .lookupFunction<
            _Win32GetFileInformationByHandleNative,
            _Win32GetFileInformationByHandleDart
          >('GetFileInformationByHandle');
      _win32GetFileSizeEx = kernel32
          .lookupFunction<_Win32GetFileSizeExNative, _Win32GetFileSizeExDart>(
            'GetFileSizeEx',
          );
      _win32SetFilePointerEx = kernel32
          .lookupFunction<
            _Win32SetFilePointerExNative,
            _Win32SetFilePointerExDart
          >('SetFilePointerEx');
      _win32ReadCloseHandle = kernel32
          .lookupFunction<_Win32CloseHandleNative, _Win32CloseHandleDart>(
            'CloseHandle',
          );
      try {
        _win32ReadGetLastError = kernel32
            .lookupFunction<_Win32GetLastErrorNative, _Win32GetLastErrorDart>(
              'GetLastError',
            );
      } catch (_) {
        _win32ReadGetLastError = null;
      }
    } catch (_) {
      _win32ReadCreateFileW = null;
      _win32ReadFile = null;
      _win32GetFileType = null;
      _win32GetFileInfo = null;
      _win32GetFileSizeEx = null;
      _win32SetFilePointerEx = null;
      _win32ReadCloseHandle = null;
      _win32ReadGetLastError = null;
    }
    return (
      _win32ReadCreateFileW,
      _win32ReadFile,
      _win32GetFileType,
      _win32GetFileInfo,
      _win32GetFileSizeEx,
      _win32SetFilePointerEx,
      _win32ReadCloseHandle,
      _win32ReadGetLastError,
    );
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

  /// Returns the libc `errno` accessor symbol for the target POSIX platform.
  static String posixErrnoSymbolForPlatform({
    required bool isApple,
    required bool isAndroid,
  }) => isApple ? '__error' : (isAndroid ? '__errno' : '__errno_location');

  /// Returns `'lseek64'` on 32-bit Android/Linux ABIs where libc `lseek` takes
  /// a 32-bit `off_t`, and `'lseek'` on Darwin and 64-bit POSIX ABIs.
  static String posixLseekSymbolForAbi(ffi.Abi abi) {
    switch (abi) {
      case ffi.Abi.androidArm:
      case ffi.Abi.androidIA32:
      case ffi.Abi.linuxArm:
      case ffi.Abi.linuxIA32:
        return 'lseek64';
      default:
        return 'lseek';
    }
  }

  static (
    _PosixOpenDart?,
    _PosixCloseDart?,
    _PosixWriteDart?,
    _PosixFsyncDart?,
    _PosixErrnoDart?,
  ) _resolvePosixIo() {
    if (_openResolved) {
      return (_posixOpen, _posixClose, _posixWrite, _posixFsync, _posixErrno);
    }
    _openResolved = true;
    if (Platform.isWindows) return (null, null, null, null, null);
    try {
      final libc = ffi.DynamicLibrary.process();
      _posixOpen = libc.lookupFunction<_PosixOpenNative, _PosixOpenDart>(
        'open',
      );
      _posixClose = libc.lookupFunction<_PosixCloseNative, _PosixCloseDart>(
        'close',
      );
      _posixWrite = libc.lookupFunction<_PosixWriteNative, _PosixWriteDart>(
        'write',
      );
      _posixRead = libc.lookupFunction<_PosixReadNative, _PosixReadDart>(
        'read',
      );
      final preferredLseek = posixLseekSymbolForAbi(ffi.Abi.current());
      try {
        _posixLseek = libc.lookupFunction<_PosixLseekNative, _PosixLseekDart>(
          preferredLseek,
        );
      } catch (_) {
        if (preferredLseek != 'lseek') {
          final lseek32 = libc
              .lookupFunction<_PosixLseek32Native, _PosixLseek32Dart>('lseek');
          _posixLseek = (fd, offset, whence) {
            if (offset < -0x80000000 || offset > 0x7FFFFFFF) {
              return -1;
            }
            return lseek32(fd, offset, whence);
          };
        } else {
          rethrow;
        }
      }
      _posixFsync = libc.lookupFunction<_PosixFsyncNative, _PosixFsyncDart>(
        'fsync',
      );
      final errnoSymbol = posixErrnoSymbolForPlatform(
        isApple: Platform.isMacOS || Platform.isIOS,
        isAndroid: Platform.isAndroid,
      );
      try {
        _posixErrno = libc.lookupFunction<_PosixErrnoNative, _PosixErrnoDart>(
          errnoSymbol,
        );
      } catch (_) {
        _posixErrno = null;
      }
    } catch (_) {
      _posixOpen = null;
      _posixClose = null;
      _posixWrite = null;
      _posixRead = null;
      _posixLseek = null;
      _posixFsync = null;
      _posixErrno = null;
    }
    return (_posixOpen, _posixClose, _posixWrite, _posixFsync, _posixErrno);
  }

  static int _posixExclusiveCreateFlagsForAbi(ffi.Abi abi) {
    switch (abi) {
      case ffi.Abi.macosArm64:
      case ffi.Abi.macosX64:
      case ffi.Abi.iosArm64:
      case ffi.Abi.iosX64:
      case ffi.Abi.iosArm:
        return 0x0001 | 0x0200 | 0x0800 | 0x0100 | 0x01000000;
      case ffi.Abi.linuxArm64:
      case ffi.Abi.linuxArm:
      case ffi.Abi.androidArm64:
      case ffi.Abi.androidArm:
        return 0x0001 | 0x0040 | 0x0080 | 0x8000 | 0x80000;
      default:
        return 0x0001 | 0x0040 | 0x0080 | 0x20000 | 0x80000;
    }
  }

  static int _openExclusivePosixFd(String path) {
    final (openFn, closeFn, _, _, errnoFn) = _resolvePosixIo();
    if (openFn == null || closeFn == null) {
      throw FileSystemException(
        'POSIX open/close unavailable for private temp file creation.',
        path,
      );
    }
    final flags = _posixExclusiveCreateFlagsForAbi(ffi.Abi.current());
    final ptr = path.toNativeUtf8().cast<ffi.Int8>();
    try {
      int fd;
      do {
        fd = openFn(ptr, flags, 0x180 /* 0600 */);
      } while (fd < 0 && errnoFn != null && errnoFn().value == 4 /* EINTR */);
      if (fd < 0) {
        throw FileSystemException(
          'Refusing to create non-exclusive or symlinked private temp file.',
          path,
        );
      }
      return fd;
    } finally {
      pkg_ffi.calloc.free(ptr);
    }
  }

  /// Atomically creates a new private regular file (`0600` on POSIX via
  /// `open(O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600)`, or on Windows via
  /// `CreateFileW(CREATE_NEW, shareMode=0, FILE_FLAG_OPEN_REPARSE_POINT)`) and
  /// immediately closes it. Prefer [openExclusivePrivateFile] when writing
  /// decrypted bytes.
  static void createExclusivePrivateFile(String path) {
    if (Platform.isWindows) {
      final (_, _, _, closeFn, _) = _resolveWin32ExclusiveIo();
      final handle = _openExclusiveWin32Handle(path);
      closeFn?.call(handle);
      return;
    }
    final (_, closeFn, _, _, _) = _resolvePosixIo();
    final fd = _openExclusivePosixFd(path);
    closeFn?.call(fd);
  }

  /// Atomically opens a new private regular file (`0600` on POSIX, or
  /// `CREATE_NEW` with exclusive share mode and `FILE_FLAG_OPEN_REPARSE_POINT`
  /// on Windows) and keeps the verified handle open for TOCTOU-free writing via
  /// [ExclusivePrivateFileWriter].
  static Future<ExclusivePrivateFileWriter> openExclusivePrivateFile(
    String path,
  ) async {
    if (Platform.isWindows) {
      final (_, writeFn, flushFn, closeFn, getLastErrorFn) =
          _resolveWin32ExclusiveIo();
      if (writeFn == null || flushFn == null || closeFn == null) {
        throw FileSystemException(
          'Win32 CreateFileW/WriteFile/FlushFileBuffers/CloseHandle unavailable for private temp file.',
          path,
        );
      }
      final handle = _openExclusiveWin32Handle(path);
      return ExclusivePrivateFileWriter._win32(
        handle,
        writeFn,
        flushFn,
        closeFn,
        getLastErrorFn,
        path: path,
      );
    }
    final (_, closeFn, writeFn, fsyncFn, errnoFn) = _resolvePosixIo();
    if (closeFn == null || writeFn == null || fsyncFn == null) {
      throw FileSystemException(
        'POSIX open/write/fsync/close unavailable for private temp file.',
        path,
      );
    }
    final fd = _openExclusivePosixFd(path);
    return ExclusivePrivateFileWriter._posix(
      fd,
      writeFn,
      fsyncFn,
      closeFn,
      errnoFn,
      path: path,
    );
  }

  static final RegExp _illegalExportChars = RegExp(
    r'[/\\:\x00-\x1F\x7F<>"|?*]',
  );
  static final RegExp _windowsReservedDevice = RegExp(
    r'^(?:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$',
    caseSensitive: false,
  );

  /// Cross-platform export filename sanitizer shared by `shareItems` and
  /// `VaultExternalDragExporter`:
  /// - Replaces `/`, `\`, `:`, control chars, and Windows illegal characters.
  /// - Strips leading dots and trailing dots/spaces.
  /// - Neutralizes Windows DOS reserved device names (`CON`, `NUL`, `COM1`..`9`,
  ///   `LPT1`..`9`, with or without extensions).
  /// - Caps total UTF-8 byte length to [maxUtf8Bytes] (preserving extension
  ///   when reasonable and never splitting multi-byte UTF-8 sequences).
  static String sanitizeExportFilename(
    String raw, {
    String fallback = 'item',
    int maxUtf8Bytes = 180,
  }) {
    var name = raw.replaceAll(_illegalExportChars, '_').trim();
    while (name.startsWith('.') || name.startsWith(' ')) {
      name = name.substring(1);
    }
    while (name.endsWith('.') || name.endsWith(' ')) {
      name = name.substring(0, name.length - 1);
    }
    if (name.isEmpty || name == '.' || name == '..') {
      name = fallback;
    }

    if (_utf8ByteLength(name) > maxUtf8Bytes && maxUtf8Bytes > 0) {
      final lastDot = name.lastIndexOf('.');
      final rawExt = lastDot > 0 ? name.substring(lastDot) : '';
      final extBytes = _utf8ByteLength(rawExt);
      final keepExt = rawExt.isNotEmpty && extBytes <= maxUtf8Bytes ~/ 2;
      final ext = keepExt ? rawExt : '';
      final stemBudget = maxUtf8Bytes - (keepExt ? extBytes : 0);
      final stemSource = keepExt ? name.substring(0, lastDot) : name;

      var truncatedStem = _truncateUtf8OnRuneBoundary(stemSource, stemBudget);
      while (truncatedStem.endsWith('.') || truncatedStem.endsWith(' ')) {
        truncatedStem = truncatedStem.substring(0, truncatedStem.length - 1);
      }
      name = truncatedStem.isEmpty ? fallback : '$truncatedStem$ext';
      while (name.startsWith('.') || name.startsWith(' ')) {
        name = name.substring(1);
      }
      while (name.endsWith('.') || name.endsWith(' ')) {
        name = name.substring(0, name.length - 1);
      }
      if (name.isEmpty || name == '.' || name == '..') {
        name = fallback;
      }
    }

    final firstDot = name.indexOf('.');
    final stemForReserved = (firstDot >= 0 ? name.substring(0, firstDot) : name)
        .trimRight();
    if (_windowsReservedDevice.hasMatch(stemForReserved)) {
      name = '_$name';
      if (maxUtf8Bytes > 0 && _utf8ByteLength(name) > maxUtf8Bytes) {
        final lastDot = name.lastIndexOf('.');
        final rawExt = lastDot > 0 ? name.substring(lastDot) : '';
        final extBytes = _utf8ByteLength(rawExt);
        final keepExt = rawExt.isNotEmpty && extBytes <= maxUtf8Bytes ~/ 2;
        final ext = keepExt ? rawExt : '';
        final stemBudget = maxUtf8Bytes - (keepExt ? extBytes : 0);
        final stemSource = keepExt ? name.substring(0, lastDot) : name;
        var reTruncatedStem = _truncateUtf8OnRuneBoundary(
          stemSource,
          stemBudget,
        );
        while (reTruncatedStem.endsWith('.') || reTruncatedStem.endsWith(' ')) {
          reTruncatedStem = reTruncatedStem.substring(
            0,
            reTruncatedStem.length - 1,
          );
        }
        name = reTruncatedStem.isEmpty ? fallback : '$reTruncatedStem$ext';
        while (name.endsWith('.') || name.endsWith(' ')) {
          name = name.substring(0, name.length - 1);
        }
        if (name.isEmpty || name == '.' || name == '..') {
          name = fallback;
        }
      }
    }
    return name;
  }

  static int _utf8ByteLengthForRune(int rune) {
    if (rune <= 0x7F) return 1;
    if (rune <= 0x7FF) return 2;
    if (rune <= 0xFFFF) return 3;
    return 4;
  }

  static int _utf8ByteLength(String value) {
    var bytes = 0;
    for (final rune in value.runes) {
      bytes += _utf8ByteLengthForRune(rune);
    }
    return bytes;
  }

  static String _truncateUtf8OnRuneBoundary(String value, int maxBytes) {
    if (maxBytes <= 0 || value.isEmpty) return '';
    final buf = StringBuffer();
    var used = 0;
    for (final rune in value.runes) {
      final chBytes = _utf8ByteLengthForRune(rune);
      if (used + chBytes > maxBytes) break;
      buf.writeCharCode(rune);
      used += chBytes;
    }
    return buf.toString();
  }

  /// Sanitizes [raw] and guarantees case-insensitive uniqueness within
  /// [usedNames] while reserving UTF-8 byte budget for ` (N)` and the file
  /// extension so long colliding names never loop infinitely under truncation.
  /// Pass a per-directory [nextSuffixByStem] map to keep large collision
  /// batches amortized `O(1)` per item instead of re-probing from `2`.
  static String uniqueSanitizedExportFilename(
    String raw,
    Set<String> usedNames, {
    String fallback = 'item',
    int maxUtf8Bytes = 180,
    Map<String, int>? nextSuffixByStem,
  }) {
    final clean = sanitizeExportFilename(
      raw,
      fallback: fallback,
      maxUtf8Bytes: maxUtf8Bytes,
    );
    final baseKey = clean.toLowerCase();
    if (usedNames.add(baseKey)) {
      return clean;
    }

    final dot = clean.lastIndexOf('.');
    final rawExt = (dot > 0 && dot < clean.length - 1)
        ? clean.substring(dot)
        : '';
    final extBytes = _utf8ByteLength(rawExt);
    final keepExt = rawExt.isNotEmpty && extBytes <= (maxUtf8Bytes ~/ 2);
    final ext = keepExt ? rawExt : '';
    final stem = keepExt ? clean.substring(0, dot) : clean;

    var suffix = nextSuffixByStem?[baseKey] ?? 2;
    while (true) {
      final tag = ' ($suffix)';
      final tagBytes = _utf8ByteLength(tag);
      final stemBudget = maxUtf8Bytes - tagBytes - (keepExt ? extBytes : 0);
      final String candidate;
      final String bucketKey;
      if (stemBudget >= 1) {
        var trimmedStem = _truncateUtf8OnRuneBoundary(stem, stemBudget);
        while (trimmedStem.endsWith('.') || trimmedStem.endsWith(' ')) {
          trimmedStem = trimmedStem.substring(0, trimmedStem.length - 1);
        }
        if (trimmedStem.isEmpty) {
          trimmedStem = _truncateUtf8OnRuneBoundary(fallback, stemBudget);
          while (trimmedStem.endsWith('.') || trimmedStem.endsWith(' ')) {
            trimmedStem = trimmedStem.substring(0, trimmedStem.length - 1);
          }
        }
        if (trimmedStem.isEmpty) {
          trimmedStem = 'i';
        }
        bucketKey =
            '$stemBudget\u0000${trimmedStem.toLowerCase()}\u0000${ext.toLowerCase()}';
        final bucketNext = nextSuffixByStem?[bucketKey];
        if (bucketNext != null && bucketNext > suffix) {
          suffix = bucketNext;
          continue;
        }
        candidate = '$trimmedStem$tag$ext';
      } else {
        bucketKey = '0\u0000$maxUtf8Bytes';
        final bucketNext = nextSuffixByStem?[bucketKey];
        if (bucketNext != null && bucketNext > suffix) {
          suffix = bucketNext;
          continue;
        }
        final itemFallback = 'item_$suffix';
        candidate = maxUtf8Bytes >= _utf8ByteLength(itemFallback)
            ? itemFallback
            : '$suffix';
      }
      if (usedNames.add(candidate.toLowerCase())) {
        if (nextSuffixByStem != null) {
          final nextVal = suffix + 1;
          final currentBase = nextSuffixByStem[baseKey] ?? 0;
          if (nextVal > currentBase) {
            nextSuffixByStem[baseKey] = nextVal;
          }
          final currentBucket = nextSuffixByStem[bucketKey] ?? 0;
          if (nextVal > currentBucket) {
            nextSuffixByStem[bucketKey] = nextVal;
          }
        }
        return candidate;
      }
      if (nextSuffixByStem != null) {
        final nextVal = suffix + 1;
        final currentBucket = nextSuffixByStem[bucketKey] ?? 0;
        if (nextVal > currentBucket) {
          nextSuffixByStem[bucketKey] = nextVal;
        }
      }
      suffix++;
    }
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

  /// Returns `O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC` for [abi].
  ///
  /// Linux/Android ARM & ARM64 define `O_NOFOLLOW` as octal `0100000` (`0x8000`);
  /// `0x10000` is `O_DIRECT` on ARM/ARM64.
  static int posixReadOnlyNoFollowFlagsForAbi(ffi.Abi abi) {
    switch (abi) {
      case ffi.Abi.macosArm64:
      case ffi.Abi.macosX64:
      case ffi.Abi.iosArm64:
      case ffi.Abi.iosX64:
      case ffi.Abi.iosArm:
        return 0x0000 | 0x0100 | 0x0004 | 0x01000000;
      case ffi.Abi.linuxArm64:
      case ffi.Abi.linuxArm:
      case ffi.Abi.androidArm64:
      case ffi.Abi.androidArm:
        return 0x0000 | 0x8000 | 0x0800 | 0x80000;
      default:
        return 0x0000 | 0x20000 | 0x0800 | 0x80000;
    }
  }

  /// Atomically opens [file] read-only without following symlinks or reparse
  /// points and verifies it is a regular disk file strictly on the opened
  /// descriptor/handle before returning:
  /// - POSIX: `open(O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)` plus
  ///   `lseek`/`read` regular-file verification.
  /// - Windows: `CreateFileW(GENERIC_READ, FILE_SHARE_READ, OPEN_EXISTING,
  ///   FILE_FLAG_OPEN_REPARSE_POINT)` plus `GetFileType(FILE_TYPE_DISK)` and
  ///   `GetFileInformationByHandle` rejecting directories, reparse points, and
  ///   devices. Fails closed if required OS symbols are unavailable.
  static Future<RegularFileReader> openRegularFileReadOnly(File file) async {
    if (Platform.isWindows) {
      final (
        createFn,
        readFn,
        getFileTypeFn,
        getFileInfoFn,
        getFileSizeExFn,
        setFilePointerExFn,
        closeFn,
        getLastErrorFn,
      ) = _resolveWin32ReadIo();
      if (createFn == null ||
          readFn == null ||
          getFileTypeFn == null ||
          getFileInfoFn == null ||
          getFileSizeExFn == null ||
          setFilePointerExFn == null ||
          closeFn == null) {
        throw BoundedFileReadException(
          BoundedReadErrorKind.notRegularFile,
          'Win32 safe regular-file read APIs unavailable: ${file.path}',
        );
      }
      final pathPtr = _toUtf16(file.path);
      final int handle;
      var openErr = -1;
      try {
        handle = createFn(
          pathPtr,
          win32ReadDesiredAccess,
          win32ReadShareMode,
          ffi.nullptr,
          win32ReadCreateDisposition,
          win32ReadCreateFlags,
          0,
        );
        if (handle == -1 || handle == 0) {
          openErr = getLastErrorFn?.call() ?? -1;
        }
      } finally {
        pkg_ffi.calloc.free(pathPtr);
      }
      if (handle == -1 || handle == 0) {
        if (openErr == 2 /* ERROR_FILE_NOT_FOUND */ ||
            openErr == 3 /* ERROR_PATH_NOT_FOUND */) {
          throw BoundedFileReadException(
            BoundedReadErrorKind.notFound,
            'File not found: ${file.path}',
          );
        }
        throw BoundedFileReadException(
          BoundedReadErrorKind.notRegularFile,
          'Refusing reparse point or non-regular file (win32Error=$openErr): ${file.path}',
        );
      }
      var transferOwnership = false;
      final infoPtr = pkg_ffi.calloc<ffi.Uint32>(13); // BY_HANDLE_FILE_INFORMATION (52B)
      try {
        if (getFileTypeFn(handle) != win32FileTypeDisk) {
          throw BoundedFileReadException(
            BoundedReadErrorKind.notRegularFile,
            'Refusing non-disk Win32 handle: ${file.path}',
          );
        }
        if (getFileInfoFn(handle, infoPtr.cast<ffi.Void>()) == 0) {
          final err = getLastErrorFn?.call() ?? -1;
          throw BoundedFileReadException(
            BoundedReadErrorKind.notRegularFile,
            'Failed to verify Win32 file handle (win32Error=$err): ${file.path}',
          );
        }
        if ((infoPtr.value & win32BlockedFileAttributes) != 0) {
          throw BoundedFileReadException(
            BoundedReadErrorKind.notRegularFile,
            'Refusing directory, reparse point, or device handle: ${file.path}',
          );
        }
        transferOwnership = true;
        return RegularFileReader._win32(
          handle,
          readFn,
          getFileSizeExFn,
          setFilePointerExFn,
          closeFn,
          getLastErrorFn,
          path: file.path,
        );
      } finally {
        infoPtr.asTypedList(13).fillRange(0, 13, 0);
        pkg_ffi.calloc.free(infoPtr);
        if (!transferOwnership) {
          closeFn(handle);
        }
      }
    }

    final (openFn, closeFn, _, _, errnoFn) = _resolvePosixIo();
    final readFn = _posixRead;
    final lseekFn = _posixLseek;
    if (openFn == null || closeFn == null || readFn == null || lseekFn == null) {
      throw BoundedFileReadException(
        BoundedReadErrorKind.notRegularFile,
        'POSIX safe regular-file read APIs unavailable: ${file.path}',
      );
    }
    final ptr = file.path.toNativeUtf8().cast<ffi.Int8>();
    int fd;
    var openErr = -1;
    try {
      final flags = posixReadOnlyNoFollowFlagsForAbi(ffi.Abi.current());
      do {
        fd = openFn(ptr, flags, 0);
      } while (fd < 0 && errnoFn != null && errnoFn().value == 4 /* EINTR */);
      if (fd < 0) {
        openErr = errnoFn != null ? errnoFn().value : -1;
      }
    } finally {
      pkg_ffi.calloc.free(ptr);
    }
    if (fd < 0) {
      if (openErr == 2 /* ENOENT */) {
        throw BoundedFileReadException(
          BoundedReadErrorKind.notFound,
          'File not found: ${file.path}',
        );
      }
      throw BoundedFileReadException(
        BoundedReadErrorKind.notRegularFile,
        'Refusing symlink or non-regular file (errno=$openErr): ${file.path}',
      );
    }
    var transferOwnership = false;
    final probeBuf = pkg_ffi.calloc<ffi.Uint8>(1);
    try {
      final endOffset = lseekFn(fd, 0, 2 /* SEEK_END */);
      if (endOffset < 0) {
        throw BoundedFileReadException(
          BoundedReadErrorKind.notRegularFile,
          'Refusing non-seekable file: ${file.path}',
        );
      }
      if (lseekFn(fd, 0, 0 /* SEEK_SET */) < 0) {
        throw BoundedFileReadException(
          BoundedReadErrorKind.notRegularFile,
          'Failed to rewind file descriptor: ${file.path}',
        );
      }
      int probed;
      do {
        probed = readFn(fd, probeBuf, 1);
      } while (probed < 0 &&
          errnoFn != null &&
          errnoFn().value == 4 /* EINTR */);
      if (probed < 0) {
        final err = errnoFn != null ? errnoFn().value : -1;
        throw BoundedFileReadException(
          BoundedReadErrorKind.notRegularFile,
          'Refusing directory or unreadable special file (errno=$err): ${file.path}',
        );
      }
      if (probed > 0 && lseekFn(fd, 0, 0 /* SEEK_SET */) < 0) {
        throw BoundedFileReadException(
          BoundedReadErrorKind.notRegularFile,
          'Failed to reset file descriptor after probe: ${file.path}',
        );
      }
      transferOwnership = true;
      return RegularFileReader._posix(
        fd,
        readFn,
        lseekFn,
        closeFn,
        errnoFn,
        path: file.path,
      );
    } finally {
      probeBuf.value = 0;
      pkg_ffi.calloc.free(probeBuf);
      if (!transferOwnership) {
        closeFn(fd);
      }
    }
  }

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
        return _consolidateChunksAndZeroize(chunks, total);
      } catch (_) {
        _zeroizeChunks(chunks);
        rethrow;
      }
    } finally {
      await reader.close();
    }
  }

  /// Streams [source] to [destination] in a background isolate using a single
  /// verified `O_NOFOLLOW | O_NONBLOCK` read handle and an exclusive `0600`
  /// writer, zeroizing each chunk buffer before releasing it.
  static Future<void> copyRegularFilePrivate(
    File source,
    File destination,
  ) {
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
