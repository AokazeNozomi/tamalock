import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/preferences_repository.dart';
import '../../../../data/repositories/vault_repository.dart';
import '../../../../data/services/apple_platform_bridge.dart';
import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import '../../../core/vault_audio_playback_controller.dart';
import '../../../core/vault_lockout_guard.dart';

/// Encrypted Liquid Glass Studio Audio Player (**Approved 1B Studio Bottom
/// Crystal Dock**) built on `liquid_glass_suite` + `liquid_glass_media` and
/// backed by [VaultAudioPlaybackController] (shared app-scoped queue when
/// passed via [audioController], or locally owned when omitted).
class AudioPlayerView extends StatefulWidget {
  const AudioPlayerView({
    super.key,
    required this.vaultRepository,
    required this.preferencesRepository,
    required this.boxId,
    required this.item,
    this.audioController,
    this.siblingAudioItems = const [],
    this.platformBridge,
    this.postureOverride,
    this.enableNativePlayback = true,
  });

  final VaultRepository vaultRepository;
  final PreferencesRepository preferencesRepository;
  final String boxId;
  final VaultItem item;
  final VaultAudioPlaybackController? audioController;
  final List<VaultItem> siblingAudioItems;
  final ApplePlatformBridge? platformBridge;
  final FoldPostureGeometry? postureOverride;
  final bool enableNativePlayback;

  @override
  State<AudioPlayerView> createState() => _AudioPlayerViewState();
}

class _AudioPlayerViewState extends State<AudioPlayerView> {
  late VaultAudioPlaybackController _controller;
  late bool _ownsController;

  @override
  void initState() {
    super.initState();
    _attachController(initial: true);
  }

  void _schedulePlayQueue({
    required VaultAudioPlaybackController controller,
    required String boxId,
    required List<VaultItem> queue,
    required int initialIndex,
    required bool autoPlay,
  }) {
    final targetItemId = widget.item.id;
    Future.microtask(() {
      if (!mounted ||
          !identical(_controller, controller) ||
          widget.boxId != boxId ||
          widget.item.id != targetItemId) {
        return;
      }
      controller.playQueue(
        boxId: boxId,
        items: queue,
        initialIndex: initialIndex,
        autoPlay: autoPlay,
      );
    });
  }

  void _attachController({required bool initial}) {
    if (widget.audioController != null) {
      _controller = widget.audioController!;
      _ownsController = false;
      final current = _controller.state.currentEntry;
      final alreadyLoaded =
          current != null &&
          current.boxId == widget.boxId &&
          current.item.id == widget.item.id;
      if (!alreadyLoaded) {
        final queue = _resolvedQueue();
        final idx = queue.indexWhere((i) => i.id == widget.item.id);
        _schedulePlayQueue(
          controller: _controller,
          boxId: widget.boxId,
          queue: queue,
          initialIndex: idx < 0 ? 0 : idx,
          autoPlay: true,
        );
      }
      return;
    }

    _controller = VaultAudioPlaybackController(
      vaultRepository: widget.vaultRepository,
      preferencesRepository: widget.preferencesRepository,
      platformBridge: widget.platformBridge,
      enableNativePlayback: widget.enableNativePlayback,
    );
    _ownsController = true;
    final queue = _resolvedQueue();
    final idx = queue.indexWhere((i) => i.id == widget.item.id);
    _schedulePlayQueue(
      controller: _controller,
      boxId: widget.boxId,
      queue: queue,
      initialIndex: idx < 0 ? 0 : idx,
      autoPlay: false,
    );
    if (!initial && mounted) setState(() {});
  }

  List<VaultItem> _resolvedQueue() {
    if (widget.siblingAudioItems.isNotEmpty) {
      return widget.siblingAudioItems;
    }
    return [widget.item];
  }

