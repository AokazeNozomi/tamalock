import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

/// Shared Liquid Glass `newKey` menu button exposing `New Box`,
/// `Open Existing…`, and conditional `Lock All (N)` across both
/// `VaultSidebar` and `CompactBoxesPopoverContent`.
class VaultBoxesMenuButton extends StatelessWidget {
  const VaultBoxesMenuButton({
    super.key,
    required this.unlockedCount,
    required this.onCreateBox,
    required this.onOpenExisting,
    required this.onLockAll,
    this.size = 40,
    this.semanticLabel = 'Boxes & Lock Menu',
  });

  final int unlockedCount;
  final VoidCallback onCreateBox;
  final VoidCallback onOpenExisting;
  final VoidCallback onLockAll;
  final double size;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final labelPrimary = GlassTheme.colorsOf(context).labelPrimary;

    return GlassMenu(
      menuWidth: 214,
      menuBorderRadius: 30,
      useRootOverlay: true,
      triggerBuilder: (_, toggle) => GlassIconButton(
        size: size,
        semanticLabel: semanticLabel,
        surfaceStyle: GlassSurfaceStyle.solid,
        icon: GlassIcon.newKey(size: 18, color: labelPrimary),
        onPressed: toggle,
      ),
      items: [
        GlassMenuItem(
          title: 'New Box',
          icon: GlassIcon.newKey(size: 17, color: labelPrimary),
          onTap: onCreateBox,
        ),
        GlassMenuItem(
          title: 'Open Existing…',
          icon: GlassIcon.folder(size: 16, color: labelPrimary),
          onTap: onOpenExisting,
        ),
        if (unlockedCount > 0)
          GlassMenuItem(
            title: 'Lock All ($unlockedCount)',
            icon: GlassIcon.solidLock(size: 15, color: labelPrimary),
            onTap: onLockAll,
          ),
      ],
    );
  }
}
