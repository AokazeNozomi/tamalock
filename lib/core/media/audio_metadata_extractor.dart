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
          final meta = readMetadata(File(path), getImage: includeArtwork);
          Uint8List? selectedArt;
          if (includeArtwork && meta.pictures.isNotEmpty) {
            final chosen = meta.pictures.firstWhere(
              (p) => p.pictureType == PictureType.coverFront,
              orElse: () => meta.pictures.first,
            );
            selectedArt = Uint8List.fromList(chosen.bytes);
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
