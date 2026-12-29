import 'dart:async';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../../domain/repositories/vault_repository.dart';
import '../../../../core/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import '../../../core/vault_item_action_dialogs.dart';
import '../../../core/vault_lockout_guard.dart';
import '../view_models/video_player_view_model.dart';
import 'video_player_layouts.dart';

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
    final ok = await showVaultDeleteDialog(
      context: context,
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      title: 'Delete Video?',
      message:
          '"${_activeItem.name}" will be permanently removed from this box.',
    );
    if (!ok || !mounted) return;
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

                  final actions = VideoPlayerLayoutActions(
                    onClose: () => Navigator.of(context).maybePop(),
                    onMoreLanguages: _showUnavailableTranscriptionNotice,
                    onExport: _vm.exportCurrent,
                    onDelete: _confirmDelete,
                    onPreviousVideo: () => _switchToSibling(-1),
                    onNextVideo: () => _switchToSibling(1),
                  );

                  if (fold.isHalfOpened) {
                    return FoldSplitVideoLayout(
                      fold: fold,
                      topSafe: topSafe,
                      bottomSafe: mq.padding.bottom,
                      state: s,
                      videoSurface: videoSurface,
                      vm: _vm,
                      actions: actions,
                    );
                  }

                  return FullscreenVideoLayout(
                    topSafe: topSafe,
                    bottomSafe: mq.padding.bottom,
                    state: s,
                    videoSurface: videoSurface,
                    vm: _vm,
                    hasPreviousVideo: _hasPreviousVideo,
                    hasNextVideo: _hasNextVideo,
                    actions: actions,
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
