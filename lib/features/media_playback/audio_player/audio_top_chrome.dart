import 'dart:typed_data';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/i18n/strings.g.dart';
import 'audio_playback_controller.dart';
import 'audio_playback_model.dart';
import 'audio_sleep_timer_controller.dart';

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
