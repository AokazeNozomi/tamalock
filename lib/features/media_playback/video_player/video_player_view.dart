import 'dart:async';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../core/models/vault_models.dart';
import '../../../app/i18n/strings.g.dart';
import '../../../app/theme.dart';
import '../../vault/vault_item_action_dialogs.dart';
import 'video_player_controller.dart';
import 'video_player_layouts.dart';
import 'video_player_model.dart';

/// Encrypted Liquid Glass Video Player backed by Riverpod
/// [VideoPlayerController].
@RoutePage()
class VideoPlayerView extends ConsumerStatefulWidget {
  const VideoPlayerView({
    super.key,
    required this.boxId,
    required this.item,
    this.siblingVideos = const [],
    this.postureOverride,
    this.enableNativePlayback,
    this.onNavigatePrevious,
    this.onNavigateNext,
    this.onItemDeleted,
  });

  final String boxId;
  final VaultItem item;
  final List<VaultItem> siblingVideos;
  final FoldPostureGeometry? postureOverride;
  final bool? enableNativePlayback;
  final VoidCallback? onNavigatePrevious;
  final VoidCallback? onNavigateNext;
  final VoidCallback? onItemDeleted;

  @override
  ConsumerState<VideoPlayerView> createState() => _VideoPlayerViewState();
}

class _VideoPlayerViewState extends ConsumerState<VideoPlayerView> {
  late VaultItem _activeItem;
  late VideoPlayerArgs _args;
  Timer? _hudAutoHideTimer;
  Timer? _seekFeedbackTimer;
  DateTime? _lastHoverRevealAt;
  int _seekFeedbackDeltaSeconds = 0;

  @override
  void initState() {
    super.initState();
    _activeItem = widget.item;
    _args = VideoPlayerArgs(
      boxId: widget.boxId,
      item: _activeItem,
      enableNativePlayback: widget.enableNativePlayback,
    );
    _hudAutoHideTimer?.cancel();
  }

