import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../vault/vault_thumbnail_image_provider.dart';

/// Renders a single encrypted photo stage frame, showing cached or decrypted
/// full-resolution bytes with a thumbnail fallback while decoding and an
/// explicit preview placeholder if decoding fails.
class PhotoStageImage extends StatefulWidget {
  const PhotoStageImage({
    super.key,
    required this.boxId,
    required this.item,
    required this.cachedFullBytes,
    required this.hasKnownDimensions,
    required this.loadBytes,
    required this.loadThumbnail,
    required this.isZoomed,
    required this.targetPhysicalWidth,
    required this.targetPhysicalHeight,
  });

  final String boxId;
  final VaultItem item;
  final Uint8List? cachedFullBytes;
  final bool hasKnownDimensions;
  final Future<Uint8List> Function(VaultItem item) loadBytes;
  final Future<Uint8List?> Function(VaultItem item) loadThumbnail;
  final bool isZoomed;
  final int targetPhysicalWidth;
  final int targetPhysicalHeight;

  @override
  State<PhotoStageImage> createState() => _PhotoStageImageState();
}

class _PhotoStageImageState extends State<PhotoStageImage> {
  bool _hasPaintedImage = false;
  late Future<Uint8List> _bytesFuture;

  @override
  void initState() {
    super.initState();
    _bytesFuture = widget.loadBytes(widget.item);
  }

  @override
  void didUpdateWidget(covariant PhotoStageImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boxId != widget.boxId ||
        oldWidget.item.id != widget.item.id) {
      _hasPaintedImage = false;
      _bytesFuture = widget.loadBytes(widget.item);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final ImageProvider? thumbProvider = item.hasThumbnail
        ? VaultThumbnailImageProvider(
            boxId: widget.boxId,
            itemId: item.id,
            cacheWidth: VaultThumbnailImageProvider.photoThumbnailMaxWidth,
            loadThumbnail: (_) => widget.loadThumbnail(item),
          )
        : null;
    final fit = widget.hasKnownDimensions ? BoxFit.cover : BoxFit.contain;

    return FutureBuilder<Uint8List>(
      initialData: widget.cachedFullBytes,
      future: _bytesFuture,
      builder: (ctx, snap) {
        final bytes = snap.data;
        final isShowingFullRes = bytes != null && bytes.isNotEmpty;
        final ImageProvider? provider;
        if (isShowingFullRes) {
          final memoryProvider = MemoryImage(bytes);
          provider = widget.isZoomed
              ? memoryProvider
              : ResizeImage(
                  memoryProvider,
                  width: widget.targetPhysicalWidth,
                  height: widget.targetPhysicalHeight,
                  policy: ResizeImagePolicy.fit,
                  allowUpscaling: false,
                );
        } else if (snap.connectionState == ConnectionState.waiting &&
            thumbProvider != null) {
          provider = thumbProvider;
        } else {
          provider = null;
        }

        if (provider != null) {
          return Image(
            key: const ValueKey<String>('photo-stage-image'),
            image: provider,
            width: double.infinity,
            height: double.infinity,
            fit: fit,
            filterQuality: isShowingFullRes && widget.isZoomed
                ? FilterQuality.medium
                : FilterQuality.low,
            isAntiAlias: true,
            gaplessPlayback: true,
            frameBuilder: (ctx, child, frame, wasSynchronouslyLoaded) {
              if (wasSynchronouslyLoaded || frame != null) {
                _hasPaintedImage = true;
                return child;
              }
              if (_hasPaintedImage) {
                return child;
              }
              if (isShowingFullRes && thumbProvider != null) {
                return Image(
                  image: thumbProvider,
                  width: double.infinity,
                  height: double.infinity,
                  fit: fit,
                  filterQuality: FilterQuality.low,
                  isAntiAlias: true,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.expand(),
                );
              }
              return child;
            },
            errorBuilder: (_, _, _) => isShowingFullRes
                ? _PhotoPreviewPlaceholder(item: item)
                : const SizedBox.expand(),
          );
        }
        if (snap.connectionState == ConnectionState.waiting) {
          return const SizedBox.expand(
            child: ColoredBox(
              color: Color(0xFF12151E),
              child: Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white54,
                ),
              ),
            ),
          );
        }
        return _PhotoPreviewPlaceholder(item: item);
      },
    );
  }
}

class _PhotoPreviewPlaceholder extends StatelessWidget {
  const _PhotoPreviewPlaceholder({required this.item});

  final VaultItem item;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: item.aspectRatio,
      child: Container(
        margin: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1F2433), Color(0xFF12151E), Color(0xFF0A0C12)],
          ),
          border: Border.all(color: const Color(0x24FFFFFF), width: 0.75),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassIcon.photoLibrary(
                size: 38,
                color: Colors.white.withValues(alpha: 0.55),
              ),
              const SizedBox(height: 10),
              Text(
                item.name,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.white70,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
