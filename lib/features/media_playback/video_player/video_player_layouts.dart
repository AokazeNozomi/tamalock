import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../i18n/strings.g.dart';
import '../../../shared/theme.dart';
import 'video_player_controller.dart';
import 'video_player_model.dart';

/// Cohesive callback bundle shared by [FullscreenVideoLayout],
/// [FoldSplitVideoLayout], and video HUD chrome.
@immutable
class VideoPlayerLayoutActions {
  const VideoPlayerLayoutActions({
    required this.onClose,
    required this.onMoreLanguages,
    required this.onExport,
    required this.onDelete,
    this.onPreviousVideo,
    this.onNextVideo,
  });

  final VoidCallback onClose;
  final VoidCallback onMoreLanguages;
  final VoidCallback onExport;
  final VoidCallback onDelete;
  final VoidCallback? onPreviousVideo;
  final VoidCallback? onNextVideo;
}

/// Full-bleed video player layout with auto-hiding Liquid Glass HUD chrome.
class FullscreenVideoLayout extends StatelessWidget {
  const FullscreenVideoLayout({
    super.key,
    required this.topSafe,
    required this.bottomSafe,
    required this.state,
    required this.videoSurface,
    required this.controller,
    required this.hasPreviousVideo,
    required this.hasNextVideo,
    required this.actions,
  });

