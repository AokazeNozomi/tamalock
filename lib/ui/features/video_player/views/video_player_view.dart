import 'dart:async';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../../data/repositories/vault_repository.dart';
import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import '../../../core/vault_lockout_guard.dart';
import '../view_models/video_player_view_model.dart';

/// Encrypted Liquid Glass Video Player built on `liquid_glass_suite` +
/// `liquid_glass_media` with HUD auto-hide, double-tap ±10s seeking, hold-for-2×,
/// speed/audio-track/aspect controls, persisted trickplay preview frames, folder
/// queue navigation, keyboard shortcuts, and CRDT playback resume.
class VideoPlayerView extends StatefulWidget {
  const VideoPlayerView({
    super.key,
    required this.vaultRepository,
    required this.boxId,
    required this.item,
    this.siblingVideos = const [],
    this.postureOverride,
    this.enableNativePlayback = true,
    this.onBeforeNativePlayback,
    this.enableLockoutGuard = true,
    this.onNavigatePrevious,
    this.onNavigateNext,
    this.onItemDeleted,
  });

  final VaultRepository vaultRepository;
  final String boxId;
  final VaultItem item;
  final List<VaultItem> siblingVideos;
  final FoldPostureGeometry? postureOverride;
  final bool enableNativePlayback;
  final VoidCallback? onBeforeNativePlayback;
  final bool enableLockoutGuard;
  final VoidCallback? onNavigatePrevious;
  final VoidCallback? onNavigateNext;
  final VoidCallback? onItemDeleted;

  @override
  State<VideoPlayerView> createState() => _VideoPlayerViewState();
}

class _VideoPlayerViewState extends State<VideoPlayerView> {
  late VideoPlayerViewModel _vm;
  late VaultItem _activeItem;
  Timer? _hudAutoHideTimer;
  Timer? _seekFeedbackTimer;
  DateTime? _lastHoverRevealAt;
  int _seekFeedbackDeltaSeconds = 0;

  @override
  void initState() {
    super.initState();
    _activeItem = widget.item;
    _vm = _createViewModel(_activeItem);
    _vm.addListener(_onVmChanged);
    _scheduleHudAutoHide();
  }

  VideoPlayerViewModel _createViewModel(VaultItem item) => VideoPlayerViewModel(
    vaultRepository: widget.vaultRepository,
    boxId: widget.boxId,
    item: item,
    enableNativePlayback: widget.enableNativePlayback,
    onBeforeNativePlayback: widget.onBeforeNativePlayback,
  );

