import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart' as pkg_ffi;

import 'file_handles.dart';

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

const int _maxNativeChunkBytes = 256 * 1024;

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
                isLeaf: true,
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

final class Win32ExclusivePrivateFileWriter extends ExclusivePrivateFileWriter {
  Win32ExclusivePrivateFileWriter(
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

final class Win32RegularFileReader extends RegularFileReader {
  Win32RegularFileReader(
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

/// Win32 file-handle operations for safe, TOCTOU-free private I/O and atomic
/// replacement.
abstract final class Win32FileHandles {
  static const int _moveFileReplaceExisting = 0x00000001;
  static const int _moveFileWriteThrough = 0x00000008;
  static const int _genericWrite = 0x40000000;
  static const int _fileAttributeNormal = 0x00000080;
  static const int _fileFlagOpenReparsePoint = 0x00200000;

  static const int exclusiveShareMode = 0;
  static const int exclusiveCreateDisposition = 1;
  static const int exclusiveCreateFlags =
      _fileAttributeNormal | _fileFlagOpenReparsePoint;
  static const int readDesiredAccess = 0x80000000;
  static const int readShareMode = 0x00000005;
  static const int readCreateDisposition = 3;
  static const int readCreateFlags = _fileFlagOpenReparsePoint;
  static const int fileTypeDisk = 0x0001;
  static const int blockedFileAttributes = 0x00000010 | 0x00000400 | 0x00000040;

  static int _openExclusiveHandle(String path) {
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
        _genericWrite,
        exclusiveShareMode,
        ffi.nullptr,
        exclusiveCreateDisposition,
        exclusiveCreateFlags,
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

  static Future<ExclusivePrivateFileWriter> openExclusivePrivateFile(
    String path,
  ) async {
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
    final handle = _openExclusiveHandle(path);
    return Win32ExclusivePrivateFileWriter(
      handle,
      writeFn,
      flushFn,
      closeFn,
      k32?.getLastError,
      path: path,
    );
  }

  static Future<void> replaceAtomically(File tempFile, File target) async {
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
  }

  static Future<RegularFileReader> openRegularFileReadOnly(File file) async {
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
        readDesiredAccess,
        readShareMode,
        ffi.nullptr,
        readCreateDisposition,
        readCreateFlags,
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
          openErr == 3 /* ERROR_PATH_NOT_FOUND */ ||
          FileSystemEntity.typeSync(file.path, followLinks: false) ==
              FileSystemEntityType.notFound) {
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
    final infoPtr = pkg_ffi.calloc<ffi.Uint32>(13);
    try {
      if (getFileTypeFn(handle) != fileTypeDisk) {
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
      if ((infoPtr.value & blockedFileAttributes) != 0) {
        throw BoundedFileReadException(
          BoundedReadErrorKind.notRegularFile,
          'Refusing directory, reparse point, or device handle: ${file.path}',
        );
      }
      transferOwnership = true;
      return Win32RegularFileReader(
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
}
