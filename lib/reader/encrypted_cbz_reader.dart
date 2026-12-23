import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// Parsed entry inside an encrypted CBZ/ZIP comic archive.
class CbzPageEntry {
  const CbzPageEntry({
    required this.index,
    required this.path,
    required this.chapterTitle,
    required this.compressionMethod,
    required this.compressedSize,
    required this.uncompressedSize,
    required this.localHeaderOffset,
  });

  final int index;
  final String path;
  final String? chapterTitle;
  final int compressionMethod;
  final int compressedSize;
  final int uncompressedSize;
  final int localHeaderOffset;

  String get displayName {
    final slash = path.lastIndexOf('/');
    return slash >= 0 ? path.substring(slash + 1) : path;
  }
}

/// Extracted chapter marker derived from nested archive directories or
/// `ComicInfo.xml`.
class CbzChapterInfo {
  const CbzChapterInfo({required this.title, required this.startPageIndex});

  final String title;
  final int startPageIndex;
}

/// Natural pixel dimensions parsed from JPEG / PNG / GIF / WebP headers.
class ImageDimensions {
  const ImageDimensions(this.width, this.height);
  final int width;
  final int height;
}

/// Random-access encrypted range reader callback (`VaultRepository.readItemRange`).
typedef EncryptedRangeReader = Future<Uint8List> Function(int offset, int length);

/// Pure-Dart random-access **CBZ/ZIP** comic archive reader operating strictly
/// over encrypted byte-range reads (`ChunkedCipherV2`) with **zero plaintext
/// temp files** and **zero full-archive RAM copies**.
///
/// Supports:
/// - Standard ZIP & ZIP64 End-of-Central-Directory (EOCD) parsing
/// - Stored (`0`) and Deflate (`8`) entries via `dart:io` `ZLibDecoder(raw: true)`
/// - Numeric-aware natural page sorting (`ch02/page_10.jpg` after `ch02/page_2.jpg`)
/// - Automatic nested-directory chapter TOC + optional `ComicInfo.xml` title
/// - Fast header-only image dimension sniffing (PNG, JPEG, GIF, WebP)
class EncryptedCbzReader {
  EncryptedCbzReader._({
    required this.totalSize,
    required this.readRange,
    required this.pages,
    required this.chapters,
    this.comicTitle,
  });

  final int totalSize;
  final EncryptedRangeReader readRange;
  final List<CbzPageEntry> pages;
  final List<CbzChapterInfo> chapters;
  final String? comicTitle;

  static const int _eocdSig = 0x06054b50;
  static const int _cdSig = 0x02014b50;
  static const int _localSig = 0x04034b50;
  static const int _zip64LocatorSig = 0x07064b50;
  static const int _zip64EocdSig = 0x06064b50;

  static const Set<String> _imageExtensions = {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'gif',
    'bmp',
    'avif',
  };

