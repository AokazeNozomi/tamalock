import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart' as pkg_ffi;

typedef _ArchiveReadNewNative = ffi.Pointer<ffi.Void> Function();
typedef _ArchiveReadNew = ffi.Pointer<ffi.Void> Function();

typedef _ArchiveIntFnNative = ffi.Int32 Function(ffi.Pointer<ffi.Void>);
typedef _ArchiveIntFn = int Function(ffi.Pointer<ffi.Void>);

typedef _ArchiveOpenMemNative = ffi.Int32 Function(
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Void>,
  ffi.Size,
);
typedef _ArchiveOpenMem = int Function(
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Void>,
  int,
);

typedef _ArchiveNextHeaderNative = ffi.Int32 Function(
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Pointer<ffi.Void>>,
);
typedef _ArchiveNextHeader = int Function(
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Pointer<ffi.Void>>,
);

typedef _ArchiveEntryPathNative = ffi.Pointer<ffi.Uint8> Function(
  ffi.Pointer<ffi.Void>,
);
typedef _ArchiveEntryPath = ffi.Pointer<ffi.Uint8> Function(
  ffi.Pointer<ffi.Void>,
);

typedef _ArchiveEntrySizeNative = ffi.Int64 Function(ffi.Pointer<ffi.Void>);
typedef _ArchiveEntrySize = int Function(ffi.Pointer<ffi.Void>);

typedef _ArchiveReadDataNative = ffi.IntPtr Function(
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Void>,
  ffi.Size,
);
typedef _ArchiveReadData = int Function(
  ffi.Pointer<ffi.Void>,
  ffi.Pointer<ffi.Void>,
  int,
);