  @override
  void didUpdateWidget(covariant VideoPlayerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boxId != widget.boxId ||
        oldWidget.item.id != widget.item.id ||
        oldWidget.enableNativePlayback != widget.enableNativePlayback) {
      _activeItem = widget.item;
      _args = VideoPlayerArgs(
        boxId: widget.boxId,
        item: _activeItem,
        enableNativePlayback: widget.enableNativePlayback,
      );
      _hudAutoHideTimer?.cancel();
    }
  }

  VideoPlayerController get _controller =>
      ref.read(videoPlayerControllerProvider(_args).notifier);

  void _scheduleHudAutoHide() {
    _hudAutoHideTimer?.cancel();
    final s = ref.read(videoPlayerControllerProvider(_args));
    if (!s.isPlaying || s.isScrubbing) return;
    _hudAutoHideTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      final current = ref.read(videoPlayerControllerProvider(_args));
      if (current.isPlaying &&
          !current.isScrubbing &&
          !current.isHoldingFastForward) {
        _controller.setHudVisible(false);
      }
    });
  }

  void _revealHud() {
    _lastHoverRevealAt = DateTime.now();
    _controller.setHudVisible(true);
    _scheduleHudAutoHide();
  }

  void _onHoverReveal() {
    final now = DateTime.now();
    final last = _lastHoverRevealAt;
    if (ref.read(videoPlayerControllerProvider(_args)).showHud &&
        last != null &&
        now.difference(last) <= const Duration(milliseconds: 500)) {
      return;
    }
    _revealHud();
  }

  void _toggleHudWithAutoHide() {
    final next = !ref.read(videoPlayerControllerProvider(_args)).showHud;
    _controller.setHudVisible(next);
    if (next) {
      _scheduleHudAutoHide();
    } else {
      _hudAutoHideTimer?.cancel();
    }
  }

  void _doubleTapSeek(int deltaSeconds) {
    _seekFeedbackTimer?.cancel();
    final sameSign =
        (_seekFeedbackDeltaSeconds >= 0 && deltaSeconds >= 0) ||
        (_seekFeedbackDeltaSeconds <= 0 && deltaSeconds <= 0);
    setState(() {
      _seekFeedbackDeltaSeconds = sameSign
          ? _seekFeedbackDeltaSeconds + deltaSeconds
          : deltaSeconds;
    });
    _controller.skipBy(deltaSeconds.toDouble());
    _seekFeedbackTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _seekFeedbackDeltaSeconds = 0);
    });
  }

  void _switchToSibling(int delta) {
    if (delta < 0 && widget.onNavigatePrevious != null) {
      widget.onNavigatePrevious!();
      return;
    }
    if (delta > 0 && widget.onNavigateNext != null) {
      widget.onNavigateNext!();
      return;
    }
    final queue = widget.siblingVideos;
    if (queue.length < 2) return;
    final currentIndex = queue.indexWhere((v) => v.id == _activeItem.id);
    if (currentIndex < 0) return;
    final nextIndex = currentIndex + delta;
    if (nextIndex < 0 || nextIndex >= queue.length) return;
    final nextItem = queue[nextIndex];
    setState(() {
      _activeItem = nextItem;
      _args = VideoPlayerArgs(
        boxId: widget.boxId,
        item: nextItem,
        enableNativePlayback: widget.enableNativePlayback,
      );
    });
    _hudAutoHideTimer?.cancel();
  }

  bool get _hasPreviousVideo {
    if (widget.onNavigatePrevious != null) return true;
    final idx = widget.siblingVideos.indexWhere((v) => v.id == _activeItem.id);
    return idx > 0;
  }

  bool get _hasNextVideo {
    if (widget.onNavigateNext != null) return true;
    final idx = widget.siblingVideos.indexWhere((v) => v.id == _activeItem.id);
    return idx >= 0 && idx < widget.siblingVideos.length - 1;
  }

  Future<void> _confirmDelete() async {
    final ok = await showVaultDeleteDialog(
      context: context,
      boxId: widget.boxId,
      title: context.t.mediaPlayback.video.deleteTitle,
      message: context.t.mediaPlayback.video.deleteMessage(
        name: _activeItem.name,
      ),
    );
    if (!ok || !mounted) return;
    await _controller.deleteCurrent();
    if (!mounted) return;
    if (widget.onItemDeleted != null) {
      widget.onItemDeleted!();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  void _showUnavailableTranscriptionNotice() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.t.mediaPlayback.video.importSubtitleHint)),
    );
  }

  @override
  void dispose() {
    _hudAutoHideTimer?.cancel();
    _seekFeedbackTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final topSafe = AppTheme.topChromeSafeInset(context);
    final fold = widget.postureOverride ?? FoldPostureGeometry.of(context);

    ref.listen<VideoPlayerState>(videoPlayerControllerProvider(_args), (_, s) {
      if (s.isPlaying && s.showHud && !s.isScrubbing) {
        _scheduleHudAutoHide();
      } else if (!s.isPlaying || s.isScrubbing) {
        _hudAutoHideTimer?.cancel();
      }
    });

    final s = ref.watch(videoPlayerControllerProvider(_args));
    final controller = ref.read(videoPlayerControllerProvider(_args).notifier);

    final videoSurface = _EncryptedVideoStage(
      state: s,
      positionSecondsListenable: controller.positionSecondsListenable,
      videoController: controller.videoController,
      seekFeedbackDeltaSeconds: _seekFeedbackDeltaSeconds,
      onToggleHud: _toggleHudWithAutoHide,
      onDoubleTapSeek: _doubleTapSeek,
      onToggleAspectFit: controller.toggleAspectFit,
      onHoldFastForwardChanged: controller.setHoldFastForward,
    );

    final actions = VideoPlayerLayoutActions(
      onClose: () => Navigator.of(context).maybePop(),
      onMoreLanguages: _showUnavailableTranscriptionNotice,
      onExport: controller.exportCurrent,
      onDelete: _confirmDelete,
      onPreviousVideo: () => _switchToSibling(-1),
      onNextVideo: () => _switchToSibling(1),
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): controller.togglePlay,
        const SingleActivator(LogicalKeyboardKey.keyK): controller.togglePlay,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            controller.skipBy(-5),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            controller.skipBy(5),
        const SingleActivator(LogicalKeyboardKey.keyJ): () =>
            _doubleTapSeek(-10),
        const SingleActivator(LogicalKeyboardKey.keyL): () =>
            _doubleTapSeek(10),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            controller.adjustVolume(5),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            controller.adjustVolume(-5),
        const SingleActivator(LogicalKeyboardKey.keyM): controller.toggleMute,
        const SingleActivator(LogicalKeyboardKey.bracketLeft): () =>
            controller.stepPlaybackRate(-1),
        const SingleActivator(LogicalKeyboardKey.bracketRight): () =>
            controller.stepPlaybackRate(1),
        const SingleActivator(LogicalKeyboardKey.keyB):
            controller.markPointClip,
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: true,
        child: MouseRegion(
          onHover: (_) => _onHoverReveal(),
          child: Scaffold(
            backgroundColor: Colors.black,
            body: fold.isHalfOpened
                ? FoldSplitVideoLayout(
                    fold: fold,
                    topSafe: topSafe,
                    bottomSafe: mq.padding.bottom,
                    state: s,
                    videoSurface: videoSurface,
                    controller: controller,
                    actions: actions,
                  )
                : FullscreenVideoLayout(
                    topSafe: topSafe,
                    bottomSafe: mq.padding.bottom,
                    state: s,
                    videoSurface: videoSurface,
                    controller: controller,
                    hasPreviousVideo: _hasPreviousVideo,
                    hasNextVideo: _hasNextVideo,
                    actions: actions,
                  ),
          ),
        ),
      ),
    );
  }
}

class _EncryptedVideoStage extends StatefulWidget {
  const _EncryptedVideoStage({
    required this.state,
    required this.positionSecondsListenable,
    required this.videoController,
    required this.seekFeedbackDeltaSeconds,
    required this.onToggleHud,
    required this.onDoubleTapSeek,
    required this.onToggleAspectFit,
    required this.onHoldFastForwardChanged,
  });

