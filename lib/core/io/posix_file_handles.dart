import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart' as pkg_ffi;

import 'file_handles.dart';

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
        final preferredLseek = PosixFileHandles.lseekSymbolForAbi(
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
        final errnoSymbol = PosixFileHandles.errnoSymbolForPlatform(
          isApple: Platform.isMacOS || Platform.isIOS,
          isAndroid: Platform.isAndroid,
        );
        try {
          errnoFn = libc.lookupFunction<_PosixErrnoNative, _PosixErrnoDart>(
            errnoSymbol,
            isLeaf: true,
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

final class PosixExclusivePrivateFileWriter extends ExclusivePrivateFileWriter {
  PosixExclusivePrivateFileWriter(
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

final class PosixRegularFileReader extends RegularFileReader {
  PosixRegularFileReader(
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

/// POSIX file-descriptor operations for safe, TOCTOU-free private I/O.
abstract final class PosixFileHandles {
  static String errnoSymbolForPlatform({
    required bool isApple,
    required bool isAndroid,
  }) => isApple ? '__error' : (isAndroid ? '__errno' : '__errno_location');

  static String lseekSymbolForAbi(ffi.Abi abi) {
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

  static int readOnlyNoFollowFlagsForAbi(ffi.Abi abi) {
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

  static int _exclusiveCreateFlagsForAbi(ffi.Abi abi) {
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

  static int _openExclusiveFd(String path) {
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
    final flags = _exclusiveCreateFlagsForAbi(ffi.Abi.current());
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
    final fd = _openExclusiveFd(path);
    return PosixExclusivePrivateFileWriter(
      fd,
      writeFn,
      fsyncFn,
      closeFn,
      libc?.errno,
      path: path,
    );
  }

  static Future<RegularFileReader> openRegularFileReadOnly(File file) async {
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
      final flags = readOnlyNoFollowFlagsForAbi(ffi.Abi.current());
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
      if (openErr == 2 /* ENOENT */ ||
          FileSystemEntity.typeSync(file.path, followLinks: false) ==
              FileSystemEntityType.notFound) {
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
      return PosixRegularFileReader(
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
}