  final double topSafe;
  final double bottomSafe;
  final VideoPlayerState state;
  final Widget videoSurface;
  final VideoPlayerController controller;
  final bool hasPreviousVideo;
  final bool hasNextVideo;
  final VideoPlayerLayoutActions actions;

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
              child: VideoTopHudBar(
                state: state,
                controller: controller,
                actions: actions,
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
                    if (hasPreviousVideo &&
                        actions.onPreviousVideo != null) ...[
                      GlassIconButton(
                        size: 42,
                        semanticLabel:
                            context.t.mediaPlayback.video.previousVideo,
                        icon: const Icon(
                          Icons.skip_previous_rounded,
                          size: 22,
                          color: Colors.white,
                        ),
                        onPressed: actions.onPreviousVideo,
                      ),
                      const SizedBox(width: 8),
                    ],
                    GlassIconButton(
                      size: 46,
                      semanticLabel: context.t.mediaPlayback.video.back10s,
                      icon: const Icon(
                        Icons.replay_10_rounded,
                        size: 22,
                        color: Colors.white,
                      ),
                      onPressed: () => controller.skipBy(-10),
                    ),
                    const SizedBox(width: 14),
                    GlassIconButton(
                      size: 62,
                      semanticLabel: state.isPlaying
                          ? context.t.mediaPlayback.video.pause
                          : context.t.mediaPlayback.video.play,
                      icon: Icon(
                        state.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 32,
                        color: Colors.white,
                      ),
                      onPressed: controller.togglePlay,
                    ),
                    const SizedBox(width: 14),
                    GlassIconButton(
                      size: 46,
                      semanticLabel: context.t.mediaPlayback.video.forward10s,
                      icon: const Icon(
                        Icons.forward_10_rounded,
                        size: 22,
                        color: Colors.white,
                      ),
                      onPressed: () => controller.skipBy(10),
                    ),
                    if (hasNextVideo && actions.onNextVideo != null) ...[
                      const SizedBox(width: 8),
                      GlassIconButton(
                        size: 42,
                        semanticLabel: context.t.mediaPlayback.video.nextVideo,
                        icon: const Icon(
                          Icons.skip_next_rounded,
                          size: 22,
                          color: Colors.white,
                        ),
                        onPressed: actions.onNextVideo,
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
                              onChanged: (v) => controller.setVolume(v * 100.0),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            context.t.app.common.rateFormat(
                              rate: state.playbackRate.toStringAsFixed(
                                state.playbackRate % 1 == 0 ? 0 : 2,
                              ),
                            ),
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
                    valueListenable: controller.positionSecondsListenable,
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
                        onChanged: controller.onScrubChanged,
                        onScrubbingChanged: controller.onScrubbingChanged,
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
                          final colors = GlassTheme.colorsOf(context);
                          return ColoredBox(
                            color: colors.cardFill,
                            child: Center(
                              child: GlassIcon.photoLibrary(
                                size: 20,
                                color: colors.labelSecondary,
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

/// Foldable Tabletop / Book Pose split video layout.
class FoldSplitVideoLayout extends StatelessWidget {
  const FoldSplitVideoLayout({
    super.key,
    required this.fold,
    required this.topSafe,
    required this.bottomSafe,
    required this.state,
    required this.videoSurface,
    required this.controller,
    required this.actions,
  });

  final FoldPostureGeometry fold;
  final double topSafe;
  final double bottomSafe;
  final VideoPlayerState state;
  final Widget videoSurface;
  final VideoPlayerController controller;
  final VideoPlayerLayoutActions actions;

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
              child: VideoTopHudBar(
                state: state,
                controller: controller,
                actions: actions,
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
                  child: VideoTopRightCluster(
                    state: state,
                    controller: controller,
                    actions: actions,
                    clear: false,
                  ),
                ),
              ),
              Expanded(
                child: ValueListenableBuilder<double>(
                  valueListenable: controller.positionSecondsListenable,
                  builder: (_, pos, _) => MediaSplitDeck(
                    clips: state.clips,
                    cues: state.transcriptCues,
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
              ValueListenableBuilder<double>(
                valueListenable: controller.positionSecondsListenable,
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
                      controller.onScrubChanged(v);
                      controller.seekToSeconds(
                        v * state.durationSeconds,
                        persist: false,
                      );
                    },
                    onTogglePlay: controller.togglePlay,
                    onSkipBackward: () => controller.skipBy(-10),
                    onSkipForward: () => controller.skipBy(10),
                    leadingWing: MediaDockWingPill(
                      label: clipActive
                          ? context.t.mediaPlayback.clips.endAb
                          : context.t.mediaPlayback.clips.clip,
                      active: clipActive,
                      onTap: controller.toggleMarkRangeClip,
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

/// Top floating Liquid Glass HUD bar for video playback.
class VideoTopHudBar extends StatelessWidget {
  const VideoTopHudBar({
    super.key,
    required this.state,
    required this.controller,
    required this.actions,
    required this.showTrailingCluster,
  });

  final VideoPlayerState state;
  final VideoPlayerController controller;
  final VideoPlayerLayoutActions actions;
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
            semanticLabel: context.t.app.common.close,
            icon: GlassIcon.close(size: 16, color: Colors.white),
            onPressed: actions.onClose,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: VideoTitlePill(state: state),
            ),
          ),
          if (showTrailingCluster) ...[
            const SizedBox(width: 8),
            VideoTopRightCluster(
              state: state,
              controller: controller,
              actions: actions,
            ),
          ],
        ],
      ),
    );
  }
}

/// Glass title pill with summary popover showing duration, clips, and tracks.
class VideoTitlePill extends StatelessWidget {
  const VideoTitlePill({super.key, required this.state});

  final VideoPlayerState state;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);

    return GlassTitlePill(
      title: state.title,
      semanticLabel: context.t.mediaPlayback.infoLabel(title: state.title),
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
              '${context.t.mediaPlayback.video.clipCount(count: state.clips.length)} · '
              '${context.t.mediaPlayback.video.trackCount(count: state.tracks.length)}',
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

/// Trailing media action platter for video playback.
class VideoTopRightCluster extends StatelessWidget {
  const VideoTopRightCluster({
    super.key,
    required this.state,
    required this.controller,
    required this.actions,
    this.clear = true,
  });

  final VideoPlayerState state;
  final VideoPlayerController controller;
  final VideoPlayerLayoutActions actions;
  final bool clear;

  @override
  Widget build(BuildContext context) {
    final labelPrimary = GlassTheme.colorsOf(context).labelPrimary;
    return MediaActionPlatter(
      currentSeconds: controller.positionSecondsListenable.value,
      currentSecondsListenable: controller.positionSecondsListenable,
      pendingMarkStartSeconds: state.pendingMarkStartSeconds,
      clips: state.clips,
      selectedClipId: state.selectedClipId,
      tracks: state.tracks,
      primaryTrackId: state.primaryTrackId,
      secondaryTrackId: state.secondaryTrackId,
      muted: state.muted,
      clear: clear,
      playbackRate: state.playbackRate,
      playbackRatePresets: VideoPlayerController.speedPresets,
      onPlaybackRateChanged: controller.setPlaybackRate,
      audioTracks: [
        for (final t in state.audioTracks)
          AudioTrackOption(id: t.id, label: t.label),
      ],
      selectedAudioTrackId: state.selectedAudioTrackId,
      onSelectAudioTrack: controller.selectAudioTrack,
      videoFitMode: state.fitCover
          ? MediaVideoFitMode.fill
          : MediaVideoFitMode.fit,
      onVideoFitModeChanged: (mode) {
        final wantCover = mode == MediaVideoFitMode.fill;
        if (wantCover != state.fitCover) controller.toggleAspectFit();
      },
      overflowActions: [
        MediaOverflowAction(
          label: context.t.app.common.exportEllipsis,
          icon: GlassIcon.share(size: 15, color: labelPrimary),
          onSelected: actions.onExport,
        ),
        MediaOverflowAction(
          label: context.t.app.common.delete,
          icon: GlassIcon.trash(size: 15, color: AppTheme.destructive),
          isDestructive: true,
          onSelected: actions.onDelete,
        ),
      ],
      onMarkPoint: controller.markPointClip,
      onMarkRangeToggle: controller.toggleMarkRangeClip,
      onSelectClip: controller.selectClip,
      onToggleLoopClip: controller.toggleLoopClip,
      onDeleteClip: controller.deleteClip,
      onSelectPrimaryTrack: controller.selectPrimaryTrack,
      onToggleSecondaryTrack: controller.toggleSecondaryTrack,
      onMoreLanguages: actions.onMoreLanguages,
      onImportSubtitles: controller.importSubtitle,
      onToggleMute: controller.toggleMute,
    );
  }
}
