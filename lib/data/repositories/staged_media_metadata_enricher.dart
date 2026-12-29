import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:tamalock_native_ffi/tamalock_native_ffi.dart';

import '../../core/crypto/pq_crypto.dart';
import '../../core/media/audio_metadata_extractor.dart';
import '../../platform/cross_platform_image_decoder.dart';
import '../../core/storage/native_file_handles.dart';
import '../../core/models/vault_models.dart';
import '../../platform/cross_platform_pdf_reader.dart';
import '../../core/media/encrypted_cbz_reader.dart';
import 'comic_reader_session_manager.dart';

/// Result of inspecting a staged import file for metadata and cover artwork.
/// Always call [dispose] in a `finally` block to zeroize any owned thumbnail
/// buffer allocated during enrichment.
final class EnrichedStagedMedia {
  const EnrichedStagedMedia({
    required this.thumbnailBytes,
    required this._ownedThumbnailBytes,
    required this.width,
    required this.height,
    required this.exif,
  });

  final Uint8List? thumbnailBytes;
  final Uint8List? _ownedThumbnailBytes;
  final int? width;
  final int? height;
  final Map<String, dynamic> exif;

  void dispose() {
    final owned = _ownedThumbnailBytes;
    if (owned != null) {
      PqCrypto.zeroize(owned);
    }
  }
}

/// Extracts bounded metadata, dimensions, and normalized cover/artwork
/// thumbnails from staged import files while guaranteeing buffer zeroization.
abstract final class StagedMediaMetadataEnricher {
  static const int _maxAudioHeaderBytes = 2 * 1024 * 1024;
  static const int _maxFallbackCoverBytes = 2 * 1024 * 1024;
  static const int _maxPdfBytes = 256 * 1024 * 1024;

  static Future<EnrichedStagedMedia> enrich({
    required StagedImportFile file,
    required File source,
  }) async {
    Uint8List? thumb = file.thumbnailBytes;
    Uint8List? ownedThumb;
    var thumbNormalized = false;
    int? width = file.width;
    int? height = file.height;
    Map<String, dynamic> exif = const {};

    try {
      if (file.kind == VaultItemKind.audio && await source.exists()) {
        final audio = await _extractAudio(source, needsArtwork: thumb == null);
        if (thumb == null && audio.artwork != null) {
          thumb = audio.artwork;
          ownedThumb = audio.artwork;
        }
        exif = audio.exif;
      } else if (file.kind == VaultItemKind.comic &&
          thumb == null &&
          await source.exists()) {
        final cover = await _extractComicCover(file.name, source);
        width ??= cover.width;
        height ??= cover.height;
        if (cover.thumbnail != null) {
          thumb = cover.thumbnail;
          ownedThumb = cover.thumbnail;
          thumbNormalized = cover.normalized;
        }
      }

      if (thumb != null && !thumbNormalized) {
        final prev = thumb;
        final normalized = await CrossPlatformImageDecoder.normalizeForFlutter(
          prev,
        );
        if (!identical(normalized, prev)) {
          if (identical(ownedThumb, prev)) {
            PqCrypto.zeroize(prev);
          }
          ownedThumb = normalized;
        }
        thumb = normalized;
      }

      final result = EnrichedStagedMedia(
        thumbnailBytes: thumb,
        ownedThumbnailBytes: ownedThumb,
        width: width,
        height: height,
        exif: exif,
      );
      ownedThumb = null;
      return result;
    } finally {
      if (ownedThumb != null) {
        PqCrypto.zeroize(ownedThumb);
      }
    }
  }

  static Future<({Uint8List? artwork, Map<String, dynamic> exif})>
  _extractAudio(File source, {required bool needsArtwork}) async {
    Uint8List? headerBytes;
    try {
      headerBytes = await _readFilePrefix(source, _maxAudioHeaderBytes);
      final meta = await AudioMetadataExtractor.extractFromFile(
        source,
        includeArtwork: needsArtwork,
        headerPrefixBytes: headerBytes,
      );
      return (
        artwork: needsArtwork ? meta.artworkBytes : null,
        exif: {
          'waveform': meta.waveformBars,
          if (meta.title != null) 'title': meta.title,
          if (meta.artist != null) 'artist': meta.artist,
          if (meta.album != null) 'album': meta.album,
        },
      );
    } catch (_) {
      return (artwork: null, exif: const <String, dynamic>{});
    } finally {
      if (headerBytes != null) {
        PqCrypto.zeroize(headerBytes);
      }
    }
  }

  static Future<
    ({Uint8List? thumbnail, int? width, int? height, bool normalized})
  >
  _extractComicCover(String name, File source) async {
    final lower = name.toLowerCase();
    if (lower.endsWith('.cbz') || lower.endsWith('.zip')) {
      return _extractCbzCover(source);
    }
    if (lower.endsWith('.pdf')) {
      return _extractPdfCover(source);
    }
    if ((lower.endsWith('.cbr') ||
            lower.endsWith('.rar') ||
            lower.endsWith('.cb7') ||
            lower.endsWith('.7z')) &&
        TamalockArchiveFfi.isAvailable) {
      return _extractFfiArchiveCover(source);
    }
    return (thumbnail: null, width: null, height: null, normalized: false);
  }

