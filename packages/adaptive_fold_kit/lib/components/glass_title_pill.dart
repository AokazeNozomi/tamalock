import 'package:liquid_glass_kit/liquid_glass_kit.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/adaptive_glass_colors.dart';

/// Compact `44pt` Liquid Glass `[leading? | Title ⌄]` capsule powered by
/// `liquid_glass_kit`'s [GlassPopover] and [GlassButton.custom], shared
/// across Audio, Video, Photo, and Manga viewers.
class GlassTitlePill extends StatelessWidget {
  const GlassTitlePill({
    super.key,
    required this.title,
    required this.popoverBuilder,
    this.leading,
    this.semanticLabel,
    this.popoverWidth = 268,
    this.popoverBorderRadius = 30,
    this.clear = false,
  });

  final String title;
  final Widget Function(BuildContext context, VoidCallback close) popoverBuilder;
  final Widget? leading;
  final String? semanticLabel;
  final double popoverWidth;
  final double popoverBorderRadius;
  final bool clear;

  @override
  Widget build(BuildContext context) {
    final colors = AdaptiveGlassColors.of(context);
    final fg = clear ? Colors.white : colors.labelPrimary;
    final chevronColor = clear ? Colors.white70 : colors.labelSecondary;

    return GlassPopover(
      popoverWidth: popoverWidth,
      popoverBorderRadius: popoverBorderRadius,
      inPlaceMorph: true,
      alignment: GlassMenuAlignment.bottomLeft,
      semanticLabel: semanticLabel ?? title,
      triggerBuilder: (_, toggle) => GlassButton.custom(
        height: 44,
        shape: const LiquidRoundedSuperellipse(borderRadius: 22),
        onTap: toggle,
        child: Padding(
          padding: EdgeInsets.fromLTRB(leading != null ? 7 : 15, 0, 12, 0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 8)],
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    color: fg,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 16,
                color: chevronColor,
              ),
            ],
          ),
        ),
      ),
      contentBuilder: (ctx, close) => InheritedGlassSurfaceStyle(
        surfaceStyle: GlassSurfaceStyle.solid,
        child: popoverBuilder(ctx, close),
      ),
    );
  }
}
