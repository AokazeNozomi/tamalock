import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/adaptive_glass_colors.dart';

/// Translucent Liquid Glass drag-and-drop overlay shown when dragging files or
/// folders onto a drop target window.
class GlassDropZone extends StatelessWidget {
  const GlassDropZone({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.isDragHovering = false,
  });

  final Widget icon;
  final String title;
  final String? subtitle;
  final bool isDragHovering;

  @override
  Widget build(BuildContext context) {
    final colors = AdaptiveGlassColors.of(context);

    return GlassContainer(
      shape: const LiquidRoundedSuperellipse(borderRadius: 32),
      quality: GlassQuality.premium,
      useOwnLayer: true,
      child: InheritedGlassSurfaceStyle(
        surfaceStyle: GlassSurfaceStyle.solid,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.accent.withValues(
                    alpha: isDragHovering ? 0.22 : 0.14,
                  ),
                ),
                child: Center(child: icon),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.35,
                  color: colors.labelPrimary,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  subtitle!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.35,
                    color: colors.labelSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
