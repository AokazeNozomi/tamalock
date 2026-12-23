import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../icons/glass_icons.dart';
import '../theme/adaptive_glass_colors.dart';

/// Non-blocking floating Liquid Glass progress capsule anchored cleanly above
/// the bottom chrome while running background work.
class GlassFloatingProgressPill extends StatelessWidget {
  const GlassFloatingProgressPill({
    super.key,
    required this.visible,
    required this.label,
    required this.progress,
    this.onCancel,
  });

  final bool visible;
  final String label;
  final double progress;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox.shrink();
    final colors = AdaptiveGlassColors.of(context);
    final pct = (progress.clamp(0.0, 1.0) * 100).round();

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 340),
      child: GlassContainer(
        shape: const LiquidRoundedSuperellipse(borderRadius: 24),
        quality: GlassQuality.premium,
        useOwnLayer: true,
        child: InheritedGlassSurfaceStyle(
          surfaceStyle: GlassSurfaceStyle.solid,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    value: progress > 0 && progress < 1 ? progress : null,
                    strokeWidth: 2.2,
                    color: colors.accent,
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    '$label · $pct%',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: colors.labelPrimary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                if (onCancel != null) ...[
                  const SizedBox(width: 8),
                  GlassIconButton(
                    size: 28,
                    semanticLabel: 'Cancel',
                    surfaceStyle: GlassSurfaceStyle.solid,
                    icon: GlassIcon.close(size: 12, color: colors.labelPrimary),
                    onPressed: onCancel,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
