import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../i18n/strings.g.dart';
import '../../../shared/theme.dart';
import 'audio_playback_controller.dart';
import 'audio_playback_model.dart';
import 'audio_sleep_timer_controller.dart';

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
                      SleepTimerBadge(expiresAt: sleepExpiresAt),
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
@visibleForTesting
class SleepTimerBadge extends StatefulWidget {
  const SleepTimerBadge({
    super.key,
    required this.expiresAt,
    this.now = DateTime.now,
  });

  final DateTime expiresAt;
  final DateTime Function() now;

  @override
  State<SleepTimerBadge> createState() => _SleepTimerBadgeState();
}

class _SleepTimerBadgeState extends State<SleepTimerBadge> {
  Timer? _nextTick;

  @override
  void initState() {
    super.initState();
    _scheduleNextMinuteBoundary();
  }

  @override
  void didUpdateWidget(covariant SleepTimerBadge oldWidget) {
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
    final ms = widget.expiresAt.difference(widget.now()).inMilliseconds;
    return math.max(0, (ms / 60000).ceil());
  }

  void _scheduleNextMinuteBoundary() {
    _nextTick?.cancel();
    final remainingMs = widget.expiresAt
        .difference(widget.now())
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
