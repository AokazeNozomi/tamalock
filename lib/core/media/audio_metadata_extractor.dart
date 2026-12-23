import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// Extracted audio container metadata (zero plaintext temp files).
class ExtractedAudioMetadata {
  const ExtractedAudioMetadata({
    this.artworkBytes,
    this.waveformBars = const [],
    this.title,
    this.artist,
    this.album,
  });

  final Uint8List? artworkBytes;
  final List<double> waveformBars;
  final String? title;
  final String? artist;
  final String? album;
}

/// Pure-Dart audio container metadata & artwork extractor supporting:
/// - **MP3** (`ID3v2.3` / `ID3v2.4` `APIC` artwork, `TIT2`, `TPE1`, `TALB`)
/// - **FLAC** (`METADATA_BLOCK_PICTURE` type 6 artwork)
/// - **MP4 / M4A / ALAC / AAC** (`moov → udta → meta → ilst → covr` artwork)
/// - **OGG / Opus** (`METADATA_BLOCK_PICTURE` base64 Vorbis comment)
/// - **Deterministic 96-bar peak envelope** computed directly from audio payload
///   bytes (so Studio Audio Dock renders a distinct, smooth waveform per track).
abstract final class AudioMetadataExtractor {
  static ExtractedAudioMetadata extract(Uint8List bytes, {int barCount = 96}) {
    Uint8List? art;
    String? title;
    String? artist;
    String? album;

    if (bytes.length >= 10 &&
        bytes[0] == 0x49 &&
        bytes[1] == 0x44 &&
        bytes[2] == 0x33) {
      // ID3v2
      final parsed = _parseId3v2(bytes);
      art = parsed.artworkBytes;
      title = parsed.title;
      artist = parsed.artist;
      album = parsed.album;
    } else if (bytes.length >= 8 &&
        bytes[0] == 0x66 &&
        bytes[1] == 0x4C &&
        bytes[2] == 0x61 &&
        bytes[3] == 0x43) {
      // fLaC
      art = _parseFlacPicture(bytes);
    } else if (bytes.length >= 12 &&
        bytes[4] == 0x66 &&
        bytes[5] == 0x74 &&
        bytes[6] == 0x79 &&
        bytes[7] == 0x70) {
      // ISO BMFF (M4A / MP4 / ALAC)
      art = _parseMp4Covr(bytes);
    } else if (bytes.length >= 28 &&
        bytes[0] == 0x4F &&
        bytes[1] == 0x67 &&
        bytes[2] == 0x67 &&
        bytes[3] == 0x53) {
      // OggS (Opus / Vorbis)
      art = _parseOggPicture(bytes);
    }

    final waveform = computeWaveformBars(bytes, barCount: barCount);
    return ExtractedAudioMetadata(
      artworkBytes: art,
      waveformBars: waveform,
      title: title,
      artist: artist,
      album: album,
    );
  }

  /// Computes a normalized `[0.16..1.0]` acoustic bar envelope across [barCount]
  /// windows directly from audio bytes (works on PCM WAV as well as compressed
  /// streams without spawning an external decoder).
  static List<double> computeWaveformBars(
    Uint8List bytes, {
    int barCount = 96,
  }) {
    if (bytes.length < 128 || barCount <= 0) {
      return List<double>.filled(math.max(1, barCount), 0.35);
    }

    // Skip leading header/artwork block where possible.
    final start = math.min(bytes.length ~/ 12, 4096);
    final span = math.max(1, bytes.length - start);
    final stride = math.max(1, span ~/ barCount);
    final raw = List<double>.filled(barCount, 0.0);
    var maxVal = 0.001;

    for (var i = 0; i < barCount; i++) {
      final winStart = start + i * stride;
      final winEnd = math.min(bytes.length, winStart + math.min(stride, 512));
      if (winStart >= winEnd) break;
      var energy = 0.0;
      var count = 0;
      var prev = bytes[winStart];
      for (var j = winStart + 1; j < winEnd; j += 2) {
        final cur = bytes[j];
        energy += (cur - prev).abs();
        prev = cur;
        count++;
      }
      final avg = count > 0 ? energy / count : 0.0;
      raw[i] = avg;
      if (avg > maxVal) maxVal = avg;
    }

    // Gentle 3-tap smoothing & clamp to [0.16, 1.0] for crisp Studio bars.
    final out = List<double>.filled(barCount, 0.2);
    for (var i = 0; i < barCount; i++) {
      final left = raw[math.max(0, i - 1)];
      final mid = raw[i];
      final right = raw[math.min(barCount - 1, i + 1)];
      final smoothed = (left * 0.2 + mid * 0.6 + right * 0.2) / maxVal;
      out[i] = (0.16 + smoothed.clamp(0.0, 1.0) * 0.84);
    }
    return out;
  }

