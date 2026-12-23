import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../controls/media_transport_row.dart';
import '../utils/media_time_format.dart';

/// Compact Tabletop / Book-Pose floating Liquid Glass video transport dock
/// built on `liquid_glass_widgets` (`GlassContainer`, `GlassSlider`,
/// `GlassIconButton`).
class CompactVideoTransportDock extends StatelessWidget {
  const CompactVideoTransportDock({
    super.key,
    required this.progress,
    required this.positionSeconds,
    required this.durationSeconds,
    required this.isPlaying,
    required this.onSeek,
    required this.onTogglePlay,
    this.onSkipBackward,
    this.onSkipForward,
    this.activeLoopLabel,
    this.leadingWing,
    this.trailingWing,
  });

  final double progress;
  final int positionSeconds;
  final int durationSeconds;
  final bool isPlaying;
  final ValueChanged<double> onSeek;
  final VoidCallback onTogglePlay;
  final VoidCallback? onSkipBackward;
  final VoidCallback? onSkipForward;
  final String? activeLoopLabel;
  final Widget? leadingWing;
  final Widget? trailingWing;

  static const Color _accent = Color(0xFF0A84FF);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelSecondary = isDark
        ? const Color(0xFF9898A0)
        : const Color(0xFF6E6E73);

    return GlassContainer(
      shape: const LiquidRoundedSuperellipse(borderRadius: 26),
      useOwnLayer: true,
      quality: GlassQuality.premium,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: InheritedGlassSurfaceStyle(
        surfaceStyle: GlassSurfaceStyle.solid,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlassSlider(
              value: progress.clamp(0.0, 1.0),
              min: 0.0,
              max: 1.0,
              onChanged: onSeek,
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  MediaTimeFormat.format(positionSeconds),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: labelSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (activeLoopLabel != null)
                  Text(
                    activeLoopLabel!,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: _accent,
                    ),
                  ),
                Text(
                  MediaTimeFormat.format(durationSeconds),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: labelSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            MediaTransportRow(
              isPlaying: isPlaying,
              onTogglePlay: onTogglePlay,
              onSkipBackward: onSkipBackward,
              onSkipForward: onSkipForward,
              leadingWing: leadingWing,
              trailingWing: trailingWing,
              height: 44,
              playButtonSize: 44,
              skipButtonSize: 36,
            ),
          ],
        ),
      ),
    );
  }
}
