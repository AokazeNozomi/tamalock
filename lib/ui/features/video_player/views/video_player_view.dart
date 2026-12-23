import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:liquid_glass_kit/liquid_glass_kit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../../data/repositories/vault_repository.dart';
import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import '../../../core/vault_lockout_guard.dart';
import '../view_models/video_player_view_model.dart';

/// Encrypted Liquid Glass Video Player built on `liquid_glass_kit` +
/// `liquid_glass_media` (with `liquid_glass_renderer` scoped strictly to the
/// custom trickplay scrubber).
class VideoPlayerView extends StatefulWidget {
  const VideoPlayerView({
    super.key,
    required this.vaultRepository,
    required this.boxId,
    required this.item,
    this.postureOverride,
    this.enableNativePlayback = true,
  });

  final VaultRepository vaultRepository;
  final String boxId;
  final VaultItem item;
  final FoldPostureGeometry? postureOverride;
  final bool enableNativePlayback;

  @override
  State<VideoPlayerView> createState() => _VideoPlayerViewState();
}

class _VideoPlayerViewState extends State<VideoPlayerView> {
  late VideoPlayerViewModel _vm;

  @override
  void initState() {
    super.initState();
    _vm = _createViewModel();
  }

  VideoPlayerViewModel _createViewModel() => VideoPlayerViewModel(
    vaultRepository: widget.vaultRepository,
    boxId: widget.boxId,
    item: widget.item,
    enableNativePlayback: widget.enableNativePlayback,
  );

  @override
  void didUpdateWidget(covariant VideoPlayerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boxId != widget.boxId ||
        oldWidget.item.id != widget.item.id ||
        oldWidget.vaultRepository != widget.vaultRepository) {
      _vm.dispose();
      _vm = _createViewModel();
    }
  }

  @override
  void dispose() {
    _vm.dispose();
    super.dispose();
  }

  void _showPhase4Hook() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'On-device transcription & translation arrives in Phase 4B.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final topSafe = AppTheme.topChromeSafeInset(context);
    final fold = widget.postureOverride ?? FoldPostureGeometry.of(context);

    return VaultLockoutGuard(
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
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
              onToggleHud: _vm.toggleHud,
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
                onMoreLanguages: _showPhase4Hook,
              );
            }

            return _FullscreenVideoLayout(
              topSafe: topSafe,
              bottomSafe: mq.padding.bottom,
              state: s,
              videoSurface: videoSurface,
              vm: _vm,
              onClose: () => Navigator.of(context).maybePop(),
              onMoreLanguages: _showPhase4Hook,
            );
          },
        ),
      ),
    );
  }
}

class _EncryptedVideoStage extends StatelessWidget {
  const _EncryptedVideoStage({
    required this.state,
    required this.positionSecondsListenable,
    required this.controller,
    required this.onToggleHud,
  });

  final VideoPlayerState state;
  final ValueListenable<double> positionSecondsListenable;
  final VideoController? controller;
  final VoidCallback onToggleHud;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onToggleHud,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (controller != null)
            Video(
              controller: controller!,
              controls: NoVideoControls,
              fit: BoxFit.contain,
              fill: Colors.black,
            )
          else
            _PreviewVideoCanvas(
              state: state,
              positionSecondsListenable: positionSecondsListenable,
            ),
          if (state.isInitializing)
            const Center(
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppTheme.labelSecondary,
              ),
            ),
          if (state.errorMessage != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  state.errorMessage!,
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
  }
}

class _PreviewVideoCanvas extends StatelessWidget {
  const _PreviewVideoCanvas({
    required this.state,
    required this.positionSecondsListenable,
  });

  final VideoPlayerState state;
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
              fit: BoxFit.contain,
              gaplessPlayback: true,
            )
          else
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GlassIcon.photoLibrary(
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

class _FullscreenVideoLayout extends StatelessWidget {
  const _FullscreenVideoLayout({
    required this.topSafe,
    required this.bottomSafe,
    required this.state,
    required this.videoSurface,
    required this.vm,
    required this.onClose,
    required this.onMoreLanguages,
  });

  final double topSafe;
  final double bottomSafe;
  final VideoPlayerState state;
  final Widget videoSurface;
  final VideoPlayerViewModel vm;
  final VoidCallback onClose;
  final VoidCallback onMoreLanguages;

  @override
  Widget build(BuildContext context) {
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
              child: ValueListenableBuilder<double>(
                valueListenable: vm.positionSecondsListenable,
                builder: (_, pos, _) {
                  final progress = state.isScrubbing
                      ? state.scrubProgress
                      : (state.durationSeconds <= 0
                            ? 0.0
                            : (pos / state.durationSeconds).clamp(0.0, 1.0));
                  return LiquidGlassVideoScrubber(
                    progress: progress,
                    totalSeconds: state.durationSeconds.round(),
                    selectedClip: state.selectedScrubberClip,
                    activeLoopLabel: state.activeLoopLabel,
                    onChanged: vm.onScrubChanged,
                    onScrubbingChanged: vm.onScrubbingChanged,
                    frameBuilder: (_, _) => state.thumbnailBytes != null
                        ? Image.memory(
                            state.thumbnailBytes!,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                          )
                        : ColoredBox(
                            color: const Color(0xFF16181F),
                            child: Center(
                              child: GlassIcon.photoLibrary(
                                size: 20,
                                color: Colors.white54,
                              ),
                            ),
                          ),
                  );
                },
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
    required this.showTrailingCluster,
  });

  final VideoPlayerState state;
  final VideoPlayerViewModel vm;
  final VoidCallback onClose;
  final VoidCallback onMoreLanguages;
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
    final colors = AdaptiveGlassColors.of(context);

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
  });

  final FoldPostureGeometry fold;
  final double topSafe;
  final double bottomSafe;
  final VideoPlayerState state;
  final Widget videoSurface;
  final VideoPlayerViewModel vm;
  final VoidCallback onClose;
  final VoidCallback onMoreLanguages;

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
    this.clear = true,
  });

  final VideoPlayerState state;
  final VideoPlayerViewModel vm;
  final VoidCallback onMoreLanguages;
  final bool clear;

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
      clear: clear,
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
