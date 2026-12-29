import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart' as pkg_ffi;

typedef _MoveFileExWNative = ffi.Int32 Function(
  ffi.Pointer<ffi.Uint16> lpExistingFileName,
  ffi.Pointer<ffi.Uint16> lpNewFileName,
  ffi.Uint32 dwFlags,
);
typedef _MoveFileExWDart = int Function(
  ffi.Pointer<ffi.Uint16> lpExistingFileName,
  ffi.Pointer<ffi.Uint16> lpNewFileName,
  int dwFlags,
);

typedef _Win32CreateFileWNative = ffi.IntPtr Function(
  ffi.Pointer<ffi.Uint16> lpFileName,
  ffi.Uint32 dwDesiredAccess,
  ffi.Uint32 dwShareMode,
  ffi.Pointer<ffi.Void> lpSecurityAttributes,
  ffi.Uint32 dwCreationDisposition,
  ffi.Uint32 dwFlagsAndAttributes,
  ffi.IntPtr hTemplateFile,
);
typedef _Win32CreateFileWDart = int Function(
  ffi.Pointer<ffi.Uint16> lpFileName,
  int dwDesiredAccess,
  int dwShareMode,
  ffi.Pointer<ffi.Void> lpSecurityAttributes,
  int dwCreationDisposition,
  int dwFlagsAndAttributes,
  int hTemplateFile,
);

