import 'dart:async';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/i18n/strings.g.dart';
import '../../app/theme.dart';
import '../../core/models/vault_models.dart';
import '../media_playback/video_player/video_player_view.dart';
import '../photo_viewer/media_viewer_backdrop.dart';
import '../photo_viewer/photo_viewer_view.dart';
import '../vault/vault_media_data_service.dart';
import '../vault/vault_thumbnail_image_provider.dart';

/// Thin mixed photo + video gallery pager so users can swipe fluidly through
/// mixed folders (matching Apple Photos) while mounting **at most one** active
/// [VideoPlayerView] (`libmpv` instance) only when tapped.
@RoutePage()
class MediaGalleryView extends ConsumerStatefulWidget {
  const MediaGalleryView({
    super.key,
    required this.boxId,
    required this.items,
    required this.initialIndex,
  });

  final String boxId;
  final List<VaultItem> items;
  final int initialIndex;

  @override
  ConsumerState<MediaGalleryView> createState() => _MediaGalleryViewState();
}

class _MediaGalleryViewState extends ConsumerState<MediaGalleryView> {
  late List<VaultItem> _items;
  late final PageController _pageController;
  late int _currentIndex;
  String? _activeVideoItemId;
  bool _isActivePhotoZoomed = false;
  bool _isSlideshowPlaying = false;
  Timer? _slideshowTimer;
  final Map<String, List<VaultItem>> _singleItemLists = {};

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

  List<VaultItem> _singleItemListFor(VaultItem item) {
    final existing = _singleItemLists[item.id];
    if (existing != null && existing.first == item) return existing;
    final list = List<VaultItem>.unmodifiable([item]);
    _singleItemLists[item.id] = list;
    return list;
  }

  void _stopSlideshow() {
    _slideshowTimer?.cancel();
    _slideshowTimer = null;
    if (_isSlideshowPlaying && mounted) {
      setState(() => _isSlideshowPlaying = false);
    } else {
      _isSlideshowPlaying = false;
    }
  }

  void _toggleSlideshow() {
    if (_isSlideshowPlaying) {
      _stopSlideshow();
      return;
    }
    if (_currentIndex >= _items.length - 1) return;
    setState(() => _isSlideshowPlaying = true);
    _slideshowTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || !_isSlideshowPlaying) return;
      if (_currentIndex < _items.length - 1) {
        _stepGalleryPage(1);
      } else {
        _stopSlideshow();
      }
    });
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
    _singleItemLists.remove(itemId);
    setState(() {
      final removedIdx = _items.indexWhere((i) => i.id == itemId);
      if (removedIdx >= 0) {
        _items.removeAt(removedIdx);
        if (_activeVideoItemId == itemId) _activeVideoItemId = null;
        if (_items.isEmpty) {
          becameEmpty = true;
          _slideshowTimer?.cancel();
          _slideshowTimer = null;
          _isSlideshowPlaying = false;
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
    _slideshowTimer?.cancel();
    _slideshowTimer = null;
    _singleItemLists.clear();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topSafe = AppTheme.topChromeSafeInset(context);
    final backdropScope = MediaViewerBackdropScope.maybeOf(context);
    final currentItem = _items.isNotEmpty
        ? _items[_currentIndex.clamp(0, _items.length - 1)]
        : null;
    final isCurrentPhoto = currentItem?.isPhoto ?? false;

    return Scaffold(
      backgroundColor: backdropScope != null
          ? Colors.transparent
          : (isCurrentPhoto ? Colors.transparent : Colors.black),
      body: PageView.builder(
        controller: _pageController,
        physics: _isActivePhotoZoomed || _activeVideoItemId != null
            ? const NeverScrollableScrollPhysics()
            : const BouncingScrollPhysics(),
        itemCount: _items.length,
        onPageChanged: (index) {
          backdropScope?.dismissAlpha.value = 1.0;
          final nextItem = _items[index];
          if (nextItem.isVideo || index >= _items.length - 1) {
            _stopSlideshow();
          }
          setState(() {
            _currentIndex = index;
            _isActivePhotoZoomed = false;
            if (_activeVideoItemId != nextItem.id) {
              _activeVideoItemId = null;
            }
          });
        },
        itemBuilder: (context, index) {
          final item = _items[index];
          if (item.isPhoto) {
            return PhotoViewerView(
              key: ValueKey<String>('gallery-photo-${item.id}'),
              boxId: widget.boxId,
              photos: _singleItemListFor(item),
              initialIndex: 0,
              galleryIndexOverride: index,
              galleryTotalOverride: _items.length,
              isSlideshowPlayingOverride: _isSlideshowPlaying,
              onToggleSlideshowOverride: _toggleSlideshow,
              onNavigatePrevious: () {
                _stopSlideshow();
                _stepGalleryPage(-1);
              },
              onNavigateNext: () {
                _stopSlideshow();
                _stepGalleryPage(1);
              },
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
              boxId: widget.boxId,
              item: item,
              siblingVideos: videoSiblings,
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
            boxId: widget.boxId,
            item: item,
            topSafe: topSafe,
            counterLabel: context.t.app.common.indexCounter(
              current: index + 1,
              total: _items.length,
            ),
            onBack: () => Navigator.of(context).maybePop(),
            onPlay: () {
              _stopSlideshow();
              setState(() => _activeVideoItemId = item.id);
            },
          );
        },
      ),
    );
  }
}

class _VideoPosterSlide extends ConsumerWidget {
  const _VideoPosterSlide({
    required this.boxId,
    required this.item,
    required this.topSafe,
    required this.counterLabel,
    required this.onBack,
    required this.onPlay,
  });

  final String boxId;
  final VaultItem item;
  final double topSafe;
  final String counterLabel;
  final VoidCallback onBack;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mediaService = ref.read(vaultMediaDataServiceProvider);
    final placeholder = Center(
      child: GlassIcon.photoLibrary(
        size: 40,
        color: Colors.white.withValues(alpha: 0.4),
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        if (item.hasThumbnail)
          Image(
            image: VaultThumbnailImageProvider(
              boxId: boxId,
              itemId: item.id,
              cacheWidth: VaultThumbnailImageProvider.photoThumbnailMaxWidth,
              loadThumbnail: (id) => mediaService.loadThumbnail(boxId, id),
            ),
            fit: BoxFit.contain,
            gaplessPlayback: true,
            frameBuilder: (_, child, frame, sync) =>
                sync || frame != null ? child : placeholder,
            errorBuilder: (_, _, _) => placeholder,
          )
        else
          placeholder,
        Center(
          child: GlassLayer(
            role: GlassSurfaceRole.chrome,
            useBackdropGroup: true,
            child: GlassIconButton(
              size: 68,
              semanticLabel: context.t.mediaGallery.playItem(
                title: item.displayTitle,
              ),
              icon: const Icon(
                Icons.play_arrow_rounded,
                size: 38,
                color: Colors.white,
              ),
              onPressed: onPlay,
            ),
          ),
        ),
        Positioned(
          top: topSafe + 10,
          left: 16,
          right: 16,
          child: GlassLayer(
            role: GlassSurfaceRole.chrome,
            useBackdropGroup: true,
            child: Row(
              children: [
                GlassIconButton(
                  semanticLabel: context.t.app.common.back,
                  icon: GlassIcon.chevronLeft(size: 18, color: Colors.white),
                  onPressed: onBack,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item.displayTitle,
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
                  counterLabel,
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
