import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../icons/glass_icons.dart';
import '../theme/adaptive_glass_colors.dart';

/// Adaptive bottom-right `44pt` Apple VisionKit control composed directly from
/// `liquid_glass_widgets` ([GlassButtonGroup] / [GlassIconButton]):
/// - **Neither detected** (`!showLasso && !showLiveText`): renders nothing.
/// - **Single capability detected**: collapses to a single `44pt` circular
///   [GlassIconButton].
/// - **Both detected**: renders a grouped `[Lasso | Live Text]`
///   [GlassButtonGroup.icons].
class VisionActionControl extends StatelessWidget {
  const VisionActionControl({
    super.key,
    required this.onToggleLasso,
    required this.onToggleLiveText,
    this.showLasso = true,
    this.showLiveText = true,
    this.lassoActive = false,
    this.liveTextActive = false,
    this.clear = false,
    this.lassoTooltip = 'Subject Lift',
    this.liveTextTooltip = 'Live Text',
  });

  final VoidCallback? onToggleLasso;
  final VoidCallback? onToggleLiveText;
  final bool showLasso;
  final bool showLiveText;
  final bool lassoActive;
  final bool liveTextActive;
  final bool clear;
  final String lassoTooltip;
  final String liveTextTooltip;

  @override
  Widget build(BuildContext context) {
    if (!showLasso && !showLiveText) {
      return const SizedBox.shrink();
    }

    final colors = AdaptiveGlassColors.of(context);
    final baseFg = clear ? Colors.white : colors.labelPrimary;
    final accent = colors.accent;

    if (showLasso && !showLiveText) {
      return GlassIconButton(
        semanticLabel: lassoTooltip,
        useOwnLayer: true,
        quality: GlassQuality.premium,
        icon: GlassIcon.lasso(
          size: 17,
          color: lassoActive ? accent : baseFg,
        ),
        onPressed: onToggleLasso,
      );
    }

    if (!showLasso && showLiveText) {
      return GlassIconButton(
        semanticLabel: liveTextTooltip,
        useOwnLayer: true,
        quality: GlassQuality.premium,
        icon: GlassIcon.liveText(
          size: 17,
          color: liveTextActive ? accent : baseFg,
        ),
        onPressed: onToggleLiveText,
      );
    }

    return GlassButtonGroup.icons(
      useOwnLayer: true,
      quality: GlassQuality.premium,
      borderRadius: 22,
      iconSize: 18,
      itemPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 11),
      items: [
        GlassButtonGroupItem(
          label: lassoTooltip,
          icon: GlassIcon.lasso(
            size: 17,
            color: lassoActive ? accent : baseFg,
          ),
          onTap: onToggleLasso,
        ),
        GlassButtonGroupItem(
          label: liveTextTooltip,
          icon: GlassIcon.liveText(
            size: 17,
            color: liveTextActive ? accent : baseFg,
          ),
          onTap: onToggleLiveText,
        ),
      ],
    );
  }
}