typedef _Win32WriteFileNative = ffi.Int32 Function(
  ffi.IntPtr hFile,
  ffi.Pointer<ffi.Uint8> lpBuffer,
  ffi.Uint32 nNumberOfBytesToWrite,
  ffi.Pointer<ffi.Uint32> lpNumberOfBytesWritten,
  ffi.Pointer<ffi.Void> lpOverlapped,
);
typedef _Win32WriteFileDart = int Function(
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

typedef _Win32ReadFileNative = ffi.Int32 Function(
  ffi.IntPtr hFile,
  ffi.Pointer<ffi.Uint8> lpBuffer,
  ffi.Uint32 nNumberOfBytesToRead,
  ffi.Pointer<ffi.Uint32> lpNumberOfBytesRead,
  ffi.Pointer<ffi.Void> lpOverlapped,
);
typedef _Win32ReadFileDart = int Function(
  int hFile,
  ffi.Pointer<ffi.Uint8> lpBuffer,
  int nNumberOfBytesToRead,
  ffi.Pointer<ffi.Uint32> lpNumberOfBytesRead,
  ffi.Pointer<ffi.Void> lpOverlapped,
);

typedef _Win32GetFileTypeNative = ffi.Uint32 Function(ffi.IntPtr hFile);
typedef _Win32GetFileTypeDart = int Function(int hFile);

typedef _Win32GetFileInformationByHandleNative = ffi.Int32 Function(
  ffi.IntPtr hFile,
  ffi.Pointer<ffi.Void> lpFileInformation,
);
typedef _Win32GetFileInformationByHandleDart = int Function(
  int hFile,
  ffi.Pointer<ffi.Void> lpFileInformation,
);

typedef _Win32GetFileSizeExNative = ffi.Int32 Function(
  ffi.IntPtr hFile,
  ffi.Pointer<ffi.Int64> lpFileSize,
);
typedef _Win32GetFileSizeExDart = int Function(
  int hFile,
  ffi.Pointer<ffi.Int64> lpFileSize,
);

typedef _Win32SetFilePointerExNative = ffi.Int32 Function(
  ffi.IntPtr hFile,
  ffi.Int64 liDistanceToMove,
  ffi.Pointer<ffi.Int64> lpNewFilePointer,
  ffi.Uint32 dwMoveMethod,
);
typedef _Win32SetFilePointerExDart = int Function(
  int hFile,
  int liDistanceToMove,
  ffi.Pointer<ffi.Int64> lpNewFilePointer,
  int dwMoveMethod,
);

typedef _Win32GetLastErrorNative = ffi.Uint32 Function();
typedef _Win32GetLastErrorDart = int Function();

typedef _PosixChmodNative = ffi.Int32 Function(
  ffi.Pointer<ffi.Int8> path,
  ffi.Uint32 mode,
);
typedef _PosixChmodDart = int Function(ffi.Pointer<ffi.Int8> path, int mode);

typedef _PosixOpenNative = ffi.Int32 Function(
  ffi.Pointer<ffi.Int8> path,
  ffi.Int32 oflag,
  ffi.VarArgs<(ffi.Uint32,)>,
);
typedef _PosixOpenDart = int Function(
  ffi.Pointer<ffi.Int8> path,
  int oflag,
  int mode,
);

typedef _PosixCloseNative = ffi.Int32 Function(ffi.Int32 fd);
typedef _PosixCloseDart = int Function(int fd);

typedef _PosixWriteNative = ffi.IntPtr Function(
  ffi.Int32 fd,
  ffi.Pointer<ffi.Uint8> buf,
  ffi.Size count,
);
typedef _PosixWriteDart = int Function(
  int fd,
  ffi.Pointer<ffi.Uint8> buf,
  int count,
);

typedef _PosixFsyncNative = ffi.Int32 Function(ffi.Int32 fd);
typedef _PosixFsyncDart = int Function(int fd);

typedef _PosixReadNative = ffi.IntPtr Function(
  ffi.Int32 fd,
  ffi.Pointer<ffi.Uint8> buf,
  ffi.Size count,
);
typedef _PosixReadDart = int Function(
  int fd,
  ffi.Pointer<ffi.Uint8> buf,
  int count,
);

typedef _PosixLseekNative = ffi.Int64 Function(
  ffi.Int32 fd,
  ffi.Int64 offset,
  ffi.Int32 whence,
);
typedef _PosixLseek32Native = ffi.Int32 Function(
  ffi.Int32 fd,
  ffi.Int32 offset,
  ffi.Int32 whence,
);
typedef _PosixLseek32Dart = int Function(int fd, int offset, int whence);
typedef _PosixLseekDart = int Function(int fd, int offset, int whence);

typedef _PosixErrnoNative = ffi.Pointer<ffi.Int32> Function();
typedef _PosixErrnoDart = ffi.Pointer<ffi.Int32> Function();

const int _maxNativeChunkBytes = 256 * 1024;
const int _posixEintr = 4;
const int _seekSet = 0;
const int _seekCur = 1;
const int _seekEnd = 2;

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

/// Lazy single-resolution lookup table for Win32 `kernel32.dll` file APIs.
final class _Win32Kernel32 {
  _Win32Kernel32._({
    required this.moveFileExW,
    required this.createFileW,
    required this.closeHandle,
    required this.getLastError,
    required this.readFile,
    required this.writeFile,
    required this.flushFileBuffers,
    required this.setFilePointerEx,
    required this.getFileSizeEx,
    required this.getFileType,
    required this.getFileInformationByHandle,
  });

  final _MoveFileExWDart? moveFileExW;
  final _Win32CreateFileWDart? createFileW;
  final _Win32CloseHandleDart? closeHandle;
  final _Win32GetLastErrorDart? getLastError;
  final _Win32ReadFileDart? readFile;
  final _Win32WriteFileDart? writeFile;
  final _Win32FlushFileBuffersDart? flushFileBuffers;
  final _Win32SetFilePointerExDart? setFilePointerEx;
  final _Win32GetFileSizeExDart? getFileSizeEx;
  final _Win32GetFileTypeDart? getFileType;
  final _Win32GetFileInformationByHandleDart? getFileInformationByHandle;

  static _Win32Kernel32? _instance;
  static bool _resolved = false;

  static _Win32Kernel32? resolve() {
    if (_resolved) return _instance;
    _resolved = true;
    if (!Platform.isWindows) return null;
    try {
      final kernel32 = ffi.DynamicLibrary.open('kernel32.dll');
      T? tryLookup<T>(T Function() fn) {
        try {
          return fn();
        } catch (_) {
          return null;
        }
      }

      _instance = _Win32Kernel32._(
        moveFileExW: tryLookup(
          () => kernel32.lookupFunction<_MoveFileExWNative, _MoveFileExWDart>(
            'MoveFileExW',
          ),
        ),
        createFileW: tryLookup(
          () => kernel32
              .lookupFunction<_Win32CreateFileWNative, _Win32CreateFileWDart>(
                'CreateFileW',
              ),
        ),
        closeHandle: tryLookup(
          () => kernel32
              .lookupFunction<_Win32CloseHandleNative, _Win32CloseHandleDart>(
                'CloseHandle',
              ),
        ),
        getLastError: tryLookup(
          () => kernel32
              .lookupFunction<_Win32GetLastErrorNative, _Win32GetLastErrorDart>(
                'GetLastError',
              ),
        ),
        readFile: tryLookup(
          () =>
              kernel32.lookupFunction<_Win32ReadFileNative, _Win32ReadFileDart>(
                'ReadFile',
              ),
        ),
        writeFile: tryLookup(
          () => kernel32
              .lookupFunction<_Win32WriteFileNative, _Win32WriteFileDart>(
                'WriteFile',
              ),
        ),
        flushFileBuffers: tryLookup(
          () =>
              kernel32.lookupFunction<
                _Win32FlushFileBuffersNative,
                _Win32FlushFileBuffersDart
              >('FlushFileBuffers'),
        ),
        setFilePointerEx: tryLookup(
          () =>
              kernel32.lookupFunction<
                _Win32SetFilePointerExNative,
                _Win32SetFilePointerExDart
              >('SetFilePointerEx'),
        ),
        getFileSizeEx: tryLookup(
          () =>
              kernel32.lookupFunction<
                _Win32GetFileSizeExNative,
                _Win32GetFileSizeExDart
              >('GetFileSizeEx'),
        ),
        getFileType: tryLookup(
          () => kernel32
              .lookupFunction<_Win32GetFileTypeNative, _Win32GetFileTypeDart>(
                'GetFileType',
              ),
        ),
        getFileInformationByHandle: tryLookup(
          () =>
              kernel32.lookupFunction<
                _Win32GetFileInformationByHandleNative,
                _Win32GetFileInformationByHandleDart
              >('GetFileInformationByHandle'),
        ),
      );
    } catch (_) {
      _instance = null;
    }
    return _instance;
  }
}

/// Lazy single-resolution lookup table for POSIX libc file APIs.
final class _PosixLibc {
  _PosixLibc._({
    required this.chmod,
    required this.open,
    required this.close,
    required this.write,
    required this.read,
    required this.lseek,
    required this.fsync,
    required this.errno,
  });

  final _PosixChmodDart? chmod;
  final _PosixOpenDart? open;
  final _PosixCloseDart? close;
  final _PosixWriteDart? write;
  final _PosixReadDart? read;
  final _PosixLseekDart? lseek;
  final _PosixFsyncDart? fsync;
  final _PosixErrnoDart? errno;

  static _PosixLibc? _instance;
  static bool _resolved = false;

  static _PosixLibc? resolve() {
    if (_resolved) return _instance;
    _resolved = true;
    if (Platform.isWindows) return null;
    try {
      final libc = ffi.DynamicLibrary.process();
      _PosixChmodDart? chmodFn;
      try {
        chmodFn = libc.lookupFunction<_PosixChmodNative, _PosixChmodDart>(
          'chmod',
        );
      } catch (_) {
        chmodFn = null;
      }

      _PosixOpenDart? openFn;
      _PosixCloseDart? closeFn;
      _PosixWriteDart? writeFn;
      _PosixReadDart? readFn;
      _PosixLseekDart? lseekFn;
      _PosixFsyncDart? fsyncFn;
      _PosixErrnoDart? errnoFn;
      try {
        openFn = libc.lookupFunction<_PosixOpenNative, _PosixOpenDart>('open');
        closeFn = libc.lookupFunction<_PosixCloseNative, _PosixCloseDart>(
          'close',
        );
        writeFn = libc.lookupFunction<_PosixWriteNative, _PosixWriteDart>(
          'write',
        );
        readFn = libc.lookupFunction<_PosixReadNative, _PosixReadDart>('read');
        final preferredLseek = NativeFileHandles.posixLseekSymbolForAbi(
          ffi.Abi.current(),
        );
        try {
          lseekFn = libc.lookupFunction<_PosixLseekNative, _PosixLseekDart>(
            preferredLseek,
          );
        } catch (_) {
          if (preferredLseek != 'lseek') {
            final lseek32 = libc
                .lookupFunction<_PosixLseek32Native, _PosixLseek32Dart>(
                  'lseek',
                );
            lseekFn = (fd, offset, whence) {
              if (offset < -0x80000000 || offset > 0x7FFFFFFF) {
                return -1;
              }
              return lseek32(fd, offset, whence);
            };
          } else {
            rethrow;
          }
        }
        fsyncFn = libc.lookupFunction<_PosixFsyncNative, _PosixFsyncDart>(
          'fsync',
        );
        final errnoSymbol = NativeFileHandles.posixErrnoSymbolForPlatform(
          isApple: Platform.isMacOS || Platform.isIOS,
          isAndroid: Platform.isAndroid,
        );
        try {
          errnoFn = libc.lookupFunction<_PosixErrnoNative, _PosixErrnoDart>(
            errnoSymbol,
          );
        } catch (_) {
          errnoFn = null;
        }
      } catch (_) {
        openFn = null;
        closeFn = null;
        writeFn = null;
        readFn = null;
        lseekFn = null;
        fsyncFn = null;
        errnoFn = null;
      }

      _instance = _PosixLibc._(
        chmod: chmodFn,
        open: openFn,
        close: closeFn,
        write: writeFn,
        read: readFn,
        lseek: lseekFn,
        fsync: fsyncFn,
        errno: errnoFn,
      );
    } catch (_) {
      _instance = null;
    }
    return _instance;
  }
}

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
sealed class ExclusivePrivateFileWriter {
  const ExclusivePrivateFileWriter({required this.path});

  final String path;

  Future<void> writeFrom(Uint8List bytes);
  Future<void> flush();
  Future<void> close();
}

final class _PosixExclusivePrivateFileWriter
    extends ExclusivePrivateFileWriter {
  _PosixExclusivePrivateFileWriter(
    this._fd,
    this._writeFn,
    this._fsyncFn,
    this._closeFn,
    this._errnoFn, {
    required super.path,
  });

  int _fd;
  final _PosixWriteDart _writeFn;
  final _PosixFsyncDart _fsyncFn;
  final _PosixCloseDart _closeFn;
  final _PosixErrnoDart? _errnoFn;

  @override
  Future<void> writeFrom(Uint8List bytes) async {
    if (bytes.isEmpty) return;
    if (_fd < 0) {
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
          } else if (n < 0 &&
              _errnoFn != null &&
              _errnoFn().value == _posixEintr) {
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

  @override
  Future<void> flush() async {
    if (_fd < 0) {
      throw FileSystemException('Private file writer is closed.', path);
    }
    int rc;
    do {
      rc = _fsyncFn(_fd);
    } while (rc < 0 && _errnoFn != null && _errnoFn().value == _posixEintr);
    if (rc < 0) {
      final err = _errnoFn != null ? _errnoFn().value : -1;
      throw FileSystemException(
        'Failed to fsync private temp file (errno=$err).',
        path,
      );
    }
  }

  @override
  Future<void> close() async {
    if (_fd >= 0) {
      final fd = _fd;
      _fd = -1;
      _closeFn(fd);
    }
  }
}

final class _Win32ExclusivePrivateFileWriter
    extends ExclusivePrivateFileWriter {
  _Win32ExclusivePrivateFileWriter(
    this._handle,
    this._writeFn,
    this._flushFn,
    this._closeFn,
    this._getLastErrorFn, {
    required super.path,
  });

  int _handle;
  final _Win32WriteFileDart _writeFn;
  final _Win32FlushFileBuffersDart _flushFn;
  final _Win32CloseHandleDart _closeFn;
  final _Win32GetLastErrorDart? _getLastErrorFn;

  @override
  Future<void> writeFrom(Uint8List bytes) async {
    if (bytes.isEmpty) return;
    if (_handle == -1 || _handle == 0) {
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
          final ok = _writeFn(
            _handle,
            ptr,
            batchLen - writtenInBatch,
            writtenPtr,
            ffi.nullptr,
          );
          final written = writtenPtr.value;
          if (ok == 0 || written == 0) {
            final err = _getLastErrorFn?.call() ?? -1;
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
  }

  @override
  Future<void> flush() async {
    if (_handle == -1 || _handle == 0) {
      throw FileSystemException('Private file writer is closed.', path);
    }
    if (_flushFn(_handle) == 0) {
      final err = _getLastErrorFn?.call() ?? -1;
      throw FileSystemException(
        'Failed to flush private temp file (win32Error=$err).',
        path,
      );
    }
  }

  @override
  Future<void> close() async {
    if (_handle != -1 && _handle != 0) {
      final handle = _handle;
      _handle = -1;
      _closeFn(handle);
    }
  }
}

/// TOCTOU-free read-only handle bound to a single POSIX
/// `open(O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)` regular-file
/// descriptor or a verified Win32 `CreateFileW(OPEN_EXISTING,
/// FILE_FLAG_OPEN_REPARSE_POINT)` disk regular-file handle.
sealed class RegularFileReader {
  const RegularFileReader({required this.path});

  final String path;

  Future<int> length();
  Future<void> setPosition(int position);
  Future<Uint8List> read(int count);
  Future<void> close();
}

final class _PosixRegularFileReader extends RegularFileReader {
  _PosixRegularFileReader(
    this._fd,
    this._readFn,
    this._lseekFn,
    this._closeFn,
    this._errnoFn, {
    required super.path,
  });

  int _fd;
  final _PosixReadDart _readFn;
  final _PosixLseekDart _lseekFn;
  final _PosixCloseDart _closeFn;
  final _PosixErrnoDart? _errnoFn;

  @override
  Future<int> length() async {
    if (_fd < 0) {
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

  @override
  Future<void> setPosition(int position) async {
    if (_fd < 0) {
      throw FileSystemException('Regular file reader is closed.', path);
    }
    if (position < 0 || _lseekFn(_fd, position, _seekSet) < 0) {
      throw FileSystemException('Failed to seek regular file.', path);
    }
  }

  @override
  Future<Uint8List> read(int count) async {
    if (count <= 0) return Uint8List(0);
    if (_fd < 0) {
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
        } while (n < 0 && _errnoFn != null && _errnoFn().value == _posixEintr);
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
      return consolidateByteChunksAndZeroize(chunks, total);
    } catch (_) {
      zeroizeByteChunks(chunks);
      rethrow;
    } finally {
      nativeView.fillRange(0, chunkSize, 0);
      pkg_ffi.calloc.free(nativeBuf);
    }
  }

  @override
  Future<void> close() async {
    if (_fd >= 0) {
      final fd = _fd;
      _fd = -1;
      _closeFn(fd);
    }
  }
}

final class _Win32RegularFileReader extends RegularFileReader {
  _Win32RegularFileReader(
    this._handle,
    this._readFn,
    this._getFileSizeExFn,
    this._setFilePointerExFn,
    this._closeFn,
    this._getLastErrorFn, {
    required super.path,
  });

  int _handle;
  final _Win32ReadFileDart _readFn;
  final _Win32GetFileSizeExDart _getFileSizeExFn;
  final _Win32SetFilePointerExDart _setFilePointerExFn;
  final _Win32CloseHandleDart _closeFn;
  final _Win32GetLastErrorDart? _getLastErrorFn;

  @override
  Future<int> length() async {
    if (_handle == -1 || _handle == 0) {
      throw FileSystemException('Regular file reader is closed.', path);
    }
    final sizePtr = pkg_ffi.calloc<ffi.Int64>(1);
    try {
      if (_getFileSizeExFn(_handle, sizePtr) == 0) {
        final err = _getLastErrorFn?.call() ?? -1;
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

  @override
  Future<void> setPosition(int position) async {
    if (_handle == -1 || _handle == 0) {
      throw FileSystemException('Regular file reader is closed.', path);
    }
    if (position < 0 ||
        _setFilePointerExFn(_handle, position, ffi.nullptr, 0) == 0) {
      final err = _getLastErrorFn?.call() ?? -1;
      throw FileSystemException(
        'Failed to seek regular file (win32Error=$err).',
        path,
      );
    }
  }

  @override
  Future<Uint8List> read(int count) async {
    if (count <= 0) return Uint8List(0);
    if (_handle == -1 || _handle == 0) {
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
        final ok = _readFn(_handle, nativeBuf, batch, readPtr, ffi.nullptr);
        if (ok == 0) {
          final err = _getLastErrorFn?.call() ?? -1;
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
      return consolidateByteChunksAndZeroize(chunks, total);
    } catch (_) {
      zeroizeByteChunks(chunks);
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

  @override
  Future<void> close() async {
    if (_handle != -1 && _handle != 0) {
      final handle = _handle;
      _handle = -1;
      _closeFn(handle);
    }
  }
}

/// Platform-native file descriptor/handle operations, bounded regular-file
/// reads, private stream copies, and atomic file replacement.
abstract final class NativeFileHandles {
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

  static int _openExclusiveWin32Handle(String path) {
    final k32 = _Win32Kernel32.resolve();
    final createFn = k32?.createFileW;
    final closeFn = k32?.closeHandle;
    if (createFn == null || closeFn == null) {
      throw FileSystemException(
        'Win32 CreateFileW/CloseHandle unavailable for private temp file creation.',
        path,
      );
    }
    final pathPtr = path
        .toNativeUtf16(allocator: pkg_ffi.calloc)
        .cast<ffi.Uint16>();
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
        final err = k32?.getLastError?.call() ?? -1;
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

  static int _openExclusivePosixFd(String path) {
    final libc = _PosixLibc.resolve();
    final openFn = libc?.open;
    final closeFn = libc?.close;
    final errnoFn = libc?.errno;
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
      } while (fd < 0 && errnoFn != null && errnoFn().value == _posixEintr);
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

  static Future<ExclusivePrivateFileWriter> openExclusivePrivateFile(
    String path,
  ) async {
    if (Platform.isWindows) {
      final k32 = _Win32Kernel32.resolve();
      final writeFn = k32?.writeFile;
      final flushFn = k32?.flushFileBuffers;
      final closeFn = k32?.closeHandle;
      if (writeFn == null || flushFn == null || closeFn == null) {
        throw FileSystemException(
          'Win32 CreateFileW/WriteFile/FlushFileBuffers/CloseHandle unavailable for private temp file.',
          path,
        );
      }
      final handle = _openExclusiveWin32Handle(path);
      return _Win32ExclusivePrivateFileWriter(
        handle,
        writeFn,
        flushFn,
        closeFn,
        k32?.getLastError,
        path: path,
      );
    }
    final libc = _PosixLibc.resolve();
    final closeFn = libc?.close;
    final writeFn = libc?.write;
    final fsyncFn = libc?.fsync;
    if (closeFn == null || writeFn == null || fsyncFn == null) {
      throw FileSystemException(
        'POSIX open/write/fsync/close unavailable for private temp file.',
        path,
      );
    }
    final fd = _openExclusivePosixFd(path);
    return _PosixExclusivePrivateFileWriter(
      fd,
      writeFn,
      fsyncFn,
      closeFn,
      libc?.errno,
      path: path,
    );
  }

  static Future<void> replaceAtomically(File tempFile, File target) async {
    if (Platform.isWindows) {
      final moveFn = _Win32Kernel32.resolve()?.moveFileExW;
      if (moveFn != null) {
        final srcPtr = tempFile.path
            .toNativeUtf16(allocator: pkg_ffi.calloc)
            .cast<ffi.Uint16>();
        final dstPtr = target.path
            .toNativeUtf16(allocator: pkg_ffi.calloc)
            .cast<ffi.Uint16>();
        try {
          const maxAttempts = 3;
          for (var attempt = 0; attempt < maxAttempts; attempt++) {
            final okWriteThrough = moveFn(
              srcPtr,
              dstPtr,
              _moveFileReplaceExisting | _moveFileWriteThrough,
            );
            if (okWriteThrough != 0) return;

            final okReplace = moveFn(srcPtr, dstPtr, _moveFileReplaceExisting);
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
      if (await target.exists()) {
        await target.delete();
      }
      await tempFile.rename(target.path);
      return;
    }
    await tempFile.rename(target.path);
  }

  static Future<RegularFileReader> openRegularFileReadOnly(File file) async {
    if (Platform.isWindows) {
      return _openRegularFileReadOnlyWin32(file);
    }
    return _openRegularFileReadOnlyPosix(file);
  }

  static Future<RegularFileReader> _openRegularFileReadOnlyWin32(
    File file,
  ) async {
    final k32 = _Win32Kernel32.resolve();
    final createFn = k32?.createFileW;
    final readFn = k32?.readFile;
    final getFileTypeFn = k32?.getFileType;
    final getFileInfoFn = k32?.getFileInformationByHandle;
    final getFileSizeExFn = k32?.getFileSizeEx;
    final setFilePointerExFn = k32?.setFilePointerEx;
    final closeFn = k32?.closeHandle;
    final getLastErrorFn = k32?.getLastError;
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
    final pathPtr = file.path
        .toNativeUtf16(allocator: pkg_ffi.calloc)
        .cast<ffi.Uint16>();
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
          openErr == 3 /* ERROR_PATH_NOT_FOUND */ ) {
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
    final infoPtr = pkg_ffi.calloc<ffi.Uint32>(
      13,
    ); // BY_HANDLE_FILE_INFORMATION (52B)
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
      return _Win32RegularFileReader(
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

  static Future<RegularFileReader> _openRegularFileReadOnlyPosix(
    File file,
  ) async {
    final libc = _PosixLibc.resolve();
    final openFn = libc?.open;
    final closeFn = libc?.close;
    final readFn = libc?.read;
    final lseekFn = libc?.lseek;
    final errnoFn = libc?.errno;
    if (openFn == null ||
        closeFn == null ||
        readFn == null ||
        lseekFn == null) {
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
      } while (fd < 0 && errnoFn != null && errnoFn().value == _posixEintr);
      if (fd < 0) {
        openErr = errnoFn != null ? errnoFn().value : -1;
      }
    } finally {
      pkg_ffi.calloc.free(ptr);
    }
    if (fd < 0) {
      if (openErr == 2 /* ENOENT */ ) {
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
      final endOffset = lseekFn(fd, 0, _seekEnd);
      if (endOffset < 0) {
        throw BoundedFileReadException(
          BoundedReadErrorKind.notRegularFile,
          'Refusing non-seekable file: ${file.path}',
        );
      }
      if (lseekFn(fd, 0, _seekSet) < 0) {
        throw BoundedFileReadException(
          BoundedReadErrorKind.notRegularFile,
          'Failed to rewind file descriptor: ${file.path}',
        );
      }
      int probed;
      do {
        probed = readFn(fd, probeBuf, 1);
      } while (probed < 0 && errnoFn != null && errnoFn().value == _posixEintr);
      if (probed < 0) {
        final err = errnoFn != null ? errnoFn().value : -1;
        throw BoundedFileReadException(
          BoundedReadErrorKind.notRegularFile,
          'Refusing directory or unreadable special file (errno=$err): ${file.path}',
        );
      }
      if (probed > 0 && lseekFn(fd, 0, _seekSet) < 0) {
        throw BoundedFileReadException(
          BoundedReadErrorKind.notRegularFile,
          'Failed to reset file descriptor after probe: ${file.path}',
        );
      }
      transferOwnership = true;
      return _PosixRegularFileReader(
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

  static void setPrivatePermissions(String path, {bool isDirectory = false}) {
    if (Platform.isWindows) return;
    final chmod = _PosixLibc.resolve()?.chmod;
    if (chmod == null) return;
    final mode = isDirectory ? 0x1C0 /* 0700 */ : 0x180 /* 0600 */;
    final ptr = path.toNativeUtf8().cast<ffi.Int8>();
    try {
      chmod(ptr, mode);
    } finally {
      pkg_ffi.calloc.free(ptr);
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
}
