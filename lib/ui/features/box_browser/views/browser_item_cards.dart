import 'dart:ui' as ui;

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';

/// Minimalist Masonry tile card supporting:
/// - Editorial frosted-bar masonry folder tiles (`FannedFolderCard`, matching
///   the grid's zoom-responsive superellipse `cornerRadius`)
/// - `2:3` comic covers with soft bottom gradient title + slim progress bar
/// - Pure, borderless full-bleed photos & videos with Apple Photos–style
///   tabular white duration numerals
/// - Compact `1:1` audio tiles with waveform emblem & tabular duration
/// - Apple Photos–style concentric sapphire `GlassSelectionHalo` on selected items.
class BrowserMasonryTile extends StatefulWidget {
  const BrowserMasonryTile({
    super.key,
    this.boxId = '',
    required this.item,
    required this.selected,
    required this.selectionMode,
    required this.loadThumbnail,
    required this.onTap,
    required this.onLongPress,
    this.folderItemCount = 0,
    this.folderPreviewItemIds = const [],
    this.cornerRadius = 10.0,
    this.searchFolderPath,
    this.onTapDown,
    this.onSecondaryTapDown,
    this.onToggleSelect,
  });

  final String boxId;
  final VaultItem item;
  final bool selected;
  final bool selectionMode;
  final Future<Uint8List?> Function(String itemId) loadThumbnail;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final int folderItemCount;
  final List<String> folderPreviewItemIds;
  final double cornerRadius;
  final String? searchFolderPath;
  final GestureTapDownCallback? onTapDown;
  final GestureTapDownCallback? onSecondaryTapDown;
  final VoidCallback? onToggleSelect;

  static double aspectRatioFor(VaultItem item) {
    if (item.isFolder) return FannedFolderCard.defaultAspectRatio;
    return switch (item.kind) {
      VaultItemKind.comic => 2 / 3,
      VaultItemKind.audio || VaultItemKind.file => 1.0,
      _ => item.aspectRatio.clamp(0.66, 1.68),
    };
  }

  @override
  State<BrowserMasonryTile> createState() => _BrowserMasonryTileState();
}

class _BrowserMasonryTileState extends State<BrowserMasonryTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final previewWidgets = item.isFolder
        ? [
            for (final previewId in widget.folderPreviewItemIds.take(4))
              _FolderPreviewThumb(
                boxId: widget.boxId,
                itemId: previewId,
                loadThumbnail: widget.loadThumbnail,
              ),
          ]
        : const <Widget>[];

    Widget card = item.isFolder
        ? FannedFolderCard(
            title: item.name,
            itemCount: widget.folderItemCount,
            previews: previewWidgets,
            cornerRadius: widget.cornerRadius,
          )
        : _MediaItemCard(
            boxId: widget.boxId,
            item: item,
            cornerRadius: widget.cornerRadius,
            searchFolderPath: widget.searchFolderPath,
            loadThumbnail: widget.loadThumbnail,
          );

    if (!item.isFolder && item.isPhoto && widget.boxId.isNotEmpty) {
      card = Hero(
        tag: 'vault-item-${widget.boxId}-${item.id}',
        child: card,
      );
    }

    if (item.isFolder &&
        widget.searchFolderPath != null &&
        widget.searchFolderPath!.isNotEmpty) {
      card = Stack(
        fit: StackFit.passthrough,
        children: [
          card,
          _SearchFolderBreadcrumbBadge(pathLabel: widget.searchFolderPath!),
        ],
      );
    }

    if (_hovered && !widget.selectionMode && widget.onToggleSelect != null) {
      card = Stack(
        fit: StackFit.passthrough,
        children: [
          card,
          Positioned(
            left: 8,
            top: 8,
            child: Semantics(
              button: true,
              label: widget.selected ? 'Deselect ${item.name}' : 'Select ${item.name}',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onToggleSelect,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.selected
                        ? AppTheme.accentBlue
                        : Colors.black.withValues(alpha: 0.45),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.85),
                      width: 1.4,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: widget.selected
                      ? const Icon(
                          Icons.check_rounded,
                          size: 13,
                          color: Colors.white,
                        )
                      : null,
                ),
              ),
            ),
          ),
        ],
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GlassSelectionHalo(
        selected: widget.selected,
        selectionMode: widget.selectionMode,
        borderRadius: widget.cornerRadius,
        child: GestureDetector(
          onTapDown: widget.onTapDown,
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          onSecondaryTapDown: widget.onSecondaryTapDown,
          child: card,
        ),
      ),
    );
  }
}

