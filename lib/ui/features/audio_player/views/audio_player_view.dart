import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:liquid_glass_kit/liquid_glass_kit.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/preferences_repository.dart';
import '../../../../data/repositories/vault_repository.dart';
import '../../../../data/services/apple_platform_bridge.dart';
import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import '../../../core/vault_lockout_guard.dart';
import '../view_models/audio_player_view_model.dart';

/// Encrypted Liquid Glass Studio Audio Player (**Approved 1B Studio Bottom
/// Crystal Dock**) built on `liquid_glass_kit` + `liquid_glass_media`.
class AudioPlayerView extends StatefulWidget {
  const AudioPlayerView({
    super.key,
    required this.vaultRepository,
    required this.preferencesRepository,
    required this.boxId,
    required this.item,
    this.platformBridge,
    this.postureOverride,
    this.enableNativePlayback = true,
  });

  final VaultRepository vaultRepository;
  final PreferencesRepository preferencesRepository;
  final String boxId;
  final VaultItem item;
  final ApplePlatformBridge? platformBridge;
  final FoldPostureGeometry? postureOverride;
  final bool enableNativePlayback;

  @override
  State<AudioPlayerView> createState() => _AudioPlayerViewState();
}

class _AudioPlayerViewState extends State<AudioPlayerView> {
  late AudioPlayerViewModel _vm;

  @override
  void initState() {
    super.initState();
    _vm = _createViewModel();
  }

  AudioPlayerViewModel _createViewModel() => AudioPlayerViewModel(
    vaultRepository: widget.vaultRepository,
    preferencesRepository: widget.preferencesRepository,
    boxId: widget.boxId,
    item: widget.item,
    platformBridge: widget.platformBridge,
    enableNativePlayback: widget.enableNativePlayback,
  );