  /// Opens an encrypted CBZ stream by reading ONLY the trailing EOCD + Central
  /// Directory chunks over [readRange].
  static Future<EncryptedCbzReader> open({
    required int totalSize,
    required EncryptedRangeReader readRange,
  }) async {
    if (totalSize < 22) {
      throw const FormatException('Archive too small to be a valid CBZ/ZIP.');
    }

    // Read tail window (up to 65,557 bytes max EOCD + comment).
    final tailLen = math.min(totalSize, 65557);
    final tailOffset = totalSize - tailLen;
    final tail = await readRange(tailOffset, tailLen);
    final tailBd = ByteData.sublistView(tail);

    var eocdLocal = -1;
    for (var i = tail.length - 22; i >= 0; i--) {
      if (tailBd.getUint32(i, Endian.little) == _eocdSig) {
        final commentLen = tailBd.getUint16(i + 20, Endian.little);
        if (i + 22 + commentLen == tail.length) {
          eocdLocal = i;
          break;
        }
      }
    }
    if (eocdLocal < 0) {
      throw const FormatException('ZIP End-of-Central-Directory not found.');
    }

    var cdSize = tailBd.getUint32(eocdLocal + 12, Endian.little);
    var cdOffset = tailBd.getUint32(eocdLocal + 16, Endian.little);

    // Handle ZIP64 archives (> 4 GiB or > 65,535 entries).
    if (cdOffset == 0xFFFFFFFF || cdSize == 0xFFFFFFFF) {
      final locPos = eocdLocal - 20;
      if (locPos >= 0 &&
          tailBd.getUint32(locPos, Endian.little) == _zip64LocatorSig) {
        final zip64Off = tailBd.getUint64(locPos + 8, Endian.little);
        if (zip64Off < 0 || zip64Off > totalSize - 56) {
          throw const FormatException('Corrupt ZIP64 EOCD offset.');
        }
        final z64 = await readRange(zip64Off, 56);
        final z64Bd = ByteData.sublistView(z64);
        if (z64.length >= 56 &&
            z64Bd.getUint32(0, Endian.little) == _zip64EocdSig) {
          cdSize = z64Bd.getUint64(40, Endian.little);
          cdOffset = z64Bd.getUint64(48, Endian.little);
        }
      }
    }

    if (cdOffset < 0 ||
        cdSize < 0 ||
        cdSize > _maxCentralDirectoryBytes ||
        cdOffset > totalSize ||
        cdSize > totalSize - cdOffset) {
      throw const FormatException('Corrupt ZIP central directory bounds.');
    }

    final cdBytes = await readRange(cdOffset, cdSize);
    final cdBd = ByteData.sublistView(cdBytes);

    final rawImages = <_RawEntry>[];
    _RawEntry? comicInfoEntry;

    var pos = 0;
    var parsedEntryCount = 0;
    while (pos + 46 <= cdBytes.length) {
      if (cdBd.getUint32(pos, Endian.little) != _cdSig) break;
      if (++parsedEntryCount > _maxEntryCount) {
        throw const FormatException('ZIP archive exceeds maximum entry count.');
      }
      final method = cdBd.getUint16(pos + 10, Endian.little);
      var compSize = cdBd.getUint32(pos + 20, Endian.little);
      var uncompSize = cdBd.getUint32(pos + 24, Endian.little);
      final nameLen = cdBd.getUint16(pos + 28, Endian.little);
      final extraLen = cdBd.getUint16(pos + 30, Endian.little);
      final commentLen = cdBd.getUint16(pos + 32, Endian.little);
      var localOff = cdBd.getUint32(pos + 42, Endian.little);

      final nameStart = pos + 46;
      final nameEnd = nameStart + nameLen;
      if (nameEnd > cdBytes.length) break;
      final name = utf8.decode(
        Uint8List.sublistView(cdBytes, nameStart, nameEnd),
        allowMalformed: true,
      );

      // Parse ZIP64 extra field if needed.
      final extraStart = nameEnd;
      final extraEnd = extraStart + extraLen;
      if ((compSize == 0xFFFFFFFF ||
              uncompSize == 0xFFFFFFFF ||
              localOff == 0xFFFFFFFF) &&
          extraEnd <= cdBytes.length) {
        var ep = extraStart;
        while (ep + 4 <= extraEnd) {
          final hid = cdBd.getUint16(ep, Endian.little);
          final hsz = cdBd.getUint16(ep + 2, Endian.little);
          ep += 4;
          if (hid == 0x0001 && ep + hsz <= extraEnd) {
            var cur = ep;
            if (uncompSize == 0xFFFFFFFF && cur + 8 <= ep + hsz) {
              uncompSize = cdBd.getUint64(cur, Endian.little);
              cur += 8;
            }
            if (compSize == 0xFFFFFFFF && cur + 8 <= ep + hsz) {
              compSize = cdBd.getUint64(cur, Endian.little);
              cur += 8;
            }
            if (localOff == 0xFFFFFFFF && cur + 8 <= ep + hsz) {
              localOff = cdBd.getUint64(cur, Endian.little);
            }
            break;
          }
          ep += hsz;
        }
      }

      pos = extraEnd + commentLen;

      final lower = name.toLowerCase();
      if (name.endsWith('/') ||
          lower.startsWith('__macosx/') ||
          name.split('/').any((seg) => seg.startsWith('.'))) {
        continue;
      }

      if (lower == 'comicinfo.xml' || lower.endsWith('/comicinfo.xml')) {
        comicInfoEntry = _RawEntry(
          path: name,
          method: method,
          compressedSize: compSize,
          uncompressedSize: uncompSize,
          localHeaderOffset: localOff,
        );
        continue;
      }

      final dot = lower.lastIndexOf('.');
      final ext = dot >= 0 ? lower.substring(dot + 1) : '';
      if (_imageExtensions.contains(ext) && (method == 0 || method == 8)) {
        rawImages.add(
          _RawEntry(
            path: name,
            method: method,
            compressedSize: compSize,
            uncompressedSize: uncompSize,
            localHeaderOffset: localOff,
          ),
        );
      }
    }

    rawImages.sort((a, b) => naturalCompare(a.path, b.path));

    // Derive chapter TOC from distinct nested folders when present.
    final pages = <CbzPageEntry>[];
    final chapters = <CbzChapterInfo>[];
    String? lastFolder;
    for (var i = 0; i < rawImages.length; i++) {
      final raw = rawImages[i];
      final slash = raw.path.lastIndexOf('/');
      final folder = slash > 0 ? raw.path.substring(0, slash) : null;
      final chapterTitle = folder != null ? _cleanChapterName(folder) : null;
      if (chapterTitle != null && folder != lastFolder) {
        chapters.add(CbzChapterInfo(title: chapterTitle, startPageIndex: i));
        lastFolder = folder;
      }
      pages.add(
        CbzPageEntry(
          index: i,
          path: raw.path,
          chapterTitle: chapterTitle,
          compressionMethod: raw.method,
          compressedSize: raw.compressedSize,
          uncompressedSize: raw.uncompressedSize,
          localHeaderOffset: raw.localHeaderOffset,
        ),
      );
    }

    String? comicTitle;
    if (comicInfoEntry != null &&
        comicInfoEntry.compressedSize >= 0 &&
        comicInfoEntry.compressedSize <= 512 * 1024) {
      try {
        final xmlBytes = await _extractRaw(
          readRange,
          comicInfoEntry,
          totalSize: totalSize,
          maxUncompressedBytes: _maxComicInfoBytes,
        );
        final xml = utf8.decode(xmlBytes, allowMalformed: true);
        String? extractTag(String tag) {
          final lower = xml.toLowerCase();
          final open = '<$tag>';
          final close = '</$tag>';
          final s = lower.indexOf(open);
          if (s < 0) return null;
          final e = lower.indexOf(close, s + open.length);
          if (e < 0) return null;
          return xml.substring(s + open.length, e).trim();
        }
        comicTitle = extractTag('title') ?? extractTag('series');
        if (comicTitle != null && comicTitle.isEmpty) comicTitle = null;
      } catch (_) {}
    }

    return EncryptedCbzReader._(
      totalSize: totalSize,
      readRange: readRange,
      pages: pages,
      chapters: chapters,
      comicTitle: comicTitle,
    );
  }

