import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/i18n/strings.g.dart';
import '../../../app/theme.dart';
import 'audio_playback_controller.dart';
import 'audio_playback_model.dart';
import 'audio_top_chrome.dart';

export 'audio_queue_control_strip.dart';
export 'audio_top_chrome.dart';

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
