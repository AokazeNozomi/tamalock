import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';

/// Approved iPadOS 26 / macOS floating `28pt`-superellipse smoked-crystal
/// Liquid Glass sidebar built on `liquid_glass_suite`:
/// - Top-left combined `[sidebarLeft | gear]` `40pt` nested pill
/// - Top-right `newKey` `40pt` `GlassPullDownButton` (`New Box`, `Open Existing…`, `Lock All N`)
/// - Bold `25pt` `Tamalock` title (zero `BOXES` micro-label, zero bottom footer)
/// - Monochrome `44pt` capsule box rows with outline open/closed padlock,
///   tabular count when unlocked, `GlassContextMenu` long-press, and trailing `•••`.
class VaultSidebar extends StatelessWidget {
  const VaultSidebar({
    super.key,
    required this.width,
    required this.boxes,
    required this.selectedBoxId,
    required this.settingsSelected,
    required this.unlockedCount,
    required this.onToggleSidebar,
    required this.onOpenSettings,
    required this.onCreateBox,
    required this.onOpenExisting,
    required this.onLockAll,
    required this.onSelectBox,
    required this.onOpenBoxSettings,
    required this.onLockBox,
    this.onDropItemsToBox,
    this.pinnedLeadingToggle = false,
  });

  final double width;
  final List<BoxSummary> boxes;
  final String? selectedBoxId;
  final bool settingsSelected;
  final int unlockedCount;
  final VoidCallback onToggleSidebar;
  final VoidCallback onOpenSettings;
  final VoidCallback onCreateBox;
  final VoidCallback onOpenExisting;
  final VoidCallback onLockAll;
  final ValueChanged<BoxSummary> onSelectBox;
  final ValueChanged<BoxSummary> onOpenBoxSettings;
  final ValueChanged<BoxSummary> onLockBox;
  final void Function(
    VaultDragPayload payload,
    BoxSummary targetBox,
    bool moveInsteadOfCopy,
  )?
  onDropItemsToBox;