/// Metadata for a single decoded comic image page extracted strictly in RAM.
class InMemoryArchivePage {
  const InMemoryArchivePage({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

/// Zero-temp-file in-memory RAR / RAR5 (CBR) & 7z (CB7) comic archive reader
/// backed dynamically by `libarchive` (`archive_read_open_memory`).
///
/// Mirrors Tamalock's strict safety limits (`256 MiB` archive, `32 MiB` single
/// page, `10,000` pages) and sorts pages in natural comic order.
final class TamalockArchiveFfi {
  TamalockArchiveFfi._(this._lib) {
    _readNew = _lib.lookupFunction<_ArchiveReadNewNative, _ArchiveReadNew>(
      'archive_read_new',
    );
    _supportFilterAll = _lib.lookupFunction<_ArchiveIntFnNative, _ArchiveIntFn>(
      'archive_read_support_filter_all',
    );
    _supportFormatAll = _lib.lookupFunction<_ArchiveIntFnNative, _ArchiveIntFn>(
      'archive_read_support_format_all',
    );
    _openMemory = _lib.lookupFunction<_ArchiveOpenMemNative, _ArchiveOpenMem>(
      'archive_read_open_memory',
    );
    _nextHeader = _lib
        .lookupFunction<_ArchiveNextHeaderNative, _ArchiveNextHeader>(
          'archive_read_next_header',
        );
    _entryPathname = _lib
        .lookupFunction<_ArchiveEntryPathNative, _ArchiveEntryPath>(
          'archive_entry_pathname',
        );
    try {
      _entryPathnameUtf8 = _lib
          .lookupFunction<_ArchiveEntryPathNative, _ArchiveEntryPath>(
            'archive_entry_pathname_utf8',
          );
    } catch (_) {
      _entryPathnameUtf8 = null;
    }
    _entrySize = _lib
        .lookupFunction<_ArchiveEntrySizeNative, _ArchiveEntrySize>(
          'archive_entry_size',
        );
    _readData = _lib.lookupFunction<_ArchiveReadDataNative, _ArchiveReadData>(
      'archive_read_data',
    );
    _readFree = _lib.lookupFunction<_ArchiveIntFnNative, _ArchiveIntFn>(
      'archive_read_free',
    );
  }

  static const int maxArchiveBytes = 256 * 1024 * 1024; // 256 MiB
  static const int maxPageBytes = 32 * 1024 * 1024; // 32 MiB
  static const int maxPageCount = 10000;
  static const int maxTotalEntries = 10000;
  static const int _archiveEof = 1;
  static const int _archiveOk = 0;
  static const int _archiveWarn = -20;
  static const Set<String> _imageExtensions = {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'heic',
    'heif',
    'gif',
    'bmp',
    'tif',
    'tiff',
    'avif',
  };

  static TamalockArchiveFfi? _instance;
  static bool _probed = false;

  final ffi.DynamicLibrary _lib;
  late final _ArchiveReadNew _readNew;
  late final _ArchiveIntFn _supportFilterAll;
  late final _ArchiveIntFn _supportFormatAll;
  late final _ArchiveOpenMem _openMemory;
  late final _ArchiveNextHeader _nextHeader;
  late final _ArchiveEntryPath _entryPathname;
  _ArchiveEntryPath? _entryPathnameUtf8;
  late final _ArchiveEntrySize _entrySize;
  late final _ArchiveReadData _readData;
  late final _ArchiveIntFn _readFree;

  static TamalockArchiveFfi? tryLoad() {
    if (_probed) return _instance;
    _probed = true;
    final candidates = <String>[
      if (Platform.isWindows) ...['archive.dll', 'libarchive.dll'],
      if (Platform.isLinux) ...[
        'libarchive.so.13',
        'libarchive.so',
        '/usr/lib/x86_64-linux-gnu/libarchive.so.13',
        '/usr/lib/aarch64-linux-gnu/libarchive.so.13',
      ],
      if (Platform.isAndroid) ...['libarchive.so'],
      if (Platform.isMacOS) ...[
        'libarchive.dylib',
        '/opt/homebrew/opt/libarchive/lib/libarchive.dylib',
        '/usr/local/opt/libarchive/lib/libarchive.dylib',
        '/usr/lib/libarchive.2.dylib',
      ],
    ];
    for (final name in candidates) {
      try {
        final lib = ffi.DynamicLibrary.open(name);
        _instance = TamalockArchiveFfi._(lib);
        return _instance;
      } catch (_) {}
    }
    return null;
  }

  static bool get isAvailable => tryLoad() != null;

  /// Extracts all image pages strictly in RAM (or only the first cover image
  /// when [coverOnly] is true). Zero plaintext temp files are created.
  List<InMemoryArchivePage> extractImagePages(
    Uint8List archiveBytes, {
    bool coverOnly = false,
  }) {
    if (archiveBytes.isEmpty || archiveBytes.length > maxArchiveBytes) {
      throw StateError(
        'Archive size ${archiveBytes.length} exceeds safe bounds ($maxArchiveBytes).',
      );
    }
    final bufPtr = pkg_ffi.calloc<ffi.Uint8>(archiveBytes.length);
    final entryOut = pkg_ffi.calloc<ffi.Pointer<ffi.Void>>();
    final chunkPtr = pkg_ffi.calloc<ffi.Uint8>(65536);
    ffi.Pointer<ffi.Void> archive = ffi.nullptr;
    try {
      bufPtr.asTypedList(archiveBytes.length).setAll(0, archiveBytes);
      archive = _readNew();
      if (archive == ffi.nullptr) {
        throw StateError('archive_read_new failed.');
      }
      _supportFilterAll(archive);
      _supportFormatAll(archive);
      final openRc = _openMemory(archive, bufPtr.cast(), archiveBytes.length);
      if (openRc != _archiveOk && openRc != _archiveWarn) {
        throw StateError('libarchive failed to open archive (code $openRc).');
      }

      final pages = <InMemoryArchivePage>[];
      String? bestCoverName;
      Uint8List? bestCoverBytes;
      var validImageCount = 0;
      var totalDecompressed = 0;
      var totalEntries = 0;

      void drainEntryBounded() {
        while (true) {
          final n = _readData(archive, chunkPtr.cast(), 65536);
          if (n < 0) {
            throw StateError(
              'libarchive read error ($n) while skipping entry.',
            );
          }
          if (n == 0) break;
          totalDecompressed += n;
          if (totalDecompressed > maxArchiveBytes) {
            throw StateError(
              'Archive uncompressed content exceeded safety limit ($maxArchiveBytes bytes).',
            );
          }
        }
      }

      try {
        while (true) {
          final rc = _nextHeader(archive, entryOut);
          if (rc == _archiveEof) break;
          if (rc != _archiveOk && rc != _archiveWarn) {
            throw StateError('libarchive header error ($rc).');
          }

          totalEntries++;
          if (totalEntries > maxTotalEntries) {
            throw StateError(
              'Archive entry count exceeded safety limit ($maxTotalEntries).',
            );
          }

          final entry = entryOut.value;
          if (entry == ffi.nullptr) continue;

          final declaredSize = _entrySize(entry);
          if (declaredSize > maxArchiveBytes ||
              (declaredSize > 0 &&
                  totalDecompressed + declaredSize > maxArchiveBytes)) {
            throw StateError(
              'Archive uncompressed content exceeded safety limit ($maxArchiveBytes bytes).',
            );
          }

          final rawPath = _readEntryPathnameLossy(entry);
          if (!_isValidComicImagePath(rawPath) ||
              validImageCount >= maxPageCount ||
              declaredSize < 0 ||
              declaredSize > maxPageBytes) {
            drainEntryBounded();
            continue;
          }

          if (coverOnly &&
              bestCoverName != null &&
              _naturalCompare(rawPath, bestCoverName) >= 0) {
            // Non-winning cover candidate: stream-drain boundedly without
            // allocating a BytesBuilder so peak RAM stays bounded to 1 image.
            validImageCount++;
            drainEntryBounded();
            continue;
          }

          final builder = BytesBuilder(copy: false);
          var entryBytes = 0;
          var entryOversized = false;
          try {
            while (true) {
              final n = _readData(archive, chunkPtr.cast(), 65536);
              if (n < 0) {
                throw StateError('libarchive read error ($n) for $rawPath.');
              }
              if (n == 0) break;
              entryBytes += n;
              totalDecompressed += n;
              if (totalDecompressed > maxArchiveBytes) {
                throw StateError(
                  'Archive uncompressed content exceeded safety limit ($maxArchiveBytes bytes).',
                );
              }
              if (entryBytes > maxPageBytes) {
                if (!entryOversized) {
                  entryOversized = true;
                  final partial = builder.takeBytes();
                  partial.fillRange(0, partial.length, 0);
                }
                // Keep draining within the archive budget so _nextHeader never
                // triggers an unbounded internal skip.
                continue;
              }
              builder.add(Uint8List.fromList(chunkPtr.asTypedList(n)));
            }
          } catch (_) {
            final partial = builder.takeBytes();
            partial.fillRange(0, partial.length, 0);
            rethrow;
          }
          if (!entryOversized && entryBytes > 0) {
            validImageCount++;
            final extracted = builder.takeBytes();
            if (coverOnly) {
              if (bestCoverBytes != null) {
                bestCoverBytes.fillRange(0, bestCoverBytes.length, 0);
              }
              bestCoverName = rawPath;
              bestCoverBytes = extracted;
            } else {
              pages.add(InMemoryArchivePage(name: rawPath, bytes: extracted));
            }
          }
        }
      } catch (_) {
        if (bestCoverBytes != null) {
          bestCoverBytes.fillRange(0, bestCoverBytes.length, 0);
        }
        for (final p in pages) {
          p.bytes.fillRange(0, p.bytes.length, 0);
        }
        rethrow;
      }

      if (coverOnly) {
        if (bestCoverBytes == null || bestCoverName == null) {
          return const [];
        }
        return [
          InMemoryArchivePage(name: bestCoverName, bytes: bestCoverBytes),
        ];
      }
      pages.sort((a, b) => _naturalCompare(a.name, b.name));
      return pages;
    } finally {
      if (archive != ffi.nullptr) {
        _readFree(archive);
      }
      chunkPtr.asTypedList(65536).fillRange(0, 65536, 0);
      bufPtr
          .asTypedList(archiveBytes.length)
          .fillRange(0, archiveBytes.length, 0);
      pkg_ffi.calloc.free(bufPtr);
      pkg_ffi.calloc.free(entryOut);
      pkg_ffi.calloc.free(chunkPtr);
    }
  }

  static const int _maxEntryPathBytes = 4096;

  String _readEntryPathnameLossy(ffi.Pointer<ffi.Void> entry) {
    final utf8Fn = _entryPathnameUtf8;
    if (utf8Fn != null) {
      final utf8Ptr = utf8Fn(entry);
      if (utf8Ptr != ffi.nullptr) {
        final decoded = _readCStringLossy(utf8Ptr);
        if (decoded.isNotEmpty) return decoded;
      }
    }
    return _readCStringLossy(_entryPathname(entry));
  }

  static String _readCStringLossy(ffi.Pointer<ffi.Uint8> ptr) {
    if (ptr == ffi.nullptr) return '';
    var len = 0;
    while (len < _maxEntryPathBytes && ptr[len] != 0) {
      len++;
    }
    if (len == 0) return '';
    return utf8.decode(ptr.asTypedList(len), allowMalformed: true);
  }

  static bool _isValidComicImagePath(String raw) {
    if (raw.isEmpty || raw.endsWith('/')) return false;
    final lower = raw.toLowerCase();
    if (lower.startsWith('__macosx/') ||
        lower.contains('/__macosx/') ||
        lower.split('/').last.startsWith('._')) {
      return false;
    }
    final dot = lower.lastIndexOf('.');
    if (dot < 0 || dot == lower.length - 1) return false;
    return _imageExtensions.contains(lower.substring(dot + 1));
  }

  static final RegExp _numToken = RegExp(r'(\d+|\D+)');

  static int _naturalCompare(String a, String b) {
    final ta = _numToken
        .allMatches(a.toLowerCase())
        .map((m) => m.group(0)!)
        .toList();
    final tb = _numToken
        .allMatches(b.toLowerCase())
        .map((m) => m.group(0)!)
        .toList();
    final len = ta.length < tb.length ? ta.length : tb.length;
    for (var i = 0; i < len; i++) {
      final sa = ta[i];
      final sb = tb[i];
      final isNumA = _isAsciiDigit(sa.codeUnitAt(0));
      final isNumB = _isAsciiDigit(sb.codeUnitAt(0));
      final int cmp;
      if (isNumA && isNumB) {
        cmp = _compareDigitRuns(sa, sb);
      } else {
        cmp = sa.compareTo(sb);
      }
      if (cmp != 0) return cmp;
    }
    return ta.length.compareTo(tb.length);
  }

  static bool _isAsciiDigit(int codeUnit) =>
      codeUnit >= 0x30 && codeUnit <= 0x39;

  static int _compareDigitRuns(String a, String b) {
    var ia = 0;
    while (ia < a.length && a.codeUnitAt(ia) == 0x30) {
      ia++;
    }
    var ib = 0;
    while (ib < b.length && b.codeUnitAt(ib) == 0x30) {
      ib++;
    }
    final aLen = a.length - ia;
    final bLen = b.length - ib;
    if (aLen != bLen) return aLen.compareTo(bLen);
    for (var i = 0; i < aLen; i++) {
      final diff = a.codeUnitAt(ia + i) - b.codeUnitAt(ib + i);
      if (diff != 0) return diff;
    }
    return a.length.compareTo(b.length);
  }
}