class _MediaItemCard extends StatelessWidget {
  const _MediaItemCard({
    required this.boxId,
    required this.item,
    required this.cornerRadius,
    required this.loadThumbnail,
    this.searchFolderPath,
  });

  final String boxId;
  final VaultItem item;
  final double cornerRadius;
  final Future<Uint8List?> Function(String itemId) loadThumbnail;
  final String? searchFolderPath;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);
    final aspect = switch (item.kind) {
      VaultItemKind.comic => 2 / 3,
      VaultItemKind.audio || VaultItemKind.file => 1.0,
      _ => item.aspectRatio.clamp(0.66, 1.68),
    };
    final mediaFraction = item.mediaProgress?.fraction ?? 0.0;
    final showMediaProgress =
        (item.isVideo || item.isAudio) &&
        mediaFraction > 0.02 &&
        mediaFraction < 0.95;

    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(cornerRadius),
      child: AspectRatio(
        aspectRatio: aspect,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _AsyncVaultThumbnail(
              boxId: boxId,
              item: item,
              loadThumbnail: loadThumbnail,
            ),
            if (searchFolderPath != null && searchFolderPath!.isNotEmpty)
              _SearchFolderBreadcrumbBadge(pathLabel: searchFolderPath!),
            if (item.isComic)
              _ComicCoverOverlay(item: item)
            else if ((item.isVideo || item.isAudio) &&
                item.formattedDuration != null)
              Positioned(
                right: 8,
                bottom: showMediaProgress ? 10 : 7,
                child: Text(
                  item.formattedDuration!,
                  style: const TextStyle(
                    fontSize: 11.5,
                    height: 1.0,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                    fontFeatures: [FontFeature.tabularFigures()],
                    shadows: [
                      Shadow(color: Color(0xBB000000), blurRadius: 6),
                      Shadow(
                        color: Color(0x88000000),
                        blurRadius: 2,
                        offset: Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
            if (showMediaProgress)
              Positioned(
                left: 8,
                right: 8,
                bottom: 5,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: SizedBox(
                    height: 2.5,
                    child: LinearProgressIndicator(
                      value: mediaFraction,
                      backgroundColor: const Color(0x45FFFFFF),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Color(0xFF409CFF),
                      ),
                    ),
                  ),
                ),
              ),
            if (item.kind == VaultItemKind.file)
              Positioned(
                left: 10,
                right: 10,
                bottom: 10,
                child: Text(
                  item.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: labelPrimary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SearchFolderBreadcrumbBadge extends StatelessWidget {
  const _SearchFolderBreadcrumbBadge({required this.pathLabel});

  final String pathLabel;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 8,
      right: 8,
      top: 8,
      child: Align(
        alignment: Alignment.topLeft,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: const Color(0x9E000000),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            pathLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

class _ComicCoverOverlay extends StatelessWidget {
  const _ComicCoverOverlay({required this.item});

  final VaultItem item;

  @override
  Widget build(BuildContext context) {
    final progress = item.comicProgress;
    final frac = (progress != null && progress.totalPages > 0)
        ? ((progress.pageIndex + 1) / progress.totalPages).clamp(0.0, 1.0)
        : 0.0;

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x00000000), Color(0x9A000000)],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 22, 10, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                  color: Colors.white,
                ),
              ),
              if (frac > 0) ...[
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: SizedBox(
                    height: 2,
                    child: LinearProgressIndicator(
                      value: frac,
                      backgroundColor: const Color(0x40FFFFFF),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Color(0xFF409CFF),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

int _quantizedCacheWidth(BuildContext context, BoxConstraints constraints) {
  final dpr = MediaQuery.devicePixelRatioOf(context);
  final rawWidth = constraints.maxWidth.isFinite && constraints.maxWidth > 0
      ? (constraints.maxWidth * dpr).round()
      : 256;
  // Quantize to 64px buckets so minor resizes reuse cached textures while
  // bounding decoded RGBA size for large fallback comic covers.
  return (((rawWidth + 63) ~/ 64) * 64).clamp(128, 960);
}

class _FolderPreviewThumb extends StatelessWidget {
  const _FolderPreviewThumb({
    required this.boxId,
    required this.itemId,
    required this.loadThumbnail,
  });

  final String boxId;
  final String itemId;
  final Future<Uint8List?> Function(String itemId) loadThumbnail;

  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(
      color: GlassTheme.colorsOf(context).trackFill,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        return Image(
          image: _VaultThumbnailImageProvider(
            boxId: boxId,
            itemId: itemId,
            cacheWidth: _quantizedCacheWidth(context, constraints),
            loadThumbnail: loadThumbnail,
          ),
          fit: BoxFit.cover,
          gaplessPlayback: true,
          frameBuilder: (ctx, child, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded || frame != null) return child;
            return placeholder;
          },
          errorBuilder: (_, _, _) => placeholder,
        );
      },
    );
  }
}

class _AsyncVaultThumbnail extends StatelessWidget {
  const _AsyncVaultThumbnail({
    required this.boxId,
    required this.item,
    required this.loadThumbnail,
  });

  final String boxId;
  final VaultItem item;
  final Future<Uint8List?> Function(String itemId) loadThumbnail;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardFill = isDark ? const Color(0xFF16181F) : const Color(0xFFEAECEF);
    final cardBorder = isDark
        ? const Color(0x1EFFFFFF)
        : const Color(0x14000000);
    final labelSecondary = isDark
        ? AppTheme.labelSecondary
        : const Color(0xFF6E6E73);

    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        color: cardFill,
        border: Border.all(color: cardBorder, width: 0.5),
      ),
      child: Center(
        child: switch (item.kind) {
          VaultItemKind.comic => GlassIcon.library(
            size: 28,
            color: labelSecondary,
          ),
          VaultItemKind.photo => GlassIcon.photoLibrary(
            size: 26,
            color: labelSecondary,
          ),
          VaultItemKind.video => Icon(
            Icons.videocam_outlined,
            size: 28,
            color: labelSecondary,
          ),
          VaultItemKind.audio => GlassIcon.waveform(
            size: 26,
            color: labelSecondary,
          ),
          _ => GlassIcon.document(size: 24, color: labelSecondary),
        },
      ),
    );

    if (!item.hasThumbnail) return placeholder;

    return LayoutBuilder(
      builder: (context, constraints) {
        return Image(
          image: _VaultThumbnailImageProvider(
            boxId: boxId,
            itemId: item.id,
            cacheWidth: _quantizedCacheWidth(context, constraints),
            loadThumbnail: loadThumbnail,
          ),
          fit: BoxFit.cover,
          gaplessPlayback: true,
          frameBuilder: (ctx, child, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded || frame != null) return child;
            return placeholder;
          },
          errorBuilder: (_, _, _) => placeholder,
        );
      },
    );
  }
}

@immutable
final class _VaultThumbnailCacheKey {
  const _VaultThumbnailCacheKey({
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
      other is _VaultThumbnailCacheKey &&
          other.boxId == boxId &&
          other.itemId == itemId &&
          other.cacheWidth == cacheWidth;

  @override
  int get hashCode => Object.hash(boxId, itemId, cacheWidth);
}

final class _VaultThumbnailImageProvider
    extends ImageProvider<_VaultThumbnailCacheKey> {
  const _VaultThumbnailImageProvider({
    required this.boxId,
    required this.itemId,
    required this.cacheWidth,
    required this.loadThumbnail,
  });

  final String boxId;
  final String itemId;
  final int cacheWidth;
  final Future<Uint8List?> Function(String itemId) loadThumbnail;

  @override
  Future<_VaultThumbnailCacheKey> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<_VaultThumbnailCacheKey>(
      _VaultThumbnailCacheKey(
        boxId: boxId,
        itemId: itemId,
        cacheWidth: cacheWidth,
      ),
    );
  }

  @override
  ImageStreamCompleter loadImage(
    _VaultThumbnailCacheKey key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode),
      scale: 1.0,
      debugLabel: 'VaultThumbnail(${key.boxId}/${key.itemId}@${key.cacheWidth})',
    );
  }

  Future<ui.Codec> _loadAsync(
    _VaultThumbnailCacheKey key,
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
      other is _VaultThumbnailImageProvider &&
          other.boxId == boxId &&
          other.itemId == itemId &&
          other.cacheWidth == cacheWidth;

  @override
  int get hashCode => Object.hash(boxId, itemId, cacheWidth);
}