  @override
  void didUpdateWidget(covariant AudioPlayerView oldWidget) {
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
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: Stack(
          fit: StackFit.expand,
          children: [
            const StudioAdaptiveBackdrop(),
            ListenableBuilder(
              listenable: _vm,
              builder: (ctx, _) {
                final s = _vm.state;
                return LayoutBuilder(
                  builder: (ctx, constraints) {
                    final spec = AdaptiveLayoutSpec.fromSize(
                      Size(constraints.maxWidth, constraints.maxHeight),
                      fold: fold,
                    );

                    final dock = ValueListenableBuilder<double>(
                      valueListenable: _vm.positionSecondsListenable,
                      builder: (_, pos, _) {
                        final progress = s.durationSeconds <= 0
                            ? 0.0
                            : (pos / s.durationSeconds).clamp(0.0, 1.0);
                        return AudioStudioCrystalDock(
                          progress: progress,
                          durationSeconds: s.durationSeconds.round(),
                          isPlaying: s.isPlaying,
                          onSeek: _vm.seekToFraction,
                          onTogglePlay: _vm.togglePlay,
                          onSkipBackward: () => _vm.skipBy(-10),
                          onSkipForward: () => _vm.skipBy(10),
                          selectedClipStartFraction:
                              s.selectedClipStartFraction,
                          selectedClipEndFraction: s.selectedClipEndFraction,
                          waveformHeights: s.waveformBars,
                          leadingWing: MediaDockWingPill(
                            label: s.pendingMarkStartSeconds != null
                                ? 'End A–B'
                                : 'Clip',
                            active: s.pendingMarkStartSeconds != null,
                            onTap: _vm.toggleMarkRangeClip,
                          ),
                          trailingWing: MediaDockWingPill(
                            label:
                                '${s.playbackRate.toStringAsFixed(s.playbackRate % 1 == 0 ? 0 : 2)}×',
                            active: (s.playbackRate - 1.0).abs() > 0.05,
                            onTap: _vm.cyclePlaybackRate,
                          ),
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
                        onMoreLanguages: _showPhase4Hook,
                        vm: _vm,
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
                        onMoreLanguages: _showPhase4Hook,
                        vm: _vm,
                      );
                    }

                    return _CompactAudioLayout(
                      topSafe: topSafe,
                      bottomSafe: mq.padding.bottom,
                      state: s,
                      dock: dock,
                      onClose: () => Navigator.of(context).maybePop(),
                      onMoreLanguages: _showPhase4Hook,
                      vm: _vm,
                    );
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _AudioTopChrome extends StatelessWidget {
  const _AudioTopChrome({
    required this.state,
    required this.onClose,
    required this.onMoreLanguages,
    required this.vm,
    this.showTitlePill = false,
    this.showTrailingPlatter = true,
  });

  final AudioPlayerState state;
  final VoidCallback onClose;
  final VoidCallback onMoreLanguages;
  final AudioPlayerViewModel vm;
  final bool showTitlePill;
  final bool showTrailingPlatter;

  @override
  Widget build(BuildContext context) {
    final labelPrimary = AdaptiveGlassColors.of(context).labelPrimary;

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
              vm: vm,
            ),
          ],
        ],
      ),
    );
  }
}

class _AudioTitlePill extends StatelessWidget {
  const _AudioTitlePill({required this.state});

  final AudioPlayerState state;

  @override
  Widget build(BuildContext context) {
    final colors = AdaptiveGlassColors.of(context);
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
    final colors = AdaptiveGlassColors.of(context);
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(color: colors.trackFill, shape: BoxShape.circle),
      clipBehavior: Clip.antiAlias,
      child: bytes != null && bytes!.isNotEmpty
          ? Image.memory(bytes!, fit: BoxFit.cover, gaplessPlayback: true)
          : Center(child: GlassIcon.waveform(size: 14, color: colors.labelSecondary)),
    );
  }
}

class _AudioActionPlatter extends StatelessWidget {
  const _AudioActionPlatter({
    required this.state,
    required this.onMoreLanguages,
    required this.vm,
  });

  final AudioPlayerState state;
  final VoidCallback onMoreLanguages;
  final AudioPlayerViewModel vm;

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

class _StudioWideAudioLayout extends StatelessWidget {
  const _StudioWideAudioLayout({
    required this.fold,
    required this.topSafe,
    required this.bottomSafe,
    required this.state,
    required this.dock,
    required this.onClose,
    required this.onMoreLanguages,
    required this.vm,
  });

  final FoldPostureGeometry fold;
  final double topSafe;
  final double bottomSafe;
  final AudioPlayerState state;
  final Widget dock;
  final VoidCallback onClose;
  final VoidCallback onMoreLanguages;
  final AudioPlayerViewModel vm;

  @override
  Widget build(BuildContext context) {
    final leftStage = _AudioHeroAndClipsStage(
      state: state,
      onSelectClip: vm.selectClip,
      onToggleLoop: vm.toggleLoopClip,
    );
    final rightLyrics = ValueListenableBuilder<double>(
      valueListenable: vm.positionSecondsListenable,
      builder: (_, pos, _) => SyncedLyricsView(
        cues: state.cues,
        currentSeconds: pos,
        onTapCue: (cue) => vm.seekToSeconds(cue.startSeconds),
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
                vm: vm,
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
                    vm: vm,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ValueListenableBuilder<double>(
                  valueListenable: vm.positionSecondsListenable,
                  builder: (_, pos, _) => MediaSplitDeck(
                    clips: state.clips,
                    cues: state.cues,
                    currentSeconds: pos,
                    selectedClipId: state.selectedClipId,
                    initialTab: 1,
                    onSelectClip: vm.selectClip,
                    onToggleLoopClip: vm.toggleLoopClip,
                    onAddClip: vm.markPointClip,
                    onTapCue: (c) => vm.seekToSeconds(c.startSeconds),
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
              vm: vm,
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
    required this.vm,
  });

  final double topSafe;
  final double bottomSafe;
  final AudioPlayerState state;
  final Widget dock;
  final VoidCallback onClose;
  final VoidCallback onMoreLanguages;
  final AudioPlayerViewModel vm;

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
                    valueListenable: vm.positionSecondsListenable,
                    builder: (_, pos, _) => SyncedLyricsView(
                      cues: state.cues,
                      currentSeconds: pos,
                      contentPadding: EdgeInsets.fromLTRB(
                        24,
                        topSafe + 60,
                        24,
                        24,
                      ),
                      onTapCue: (c) => vm.seekToSeconds(c.startSeconds),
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
                    vm: vm,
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
    required this.vm,
  });

  final FoldPostureGeometry fold;
  final double topSafe;
  final double bottomSafe;
  final AudioPlayerState state;
  final Widget dock;
  final VoidCallback onClose;
  final VoidCallback onMoreLanguages;
  final AudioPlayerViewModel vm;

  @override
  Widget build(BuildContext context) {
    return HingeSplitDeckLayout(
      postureOverride: fold,
      primaryPane: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: ValueListenableBuilder<double>(
              valueListenable: vm.positionSecondsListenable,
              builder: (_, pos, _) => SyncedLyricsView(
                cues: state.cues,
                currentSeconds: pos,
                contentPadding: EdgeInsets.fromLTRB(24, topSafe + 56, 24, 16),
                onTapCue: (c) => vm.seekToSeconds(c.startSeconds),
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
              vm: vm,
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
                  vm: vm,
                ),
              ),
            ),
            Expanded(
              child: ValueListenableBuilder<double>(
                valueListenable: vm.positionSecondsListenable,
                builder: (_, pos, _) => MediaSplitDeck(
                  clips: state.clips,
                  cues: state.cues,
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

  final AudioPlayerState state;
  final ValueChanged<MediaClipBookmark> onSelectClip;
  final ValueChanged<MediaClipBookmark> onToggleLoop;

  @override
  Widget build(BuildContext context) {
    final colors = AdaptiveGlassColors.of(context);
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
                  surfaceStyle: GlassSurfaceStyle.solid,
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
    final colors = AdaptiveGlassColors.of(context);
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