  final VideoPlayerState state;
  final ValueListenable<double> positionSecondsListenable;
  final VideoController? videoController;
  final int seekFeedbackDeltaSeconds;
  final VoidCallback onToggleHud;
  final ValueChanged<int> onDoubleTapSeek;
  final VoidCallback onToggleAspectFit;
  final ValueChanged<bool> onHoldFastForwardChanged;

  @override
  State<_EncryptedVideoStage> createState() => _EncryptedVideoStageState();
}

class _EncryptedVideoStageState extends State<_EncryptedVideoStage> {
  Offset? _lastDoubleTapLocal;

  @override
  Widget build(BuildContext context) {
    final fit = widget.state.fitCover ? BoxFit.cover : BoxFit.contain;

    return LayoutBuilder(
      builder: (context, constraints) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onToggleHud,
          onDoubleTapDown: (details) =>
              _lastDoubleTapLocal = details.localPosition,
          onDoubleTap: () {
            final width = constraints.maxWidth;
            final x = _lastDoubleTapLocal?.dx ?? (width / 2);
            if (x < width / 3) {
              widget.onDoubleTapSeek(-10);
            } else if (x > width * 2 / 3) {
              widget.onDoubleTapSeek(10);
            } else {
              widget.onToggleAspectFit();
            }
          },
          onLongPressStart: (_) => widget.onHoldFastForwardChanged(true),
          onLongPressEnd: (_) => widget.onHoldFastForwardChanged(false),
          onLongPressCancel: () => widget.onHoldFastForwardChanged(false),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ZoomableMediaViewport(
                minScale: 1.0,
                maxScale: 4.0,
                shouldHandleDoubleTap: (_, _) => false,
                child: Center(
                  child: widget.videoController != null
                      ? Video(
                          controller: widget.videoController!,
                          controls: NoVideoControls,
                          fit: fit,
                          fill: Colors.black,
                        )
                      : _PreviewVideoCanvas(
                          state: widget.state,
                          fit: fit,
                          positionSecondsListenable:
                              widget.positionSecondsListenable,
                        ),
                ),
              ),
              if (widget.state.isHoldingFastForward)
                Positioned(
                  top: 72,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: Center(
                      child: Text(
                        context.t.mediaPlayback.video.fastForward2x,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          shadows: [Shadow(color: Colors.black, blurRadius: 8)],
                        ),
                      ),
                    ),
                  ),
                ),
              if (widget.seekFeedbackDeltaSeconds != 0)
                IgnorePointer(
                  child: Align(
                    alignment: widget.seekFeedbackDeltaSeconds < 0
                        ? const Alignment(-0.55, 0)
                        : const Alignment(0.55, 0),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0x99000000),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        widget.seekFeedbackDeltaSeconds > 0
                            ? context.t.mediaPlayback.video.seekForward(
                                seconds: widget.seekFeedbackDeltaSeconds,
                              )
                            : context.t.mediaPlayback.video.seekBackward(
                                seconds: widget.seekFeedbackDeltaSeconds,
                              ),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              if (widget.state.isInitializing)
                const Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTheme.labelSecondary,
                  ),
                ),
              if (widget.state.errorMessage != null)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      widget.state.errorMessage!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppTheme.destructive,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _PreviewVideoCanvas extends StatelessWidget {
  const _PreviewVideoCanvas({
    required this.state,
    required this.fit,
    required this.positionSecondsListenable,
  });

  final VideoPlayerState state;
  final BoxFit fit;
  final ValueListenable<double> positionSecondsListenable;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF141824), Color(0xFF0A0C12), Color(0xFF050608)],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (state.thumbnailBytes != null && state.thumbnailBytes!.isNotEmpty)
            Image.memory(state.thumbnailBytes!, fit: fit, gaplessPlayback: true)
          else if (!state.showHud)
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.videocam_outlined,
                    size: 40,
                    color: Colors.white.withValues(alpha: 0.42),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    state.title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
          if (state.transcriptCues.isNotEmpty)
            ValueListenableBuilder<double>(
              valueListenable: positionSecondsListenable,
              builder: (_, pos, _) {
                final activeCue = state.transcriptCues
                    .where((c) => c.containsTime(pos))
                    .firstOrNull;
                if (activeCue == null) return const SizedBox.shrink();
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    if (activeCue.secondaryText != null)
                      Positioned(
                        top: 56,
                        left: 24,
                        right: 24,
                        child: Text(
                          activeCue.secondaryText!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                            shadows: [
                              Shadow(color: Colors.black, blurRadius: 8),
                            ],
                          ),
                        ),
                      ),
                    Positioned(
                      bottom: 24,
                      left: 24,
                      right: 24,
                      child: Text(
                        activeCue.primaryText,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          shadows: [Shadow(color: Colors.black, blurRadius: 8)],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}
