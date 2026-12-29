import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Cache key for [VaultThumbnailImageProvider] in Flutter's global
/// `ImageCache`.
@immutable
final class VaultThumbnailCacheKey {
  const VaultThumbnailCacheKey({
    required this.boxId,
    required this.itemId,
    required this.cacheWidth,
  });

  final String boxId;
  final String itemId;
  final int cacheWidth;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VaultThumbnailCacheKey &&
          other.boxId == boxId &&
          other.itemId == itemId &&
          other.cacheWidth == cacheWidth;

  @override
  int get hashCode => Object.hash(boxId, itemId, cacheWidth);
}

/// Shared `ImageProvider` for encrypted vault thumbnails backed by Flutter's
/// `ImageCache` so browser tiles, Hero flights, and viewers resolve cached
/// textures synchronously on frame 0 without black flashes.
final class VaultThumbnailImageProvider
    extends ImageProvider<VaultThumbnailCacheKey> {
  const VaultThumbnailImageProvider({
    required this.boxId,
    required this.itemId,
    required this.cacheWidth,
    required this.loadThumbnail,
  });

  /// Canonical decode width shared across photo masonry tiles, Hero shuttles,
  /// and `PhotoViewerView` so textures hit the same `ImageCache` entry.
  static const int photoThumbnailMaxWidth = 720;

  final String boxId;
  final String itemId;
  final int cacheWidth;
  final Future<Uint8List?> Function(String itemId) loadThumbnail;

  @override
  Future<VaultThumbnailCacheKey> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<VaultThumbnailCacheKey>(
      VaultThumbnailCacheKey(
        boxId: boxId,
        itemId: itemId,
        cacheWidth: cacheWidth,
      ),
    );
  }

  @override
  ImageStreamCompleter loadImage(
    VaultThumbnailCacheKey key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode),
      scale: 1.0,
      debugLabel:
          'VaultThumbnail(${key.boxId}/${key.itemId}@${key.cacheWidth})',
    );
  }

  Future<ui.Codec> _loadAsync(
    VaultThumbnailCacheKey key,
    ImageDecoderCallback decode,
  ) async {
    final bytes = await loadThumbnail(key.itemId);
    if (bytes == null || bytes.isEmpty) {
      PaintingBinding.instance.imageCache.evict(key);
      throw StateError('No thumbnail bytes available for ${key.itemId}.');
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(
      buffer,
      getTargetSize: (int intrinsicWidth, int intrinsicHeight) {
        if (key.cacheWidth > 0 && intrinsicWidth > key.cacheWidth) {
          return ui.TargetImageSize(width: key.cacheWidth);
        }
        return const ui.TargetImageSize();
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VaultThumbnailImageProvider &&
          other.boxId == boxId &&
          other.itemId == itemId &&
          other.cacheWidth == cacheWidth;

  @override
  int get hashCode => Object.hash(boxId, itemId, cacheWidth);
}
