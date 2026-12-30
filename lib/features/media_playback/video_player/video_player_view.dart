import 'dart:async';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/vault_models.dart';
import '../../../i18n/strings.g.dart';
import '../../../shared/theme.dart';
import '../../vault/vault_item_action_dialogs.dart';
import 'encrypted_video_stage.dart';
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
    this.onNavigatePrevious,
    this.onNavigateNext,
    this.onItemDeleted,
  });

  final String boxId;
  final VaultItem item;
  final List<VaultItem> siblingVideos;
  final FoldPostureGeometry? postureOverride;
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
    _args = VideoPlayerArgs(boxId: widget.boxId, item: _activeItem);
    _hudAutoHideTimer?.cancel();
  }

  @override
  void didUpdateWidget(covariant VideoPlayerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boxId != widget.boxId ||
        oldWidget.item.id != widget.item.id) {
      _activeItem = widget.item;
      _args = VideoPlayerArgs(boxId: widget.boxId, item: _activeItem);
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
      _args = VideoPlayerArgs(boxId: widget.boxId, item: nextItem);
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
    var deleted = false;
    await runVaultActionWithFeedback(context, () async {
      await _controller.deleteCurrent();
      deleted = true;
    });
    if (!deleted || !mounted) return;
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

    final videoSurface = EncryptedVideoStage(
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
      onExport: () => unawaited(
        runVaultActionWithFeedback(context, controller.exportCurrent),
      ),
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
