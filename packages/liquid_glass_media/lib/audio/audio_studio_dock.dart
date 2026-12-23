import 'dart:math' as math;

import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../controls/media_transport_row.dart';
import '../utils/media_time_format.dart';

/// Approved 1B Studio Bottom Crystal Dock for audio playback built on
/// `liquid_glass_widgets`:
/// - **Mathematically centered transport**: uses a `Stack` so `[<< | ▶ | >>]`
///   sits dead-center horizontally regardless of left/right wing widths.
/// - **Selected-clip-only scrubber highlight**: shows only the active clip's
///   A–B span on the acoustic waveform progress bar.
class AudioStudioCrystalDock extends StatelessWidget {
  const AudioStudioCrystalDock({
    super.key,
    required this.progress,
    required this.durationSeconds,
    required this.isPlaying,
    required this.onSeek,
    required this.onTogglePlay,
    this.onSkipBackward,
    this.onSkipForward,
    this.selectedClipStartFraction,
    this.selectedClipEndFraction,
    this.leadingWing,
    this.trailingWing,
    this.waveformHeights,
  });

  final double progress;
  final int durationSeconds;
  final bool isPlaying;
  final ValueChanged<double> onSeek;
  final VoidCallback onTogglePlay;
  final VoidCallback? onSkipBackward;
  final VoidCallback? onSkipForward;
  final double? selectedClipStartFraction;
  final double? selectedClipEndFraction;
  final Widget? leadingWing;
  final Widget? trailingWing;
  final List<double>? waveformHeights;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelSecondary = isDark
        ? const Color(0xFF9898A0)
        : const Color(0xFF6E6E73);
    final p = progress.clamp(0.0, 1.0);
    final elapsed = (durationSeconds * p).round();
    final remaining = math.max(0, durationSeconds - elapsed);

    return GlassContainer(
      shape: const LiquidRoundedSuperellipse(borderRadius: 28),
      useOwnLayer: true,
      quality: GlassQuality.premium,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: InheritedGlassSurfaceStyle(
        surfaceStyle: GlassSurfaceStyle.solid,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _WaveformScrubberBar(
              progress: p,
              onSeek: onSeek,
              clipStart: selectedClipStartFraction,
              clipEnd: selectedClipEndFraction,
              heights: waveformHeights,
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  MediaTimeFormat.format(elapsed),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: labelSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  '-${MediaTimeFormat.format(remaining)}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: labelSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            MediaTransportRow(
              isPlaying: isPlaying,
              onTogglePlay: onTogglePlay,
              onSkipBackward: onSkipBackward,
              onSkipForward: onSkipForward,
              leadingWing: leadingWing,
              trailingWing: trailingWing,
              height: 46,
              playButtonSize: 46,
              skipButtonSize: 38,
            ),
          ],
        ),
      ),
    );
  }
}

class _WaveformScrubberBar extends StatelessWidget {
  const _WaveformScrubberBar({
    required this.progress,
    required this.onSeek,
    this.clipStart,
    this.clipEnd,
    this.heights,
  });

  final double progress;
  final ValueChanged<double> onSeek;
  final double? clipStart;
  final double? clipEnd;
  final List<double>? heights;

  static const _defaultBars = <double>[
    0.26, 0.42, 0.68, 0.52, 0.84, 0.94, 0.62, 0.46, 0.78, 0.88,
    0.58, 0.36, 0.72, 0.96, 0.82, 0.48, 0.66, 0.90, 0.54, 0.40,
    0.74, 0.86, 0.64, 0.50, 0.80, 0.92, 0.60, 0.44, 0.70, 0.56,
    0.34, 0.48,
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? const Color(0xFFF5F5F7)
        : const Color(0xFF1C1C1E);
    final labelTertiary = isDark
        ? const Color(0xFF636366)
        : const Color(0xFF8E8E93);
    const accent = Color(0xFF0A84FF);
    final bars = heights != null && heights!.isNotEmpty
        ? heights!
        : _defaultBars;

    return LayoutBuilder(
      builder: (_, constraints) {
        final w = math.max(1.0, constraints.maxWidth);
        void seekAt(double dx) => onSeek((dx / w).clamp(0.0, 1.0));

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => seekAt(d.localPosition.dx),
          onHorizontalDragUpdate: (d) => seekAt(d.localPosition.dx),
          child: SizedBox(
            height: 30,
            width: w,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (clipStart != null &&
                    clipEnd != null &&
                    clipEnd! > clipStart!)
                  Positioned(
                    left: w * clipStart!.clamp(0.0, 1.0),
                    width: math.max(
                      6.0,
                      w *
                          (clipEnd!.clamp(0.0, 1.0) -
                              clipStart!.clamp(0.0, 1.0)),
                    ),
                    top: 2,
                    bottom: 2,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(6),
                        border: const Border.symmetric(
                          vertical: BorderSide(color: accent, width: 1.6),
                        ),
                      ),
                    ),
                  ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    for (var i = 0; i < bars.length; i++)
                      Container(
                        width: math.max(2.2, (w / bars.length) * 0.44),
                        height: (bars[i].clamp(0.15, 1.0)) * 24,
                        decoration: BoxDecoration(
                          color: (i / bars.length) <= progress
                              ? labelPrimary
                              : labelTertiary.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