  /// Streams and decompresses a single page directly in RAM.
  Future<Uint8List> readPageBytes(int pageIndex) async {
    if (pageIndex < 0 || pageIndex >= pages.length) {
      throw RangeError.index(pageIndex, pages, 'pageIndex');
    }
    final page = pages[pageIndex];
    return _extractRaw(
      readRange,
      _RawEntry(
        path: page.path,
        method: page.compressionMethod,
        compressedSize: page.compressedSize,
        uncompressedSize: page.uncompressedSize,
        localHeaderOffset: page.localHeaderOffset,
      ),
      totalSize: totalSize,
    );
  }

  static const int _maxCentralDirectoryBytes = 8 * 1024 * 1024; // 8 MiB
  static const int _maxEntryCount = 10000;
  static const int _maxCompressedEntryBytes = 64 * 1024 * 1024; // 64 MiB
  static const int _maxUncompressedEntryBytes = 64 * 1024 * 1024; // 64 MiB
  static const int _maxComicInfoBytes = 1024 * 1024; // 1 MiB

  static Future<Uint8List> _extractRaw(
    EncryptedRangeReader readRange,
    _RawEntry entry, {
    required int totalSize,
    int maxUncompressedBytes = _maxUncompressedEntryBytes,
  }) async {
    if (entry.localHeaderOffset < 0 ||
        totalSize < 30 ||
        entry.localHeaderOffset > totalSize - 30) {
      throw const FormatException('ZIP local file header out of bounds.');
    }
    if (entry.uncompressedSize < 0 ||
        entry.uncompressedSize > maxUncompressedBytes) {
      throw const FormatException('ZIP entry exceeds maximum safe size.');
    }
    if (entry.compressedSize < 0 ||
        entry.compressedSize > _maxCompressedEntryBytes) {
      throw const FormatException('ZIP compressed entry exceeds safe size.');
    }
    final hdr = await readRange(entry.localHeaderOffset, 30);
    if (hdr.length < 30) {
      throw const FormatException('Truncated ZIP local file header.');
    }
    final bd = ByteData.sublistView(hdr);
    if (bd.getUint32(0, Endian.little) != _localSig) {
      throw const FormatException('Invalid ZIP local file header signature.');
    }
    final nameLen = bd.getUint16(26, Endian.little);
    final extraLen = bd.getUint16(28, Endian.little);
    final headerSpan = 30 + nameLen + extraLen;
    if (headerSpan > totalSize - entry.localHeaderOffset) {
      throw const FormatException('ZIP local file header span out of bounds.');
    }
    final dataOffset = entry.localHeaderOffset + headerSpan;
    if (entry.compressedSize > totalSize - dataOffset) {
      throw const FormatException('ZIP entry payload out of bounds.');
    }
    final payload = await readRange(dataOffset, entry.compressedSize);
    if (payload.length != entry.compressedSize) {
      throw const FormatException('Truncated ZIP entry payload.');
    }

    if (entry.method == 0) {
      return payload;
    }
    if (entry.method == 8) {
      return _inflateBounded(payload, maxBytes: maxUncompressedBytes);
    }
    throw UnsupportedError('Unsupported ZIP compression method ${entry.method}');
  }

