import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';

import '../crypto/pq_crypto.dart';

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

/// Audio metadata & artwork extractor backed by `audio_metadata_reader`
/// (executed inside a background isolate strictly on non-symlink pre-encryption
/// staged files) plus a compact peak-envelope waveform sampler.
abstract final class AudioMetadataExtractor {
  static const int maxTagChars = 512;
  static const int maxArtworkBytes = 8 * 1024 * 1024;
  static const int _maxMetadataBlockBytes = 16 * 1024 * 1024;
  static const int _maxFrames = 2048;
  static const int _maxFlacBlocks = 1024;
  static const int _maxRiffChunks = 4096;
  static final RegExp _asciiControlChars = RegExp(r'[\x00-\x1F\x7F]');

  /// Extracts title/artist/album tags and optional cover artwork from [file]
  /// (rejecting symlinks and non-regular files) while computing waveform bars
  /// from [headerPrefixBytes] when provided.
  static Future<ExtractedAudioMetadata> extractFromFile(
    File file, {
    bool includeArtwork = true,
    int barCount = 96,
    Uint8List? headerPrefixBytes,
  }) async {
    final waveform = headerPrefixBytes == null
        ? const <double>[]
        : computeWaveformBars(headerPrefixBytes, barCount: barCount);
    final path = file.path;

    try {
      if (await FileSystemEntity.isLink(path)) {
        return ExtractedAudioMetadata(waveformBars: waveform);
      }
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file) {
        return ExtractedAudioMetadata(waveformBars: waveform);
      }

      final parsed = await Isolate.run(() {
        try {
          final raf = File(path).openSync();
          final bool safeBounds;
          try {
            safeBounds = _hasSafeContainerBounds(
              raf,
              raf.lengthSync(),
              includeArtwork: includeArtwork,
            );
          } finally {
            raf.closeSync();
          }
          if (!safeBounds) {
            return (title: null, artist: null, album: null, artwork: null);
          }

          final meta = readMetadata(File(path), getImage: includeArtwork);
          Uint8List? selectedArt;
          try {
            if (includeArtwork && meta.pictures.isNotEmpty) {
              final chosen = meta.pictures.firstWhere(
                (p) => p.pictureType == PictureType.coverFront,
                orElse: () => meta.pictures.first,
              );
              if (chosen.bytes.isNotEmpty &&
                  chosen.bytes.length <= maxArtworkBytes) {
                selectedArt = Uint8List.fromList(chosen.bytes);
              }
            }
          } finally {
            for (final pic in meta.pictures) {
              PqCrypto.zeroize(pic.bytes);
            }
          }
          return (
            title: _sanitizeTag(meta.title),
            artist: _sanitizeTag(meta.artist),
            album: _sanitizeTag(meta.album),
            artwork: selectedArt,
          );
        } catch (_) {
          return (title: null, artist: null, album: null, artwork: null);
        }
      });

      return ExtractedAudioMetadata(
        artworkBytes: parsed.artwork,
        waveformBars: waveform,
        title: parsed.title,
        artist: parsed.artist,
        album: parsed.album,
      );
    } catch (_) {
      return ExtractedAudioMetadata(waveformBars: waveform);
    }
  }

  static bool _hasSafeContainerBounds(
    RandomAccessFile raf,
    int fileLength, {
    required bool includeArtwork,
  }) {
    if (fileLength <= 0) return false;
    raf.setPositionSync(0);
    final magic = raf.readSync(math.min(12, fileLength));
    if (magic.length >= 3 &&
        magic[0] == 0x49 && // I
        magic[1] == 0x44 && // D
        magic[2] == 0x33) {
      return _validateId3v2At(raf, offset: 0, limit: fileLength);
    }
    if (magic.length >= 4 &&
        magic[0] == 0x66 && // f
        magic[1] == 0x4C && // L
        magic[2] == 0x61 && // a
        magic[3] == 0x43) {
      return _validateFlac(raf, fileLength, includeArtwork: includeArtwork);
    }
    if (magic.length >= 12 &&
        magic[0] == 0x52 && // R
        magic[1] == 0x49 && // I
        magic[2] == 0x46 && // F
        magic[3] == 0x46) {
      return _validateRiff(raf, fileLength);
    }
    if (magic.length >= 12 &&
        magic[0] == 0x46 && // F
        magic[1] == 0x4F && // O
        magic[2] == 0x52 && // R
        magic[3] == 0x4D && // M
        magic[8] == 0x41 && // A
        magic[9] == 0x49 && // I
        magic[10] == 0x46 && // F
        (magic[11] == 0x46 || magic[11] == 0x43)) {
      return _validateAiff(raf, fileLength);
    }
    return true;
  }

  static bool _validateId3v2At(
    RandomAccessFile raf, {
    required int offset,
    required int limit,
  }) {
    if (offset < 0 || limit - offset < 10) return false;
    raf.setPositionSync(offset);
    final header = raf.readSync(10);
    if (header.length < 10) return false;
    final majorVersion = header[3];
    if (majorVersion == 1) return true;
    final flags = header[5];
    final tagSize = _readSyncSafe28(header, 6);
    if (tagSize < 0 ||
        tagSize > _maxMetadataBlockBytes ||
        tagSize > limit - (offset + 10)) {
      return false;
    }
    final tagEnd = offset + 10 + tagSize;
    var pos = offset + 10;
    var logicalOffset = 10;
    if ((flags & 0x40) != 0) {
      if (limit - pos < 4) return false;
      raf.setPositionSync(pos);
      final extBytes = raf.readSync(4);
      if (extBytes.length < 4) return false;
      final extSize = _readUint32Be(extBytes, 0);
      if (extSize < 4 || extSize > limit - pos) return false;
      pos += extSize;
    }

    if (majorVersion == 3 || majorVersion == 4) {
      var frameCount = 0;
      while (logicalOffset < tagSize) {
        if (frameCount++ >= _maxFrames) return false;
        if (pos + 10 > limit) return false;
        raf.setPositionSync(pos);
        final frameHeader = raf.readSync(10);
        if (frameHeader.length < 10) return false;
        if (frameHeader.every((b) => b == 0)) return true;
        if (majorVersion == 4 &&
            ((frameHeader[4] & 0x80) != 0 ||
                (frameHeader[5] & 0x80) != 0 ||
                (frameHeader[6] & 0x80) != 0 ||
                (frameHeader[7] & 0x80) != 0)) {
          return false;
        }
        final frameSize = majorVersion == 4
            ? _readSyncSafe28(frameHeader, 4)
            : _readUint32Be(frameHeader, 4);
        final remaining = limit - (pos + 10);
        if (frameSize < 0 ||
            frameSize > _maxMetadataBlockBytes ||
            frameSize > remaining) {
          return false;
        }
        pos += 10 + frameSize;
        logicalOffset += 10 + frameSize;
      }
      return true;
    }

    if (majorVersion == 2) {
      var frameCount = 0;
      while (pos + 6 <= tagEnd) {
        if (frameCount++ >= _maxFrames) return false;
        raf.setPositionSync(pos);
        final frameHeader = raf.readSync(6);
        if (frameHeader.length < 6) return false;
        if (frameHeader.every((b) => b == 0)) return true;
        final frameSize =
            (frameHeader[3] << 16) | (frameHeader[4] << 8) | frameHeader[5];
        final remaining = tagEnd - (pos + 6);
        if (frameSize < 0 ||
            frameSize > _maxMetadataBlockBytes ||
            frameSize > remaining) {
          return false;
        }
        pos += 6 + frameSize;
      }
      return true;
    }

    return false;
  }

  static bool _validateFlac(
    RandomAccessFile raf,
    int fileLength, {
    required bool includeArtwork,
  }) {
    var pos = 4;
    for (var i = 0; i < _maxFlacBlocks; i++) {
      if (pos + 4 > fileLength) return false;
      raf.setPositionSync(pos);
      final header = raf.readSync(4);
      if (header.length < 4) return false;
      final isLast = (header[0] & 0x80) != 0;
      final type = header[0] & 0x7F;
      final blockLen = (header[1] << 16) | (header[2] << 8) | header[3];
      final dataStart = pos + 4;
      if (blockLen < 0 || blockLen > fileLength - dataStart) return false;
      final blockEnd = dataStart + blockLen;

      if (type == 4 && blockLen > _maxMetadataBlockBytes) {
        return false;
      }
      if (type == 6) {
        if (blockLen > _maxMetadataBlockBytes) return false;
        if (includeArtwork) {
          var p = dataStart;
          if (blockEnd - p < 8) return false;
          raf.setPositionSync(p);
          final head = raf.readSync(8);
          if (head.length < 8) return false;
          final mimeLen = _readUint32Be(head, 4);
          p += 8;
          if (mimeLen < 0 || mimeLen > blockEnd - p) return false;
          p += mimeLen;
          if (blockEnd - p < 4) return false;
          raf.setPositionSync(p);
          final descLenBytes = raf.readSync(4);
          if (descLenBytes.length < 4) return false;
          final descLen = _readUint32Be(descLenBytes, 0);
          p += 4;
          if (descLen < 0 || descLen > blockEnd - p - 20) return false;
          p += descLen + 16;
          raf.setPositionSync(p);
          final dataLenBytes = raf.readSync(4);
          if (dataLenBytes.length < 4) return false;
          final dataLen = _readUint32Be(dataLenBytes, 0);
          p += 4;
          if (dataLen < 0 ||
              dataLen > _maxMetadataBlockBytes ||
              dataLen > blockEnd - p) {
            return false;
          }
        }
      }

      pos = blockEnd;
      if (isLast) return true;
    }
    return false;
  }

  static bool _validateRiff(RandomAccessFile raf, int fileLength) {
    var pos = 12;
    for (var i = 0; i < _maxRiffChunks && pos + 8 <= fileLength; i++) {
      raf.setPositionSync(pos);
      final header = raf.readSync(8);
      if (header.length < 8) return false;
      final id = String.fromCharCodes(header.sublist(0, 4));
      final chunkSize = _readUint32Le(header, 4);
      final dataPos = pos + 8;
      if (chunkSize < 0 || chunkSize > fileLength - dataPos) return true;
      if (id != 'data' && chunkSize > _maxMetadataBlockBytes) return false;
      if (id == 'ID3 ' || id == 'id3 ') {
        if (chunkSize >= 10) {
          raf.setPositionSync(dataPos);
          final probe = raf.readSync(3);
          if (probe.length == 3 &&
              probe[0] == 0x49 &&
              probe[1] == 0x44 &&
              probe[2] == 0x33) {
            if (!_validateId3v2At(
              raf,
              offset: dataPos,
              limit: dataPos + chunkSize,
            )) {
              return false;
            }
          }
        }
      }
      pos = dataPos + chunkSize + (chunkSize.isOdd ? 1 : 0);
    }
    return pos + 8 > fileLength;
  }

  static bool _validateAiff(RandomAccessFile raf, int fileLength) {
    var pos = 12;
    for (var i = 0; i < _maxRiffChunks && pos + 8 <= fileLength; i++) {
      raf.setPositionSync(pos);
      final header = raf.readSync(8);
      if (header.length < 8) return false;
      final id = String.fromCharCodes(header.sublist(0, 4));
      final chunkSize = _readUint32Be(header, 4);
      final dataPos = pos + 8;
      if (chunkSize < 0 || chunkSize > fileLength - dataPos) return true;
      if ((id == 'COMM' ||
              id == 'NAME' ||
              id == 'AUTH' ||
              id == 'ANNO' ||
              id == '(c) ') &&
          chunkSize > _maxMetadataBlockBytes) {
        return false;
      }
      if (id == 'ID3 ' && chunkSize >= 10) {
        raf.setPositionSync(dataPos);
        final probe = raf.readSync(3);
        if (probe.length == 3 &&
            probe[0] == 0x49 &&
            probe[1] == 0x44 &&
            probe[2] == 0x33) {
          if (!_validateId3v2At(
            raf,
            offset: dataPos,
            limit: dataPos + chunkSize,
          )) {
            return false;
          }
        }
      }
      pos = dataPos + chunkSize + (chunkSize.isOdd ? 1 : 0);
    }
    return pos + 8 > fileLength;
  }

  static int _readSyncSafe28(Uint8List b, int offset) =>
      ((b[offset] & 0x7F) << 21) |
      ((b[offset + 1] & 0x7F) << 14) |
      ((b[offset + 2] & 0x7F) << 7) |
      (b[offset + 3] & 0x7F);

  static int _readUint32Be(Uint8List b, int offset) =>
      (b[offset] << 24) |
      (b[offset + 1] << 16) |
      (b[offset + 2] << 8) |
      b[offset + 3];

  static int _readUint32Le(Uint8List b, int offset) =>
      b[offset] |
      (b[offset + 1] << 8) |
      (b[offset + 2] << 16) |
      (b[offset + 3] << 24);

  /// Computes a normalized `[0.16..1.0]` acoustic bar envelope across [barCount]
  /// windows directly from audio bytes.
  static List<double> computeWaveformBars(
    Uint8List bytes, {
    int barCount = 96,
  }) {
    if (bytes.length < 128 || barCount <= 0) {
      return List<double>.filled(math.max(1, barCount), 0.35);
    }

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

    final out = List<double>.filled(barCount, 0.2);
    for (var i = 0; i < barCount; i++) {
      final left = raw[math.max(0, i - 1)];
      final mid = raw[i];
      final right = raw[math.min(barCount - 1, i + 1)];
      final smoothed = (left * 0.2 + mid * 0.6 + right * 0.2) / maxVal;
      out[i] = 0.16 + smoothed.clamp(0.0, 1.0) * 0.84;
    }
    return out;
  }

  static String? _sanitizeTag(String? raw) {
    if (raw == null) return null;
    final cleaned = raw.replaceAll(_asciiControlChars, '').trim();
    if (cleaned.isEmpty || cleaned.length > maxTagChars) return null;
    return cleaned;
  }
}
