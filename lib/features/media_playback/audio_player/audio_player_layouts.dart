import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/i18n/strings.g.dart';
import '../../../app/theme.dart';
import 'audio_playback_controller.dart';
import 'audio_playback_model.dart';
import 'audio_sleep_timer_controller.dart';

/// Cohesive layout parameter object shared across compact, wide, and tabletop
/// audio player layouts.
@immutable
class AudioPlayerLayoutData {
  const AudioPlayerLayoutData({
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
  final AudioPlaybackState state;
  final Widget dock;
  final VoidCallback onClose;
  final VoidCallback onMoreLanguages;
  final AudioPlaybackController controller;
}

/// Queue shuffle/prev/next/repeat/up-next/sleep-timer pill strip shown above
/// the audio crystal dock when a queue or sleep timer is active.
class AudioQueueControlStrip extends ConsumerWidget {
  const AudioQueueControlStrip({
    super.key,
    required this.state,
    required this.controller,
  });

  final AudioPlaybackState state;
  final AudioPlaybackController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sleepExpiresAt = ref.watch(audioSleepTimerControllerProvider);
    final colors = GlassTheme.colorsOf(context);
    final labelPrimary = colors.labelPrimary;
    final labelSecondary = colors.labelSecondary;
    final repeatIcon = switch (state.repeatMode) {
      AudioRepeatMode.off => Icons.repeat_rounded,
      AudioRepeatMode.all => Icons.repeat_rounded,
      AudioRepeatMode.one => Icons.repeat_one_rounded,
    };

    return GlassLayer(
      role: GlassSurfaceRole.chrome,
      blendAmount: 18.0,
      useBackdropGroup: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GlassIconButton(
            size: 36,
            semanticLabel: context.t.mediaPlayback.audio.shuffle,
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
              semanticLabel: context.t.mediaPlayback.audio.previousTrack,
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
              semanticLabel: context.t.mediaPlayback.audio.nextTrack,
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
            semanticLabel: context.t.mediaPlayback.repeat.label(
              mode: switch (state.repeatMode) {
                AudioRepeatMode.off => context.t.mediaPlayback.repeat.off,
                AudioRepeatMode.all => context.t.mediaPlayback.repeat.all,
                AudioRepeatMode.one => context.t.mediaPlayback.repeat.one,
              },
            ),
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
              semanticLabel: context.t.mediaPlayback.audio.upNext,
              triggerBuilder: (_, toggle) => GlassIconButton(
                size: 36,
                semanticLabel: context.t.mediaPlayback.audio.upNext,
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
                            context.t.mediaPlayback.audio.upNext,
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
                      color: sleepExpiresAt != null
                          ? AppTheme.accentBlue
                          : labelSecondary,
                    ),
                    if (sleepExpiresAt != null) ...[
                      const SizedBox(width: 4),
                      _SleepTimerBadge(expiresAt: sleepExpiresAt),
                    ],
                  ],
                ),
              ),
            ),
            items: [
              GlassMenuSectionHeader(
                title: context.t.mediaPlayback.audio.sleepTimer,
              ),
              GlassMenuItem(
                title: context.t.app.common.off,
                isSelected: sleepExpiresAt == null,
                onTap: () => controller.setSleepTimerMinutes(null),
              ),
              for (final minutes in const [15, 30, 60])
                GlassMenuItem(
                  title: context.t.mediaPlayback.audio.sleepTimerMinutes(
                    minutes: minutes,
                  ),
                  onTap: () => controller.setSleepTimerMinutes(minutes),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Minute-boundary-aligned countdown badge running only while mounted.
class _SleepTimerBadge extends StatefulWidget {
  const _SleepTimerBadge({required this.expiresAt});

  final DateTime expiresAt;

  @override
  State<_SleepTimerBadge> createState() => _SleepTimerBadgeState();
}

class _SleepTimerBadgeState extends State<_SleepTimerBadge> {
  Timer? _nextTick;

  @override
  void initState() {
    super.initState();
    _scheduleNextMinuteBoundary();
  }

  @override
  void didUpdateWidget(covariant _SleepTimerBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expiresAt != widget.expiresAt) {
      _scheduleNextMinuteBoundary();
    }
  }

  @override
  void dispose() {
    _nextTick?.cancel();
    super.dispose();
  }

  int _remainingMinutes() {
    final ms = widget.expiresAt.difference(DateTime.now()).inMilliseconds;
    return math.max(0, (ms / 60000).ceil());
  }

  void _scheduleNextMinuteBoundary() {
    _nextTick?.cancel();
    final remainingMs = widget.expiresAt
        .difference(DateTime.now())
        .inMilliseconds;
    if (remainingMs <= 0) return;
    final moduloMs = remainingMs % 60000;
    final delayMs = moduloMs == 0 ? 60000 : moduloMs + 50;
    _nextTick = Timer(Duration(milliseconds: delayMs), () {
      if (!mounted) return;
      setState(() {});
      _scheduleNextMinuteBoundary();
    });
  }

  @override
  Widget build(BuildContext context) {
    final mins = _remainingMinutes();
    if (mins <= 0) return const SizedBox.shrink();
    return Text(
      context.t.mediaPlayback.audio.sleepTimerBadge(minutes: mins),
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: AppTheme.accentBlue,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// Top floating chrome row for audio player views.
class AudioTopChrome extends StatelessWidget {
  const AudioTopChrome({
    super.key,
    required this.state,
    required this.onClose,
    required this.onMoreLanguages,
    required this.controller,
    this.showTitlePill = false,
    this.showTrailingPlatter = true,
  });

  final AudioPlaybackState state;
  final VoidCallback onClose;
  final VoidCallback onMoreLanguages;
  final AudioPlaybackController controller;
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
            semanticLabel: context.t.app.common.close,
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
            AudioActionPlatter(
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

  final AudioPlaybackState state;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final labelPrimary = colors.labelPrimary;
    final labelSecondary = colors.labelSecondary;
    final labelTertiary = colors.labelTertiary;

    return GlassTitlePill(
      title: state.title,
      semanticLabel: context.t.mediaPlayback.infoLabel(title: state.title),
      leading: _AudioMiniArtworkCircle(bytes: state.artworkBytes),
      popoverWidth: 268,
      popoverBorderRadius: 28,
      popoverBuilder: (_, _) => Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            AudioArtworkSquare(bytes: state.artworkBytes, size: 112),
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
              context.t.mediaPlayback.audio.summary(
                duration: MediaTimeFormat.format(state.durationSeconds.round()),
                count: state.clips.length,
              ),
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
      decoration: BoxDecoration(
        color: colors.trackFill,
        shape: BoxShape.circle,
      ),
      clipBehavior: Clip.antiAlias,
      child: bytes != null && bytes!.isNotEmpty
          ? Image.memory(bytes!, fit: BoxFit.cover, gaplessPlayback: true)
          : Center(
              child: GlassIcon.waveform(size: 14, color: colors.labelSecondary),
            ),
    );
  }
}

/// Trailing media action platter for audio playback.
class AudioActionPlatter extends ConsumerWidget {
  const AudioActionPlatter({
    super.key,
    required this.state,
    required this.onMoreLanguages,
    required this.controller,
  });

  final AudioPlaybackState state;
  final VoidCallback onMoreLanguages;
  final AudioPlaybackController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sleepActive = ref.watch(
      audioSleepTimerControllerProvider.select(
        (expiresAt) => expiresAt != null,
      ),
    );
    return MediaActionPlatter(
      currentSeconds: controller.currentPositionSeconds,
      currentSecondsListenable: controller.positionSecondsListenable,
      pendingMarkStartSeconds: state.pendingMarkStartSeconds,
      clips: state.clips,
      selectedClipId: state.selectedClipId,
      tracks: state.tracks,
      primaryTrackId: state.primaryTrackId,
      secondaryTrackId: state.secondaryTrackId,
      muted: state.muted,
      playbackRate: state.playbackRate,
      playbackRatePresets: AudioPlaybackController.speedPresets,
      onPlaybackRateChanged: controller.setPlaybackRate,
      overflowActions: [
        MediaOverflowAction(
          label: sleepActive
              ? context.t.mediaPlayback.audio.cancelSleepTimer
              : context.t.mediaPlayback.audio.sleepTimer15,
          onSelected: () =>
              controller.setSleepTimerMinutes(sleepActive ? null : 15),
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

/// Wide two-pane / Book Pose audio player layout.
class StudioWideAudioLayout extends StatelessWidget {
  const StudioWideAudioLayout({
    super.key,
    required this.fold,
    required this.data,
  });

  final FoldPostureGeometry fold;
  final AudioPlayerLayoutData data;

  @override
  Widget build(BuildContext context) {
    final leftStage = _AudioHeroAndClipsStage(
      state: data.state,
      onSelectClip: data.controller.selectClip,
      onToggleLoop: data.controller.toggleLoopClip,
    );
    final rightLyrics = ValueListenableBuilder<double>(
      valueListenable: data.controller.positionSecondsListenable,
      builder: (_, pos, _) => SyncedLyricsView(
        cues: data.state.cues,
        currentSeconds: pos,
        onTapCue: (cue) => data.controller.seekToSeconds(cue.startSeconds),
      ),
    );

    if (fold.isBookHalfOpened) {
      return HingeSplitDeckLayout(
        postureOverride: fold,
        primaryPane: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            data.topSafe + 10,
            14,
            data.bottomSafe + 14,
          ),
          child: Column(
            children: [
              AudioTopChrome(
                state: data.state,
                onClose: data.onClose,
                onMoreLanguages: data.onMoreLanguages,
                controller: data.controller,
                showTrailingPlatter: false,
              ),
              const SizedBox(height: 12),
              Expanded(child: leftStage),
            ],
          ),
        ),
        secondaryDeck: Padding(
          padding: EdgeInsets.fromLTRB(
            14,
            data.topSafe + 10,
            16,
            data.bottomSafe + 14,
          ),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: GlassLayer(
                  role: GlassSurfaceRole.chrome,
                  blendAmount: 24.0,
                  child: AudioActionPlatter(
                    state: data.state,
                    onMoreLanguages: data.onMoreLanguages,
                    controller: data.controller,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ValueListenableBuilder<double>(
                  valueListenable: data.controller.positionSecondsListenable,
                  builder: (_, pos, _) => MediaSplitDeck(
                    clips: data.state.clips,
                    cues: data.state.cues,
                    currentSeconds: pos,
                    selectedClipId: data.state.selectedClipId,
                    initialTab: 1,
                    onSelectClip: data.controller.selectClip,
                    onToggleLoopClip: data.controller.toggleLoopClip,
                    onAddClip: data.controller.markPointClip,
                    onTapCue: (c) =>
                        data.controller.seekToSeconds(c.startSeconds),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              data.dock,
            ],
          ),
        ),
      );
    }

    return BackdropGroup(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          data.topSafe + 12,
          20,
          data.bottomSafe + 16,
        ),
        child: Column(
          children: [
            AudioTopChrome(
              state: data.state,
              onClose: data.onClose,
              onMoreLanguages: data.onMoreLanguages,
              controller: data.controller,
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
              child: data.dock,
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact single-pane audio player layout with synced lyrics and bottom dock.
class CompactAudioLayout extends StatelessWidget {
  const CompactAudioLayout({super.key, required this.data});

  final AudioPlayerLayoutData data;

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
                    valueListenable: data.controller.positionSecondsListenable,
                    builder: (_, pos, _) => SyncedLyricsView(
                      cues: data.state.cues,
                      currentSeconds: pos,
                      contentPadding: EdgeInsets.fromLTRB(
                        24,
                        data.topSafe + 60,
                        24,
                        24,
                      ),
                      onTapCue: (c) =>
                          data.controller.seekToSeconds(c.startSeconds),
                    ),
                  ),
                ),
                Positioned(
                  top: data.topSafe + 10,
                  left: 16,
                  right: 16,
                  child: AudioTopChrome(
                    state: data.state,
                    onClose: data.onClose,
                    onMoreLanguages: data.onMoreLanguages,
                    controller: data.controller,
                    showTitlePill: true,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, data.bottomSafe + 14),
            child: data.dock,
          ),
        ],
      ),
    );
  }
}

/// Foldable Tabletop audio player layout splitting lyrics above and controls below.
class TabletopAudioLayout extends StatelessWidget {
  const TabletopAudioLayout({
    super.key,
    required this.fold,
    required this.data,
  });

  final FoldPostureGeometry fold;
  final AudioPlayerLayoutData data;

  @override
  Widget build(BuildContext context) {
    return HingeSplitDeckLayout(
      postureOverride: fold,
      primaryPane: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: ValueListenableBuilder<double>(
              valueListenable: data.controller.positionSecondsListenable,
              builder: (_, pos, _) => SyncedLyricsView(
                cues: data.state.cues,
                currentSeconds: pos,
                contentPadding: EdgeInsets.fromLTRB(
                  24,
                  data.topSafe + 56,
                  24,
                  16,
                ),
                onTapCue: (c) => data.controller.seekToSeconds(c.startSeconds),
              ),
            ),
          ),
          Positioned(
            top: data.topSafe + 8,
            left: 14,
            right: 14,
            child: AudioTopChrome(
              state: data.state,
              onClose: data.onClose,
              onMoreLanguages: data.onMoreLanguages,
              controller: data.controller,
              showTitlePill: true,
              showTrailingPlatter: false,
            ),
          ),
        ],
      ),
      secondaryDeck: Padding(
        padding: EdgeInsets.fromLTRB(14, 6, 14, data.bottomSafe + 10),
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: GlassLayer(
                role: GlassSurfaceRole.chrome,
                child: AudioActionPlatter(
                  state: data.state,
                  onMoreLanguages: data.onMoreLanguages,
                  controller: data.controller,
                ),
              ),
            ),
            Expanded(
              child: ValueListenableBuilder<double>(
                valueListenable: data.controller.positionSecondsListenable,
                builder: (_, pos, _) => MediaSplitDeck(
                  clips: data.state.clips,
                  cues: data.state.cues,
                  currentSeconds: pos,
                  selectedClipId: data.state.selectedClipId,
                  onSelectClip: data.controller.selectClip,
                  onToggleLoopClip: data.controller.toggleLoopClip,
                  onAddClip: data.controller.markPointClip,
                  onTapCue: (c) =>
                      data.controller.seekToSeconds(c.startSeconds),
                ),
              ),
            ),
            const SizedBox(height: 6),
            data.dock,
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

  final AudioPlaybackState state;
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
              AudioArtworkSquare(bytes: state.artworkBytes, size: artSize),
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
                  header: Text(context.t.mediaPlayback.clips.header),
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
                                    clip.isLooping
                                        ? context.t.mediaPlayback.clips.loop
                                        : context.t.mediaPlayback.clips.ab,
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

/// Square rounded album artwork frame with waveform placeholder.
class AudioArtworkSquare extends StatelessWidget {
  const AudioArtworkSquare({
    super.key,
    required this.bytes,
    required this.size,
  });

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