  /// Inflates a raw DEFLATE stream in bounded chunks, aborting immediately if
  /// decompressed output exceeds [maxBytes] (prevents zip-bomb OOMs).
  static Uint8List _inflateBounded(
    Uint8List payload, {
    required int maxBytes,
  }) {
    final sink = _BoundedBytesSink(maxBytes);
    final inputSink = ZLibDecoder(raw: true).startChunkedConversion(sink);
    const step = 16 * 1024;
    for (var offset = 0; offset < payload.length; offset += step) {
      final end = math.min(offset + step, payload.length);
      inputSink.add(Uint8List.sublistView(payload, offset, end));
    }
    inputSink.close();
    return sink.takeBytes();
  }

  /// Sniffs natural pixel dimensions from PNG, JPEG, GIF, or WebP header bytes.
  static ImageDimensions? sniffDimensions(Uint8List bytes) {
    if (bytes.length < 24) return null;
    final bd = ByteData.sublistView(bytes);

    // PNG: 89 50 4E 47 0D 0A 1A 0A, IHDR at byte 16..24
    if (bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      final w = bd.getUint32(16, Endian.big);
      final h = bd.getUint32(20, Endian.big);
      if (w > 0 && h > 0) return ImageDimensions(w, h);
    }

    // GIF87a / GIF89a
    if (bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46) {
      final w = bd.getUint16(6, Endian.little);
      final h = bd.getUint16(8, Endian.little);
      if (w > 0 && h > 0) return ImageDimensions(w, h);
    }

    // WebP (RIFF....WEBP)
    if (bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50 &&
        bytes.length >= 30) {
      // VP8X extended
      if (bytes[12] == 0x56 &&
          bytes[13] == 0x50 &&
          bytes[14] == 0x38 &&
          bytes[15] == 0x58) {
        final w = 1 + (bytes[24] | (bytes[25] << 8) | (bytes[26] << 16));
        final h = 1 + (bytes[27] | (bytes[28] << 8) | (bytes[29] << 16));
        return ImageDimensions(w, h);
      }
      // VP8L lossless
      if (bytes[12] == 0x56 &&
          bytes[13] == 0x50 &&
          bytes[14] == 0x38 &&
          bytes[15] == 0x4C) {
        final bits = bd.getUint32(21, Endian.little);
        final w = (bits & 0x3FFF) + 1;
        final h = ((bits >> 14) & 0x3FFF) + 1;
        return ImageDimensions(w, h);
      }
      // VP8 lossy
      if (bytes[12] == 0x56 &&
          bytes[13] == 0x50 &&
          bytes[14] == 0x38 &&
          bytes[15] == 0x20) {
        final w = bd.getUint16(26, Endian.little) & 0x3FFF;
        final h = bd.getUint16(28, Endian.little) & 0x3FFF;
        if (w > 0 && h > 0) return ImageDimensions(w, h);
      }
    }

    // JPEG: FF D8 ... scan SOF0/SOF1/SOF2 markers
    if (bytes[0] == 0xFF && bytes[1] == 0xD8) {
      var i = 2;
      while (i + 9 < bytes.length) {
        if (bytes[i] != 0xFF) {
          i++;
          continue;
        }
        while (i < bytes.length && bytes[i] == 0xFF) {
          i++;
        }
        if (i >= bytes.length) break;
        final marker = bytes[i++];
        if (marker == 0xD9 || marker == 0xDA) break; // EOI / SOS
        if (i + 2 > bytes.length) break;
        final segLen = bd.getUint16(i, Endian.big);
        if (segLen < 2 || i + segLen > bytes.length) break;
        final isSof =
            (marker >= 0xC0 && marker <= 0xC3) ||
            (marker >= 0xC5 && marker <= 0xC7) ||
            (marker >= 0xC9 && marker <= 0xCB) ||
            (marker >= 0xCD && marker <= 0xCF);
        if (isSof && segLen >= 7) {
          final h = bd.getUint16(i + 3, Endian.big);
          final w = bd.getUint16(i + 5, Endian.big);
          if (w > 0 && h > 0) return ImageDimensions(w, h);
        }
        i += segLen;
      }
    }

    return null;
  }