  @override
  void didUpdateWidget(covariant AudioPlayerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final controllerChanged =
        oldWidget.audioController != widget.audioController;
    final itemChanged =
        oldWidget.boxId != widget.boxId ||
        oldWidget.item.id != widget.item.id ||
        oldWidget.vaultRepository != widget.vaultRepository;
    if (controllerChanged || (itemChanged && _ownsController)) {
      if (_ownsController) {
        _controller.dispose();
      }
      _attachController(initial: false);
    } else if (itemChanged && !_ownsController) {
      final current = _controller.state.currentEntry;
      if (current == null ||
          current.boxId != widget.boxId ||
          current.item.id != widget.item.id) {
        final queue = _resolvedQueue();
        final idx = queue.indexWhere((i) => i.id == widget.item.id);
        _schedulePlayQueue(
          controller: _controller,
          boxId: widget.boxId,
          queue: queue,
          initialIndex: idx < 0 ? 0 : idx,
          autoPlay: true,
        );
      }
    }
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  void _showUnavailableTranscriptionNotice() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('On-device transcription is not available on this device.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final topSafe = AppTheme.topChromeSafeInset(context);
    final fold = widget.postureOverride ?? FoldPostureGeometry.of(context);

    return ListenableBuilder(
      listenable: _controller,
      builder: (ctx, _) {
        final s = _controller.state;
        final guardedBoxId = s.currentEntry?.boxId ?? widget.boxId;

        return VaultLockoutGuard(
          vaultRepository: widget.vaultRepository,
          boxId: guardedBoxId,
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.space):
                  _controller.togglePlay,
              const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                  _controller.skipBy(-10),
              const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                  _controller.skipBy(10),
              const SingleActivator(LogicalKeyboardKey.keyM):
                  _controller.toggleMute,
              const SingleActivator(LogicalKeyboardKey.keyN):
                  _controller.skipNext,
              const SingleActivator(LogicalKeyboardKey.keyP):
                  _controller.skipPrevious,
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  Navigator.of(context).maybePop(),
            },
            child: Focus(
              autofocus: true,
              child: Scaffold(
                backgroundColor: Theme.of(context).scaffoldBackgroundColor,
                body: Stack(
                  fit: StackFit.expand,
                  children: [
                    const StudioAdaptiveBackdrop(),
                    LayoutBuilder(
                      builder: (ctx, constraints) {
                        final spec = AdaptiveLayoutSpec.fromSize(
                          Size(constraints.maxWidth, constraints.maxHeight),
                          fold: fold,
                        );

                        final dock = ValueListenableBuilder<double>(
                          valueListenable:
                              _controller.positionSecondsListenable,
                          builder: (_, pos, _) {
                            final progress = s.durationSeconds <= 0
                                ? 0.0
                                : (pos / s.durationSeconds).clamp(0.0, 1.0);
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (s.queue.length > 1 ||
                                    s.sleepTimerRemainingSeconds != null)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: _QueueControlStrip(
                                      state: s,
                                      controller: _controller,
                                    ),
                                  ),
                                AudioStudioCrystalDock(
                                  progress: progress,
                                  durationSeconds: s.durationSeconds.round(),
                                  isPlaying: s.isPlaying,
                                  onSeek: _controller.seekToFraction,
                                  onTogglePlay: _controller.togglePlay,
                                  onSkipBackward: () => _controller.skipBy(-10),
                                  onSkipForward: () => _controller.skipBy(10),
                                  selectedClipStartFraction:
                                      s.selectedClipStartFraction,
                                  selectedClipEndFraction:
                                      s.selectedClipEndFraction,
                                  waveformHeights: s.waveformBars,
                                  leadingWing: MediaDockWingPill(
                                    label: s.pendingMarkStartSeconds != null
                                        ? 'End A–B'
                                        : 'Clip',
                                    active: s.pendingMarkStartSeconds != null,
                                    onTap: _controller.toggleMarkRangeClip,
                                  ),
                                  trailingWing: MediaDockWingPill(
                                    label:
                                        '${s.playbackRate.toStringAsFixed(s.playbackRate % 1 == 0 ? 0 : 2)}×',
                                    active: (s.playbackRate - 1.0).abs() > 0.05,
                                    onTap: _controller.cyclePlaybackRate,
                                  ),
                                ),
                              ],
                            );
                          },
                        );

                        if (fold.isTabletop) {
                          return _TabletopAudioLayout(
                            fold: fold,
                            topSafe: topSafe,
                            bottomSafe: mq.padding.bottom,
                            state: s,
                            dock: dock,
                            onClose: () => Navigator.of(context).maybePop(),
                            onMoreLanguages: _showUnavailableTranscriptionNotice,
                            controller: _controller,
                          );
                        }

                        if (spec.twoPaneStage || fold.isBookHalfOpened) {
                          return _StudioWideAudioLayout(
                            fold: fold,
                            topSafe: topSafe,
                            bottomSafe: mq.padding.bottom,
                            state: s,
                            dock: dock,
                            onClose: () => Navigator.of(context).maybePop(),
                            onMoreLanguages: _showUnavailableTranscriptionNotice,
                            controller: _controller,
                          );
                        }

                        return _CompactAudioLayout(
                          topSafe: topSafe,
                          bottomSafe: mq.padding.bottom,
                          state: s,
                          dock: dock,
                          onClose: () => Navigator.of(context).maybePop(),
                          onMoreLanguages: _showUnavailableTranscriptionNotice,
                          controller: _controller,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _QueueControlStrip extends StatelessWidget {
  const _QueueControlStrip({
    required this.state,
    required this.controller,
  });

  final VaultAudioPlaybackState state;
  final VaultAudioPlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final labelPrimary = colors.labelPrimary;
    final labelSecondary = colors.labelSecondary;
    final repeatIcon = switch (state.repeatMode) {
      AudioRepeatMode.off => Icons.repeat_rounded,
      AudioRepeatMode.all => Icons.repeat_rounded,
      AudioRepeatMode.one => Icons.repeat_one_rounded,
    };
    final sleepLeft = state.sleepTimerRemainingSeconds;
    final sleepLabel = sleepLeft == null
        ? null
        : '${(sleepLeft / 60).ceil()}m';

    return GlassLayer(
      role: GlassSurfaceRole.chrome,
      blendAmount: 18.0,
      useBackdropGroup: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GlassIconButton(
            size: 36,
            semanticLabel: 'Shuffle',
            icon: Icon(
              Icons.shuffle_rounded,
              size: 17,
              color: state.shuffleEnabled
                  ? AppTheme.accentBlue
                  : labelSecondary,
            ),
            onPressed: controller.toggleShuffle,
          ),
          if (state.queue.length > 1) ...[
            const SizedBox(width: 4),
            GlassIconButton(
              size: 36,
              semanticLabel: 'Previous Track',
              icon: Icon(
                Icons.skip_previous_rounded,
                size: 19,
                color: state.hasPrevious ? labelPrimary : labelSecondary,
              ),
              onPressed: state.hasPrevious ? controller.skipPrevious : null,
            ),
            const SizedBox(width: 4),
            GlassIconButton(
              size: 36,
              semanticLabel: 'Next Track',
              icon: Icon(
                Icons.skip_next_rounded,
                size: 19,
                color: state.hasNext ? labelPrimary : labelSecondary,
              ),
              onPressed: state.hasNext ? controller.skipNext : null,
            ),
          ],
          const SizedBox(width: 4),
          GlassIconButton(
            size: 36,
            semanticLabel: 'Repeat: ${state.repeatMode.name}',
            icon: Icon(
              repeatIcon,
              size: 17,
              color: state.repeatMode == AudioRepeatMode.off
                  ? labelSecondary
                  : AppTheme.accentBlue,
            ),
            onPressed: controller.cycleRepeatMode,
          ),
          if (state.queue.length > 1) ...[
            const SizedBox(width: 4),
            GlassPopover(
              inPlaceMorph: true,
              popoverWidth: 268,
              popoverBorderRadius: 28,
              alignment: GlassMenuAlignment.topCenter,
              semanticLabel: 'Up Next',
              triggerBuilder: (_, toggle) => GlassIconButton(
                size: 36,
                semanticLabel: 'Up Next',
                icon: Icon(
                  Icons.queue_music_rounded,
                  size: 18,
                  color: labelPrimary,
                ),
                onPressed: toggle,
              ),
              contentBuilder: (_, close) => InheritedGlassSurfaceStyle(
                surfaceStyle: GlassSurfaceStyle.solid,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 280),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Up Next',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: labelSecondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          for (var i = 0; i < state.queue.length; i++)
                            GlassListTile(
                              title: Text(
                                state.queue[i].item.displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: i == state.currentIndex
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                  color: i == state.currentIndex
                                      ? AppTheme.accentBlue
                                      : labelPrimary,
                                ),
                              ),
                              onTap: () {
                                close();
                                controller.playTrackAtIndex(i);
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(width: 4),
          GlassMenu(
            menuWidth: 168,
            menuBorderRadius: 26,
            menuAlignment: GlassMenuAlignment.topRight,
            useRootOverlay: true,
            triggerBuilder: (_, toggle) => GlassButton.custom(
              height: 36,
              shape: const LiquidRoundedSuperellipse(borderRadius: 18),
              onTap: toggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.bedtime_outlined,
                      size: 15,
                      color: sleepLeft != null
                          ? AppTheme.accentBlue
                          : labelSecondary,
                    ),
                    if (sleepLabel != null) ...[
                      const SizedBox(width: 4),
                      Text(
                        sleepLabel,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.accentBlue,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            items: [
              const GlassMenuSectionHeader(title: 'Sleep Timer'),
              GlassMenuItem(
                title: 'Off',
                isSelected: sleepLeft == null,
                onTap: () => controller.setSleepTimerMinutes(null),
              ),
              for (final minutes in const [15, 30, 60])
                GlassMenuItem(
                  title: '$minutes min',
                  onTap: () => controller.setSleepTimerMinutes(minutes),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AudioTopChrome extends StatelessWidget {
  const _AudioTopChrome({
    required this.state,
    required this.onClose,
    required this.onMoreLanguages,
    required this.controller,
    this.showTitlePill = false,
    this.showTrailingPlatter = true,
  });

  final VaultAudioPlaybackState state;
  final VoidCallback onClose;
  final VoidCallback onMoreLanguages;
  final VaultAudioPlaybackController controller;
  final bool showTitlePill;
  final bool showTrailingPlatter;

  @override
  Widget build(BuildContext context) {
    final labelPrimary = GlassTheme.colorsOf(context).labelPrimary;

    return GlassLayer(
      role: GlassSurfaceRole.chrome,
      blendAmount: 24.0,
      useBackdropGroup: true,
      child: Row(
        children: [
          GlassIconButton(
            semanticLabel: 'Close',
            icon: GlassIcon.close(size: 16, color: labelPrimary),
            onPressed: onClose,
          ),
          if (showTitlePill) ...[
            const SizedBox(width: 6),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: _AudioTitlePill(state: state),
              ),
            ),
          ] else
            const Spacer(),
          if (showTrailingPlatter) ...[
            const SizedBox(width: 8),
            _AudioActionPlatter(
              state: state,
              onMoreLanguages: onMoreLanguages,
              controller: controller,
            ),
          ],
        ],
      ),
    );
  }
}

class _AudioTitlePill extends StatelessWidget {
  const _AudioTitlePill({required this.state});

  final VaultAudioPlaybackState state;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final labelPrimary = colors.labelPrimary;
    final labelSecondary = colors.labelSecondary;
    final labelTertiary = colors.labelTertiary;

    return GlassTitlePill(
      title: state.title,
      semanticLabel: '${state.title} info',
      leading: _AudioMiniArtworkCircle(bytes: state.artworkBytes),
      popoverWidth: 268,
      popoverBorderRadius: 28,
      popoverBuilder: (_, _) => Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _AudioArtworkSquare(bytes: state.artworkBytes, size: 112),
            const SizedBox(height: 12),
            Text(
              state.title,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: labelPrimary,
              ),
            ),
            if (state.artist != null) ...[
              const SizedBox(height: 3),
              Text(
                state.artist!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: labelSecondary),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              '${MediaTimeFormat.format(state.durationSeconds.round())} · '
              '${state.clips.length} ${state.clips.length == 1 ? 'Clip' : 'Clips'}',
              style: TextStyle(
                fontSize: 12,
                color: labelTertiary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AudioMiniArtworkCircle extends StatelessWidget {
  const _AudioMiniArtworkCircle({required this.bytes});

  final Uint8List? bytes;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(color: colors.trackFill, shape: BoxShape.circle),
      clipBehavior: Clip.antiAlias,
      child: bytes != null && bytes!.isNotEmpty
          ? Image.memory(bytes!, fit: BoxFit.cover, gaplessPlayback: true)
          : Center(
              child: GlassIcon.waveform(size: 14, color: colors.labelSecondary),
            ),
    );
  }
}

class _AudioActionPlatter extends StatelessWidget {
  const _AudioActionPlatter({
    required this.state,
    required this.onMoreLanguages,
    required this.controller,
  });

  final VaultAudioPlaybackState state;
  final VoidCallback onMoreLanguages;
  final VaultAudioPlaybackController controller;

  @override
  Widget build(BuildContext context) {
    return MediaActionPlatter(
      currentSeconds: state.positionSeconds,
      pendingMarkStartSeconds: state.pendingMarkStartSeconds,
      clips: state.clips,
      selectedClipId: state.selectedClipId,
      tracks: state.tracks,
      primaryTrackId: state.primaryTrackId,
      secondaryTrackId: state.secondaryTrackId,
      muted: state.muted,
      playbackRate: state.playbackRate,
      playbackRatePresets: VaultAudioPlaybackController.speedPresets,
      onPlaybackRateChanged: controller.setPlaybackRate,
      overflowActions: [
        MediaOverflowAction(
          label: state.sleepTimerRemainingSeconds == null
              ? 'Sleep Timer (15m)'
              : 'Cancel Sleep Timer',
          onSelected: () => controller.setSleepTimerMinutes(
            state.sleepTimerRemainingSeconds == null ? 15 : null,
          ),
        ),
      ],
      onMarkPoint: controller.markPointClip,
      onMarkRangeToggle: controller.toggleMarkRangeClip,
      onSelectClip: controller.selectClip,
      onToggleLoopClip: controller.toggleLoopClip,
      onDeleteClip: controller.deleteClip,
      onSelectPrimaryTrack: controller.selectPrimaryTrack,
      onToggleSecondaryTrack: controller.toggleSecondaryTrack,
      onMoreLanguages: onMoreLanguages,
      onImportSubtitles: controller.importSubtitle,
      onToggleMute: controller.toggleMute,
    );
  }
}

class _StudioWideAudioLayout extends StatelessWidget {
  const _StudioWideAudioLayout({
    required this.fold,
    required this.topSafe,
    required this.bottomSafe,
    required this.state,
    required this.dock,
    required this.onClose,
    required this.onMoreLanguages,
    required this.controller,
  });

  final FoldPostureGeometry fold;
  final double topSafe;
  final double bottomSafe;
  final VaultAudioPlaybackState state;
  final Widget dock;
  final VoidCallback onClose;
  final VoidCallback onMoreLanguages;
  final VaultAudioPlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final leftStage = _AudioHeroAndClipsStage(
      state: state,
      onSelectClip: controller.selectClip,
      onToggleLoop: controller.toggleLoopClip,
    );
    final rightLyrics = ValueListenableBuilder<double>(
      valueListenable: controller.positionSecondsListenable,
      builder: (_, pos, _) => SyncedLyricsView(
        cues: state.cues,
        currentSeconds: pos,
        onTapCue: (cue) => controller.seekToSeconds(cue.startSeconds),
      ),
    );

    if (fold.isBookHalfOpened) {
      return HingeSplitDeckLayout(
        postureOverride: fold,
        primaryPane: Padding(
          padding: EdgeInsets.fromLTRB(16, topSafe + 10, 14, bottomSafe + 14),
          child: Column(
            children: [
              _AudioTopChrome(
                state: state,
                onClose: onClose,
                onMoreLanguages: onMoreLanguages,
                controller: controller,
                showTrailingPlatter: false,
              ),
              const SizedBox(height: 12),
              Expanded(child: leftStage),
            ],
          ),
        ),
        secondaryDeck: Padding(
          padding: EdgeInsets.fromLTRB(14, topSafe + 10, 16, bottomSafe + 14),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: GlassLayer(
                  role: GlassSurfaceRole.chrome,
                  blendAmount: 24.0,
                  child: _AudioActionPlatter(
                    state: state,
                    onMoreLanguages: onMoreLanguages,
                    controller: controller,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ValueListenableBuilder<double>(
                  valueListenable: controller.positionSecondsListenable,
                  builder: (_, pos, _) => MediaSplitDeck(
                    clips: state.clips,
                    cues: state.cues,
                    currentSeconds: pos,
                    selectedClipId: state.selectedClipId,
                    initialTab: 1,
                    onSelectClip: controller.selectClip,
                    onToggleLoopClip: controller.toggleLoopClip,
                    onAddClip: controller.markPointClip,
                    onTapCue: (c) => controller.seekToSeconds(c.startSeconds),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              dock,
            ],
          ),
        ),
      );
    }

    return BackdropGroup(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, topSafe + 12, 20, bottomSafe + 16),
        child: Column(
          children: [
            _AudioTopChrome(
              state: state,
              onClose: onClose,
              onMoreLanguages: onMoreLanguages,
              controller: controller,
            ),
            const SizedBox(height: 12),
            Expanded(
              child: Row(
                children: [
                  Expanded(flex: 5, child: leftStage),
                  const SizedBox(width: 24),
                  Expanded(flex: 6, child: rightLyrics),
                ],
              ),
            ),
            const SizedBox(height: 14),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 780),
              child: dock,
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactAudioLayout extends StatelessWidget {
  const _CompactAudioLayout({
    required this.topSafe,
    required this.bottomSafe,
    required this.state,
    required this.dock,
    required this.onClose,
    required this.onMoreLanguages,
    required this.controller,
  });

  final double topSafe;
  final double bottomSafe;
  final VaultAudioPlaybackState state;
  final Widget dock;
  final VoidCallback onClose;
  final VoidCallback onMoreLanguages;
  final VaultAudioPlaybackController controller;

  @override
  Widget build(BuildContext context) {
    return BackdropGroup(
      child: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: ValueListenableBuilder<double>(
                    valueListenable: controller.positionSecondsListenable,
                    builder: (_, pos, _) => SyncedLyricsView(
                      cues: state.cues,
                      currentSeconds: pos,
                      contentPadding: EdgeInsets.fromLTRB(
                        24,
                        topSafe + 60,
                        24,
                        24,
                      ),
                      onTapCue: (c) => controller.seekToSeconds(c.startSeconds),
                    ),
                  ),
                ),
                Positioned(
                  top: topSafe + 10,
                  left: 16,
                  right: 16,
                  child: _AudioTopChrome(
                    state: state,
                    onClose: onClose,
                    onMoreLanguages: onMoreLanguages,
                    controller: controller,
                    showTitlePill: true,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, bottomSafe + 14),
            child: dock,
          ),
        ],
      ),
    );
  }
}

class _TabletopAudioLayout extends StatelessWidget {
  const _TabletopAudioLayout({
    required this.fold,
    required this.topSafe,
    required this.bottomSafe,
    required this.state,
    required this.dock,
    required this.onClose,
    required this.onMoreLanguages,
    required this.controller,
  });

  final FoldPostureGeometry fold;
  final double topSafe;
  final double bottomSafe;
  final VaultAudioPlaybackState state;
  final Widget dock;
  final VoidCallback onClose;
  final VoidCallback onMoreLanguages;
  final VaultAudioPlaybackController controller;

  @override
  Widget build(BuildContext context) {
    return HingeSplitDeckLayout(
      postureOverride: fold,
      primaryPane: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: ValueListenableBuilder<double>(
              valueListenable: controller.positionSecondsListenable,
              builder: (_, pos, _) => SyncedLyricsView(
                cues: state.cues,
                currentSeconds: pos,
                contentPadding: EdgeInsets.fromLTRB(24, topSafe + 56, 24, 16),
                onTapCue: (c) => controller.seekToSeconds(c.startSeconds),
              ),
            ),
          ),
          Positioned(
            top: topSafe + 8,
            left: 14,
            right: 14,
            child: _AudioTopChrome(
              state: state,
              onClose: onClose,
              onMoreLanguages: onMoreLanguages,
              controller: controller,
              showTitlePill: true,
              showTrailingPlatter: false,
            ),
          ),
        ],
      ),
      secondaryDeck: Padding(
        padding: EdgeInsets.fromLTRB(14, 6, 14, bottomSafe + 10),
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: GlassLayer(
                role: GlassSurfaceRole.chrome,
                child: _AudioActionPlatter(
                  state: state,
                  onMoreLanguages: onMoreLanguages,
                  controller: controller,
                ),
              ),
            ),
            Expanded(
              child: ValueListenableBuilder<double>(
                valueListenable: controller.positionSecondsListenable,
                builder: (_, pos, _) => MediaSplitDeck(
                  clips: state.clips,
                  cues: state.cues,
                  currentSeconds: pos,
                  selectedClipId: state.selectedClipId,
                  onSelectClip: controller.selectClip,
                  onToggleLoopClip: controller.toggleLoopClip,
                  onAddClip: controller.markPointClip,
                  onTapCue: (c) => controller.seekToSeconds(c.startSeconds),
                ),
              ),
            ),
            const SizedBox(height: 6),
            dock,
          ],
        ),
      ),
    );
  }
}

class _AudioHeroAndClipsStage extends StatelessWidget {
  const _AudioHeroAndClipsStage({
    required this.state,
    required this.onSelectClip,
    required this.onToggleLoop,
  });

  final VaultAudioPlaybackState state;
  final ValueChanged<MediaClipBookmark> onSelectClip;
  final ValueChanged<MediaClipBookmark> onToggleLoop;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final labelPrimary = colors.labelPrimary;
    final labelSecondary = colors.labelSecondary;
    final trackFill = colors.trackFill;

    return LayoutBuilder(
      builder: (_, constraints) {
        final artSize = (constraints.maxWidth * 0.56).clamp(140.0, 240.0);
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _AudioArtworkSquare(bytes: state.artworkBytes, size: artSize),
              const SizedBox(height: 16),
              Text(
                state.title,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.45,
                  color: labelPrimary,
                ),
              ),
              if (state.artist != null) ...[
                const SizedBox(height: 4),
                Text(
                  state.artist!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: labelSecondary),
                ),
              ],
              if (state.clips.isNotEmpty) ...[
                const SizedBox(height: 18),
                GlassGroupedSection(
                  margin: EdgeInsets.zero,
                  header: const Text('CLIPS'),
                  children: [
                    for (final clip in state.clips)
                      GlassListTile(
                        title: Text(clip.title),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              clip.formattedRange(),
                              style: TextStyle(
                                fontSize: 13.5,
                                color: labelSecondary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            if (clip.isRange) ...[
                              const SizedBox(width: 8),
                              GestureDetector(
                                onTap: () => onToggleLoop(clip),
                                child: Container(
                                  height: 24,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: clip.isLooping
                                        ? AppTheme.accentBlue
                                        : trackFill,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    clip.isLooping ? 'Loop' : 'A–B',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: clip.isLooping
                                          ? Colors.white
                                          : labelPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        onTap: () => onSelectClip(clip),
                      ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _AudioArtworkSquare extends StatelessWidget {
  const _AudioArtworkSquare({required this.bytes, required this.size});

  final Uint8List? bytes;
  final double size;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = GlassTheme.colorsOf(context);
    final cardFill = isDark ? const Color(0xFF16181F) : const Color(0xFFEAECEF);
    final cardBorder = isDark
        ? const Color(0x1EFFFFFF)
        : const Color(0x14000000);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: cardFill,
        borderRadius: BorderRadius.circular(size >= 120 ? 22 : 14),
        border: Border.all(color: cardBorder, width: 0.75),
        boxShadow: [
          BoxShadow(
            color: isDark ? const Color(0x55000000) : const Color(0x18000000),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: bytes != null && bytes!.isNotEmpty
          ? Image.memory(bytes!, fit: BoxFit.cover, gaplessPlayback: true)
          : Center(
              child: GlassIcon.waveform(
                size: size * 0.34,
                color: colors.labelSecondary,
              ),
            ),
    );
  }
}