  @override
  void didUpdateWidget(covariant VideoPlayerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boxId != widget.boxId ||
        oldWidget.item.id != widget.item.id ||
        oldWidget.vaultRepository != widget.vaultRepository) {
      _activeItem = widget.item;
      _vm.removeListener(_onVmChanged);
      _vm.dispose();
      _vm = _createViewModel(_activeItem);
      _vm.addListener(_onVmChanged);
      _scheduleHudAutoHide();
    }
  }

  void _onVmChanged() {
    if (_vm.state.isPlaying && _vm.state.showHud && !_vm.state.isScrubbing) {
      _scheduleHudAutoHide();
    } else if (!_vm.state.isPlaying || _vm.state.isScrubbing) {
      _hudAutoHideTimer?.cancel();
    }
  }

  void _scheduleHudAutoHide() {
    _hudAutoHideTimer?.cancel();
    if (!_vm.state.isPlaying || _vm.state.isScrubbing) return;
    _hudAutoHideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted &&
          _vm.state.isPlaying &&
          !_vm.state.isScrubbing &&
          !_vm.state.isHoldingFastForward) {
        _vm.setHudVisible(false);
      }
    });
  }

  void _revealHud() {
    _lastHoverRevealAt = DateTime.now();
    _vm.setHudVisible(true);
    _scheduleHudAutoHide();
  }

  void _onHoverReveal() {
    final now = DateTime.now();
    final last = _lastHoverRevealAt;
    if (_vm.state.showHud &&
        last != null &&
        now.difference(last) <= const Duration(milliseconds: 500)) {
      return;
    }
    _revealHud();
  }

  void _toggleHudWithAutoHide() {
    final next = !_vm.state.showHud;
    _vm.setHudVisible(next);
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
    _vm.skipBy(deltaSeconds.toDouble());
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
    _vm.removeListener(_onVmChanged);
    _vm.dispose();
    setState(() {
      _activeItem = nextItem;
      _vm = _createViewModel(nextItem);
      _vm.addListener(_onVmChanged);
    });
    _scheduleHudAutoHide();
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
    final ok = await showBoxAlertConfirmation(
      context: context,
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      title: 'Delete Video?',
      message: '"${_activeItem.name}" will be permanently removed from this box.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    await _vm.deleteCurrent();
    if (!mounted) return;
    if (widget.onItemDeleted != null) {
      widget.onItemDeleted!();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  void _showUnavailableTranscriptionNotice() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Import an .srt, .vtt, or .ass subtitle track below.'),
      ),
    );
  }

  @override
  void dispose() {
    _hudAutoHideTimer?.cancel();
    _seekFeedbackTimer?.cancel();
    _vm.removeListener(_onVmChanged);
    _vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final topSafe = AppTheme.topChromeSafeInset(context);
    final fold = widget.postureOverride ?? FoldPostureGeometry.of(context);

    return VaultLockoutGuard(
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      enabled: widget.enableLockoutGuard,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.space): _vm.togglePlay,
          const SingleActivator(LogicalKeyboardKey.keyK): _vm.togglePlay,
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              _vm.skipBy(-5),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              _vm.skipBy(5),
          const SingleActivator(LogicalKeyboardKey.keyJ): () =>
              _doubleTapSeek(-10),
          const SingleActivator(LogicalKeyboardKey.keyL): () =>
              _doubleTapSeek(10),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
              _vm.adjustVolume(5),
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              _vm.adjustVolume(-5),
          const SingleActivator(LogicalKeyboardKey.keyM): _vm.toggleMute,
          const SingleActivator(LogicalKeyboardKey.bracketLeft): () =>
              _vm.stepPlaybackRate(-1),
          const SingleActivator(LogicalKeyboardKey.bracketRight): () =>
              _vm.stepPlaybackRate(1),
          const SingleActivator(LogicalKeyboardKey.keyB): _vm.markPointClip,
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.of(context).maybePop(),
        },
        child: Focus(
          autofocus: true,
          child: MouseRegion(
            onHover: (_) => _onHoverReveal(),
            child: Scaffold(
              backgroundColor: Colors.black,
              body: ListenableBuilder(
                listenable: _vm,
                builder: (ctx, _) {
                  final s = _vm.state;
                  final videoSurface = _EncryptedVideoStage(
                    state: s,
                    positionSecondsListenable: _vm.positionSecondsListenable,
                    controller: _vm.videoController,
                    seekFeedbackDeltaSeconds: _seekFeedbackDeltaSeconds,
                    onToggleHud: _toggleHudWithAutoHide,
                    onDoubleTapSeek: _doubleTapSeek,
                    onToggleAspectFit: _vm.toggleAspectFit,
                    onHoldFastForwardChanged: _vm.setHoldFastForward,
                  );

                  if (fold.isHalfOpened) {
                    return _FoldSplitVideoLayout(
                      fold: fold,
                      topSafe: topSafe,
                      bottomSafe: mq.padding.bottom,
                      state: s,
                      videoSurface: videoSurface,
                      vm: _vm,
                      onClose: () => Navigator.of(context).maybePop(),
                      onMoreLanguages: _showUnavailableTranscriptionNotice,
                      onExport: _vm.exportCurrent,
                      onDelete: _confirmDelete,
                    );
                  }

                  return _FullscreenVideoLayout(
                    topSafe: topSafe,
                    bottomSafe: mq.padding.bottom,
                    state: s,
                    videoSurface: videoSurface,
                    vm: _vm,
                    hasPreviousVideo: _hasPreviousVideo,
                    hasNextVideo: _hasNextVideo,
                    onPreviousVideo: () => _switchToSibling(-1),
                    onNextVideo: () => _switchToSibling(1),
                    onClose: () => Navigator.of(context).maybePop(),
                    onMoreLanguages: _showUnavailableTranscriptionNotice,
                    onExport: _vm.exportCurrent,
                    onDelete: _confirmDelete,
                  );
                },
              ),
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
    required this.controller,
    required this.seekFeedbackDeltaSeconds,
    required this.onToggleHud,
    required this.onDoubleTapSeek,
    required this.onToggleAspectFit,
    required this.onHoldFastForwardChanged,
  });

  final VideoPlayerState state;
  final ValueListenable<double> positionSecondsListenable;
  final VideoController? controller;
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
                  child: widget.controller != null
                      ? Video(
                          controller: widget.controller!,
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
                const Positioned(
                  top: 72,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: Center(
                      child: Text(
                        '2×',
                        style: TextStyle(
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
                            ? '+${widget.seekFeedbackDeltaSeconds}s'
                            : '${widget.seekFeedbackDeltaSeconds}s',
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
            Image.memory(
              state.thumbnailBytes!,
              fit: fit,
              gaplessPlayback: true,
            )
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
                            shadows: [Shadow(color: Colors.black, blurRadius: 8)],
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

class _FullscreenVideoLayout extends StatelessWidget {
  const _FullscreenVideoLayout({
    required this.topSafe,
    required this.bottomSafe,
    required this.state,
    required this.videoSurface,
    required this.vm,
    required this.hasPreviousVideo,
    required this.hasNextVideo,
    required this.onPreviousVideo,
    required this.onNextVideo,
    required this.onClose,
    required this.onMoreLanguages,
    required this.onExport,
    required this.onDelete,
  });

  final double topSafe;
  final double bottomSafe;
  final VideoPlayerState state;
  final Widget videoSurface;
  final VideoPlayerViewModel vm;
  final bool hasPreviousVideo;
  final bool hasNextVideo;
  final VoidCallback onPreviousVideo;
  final VoidCallback onNextVideo;
  final VoidCallback onClose;
  final VoidCallback onMoreLanguages;
  final VoidCallback onExport;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final isDesktop =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux);

    return BackdropGroup(
      child: Stack(
        fit: StackFit.expand,
        children: [
          videoSurface,
          Positioned(
            top: topSafe + 10,
            left: 16,
            right: 16,
            child: GlassMaterialize(
              visible: state.showHud,
              scaleFrom: 1.04,
              maintainState: false,
              child: _VideoTopHudBar(
                state: state,
                vm: vm,
                onClose: onClose,
                onMoreLanguages: onMoreLanguages,
                onExport: onExport,
                onDelete: onDelete,
                showTrailingCluster: true,
              ),
            ),
          ),
          Center(
            child: GlassMaterialize(
              visible: state.showHud && !state.isScrubbing,
              scaleFrom: 1.04,
              maintainState: false,
              child: GlassLayer(
                role: GlassSurfaceRole.chrome,
                blendAmount: 24.0,
                useBackdropGroup: true,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (hasPreviousVideo) ...[
                      GlassIconButton(
                        size: 42,
                        semanticLabel: 'Previous Video',
                        icon: const Icon(
                          Icons.skip_previous_rounded,
                          size: 22,
                          color: Colors.white,
                        ),
                        onPressed: onPreviousVideo,
                      ),
                      const SizedBox(width: 8),
                    ],
                    GlassIconButton(
                      size: 46,
                      semanticLabel: 'Back 10s',
                      icon: const Icon(
                        Icons.replay_10_rounded,
                        size: 22,
                        color: Colors.white,
                      ),
                      onPressed: () => vm.skipBy(-10),
                    ),
                    const SizedBox(width: 14),
                    GlassIconButton(
                      size: 62,
                      semanticLabel: state.isPlaying ? 'Pause' : 'Play',
                      icon: Icon(
                        state.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 32,
                        color: Colors.white,
                      ),
                      onPressed: vm.togglePlay,
                    ),
                    const SizedBox(width: 14),
                    GlassIconButton(
                      size: 46,
                      semanticLabel: 'Forward 10s',
                      icon: const Icon(
                        Icons.forward_10_rounded,
                        size: 22,
                        color: Colors.white,
                      ),
                      onPressed: () => vm.skipBy(10),
                    ),
                    if (hasNextVideo) ...[
                      const SizedBox(width: 8),
                      GlassIconButton(
                        size: 42,
                        semanticLabel: 'Next Video',
                        icon: const Icon(
                          Icons.skip_next_rounded,
                          size: 22,
                          color: Colors.white,
                        ),
                        onPressed: onNextVideo,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: bottomSafe + 12,
            child: GlassMaterialize(
              visible: state.showHud,
              scaleFrom: 1.04,
              maintainState: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isDesktop)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(22, 0, 22, 6),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 132,
                            child: GlassSlider(
                              value: state.muted ? 0.0 : state.volume / 100.0,
                              onChanged: (v) => vm.setVolume(v * 100.0),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${state.playbackRate.toStringAsFixed(state.playbackRate % 1 == 0 ? 0 : 2)}×',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white70,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ValueListenableBuilder<double>(
                    valueListenable: vm.positionSecondsListenable,
                    builder: (_, pos, _) {
                      final progress = state.isScrubbing
                          ? state.scrubProgress
                          : (state.durationSeconds <= 0
                                ? 0.0
                                : (pos / state.durationSeconds).clamp(
                                    0.0,
                                    1.0,
                                  ));
                      return LiquidGlassVideoScrubber(
                        progress: progress,
                        totalSeconds: state.durationSeconds.round(),
                        selectedClip: state.selectedScrubberClip,
                        activeLoopLabel: state.activeLoopLabel,
                        onChanged: vm.onScrubChanged,
                        onScrubbingChanged: vm.onScrubbingChanged,
                        frameBuilder: (_, frameProgress) {
                          final frame = state.trickplayPack?.frameBytesAt(
                            frameProgress,
                          );
                          final displayBytes = frame ?? state.thumbnailBytes;
                          if (displayBytes != null && displayBytes.isNotEmpty) {
                            return Image.memory(
                              displayBytes,
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                            );
                          }
                          return ColoredBox(
                            color: const Color(0xFF16181F),
                            child: Center(
                              child: GlassIcon.photoLibrary(
                                size: 20,
                                color: Colors.white54,
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VideoTopHudBar extends StatelessWidget {
  const _VideoTopHudBar({
    required this.state,
    required this.vm,
    required this.onClose,
    required this.onMoreLanguages,
    required this.onExport,
    required this.onDelete,
    required this.showTrailingCluster,
  });

  final VideoPlayerState state;
  final VideoPlayerViewModel vm;
  final VoidCallback onClose;
  final VoidCallback onMoreLanguages;
  final VoidCallback onExport;
  final VoidCallback onDelete;
  final bool showTrailingCluster;

  @override
  Widget build(BuildContext context) {
    return GlassLayer(
      role: GlassSurfaceRole.chrome,
      blendAmount: 24.0,
      useBackdropGroup: true,
      child: Row(
        children: [
          GlassIconButton(
            semanticLabel: 'Close',
            icon: GlassIcon.close(size: 16, color: Colors.white),
            onPressed: onClose,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: _VideoTitlePill(state: state),
            ),
          ),
          if (showTrailingCluster) ...[
            const SizedBox(width: 8),
            _VideoTopRightCluster(
              state: state,
              vm: vm,
              onMoreLanguages: onMoreLanguages,
              onExport: onExport,
              onDelete: onDelete,
            ),
          ],
        ],
      ),
    );
  }
}

class _VideoTitlePill extends StatelessWidget {
  const _VideoTitlePill({required this.state});

  final VideoPlayerState state;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);

    return GlassTitlePill(
      title: state.title,
      semanticLabel: '${state.title} info',
      clear: true,
      popoverWidth: 264,
      popoverBorderRadius: 26,
      popoverBuilder: (_, _) => Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              state.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.25,
                color: colors.labelPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${MediaTimeFormat.format(state.durationSeconds.round())} · '
              '${state.clips.length} ${state.clips.length == 1 ? 'Clip' : 'Clips'} · '
              '${state.tracks.length} ${state.tracks.length == 1 ? 'Track' : 'Tracks'}',
              style: TextStyle(
                fontSize: 12.5,
                color: colors.labelSecondary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FoldSplitVideoLayout extends StatelessWidget {
  const _FoldSplitVideoLayout({
    required this.fold,
    required this.topSafe,
    required this.bottomSafe,
    required this.state,
    required this.videoSurface,
    required this.vm,
    required this.onClose,
    required this.onMoreLanguages,
    required this.onExport,
    required this.onDelete,
  });

  final FoldPostureGeometry fold;
  final double topSafe;
  final double bottomSafe;
  final VideoPlayerState state;
  final Widget videoSurface;
  final VideoPlayerViewModel vm;
  final VoidCallback onClose;
  final VoidCallback onMoreLanguages;
  final VoidCallback onExport;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final clipActive = state.pendingMarkStartSeconds != null;

    return HingeSplitDeckLayout(
      postureOverride: fold,
      primaryPane: Stack(
        fit: StackFit.expand,
        children: [
          videoSurface,
          Positioned(
            top: topSafe + 8,
            left: 14,
            right: 14,
            child: GlassMaterialize(
              visible: state.showHud,
              scaleFrom: 1.04,
              maintainState: false,
              child: _VideoTopHudBar(
                state: state,
                vm: vm,
                onClose: onClose,
                onMoreLanguages: onMoreLanguages,
                onExport: onExport,
                onDelete: onDelete,
                showTrailingCluster: false,
              ),
            ),
          ),
        ],
      ),
      secondaryDeck: ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            12,
            fold.isBookHalfOpened ? topSafe + 10 : 6,
            12,
            bottomSafe + 10,
          ),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: GlassLayer(
                  role: GlassSurfaceRole.chrome,
                  blendAmount: 24.0,
                  child: _VideoTopRightCluster(
                    state: state,
                    vm: vm,
                    onMoreLanguages: onMoreLanguages,
                    onExport: onExport,
                    onDelete: onDelete,
                    clear: false,
                  ),
                ),
              ),
              Expanded(
                child: ValueListenableBuilder<double>(
                  valueListenable: vm.positionSecondsListenable,
                  builder: (_, pos, _) => MediaSplitDeck(
                    clips: state.clips,
                    cues: state.transcriptCues,
                    currentSeconds: pos,
                    selectedClipId: state.selectedClipId,
                    onSelectClip: vm.selectClip,
                    onToggleLoopClip: vm.toggleLoopClip,
                    onAddClip: vm.markPointClip,
                    onTapCue: (c) => vm.seekToSeconds(c.startSeconds),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              ValueListenableBuilder<double>(
                valueListenable: vm.positionSecondsListenable,
                builder: (_, pos, _) {
                  final progress = state.isScrubbing
                      ? state.scrubProgress
                      : (state.durationSeconds <= 0
                            ? 0.0
                            : (pos / state.durationSeconds).clamp(0.0, 1.0));
                  return CompactVideoTransportDock(
                    progress: progress,
                    positionSeconds: pos.round(),
                    durationSeconds: state.durationSeconds.round(),
                    isPlaying: state.isPlaying,
                    activeLoopLabel: state.selectedScrubberClip != null
                        ? state.activeLoopLabel
                        : null,
                    onSeek: (v) {
                      vm.onScrubChanged(v);
                      vm.seekToSeconds(v * state.durationSeconds);
                    },
                    onTogglePlay: vm.togglePlay,
                    onSkipBackward: () => vm.skipBy(-10),
                    onSkipForward: () => vm.skipBy(10),
                    leadingWing: MediaDockWingPill(
                      label: clipActive ? 'End A–B' : 'Clip',
                      active: clipActive,
                      onTap: vm.toggleMarkRangeClip,
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VideoTopRightCluster extends StatelessWidget {
  const _VideoTopRightCluster({
    required this.state,
    required this.vm,
    required this.onMoreLanguages,
    required this.onExport,
    required this.onDelete,
    this.clear = true,
  });

  final VideoPlayerState state;
  final VideoPlayerViewModel vm;
  final VoidCallback onMoreLanguages;
  final VoidCallback onExport;
  final VoidCallback onDelete;
  final bool clear;

  @override
  Widget build(BuildContext context) {
    final labelPrimary = GlassTheme.colorsOf(context).labelPrimary;
    return MediaActionPlatter(
      currentSeconds: state.positionSeconds,
      pendingMarkStartSeconds: state.pendingMarkStartSeconds,
      clips: state.clips,
      selectedClipId: state.selectedClipId,
      tracks: state.tracks,
      primaryTrackId: state.primaryTrackId,
      secondaryTrackId: state.secondaryTrackId,
      muted: state.muted,
      clear: clear,
      playbackRate: state.playbackRate,
      playbackRatePresets: VideoPlayerViewModel.speedPresets,
      onPlaybackRateChanged: vm.setPlaybackRate,
      audioTracks: [
        for (final t in state.audioTracks)
          AudioTrackOption(id: t.id, label: t.label),
      ],
      selectedAudioTrackId: state.selectedAudioTrackId,
      onSelectAudioTrack: vm.selectAudioTrack,
      videoFitMode: state.fitCover
          ? MediaVideoFitMode.fill
          : MediaVideoFitMode.fit,
      onVideoFitModeChanged: (mode) {
        final wantCover = mode == MediaVideoFitMode.fill;
        if (wantCover != state.fitCover) vm.toggleAspectFit();
      },
      overflowActions: [
        MediaOverflowAction(
          label: 'Export…',
          icon: GlassIcon.share(size: 15, color: labelPrimary),
          onSelected: onExport,
        ),
        MediaOverflowAction(
          label: 'Delete',
          icon: GlassIcon.trash(size: 15, color: AppTheme.destructive),
          isDestructive: true,
          onSelected: onDelete,
        ),
      ],
      onMarkPoint: vm.markPointClip,
      onMarkRangeToggle: vm.toggleMarkRangeClip,
      onSelectClip: vm.selectClip,
      onToggleLoopClip: vm.toggleLoopClip,
      onDeleteClip: vm.deleteClip,
      onSelectPrimaryTrack: vm.selectPrimaryTrack,
      onToggleSecondaryTrack: vm.toggleSecondaryTrack,
      onMoreLanguages: onMoreLanguages,
      onImportSubtitles: vm.importSubtitle,
      onToggleMute: vm.toggleMute,
    );
  }
}
