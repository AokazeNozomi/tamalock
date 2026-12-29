import 'dart:typed_data';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/repositories/vault_repository.dart';
import '../../../../data/services/tamalock_platform_bridge.dart';
import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import '../../../core/vault_lockout_guard.dart';
import '../../photo_viewer/views/photo_viewer_view.dart';
import '../../video_player/views/video_player_view.dart';

/// Thin mixed photo + video gallery pager so users can swipe fluidly through
/// mixed folders (matching Apple Photos) while mounting **at most one** active
/// `VideoPlayerView` (`libmpv` instance) only when tapped.
class MediaGalleryView extends StatefulWidget {
  const MediaGalleryView({
    super.key,
    required this.vaultRepository,
    required this.boxId,
    required this.items,
    required this.initialIndex,
    this.platformBridge,
    this.onBeforeVideoPlayback,
  });

  final VaultRepository vaultRepository;
  final String boxId;
  final List<VaultItem> items;
  final int initialIndex;
  final TamalockPlatformBridge? platformBridge;
  final VoidCallback? onBeforeVideoPlayback;

  @override
  State<MediaGalleryView> createState() => _MediaGalleryViewState();
}

class _MediaGalleryViewState extends State<MediaGalleryView> {
  late List<VaultItem> _items;
  late final PageController _pageController;
  late int _currentIndex;
  String? _activeVideoItemId;
  bool _isActivePhotoZoomed = false;

