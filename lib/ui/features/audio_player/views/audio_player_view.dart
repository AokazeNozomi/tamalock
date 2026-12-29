import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/preferences_repository.dart';
import '../../../../domain/repositories/vault_repository.dart';
import '../../../../data/services/tamalock_platform_bridge.dart';
import '../../../../core/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import '../../../core/vault_audio_playback_controller.dart';
import '../../../core/vault_lockout_guard.dart';
import 'audio_player_layouts.dart';

/// Encrypted Liquid Glass Studio Audio Player (studio bottom crystal dock)
/// built on `liquid_glass_suite` + `liquid_glass_media` and backed by [VaultAudioPlaybackController] (shared app-scoped queue when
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
  final TamalockPlatformBridge? platformBridge;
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
                                    child: AudioQueueControlStrip(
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

                        final layoutData = AudioPlayerLayoutData(
                          topSafe: topSafe,
                          bottomSafe: mq.padding.bottom,
                          state: s,
                          dock: dock,
                          onClose: () => Navigator.of(context).maybePop(),
                          onMoreLanguages: _showUnavailableTranscriptionNotice,
                          controller: _controller,
                        );

                        if (fold.isTabletop) {
                          return TabletopAudioLayout(
                            fold: fold,
                            data: layoutData,
                          );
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
      },
    );
  }
}