  /// When `true`, leaves the `40×40` leading toggle slot empty so an
  /// enclosing split-view workspace can pin a single persistent `sidebarLeft`
  /// button directly on top of the sliding sidebar with zero movement.
  final bool pinnedLeadingToggle;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);

    return SizedBox(
      width: width,
      child: GlassContainer(
        // 32pt outer superellipse - 12pt padding = 20pt concentric radius for
        // the 40pt top leading pill and newKey circle.
        shape: const LiquidRoundedSuperellipse(borderRadius: 32),
        role: GlassSurfaceRole.sidebar,
        useOwnLayer: true,
        child: InheritedGlassSurfaceStyle(
          surfaceStyle: GlassSurfaceStyle.solid,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              12,
              defaultTargetPlatform == TargetPlatform.macOS ? 36 : 12,
              12,
              12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    _SidebarLeadingPill(
                      settingsSelected: settingsSelected,
                      pinnedLeadingToggle: pinnedLeadingToggle,
                      onToggleSidebar: onToggleSidebar,
                      onOpenSettings: onOpenSettings,
                    ),
                    const Spacer(),
                    GlassMenu(
                      menuWidth: 214,
                      menuBorderRadius: 30,
                      useRootOverlay: true,
                      triggerBuilder: (_, toggle) => GlassIconButton(
                        size: 40,
                        semanticLabel: 'Boxes & Lock Menu',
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
                            icon: GlassIcon.solidLock(
                              size: 15,
                              color: labelPrimary,
                            ),
                            onTap: onLockAll,
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    'Tamalock',
                    style: TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.6,
                      color: labelPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: ListView.builder(
                    padding: EdgeInsets.zero,
                    itemCount: boxes.length,
                    itemBuilder: (ctx, idx) {
                      final box = boxes[idx];
                      final isSelected =
                          !settingsSelected && box.id == selectedBoxId;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: _SidebarBoxRow(
                          box: box,
                          selected: isSelected,
                          onTap: () => onSelectBox(box),
                          onOpenBoxSettings: () => onOpenBoxSettings(box),
                          onLockBox: () => onLockBox(box),
                          onDropItemsToBox: onDropItemsToBox == null
                              ? null
                              : (payload, move) =>
                                    onDropItemsToBox!(payload, box, move),
                        ),
                      );
                    },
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

class _SidebarLeadingPill extends StatelessWidget {
  const _SidebarLeadingPill({
    required this.settingsSelected,
    required this.pinnedLeadingToggle,
    required this.onToggleSidebar,
    required this.onOpenSettings,
  });

  final bool settingsSelected;
  final bool pinnedLeadingToggle;
  final VoidCallback onToggleSidebar;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);
    final trackFill = isDark
        ? const Color(0x16FFFFFF)
        : const Color(0x0D000000);

    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: trackFill,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? const Color(0x26FFFFFF) : const Color(0x16000000),
          width: 0.65,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pinnedLeadingToggle)
            const SizedBox(width: 40, height: 40)
          else
            Semantics(
              button: true,
              label: 'Hide Sidebar',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onToggleSidebar,
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: Center(
                    child: GlassIcon.sidebarLeft(size: 17, color: labelPrimary),
                  ),
                ),
              ),
            ),
          Container(
            width: 0.65,
            height: 18,
            color: isDark ? const Color(0x24FFFFFF) : const Color(0x18000000),
          ),
          Semantics(
            button: true,
            selected: settingsSelected,
            label: 'Settings',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onOpenSettings,
              child: SizedBox(
                width: 40,
                height: 40,
                child: Center(
                  child: GlassIcon.gear(
                    size: 17,
                    color: settingsSelected
                        ? AppTheme.accentBlue
                        : labelPrimary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SidebarBoxRow extends StatelessWidget {
  const _SidebarBoxRow({
    required this.box,
    required this.selected,
    required this.onTap,
    required this.onOpenBoxSettings,
    required this.onLockBox,
    this.onDropItemsToBox,
  });

  final BoxSummary box;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onOpenBoxSettings;
  final VoidCallback onLockBox;
  final void Function(VaultDragPayload payload, bool moveInsteadOfCopy)?
  onDropItemsToBox;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);
    final labelSecondary = isDark
        ? AppTheme.labelSecondary
        : const Color(0xFF6E6E73);
    final labelTertiary = isDark
        ? AppTheme.labelTertiary
        : const Color(0xFF8E8E93);
    final selectedFill = isDark
        ? const Color(0x1EFFFFFF)
        : const Color(0x14000000);
    final trailingColor = selected
        ? labelPrimary.withValues(alpha: 0.72)
        : labelTertiary;

    Widget buildRow(bool isDropHovering) => GlassContextMenu(
      menuWidth: 204,
      actions: [
        GlassContextMenuAction(
          icon: GlassIcon.gear(size: 15, color: labelPrimary),
          onPressed: onOpenBoxSettings,
          child: const Text('Box Settings'),
        ),
        if (box.isUnlocked)
          GlassContextMenuAction(
            icon: GlassIcon.solidLock(size: 15, color: labelPrimary),
            onPressed: onLockBox,
            child: const Text('Lock Box'),
          ),
      ],
      child: Semantics(
        button: true,
        selected: selected,
        label: box.name,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 130),
            height: 44,
            padding: const EdgeInsets.only(left: 14, right: 6),
            decoration: BoxDecoration(
              color: isDropHovering
                  ? AppTheme.accentBlue.withValues(alpha: 0.22)
                  : (selected ? selectedFill : Colors.transparent),
              borderRadius: BorderRadius.circular(22),
              border: isDropHovering
                  ? Border.all(color: AppTheme.accentBlue, width: 1.8)
                  : null,
            ),
            child: Row(
              children: [
                box.isUnlocked
                    ? GlassIcon.lockOpen(
                        size: 16,
                        color: selected ? labelPrimary : labelSecondary,
                      )
                    : GlassIcon.lockClosed(
                        size: 16,
                        color: selected ? labelPrimary : labelSecondary,
                      ),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    box.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      letterSpacing: -0.15,
                      color: selected ? labelPrimary : labelSecondary,
                    ),
                  ),
                ),
                if (box.isUnlocked && box.itemCount != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text(
                      '${box.itemCount}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: trailingColor,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                GlassMenu(
                  menuWidth: 196,
                  menuBorderRadius: 30,
                  useRootOverlay: true,
                  triggerBuilder: (_, toggle) => Semantics(
                    button: true,
                    label: '${box.name} options',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: toggle,
                      child: SizedBox(
                        width: 28,
                        height: 28,
                        child: Center(
                          child: GlassIcon.ellipsis(
                            size: 14,
                            color: trailingColor,
                          ),
                        ),
                      ),
                    ),
                  ),
                  items: [
                    GlassMenuItem(
                      title: 'Box Settings',
                      icon: GlassIcon.gear(size: 15, color: labelPrimary),
                      onTap: onOpenBoxSettings,
                    ),
                    if (box.isUnlocked)
                      GlassMenuItem(
                        title: 'Lock Box',
                        icon: GlassIcon.solidLock(
                          size: 15,
                          color: labelPrimary,
                        ),
                        onTap: onLockBox,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (onDropItemsToBox == null || !box.isUnlocked) {
      return buildRow(false);
    }

    return DragTarget<VaultDragPayload>(
      onWillAcceptWithDetails: (details) =>
          details.data.itemIds.isNotEmpty && details.data.boxId != box.id,
      onAcceptWithDetails: (details) {
        final movePressed = HardwareKeyboard.instance.isAltPressed;
        onDropItemsToBox!(details.data, movePressed);
      },
      builder: (_, candidates, _) => buildRow(candidates.isNotEmpty),
    );
  }
}