  static ExtractedAudioMetadata _parseId3v2(Uint8List bytes) {
    final version = bytes[3];
    final tagSize = _syncSafe32(bytes, 6);
    final end = math.min(bytes.length, 10 + tagSize);
    var pos = 10;
    final bd = ByteData.sublistView(bytes);

    Uint8List? art;
    String? title;
    String? artist;
    String? album;

    while (pos + 10 <= end) {
      if (bytes[pos] == 0) break;
      final frameId = String.fromCharCodes(bytes.sublist(pos, pos + 4));
      final frameSize = version >= 4
          ? _syncSafe32(bytes, pos + 4)
          : bd.getUint32(pos + 4, Endian.big);
      pos += 10;
      if (frameSize <= 0 || pos + frameSize > end) break;

      if (frameId == 'APIC' && art == null) {
        art = _parseId3Apic(Uint8List.sublistView(bytes, pos, pos + frameSize));
      } else if (frameId == 'TIT2') {
        title = _decodeId3Text(
          Uint8List.sublistView(bytes, pos, pos + frameSize),
        );
      } else if (frameId == 'TPE1') {
        artist = _decodeId3Text(
          Uint8List.sublistView(bytes, pos, pos + frameSize),
        );
      } else if (frameId == 'TALB') {
        album = _decodeId3Text(
          Uint8List.sublistView(bytes, pos, pos + frameSize),
        );
      }
      pos += frameSize;
    }

    return ExtractedAudioMetadata(
      artworkBytes: art,
      title: title,
      artist: artist,
      album: album,
    );
  }

  static Uint8List? _parseId3Apic(Uint8List frame) {
    if (frame.length < 6) return null;
    final encoding = frame[0];
    var p = 1;
    // Skip MIME string (null-terminated)
    while (p < frame.length && frame[p] != 0) {
      p++;
    }
    p += 2; // null + pictureType byte
    if (p >= frame.length) return null;
    // Skip description string
    if (encoding == 1 || encoding == 2) {
      while (p + 1 < frame.length && !(frame[p] == 0 && frame[p + 1] == 0)) {
        p += 2;
      }
      p += 2;
    } else {
      while (p < frame.length && frame[p] != 0) {
        p++;
      }
      p += 1;
    }
    if (p >= frame.length) return null;
    return Uint8List.fromList(frame.sublist(p));
  }

  static String? _decodeId3Text(Uint8List frame) {
    if (frame.length < 2) return null;
    final encoding = frame[0];
    final body = frame.sublist(1);
    final String raw;
    if (encoding == 3) {
      raw = utf8.decode(body, allowMalformed: true);
    } else if (encoding == 1 || encoding == 2) {
      raw = _decodeUtf16(body, defaultBigEndian: encoding == 2);
    } else {
      raw = latin1.decode(body, allowInvalid: true);
    }
    final cleaned = raw.replaceAll('\u0000', '').trim();
    return cleaned.isEmpty ? null : cleaned;
  }