  /// Numeric-aware natural string comparison (`ch2` < `ch10`, `p2` < `p10`),
  /// overflow-safe for arbitrarily long digit runs.
  static int naturalCompare(String a, String b) {
    final la = a.toLowerCase();
    final lb = b.toLowerCase();
    var ia = 0;
    var ib = 0;
    while (ia < la.length && ib < lb.length) {
      final ca = la.codeUnitAt(ia);
      final cb = lb.codeUnitAt(ib);
      final da = ca >= 48 && ca <= 57;
      final db = cb >= 48 && cb <= 57;
      if (da && db) {
        final startA = ia;
        while (ia < la.length &&
            la.codeUnitAt(ia) >= 48 &&
            la.codeUnitAt(ia) <= 57) {
          ia++;
        }
        final startB = ib;
        while (ib < lb.length &&
            lb.codeUnitAt(ib) >= 48 &&
            lb.codeUnitAt(ib) <= 57) {
          ib++;
        }
        var nzA = startA;
        while (nzA < ia - 1 && la.codeUnitAt(nzA) == 48) {
          nzA++;
        }
        var nzB = startB;
        while (nzB < ib - 1 && lb.codeUnitAt(nzB) == 48) {
          nzB++;
        }
        final lenA = ia - nzA;
        final lenB = ib - nzB;
        if (lenA != lenB) return lenA.compareTo(lenB);
        for (var k = 0; k < lenA; k++) {
          final d = la.codeUnitAt(nzA + k) - lb.codeUnitAt(nzB + k);
          if (d != 0) return d;
        }
      } else {
        if (ca != cb) return ca.compareTo(cb);
        ia++;
        ib++;
      }
    }
    return la.length.compareTo(lb.length);
  }

  static String _cleanChapterName(String folderPath) {
    final parts = folderPath.split('/');
    final leaf = parts.isNotEmpty ? parts.last : folderPath;
    return leaf.replaceAll('_', ' ').trim();
  }
}

class _BoundedBytesSink implements Sink<List<int>> {
  _BoundedBytesSink(this.maxBytes);

  final int maxBytes;
  final BytesBuilder _builder = BytesBuilder(copy: false);
  int _total = 0;

  @override
  void add(List<int> data) {
    if (data.length > maxBytes - _total) {
      throw const FormatException('Decompressed ZIP entry exceeds safe size.');
    }
    _total += data.length;
    _builder.add(data);
  }

  @override
  void close() {}

  Uint8List takeBytes() => _builder.takeBytes();
}

class _RawEntry {
  const _RawEntry({
    required this.path,
    required this.method,
    required this.compressedSize,
    required this.uncompressedSize,
    required this.localHeaderOffset,
  });

  final String path;
  final int method;
  final int compressedSize;
  final int uncompressedSize;
  final int localHeaderOffset;
}
