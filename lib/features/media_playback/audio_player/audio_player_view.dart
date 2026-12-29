import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/vault_models.dart';
import '../../../theme/app_theme.dart';
import '../../vault/vault_item_action_dialogs.dart';
import 'audio_playback_controller.dart';
import 'audio_player_layouts.dart';
import 'audio_sleep_timer_controller.dart';

/// Encrypted Liquid Glass Studio Audio Player backed by app-scoped Riverpod
/// [AudioPlaybackController] and isolated [AudioSleepTimerController].
class AudioPlayerView extends ConsumerStatefulWidget {
  const AudioPlayerView({
    super.key,
    required this.boxId,
    required this.item,
    this.siblingAudioItems = const [],
    this.postureOverride,
  });

  final String boxId;
  final VaultItem item;
  final List<VaultItem> siblingAudioItems;
  final FoldPostureGeometry? postureOverride;

  @override
  ConsumerState<AudioPlayerView> createState() => _AudioPlayerViewState();
}

class _AudioPlayerViewState extends ConsumerState<AudioPlayerView> {
  @override
  void initState() {
    super.initState();
    _ensureQueued();
  }

  @override
  void didUpdateWidget(covariant AudioPlayerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boxId != widget.boxId ||
        oldWidget.item.id != widget.item.id) {
      _ensureQueued();
    }
  }

  void _ensureQueued() {
    final targetBoxId = widget.boxId;
    final targetItemId = widget.item.id;
    final queue = widget.siblingAudioItems.isNotEmpty
        ? widget.siblingAudioItems
        : [widget.item];
    Future.microtask(() {
      if (!mounted ||
          widget.boxId != targetBoxId ||
          widget.item.id != targetItemId) {
        return;
      }
      final current = ref.read(audioPlaybackControllerProvider).currentEntry;
      final alreadyLoaded =
          current != null &&
          current.boxId == targetBoxId &&
          current.item.id == targetItemId;
      if (!alreadyLoaded) {
        final idx = queue.indexWhere((i) => i.id == targetItemId);
        ref
            .read(audioPlaybackControllerProvider.notifier)
            .playQueue(
              boxId: targetBoxId,
              items: queue,
              initialIndex: idx < 0 ? 0 : idx,
              autoPlay: true,
            );
      }
    });
  }

  void _showUnavailableTranscriptionNotice() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'On-device transcription is not available on this device.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final topSafe = AppTheme.topChromeSafeInset(context);
    final fold = widget.postureOverride ?? FoldPostureGeometry.of(context);
    final s = ref.watch(audioPlaybackControllerProvider);
    final hasSleepTimer = ref.watch(
      audioSleepTimerControllerProvider.select((v) => v != null),
    );
    final controller = ref.read(audioPlaybackControllerProvider.notifier);
    final guardedBoxId = s.currentEntry?.boxId ?? widget.boxId;

    return VaultBoxLockoutGuard(
      boxId: guardedBoxId,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.space):
              controller.togglePlay,
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              controller.skipBy(-10),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              controller.skipBy(10),
          const SingleActivator(LogicalKeyboardKey.keyM): controller.toggleMute,
          const SingleActivator(LogicalKeyboardKey.keyN): controller.skipNext,
          const SingleActivator(LogicalKeyboardKey.keyP):
              controller.skipPrevious,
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
                      valueListenable: controller.positionSecondsListenable,
                      builder: (_, pos, _) {
                        final progress = s.durationSeconds <= 0
                            ? 0.0
                            : (pos / s.durationSeconds).clamp(0.0, 1.0);
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (s.queue.length > 1 || hasSleepTimer)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: AudioQueueControlStrip(
                                  state: s,
                                  controller: controller,
                                ),
                              ),
                            AudioStudioCrystalDock(
                              progress: progress,
                              durationSeconds: s.durationSeconds.round(),
                              isPlaying: s.isPlaying,
                              onSeek: controller.seekToFraction,
                              onTogglePlay: controller.togglePlay,
                              onSkipBackward: () => controller.skipBy(-10),
                              onSkipForward: () => controller.skipBy(10),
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
                                onTap: controller.toggleMarkRangeClip,
                              ),
                              trailingWing: MediaDockWingPill(
                                label:
                                    '${s.playbackRate.toStringAsFixed(s.playbackRate % 1 == 0 ? 0 : 2)}×',
                                active: (s.playbackRate - 1.0).abs() > 0.05,
                                onTap: controller.cyclePlaybackRate,
                              ),
                            ),
                          ],
                        );
                      },
                    );

                    final layoutData = AudioPlayerLayoutData(
                      topSafe: topSafe,
                      bottomSafe: mq.padding.bottom,
                      state: s,
                      dock: dock,
                      onClose: () => Navigator.of(context).maybePop(),
                      onMoreLanguages: _showUnavailableTranscriptionNotice,
                      controller: controller,
                    );

                    if (fold.isTabletop) {
                      return TabletopAudioLayout(fold: fold, data: layoutData);
                    }

                    if (spec.twoPaneStage || fold.isBookHalfOpened) {
                      return StudioWideAudioLayout(
                        fold: fold,
                        data: layoutData,
                      );
                    }

                    return CompactAudioLayout(data: layoutData);
                  },
                ),
                if (s.errorMessage != null)
                  Positioned(
                    top: topSafe + 64,
                    left: 16,
                    right: 16,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: GlassContainer(
                          useOwnLayer: true,
                          shape: const LiquidRoundedSuperellipse(
                            borderRadius: 16,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          child: InheritedGlassSurfaceStyle(
                            surfaceStyle: GlassSurfaceStyle.solid,
                            child: Text(
                              s.errorMessage!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: AppTheme.destructive,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