  static String _decodeUtf16(Uint8List bytes, {required bool defaultBigEndian}) {
    if (bytes.length < 2) return '';
    var offset = 0;
    var bigEndian = defaultBigEndian;
    if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
      bigEndian = true;
      offset = 2;
    } else if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
      bigEndian = false;
      offset = 2;
    }
    final units = <int>[];
    for (var i = offset; i + 1 < bytes.length; i += 2) {
      final codeUnit = bigEndian
          ? (bytes[i] << 8) | bytes[i + 1]
          : bytes[i] | (bytes[i + 1] << 8);
      if (codeUnit == 0) break;
      units.add(codeUnit);
    }
    return String.fromCharCodes(units);
  }

  static Uint8List? _parseFlacPicture(Uint8List bytes) {
    var pos = 4;
    while (pos + 4 <= bytes.length) {
      final header = bytes[pos];
      final isLast = (header & 0x80) != 0;
      final blockType = header & 0x7F;
      final len = (bytes[pos + 1] << 16) | (bytes[pos + 2] << 8) | bytes[pos + 3];
      pos += 4;
      if (pos + len > bytes.length) break;
      if (blockType == 6) {
        return _parseFlacPictureBlock(
          Uint8List.sublistView(bytes, pos, pos + len),
        );
      }
      pos += len;
      if (isLast) break;
    }
    return null;
  }

  static Uint8List? _parseFlacPictureBlock(Uint8List block) {
    if (block.length < 32) return null;
    final bd = ByteData.sublistView(block);
    var p = 4; // skip picture type
    final mimeLen = bd.getUint32(p, Endian.big);
    p += 4 + mimeLen;
    if (p + 4 > block.length) return null;
    final descLen = bd.getUint32(p, Endian.big);
    p += 4 + descLen + 16; // skip width, height, depth, colors
    if (p + 4 > block.length) return null;
    final dataLen = bd.getUint32(p, Endian.big);
    p += 4;
    if (dataLen <= 0 || p + dataLen > block.length) return null;
    return Uint8List.fromList(block.sublist(p, p + dataLen));
  }

  static Uint8List? _parseMp4Covr(Uint8List bytes) {
    // Scan top-level & nested atoms for 'covr' -> 'data' payload.
    return _scanMp4Atoms(bytes, 0, bytes.length, 0);
  }

  static const int _maxMp4Depth = 16;

  static Uint8List? _scanMp4Atoms(
    Uint8List bytes,
    int start,
    int end,
    int depth,
  ) {
    if (depth > _maxMp4Depth) return null;
    final bd = ByteData.sublistView(bytes);
    var pos = start;
    while (pos + 8 <= end) {
      var size = bd.getUint32(pos, Endian.big);
      final type = String.fromCharCodes(bytes.sublist(pos + 4, pos + 8));
      var headerLen = 8;
      if (size == 1 && pos + 16 <= end) {
        size = bd.getUint64(pos + 8, Endian.big);
        headerLen = 16;
      } else if (size == 0) {
        size = end - pos;
      }
      // Overflow-safe subtraction bounds check (prevents 64-bit largesize wrap).
      if (size < headerLen || size > end - pos) break;

      final bodyStart = pos + headerLen;
      final bodyEnd = pos + size;

      if (type == 'covr') {
        // Inside covr, find 'data' atom (skip 8 bytes flags+locale).
        var dp = bodyStart;
        while (dp + 16 <= bodyEnd) {
          final dSize = bd.getUint32(dp, Endian.big);
          final dType = String.fromCharCodes(bytes.sublist(dp + 4, dp + 8));
          if (dSize < 16 || dSize > bodyEnd - dp) break;
          if (dType == 'data') {
            return Uint8List.fromList(bytes.sublist(dp + 16, dp + dSize));
          }
          dp += dSize;
        }
      } else if (type == 'moov' || type == 'udta' || type == 'ilst') {
        final found = _scanMp4Atoms(bytes, bodyStart, bodyEnd, depth + 1);
        if (found != null) return found;
      } else if (type == 'meta' && bodyStart + 4 <= bodyEnd) {
        final found = _scanMp4Atoms(bytes, bodyStart + 4, bodyEnd, depth + 1);
        if (found != null) return found;
      }
      pos = bodyEnd;
    }
    return null;
  }

  static Uint8List? _parseOggPicture(Uint8List bytes) {
    // Search first 256 KiB for Vorbis comment `METADATA_BLOCK_PICTURE=<b64>`.
    const maxAttempts = 8;
    const maxCommentBytes = 2 * 1024 * 1024;
    final scanLen = math.min(bytes.length, 256 * 1024);
    final marker = ascii.encode('METADATA_BLOCK_PICTURE=');
    var attempts = 0;
    for (var i = 4; i + marker.length < scanLen; i++) {
      var matched = true;
      for (var j = 0; j < marker.length; j++) {
        if (bytes[i + j] != marker[j]) {
          matched = false;
          break;
        }
      }
      if (!matched) continue;
      if (++attempts > maxAttempts) break;
      final commentLen = ByteData.sublistView(bytes).getUint32(
        i - 4,
        Endian.little,
      );
      if (commentLen <= marker.length || commentLen > maxCommentBytes) {
        continue;
      }
      final b64Start = i + marker.length;
      final b64End = math.min(bytes.length, i + commentLen);
      if (b64End <= b64Start) continue;
      try {
        final b64 = ascii.decode(bytes.sublist(b64Start, b64End));
        final raw = base64Decode(b64);
        return _parseFlacPictureBlock(raw);
      } catch (_) {}
    }
    return null;
  }

  static int _syncSafe32(Uint8List b, int offset) =>
      ((b[offset] & 0x7F) << 21) |
      ((b[offset + 1] & 0x7F) << 14) |
      ((b[offset + 2] & 0x7F) << 7) |
      (b[offset + 3] & 0x7F);
}