  @override
  void initState() {
    super.initState();
    _items = List<VaultItem>.of(widget.items);
    _currentIndex = _items.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, _items.length - 1);
    _pageController = PageController(initialPage: _currentIndex);
    final initial = _items.isNotEmpty ? _items[_currentIndex] : null;
    if (initial != null && initial.isVideo) {
      _activeVideoItemId = initial.id;
    }
  }

  void _stepGalleryPage(int delta) {
    final target = (_currentIndex + delta).clamp(0, _items.length - 1);
    if (target == _currentIndex || !_pageController.hasClients) return;
    _pageController.animateToPage(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  void _handleItemDeleted(String itemId) {
    var becameEmpty = false;
    setState(() {
      final removedIdx = _items.indexWhere((i) => i.id == itemId);
      if (removedIdx >= 0) {
        _items.removeAt(removedIdx);
        if (_activeVideoItemId == itemId) _activeVideoItemId = null;
        if (_items.isEmpty) {
          becameEmpty = true;
          return;
        }
        _currentIndex = _currentIndex.clamp(0, _items.length - 1);
        _isActivePhotoZoomed = false;
      }
    });
    if (becameEmpty) {
      if (mounted) Navigator.of(context).pop(true);
      return;
    }
    if (_items.isNotEmpty && _pageController.hasClients) {
      _pageController.jumpToPage(_currentIndex);
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topSafe = AppTheme.topChromeSafeInset(context);
    final currentItem = _items.isNotEmpty
        ? _items[_currentIndex.clamp(0, _items.length - 1)]
        : null;
    final isCurrentPhoto = currentItem?.isPhoto ?? false;

    return VaultLockoutGuard(
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      child: AnimatedBuilder(
        animation:
            ModalRoute.of(context)?.animation ??
            const AlwaysStoppedAnimation<double>(1.0),
        builder: (routeCtx, body) {
          final routeAnimation = ModalRoute.of(routeCtx)?.animation;
          final routeT = routeAnimation != null
              ? Curves.easeOutCubic.transform(
                  routeAnimation.value.clamp(0.0, 1.0),
                )
              : 1.0;
          return Scaffold(
            backgroundColor: isCurrentPhoto
                ? Colors.transparent
                : Colors.black.withValues(alpha: routeT),
            body: body,
          );
        },
        child: PageView.builder(
          controller: _pageController,
          physics: _isActivePhotoZoomed || _activeVideoItemId != null
              ? const NeverScrollableScrollPhysics()
              : const BouncingScrollPhysics(),
          itemCount: _items.length,
          onPageChanged: (index) {
            setState(() {
              _currentIndex = index;
              _isActivePhotoZoomed = false;
              if (_activeVideoItemId != _items[index].id) {
                _activeVideoItemId = null;
              }
            });
          },
          itemBuilder: (context, index) {
            final item = _items[index];
            if (item.isPhoto) {
              return PhotoViewerView(
                key: ValueKey<String>('gallery-photo-${item.id}'),
                vaultRepository: widget.vaultRepository,
                boxId: widget.boxId,
                photos: [item],
                initialIndex: 0,
                platformBridge: widget.platformBridge,
                enableLockoutGuard: false,
                galleryIndexOverride: index,
                galleryTotalOverride: _items.length,
                onNavigatePrevious: () => _stepGalleryPage(-1),
                onNavigateNext: () => _stepGalleryPage(1),
                onItemDeleted: () => _handleItemDeleted(item.id),
                onZoomChanged: index == _currentIndex
                    ? (zoomed) {
                        if (mounted && zoomed != _isActivePhotoZoomed) {
                          setState(() => _isActivePhotoZoomed = zoomed);
                        }
                      }
                    : null,
              );
            }

            if (_activeVideoItemId == item.id) {
              final videoSiblings = _items
                  .where((entry) => entry.isVideo)
                  .toList(growable: false);
              return VideoPlayerView(
                key: ValueKey<String>('gallery-video-${item.id}'),
                vaultRepository: widget.vaultRepository,
                boxId: widget.boxId,
                item: item,
                siblingVideos: videoSiblings,
                enableLockoutGuard: false,
                onBeforeNativePlayback: widget.onBeforeVideoPlayback,
                onNavigatePrevious: index > 0
                    ? () {
                        if (_activeVideoItemId != null) {
                          setState(() => _activeVideoItemId = null);
                        }
                        _stepGalleryPage(-1);
                      }
                    : null,
                onNavigateNext: index < _items.length - 1
                    ? () {
                        if (_activeVideoItemId != null) {
                          setState(() => _activeVideoItemId = null);
                        }
                        _stepGalleryPage(1);
                      }
                    : null,
                onItemDeleted: () => _handleItemDeleted(item.id),
              );
            }

            return _VideoPosterSlide(
              vaultRepository: widget.vaultRepository,
              boxId: widget.boxId,
              item: item,
              topSafe: topSafe,
              counterLabel: '${index + 1} / ${_items.length}',
              onBack: () => Navigator.of(context).maybePop(),
              onPlay: () => setState(() => _activeVideoItemId = item.id),
            );
          },
        ),
      ),
    );
  }
}

class _VideoPosterSlide extends StatefulWidget {
  const _VideoPosterSlide({
    required this.vaultRepository,
    required this.boxId,
    required this.item,
    required this.topSafe,
    required this.counterLabel,
    required this.onBack,
    required this.onPlay,
  });

  final VaultRepository vaultRepository;
  final String boxId;
  final VaultItem item;
  final double topSafe;
  final String counterLabel;
  final VoidCallback onBack;
  final VoidCallback onPlay;

  @override
  State<_VideoPosterSlide> createState() => _VideoPosterSlideState();
}

class _VideoPosterSlideState extends State<_VideoPosterSlide> {
  late Future<Uint8List?> _thumbnailFuture;

  @override
  void initState() {
    super.initState();
    _thumbnailFuture = _loadThumbnail();
  }

  @override
  void didUpdateWidget(covariant _VideoPosterSlide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.vaultRepository != widget.vaultRepository ||
        oldWidget.boxId != widget.boxId ||
        oldWidget.item.id != widget.item.id ||
        oldWidget.item.hasThumbnail != widget.item.hasThumbnail) {
      _thumbnailFuture = _loadThumbnail();
    }
  }

  Future<Uint8List?> _loadThumbnail() {
    if (!widget.item.hasThumbnail) return Future<Uint8List?>.value(null);
    return widget.vaultRepository.loadThumbnail(widget.boxId, widget.item.id);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        FutureBuilder<Uint8List?>(
          future: _thumbnailFuture,
          builder: (_, snapshot) {
            final bytes = snapshot.data;
            if (bytes != null && bytes.isNotEmpty) {
              return Image.memory(
                bytes,
                fit: BoxFit.contain,
                gaplessPlayback: true,
              );
            }
            return Center(
              child: GlassIcon.photoLibrary(
                size: 40,
                color: Colors.white.withValues(alpha: 0.4),
              ),
            );
          },
        ),
        Center(
          child: GlassLayer(
            role: GlassSurfaceRole.chrome,
            useBackdropGroup: true,
            child: GlassIconButton(
              size: 68,
              semanticLabel: 'Play ${widget.item.displayTitle}',
              icon: const Icon(
                Icons.play_arrow_rounded,
                size: 38,
                color: Colors.white,
              ),
              onPressed: widget.onPlay,
            ),
          ),
        ),
        Positioned(
          top: widget.topSafe + 10,
          left: 16,
          right: 16,
          child: GlassLayer(
            role: GlassSurfaceRole.chrome,
            useBackdropGroup: true,
            child: Row(
              children: [
                GlassIconButton(
                  semanticLabel: 'Back',
                  icon: GlassIcon.chevronLeft(size: 18, color: Colors.white),
                  onPressed: widget.onBack,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.item.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
                Text(
                  widget.counterLabel,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.white70,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