  static Future<
    ({Uint8List? thumbnail, int? width, int? height, bool normalized})
  >
  _extractCbzCover(File source) async {
    RegularFileReader? readerHandle;
    try {
      final opened = await NativeFileHandles.openRegularFileReadOnly(source);
      readerHandle = opened;
      final totalSize = await opened.length();
      final reader = await EncryptedCbzReader.open(
        totalSize: totalSize,
        readRange: (offset, length) async {
          await opened.setPosition(offset);
          return opened.read(length);
        },
      );
      if (reader.pages.isEmpty) {
        return (thumbnail: null, width: null, height: null, normalized: false);
      }
      final coverBytes = await reader.readPageBytes(0);
      var keepCover = false;
      try {
        if (coverBytes.isEmpty) {
          return (
            thumbnail: null,
            width: null,
            height: null,
            normalized: false,
          );
        }
        final dims = EncryptedCbzReader.sniffDimensions(coverBytes);
        // Cap raw fallback cover thumbnail size (2 MiB) so huge unresized
        // manga scans do not bloat encrypted thumbnail blobs or RAM cache.
        if (coverBytes.length <= _maxFallbackCoverBytes) {
          keepCover = true;
          return (
            thumbnail: coverBytes,
            width: dims?.width,
            height: dims?.height,
            normalized: false,
          );
        }
        return (
          thumbnail: null,
          width: dims?.width,
          height: dims?.height,
          normalized: false,
        );
      } finally {
        if (!keepCover) {
          PqCrypto.zeroize(coverBytes);
        }
      }
    } catch (_) {
      // Leave cover thumbnail absent if archive is malformed.
      return (thumbnail: null, width: null, height: null, normalized: false);
    } finally {
      await readerHandle?.close();
    }
  }

  static Future<
    ({Uint8List? thumbnail, int? width, int? height, bool normalized})
  >
  _extractPdfCover(File source) async {
    try {
      final pdfBytes = await NativeFileHandles.readBoundedRegularFile(
        source,
        maxBytes: _maxPdfBytes,
      );
      if (pdfBytes.isEmpty) {
        return (thumbnail: null, width: null, height: null, normalized: false);
      }
      try {
        final reader = await CrossPlatformPdfReader.openFromBytes(pdfBytes);
        if (reader == null) {
          return (
            thumbnail: null,
            width: null,
            height: null,
            normalized: false,
          );
        }
        try {
          if (reader.pageCount <= 0) {
            return (
              thumbnail: null,
              width: null,
              height: null,
              normalized: false,
            );
          }
          final page = reader.pages.first;
          final rendered = await reader.renderPagePng(
            0,
            maxPixelDimension: 480,
          );
          return (
            thumbnail: rendered,
            width: page.width?.round(),
            height: page.height?.round(),
            normalized: false,
          );
        } finally {
          await reader.close();
        }
      } finally {
        PqCrypto.zeroize(pdfBytes);
      }
    } catch (_) {
      // Leave cover thumbnail absent if PDFium is unavailable or PDF malformed.
      return (thumbnail: null, width: null, height: null, normalized: false);
    }
  }

  static Future<
    ({Uint8List? thumbnail, int? width, int? height, bool normalized})
  >
  _extractFfiArchiveCover(File source) async {
    try {
      final archiveBytes = await NativeFileHandles.readBoundedRegularFile(
        source,
        maxBytes: TamalockArchiveFfi.maxArchiveBytes,
      );
      if (archiveBytes.isEmpty) {
        return (thumbnail: null, width: null, height: null, normalized: false);
      }
      try {
        final pages = await Isolate.run(() {
          try {
            return TamalockArchiveFfi.tryLoad()?.extractImagePages(
              archiveBytes,
              coverOnly: true,
            );
          } finally {
            PqCrypto.zeroize(archiveBytes);
          }
        });
        if (pages == null || pages.isEmpty) {
          return (
            thumbnail: null,
            width: null,
            height: null,
            normalized: false,
          );
        }
        try {
          final coverBytes =
              await CrossPlatformImageDecoder.normalizeForFlutter(
                pages.first.bytes,
              );
          try {
            final dims = EncryptedCbzReader.sniffDimensions(coverBytes);
            final thumb = coverBytes.length <= _maxFallbackCoverBytes
                ? Uint8List.fromList(coverBytes)
                : null;
            return (
              thumbnail: thumb,
              width: dims?.width,
              height: dims?.height,
              normalized: thumb != null,
            );
          } finally {
            if (!identical(coverBytes, pages.first.bytes)) {
              PqCrypto.zeroize(coverBytes);
            }
          }
        } finally {
          ComicReaderSessionManager.zeroizeArchivePages(pages);
        }
      } finally {
        PqCrypto.zeroize(archiveBytes);
      }
    } catch (_) {
      // Leave cover thumbnail absent if archive is malformed.
      return (thumbnail: null, width: null, height: null, normalized: false);
    }
  }

  static Future<Uint8List> _readFilePrefix(File file, int maxBytes) async {
    final reader = await NativeFileHandles.openRegularFileReadOnly(file);
    try {
      final total = await reader.length();
      final toRead = total < maxBytes ? total : maxBytes;
      return await reader.read(toRead);
    } finally {
      await reader.close();
    }
  }
}
