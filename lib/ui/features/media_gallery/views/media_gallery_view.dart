import 'dart:typed_data';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/vault_repository.dart';
import '../../../../data/services/apple_platform_bridge.dart';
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
  final ApplePlatformBridge? platformBridge;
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
    setState(() {
      final removedIdx = _items.indexWhere((i) => i.id == itemId);
      if (removedIdx >= 0) {
        _items.removeAt(removedIdx);
        if (_activeVideoItemId == itemId) _activeVideoItemId = null;
        if (_items.isEmpty) {
          Navigator.of(context).pop(true);
          return;
        }
        _currentIndex = _currentIndex.clamp(0, _items.length - 1);
        _isActivePhotoZoomed = false;
      }
    });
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

    return VaultLockoutGuard(
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: PageView.builder(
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
                onBeforeNativePlayback: widget.onBeforeVideoPlayback,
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

class _VideoPosterSlide extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        FutureBuilder<Uint8List?>(
          future: item.hasThumbnail
              ? vaultRepository.loadThumbnail(boxId, item.id)
              : Future<Uint8List?>.value(null),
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
              semanticLabel: 'Play ${item.displayTitle}',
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
                  semanticLabel: 'Back',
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
