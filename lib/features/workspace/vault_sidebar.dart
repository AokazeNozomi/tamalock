import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../../i18n/strings.g.dart';
import '../../shared/theme.dart';
import 'vault_boxes_menu.dart';

/// Cohesive callback bundle shared across sidebar, book-pose, and compact-dock
/// workspace layouts.
@immutable
class WorkspaceLayoutActions {
  const WorkspaceLayoutActions({
    required this.onToggleSidebar,
    required this.onOpenSettings,
    required this.onCreateBox,
    required this.onOpenExisting,
    required this.onLockAll,
    required this.onSelectBox,
    required this.onOpenBoxSettings,
    required this.onLockBox,
    required this.onDropItemsToBox,
    required this.onOpenAudioPlayer,
    required this.onOpenItem,
  });

  final VoidCallback onToggleSidebar;
  final VoidCallback onOpenSettings;
  final VoidCallback onCreateBox;
  final VoidCallback onOpenExisting;
  final VoidCallback onLockAll;
  final ValueChanged<BoxSummary> onSelectBox;
  final ValueChanged<BoxSummary> onOpenBoxSettings;
  final ValueChanged<BoxSummary> onLockBox;
  final void Function(VaultDragPayload, BoxSummary, bool) onDropItemsToBox;
  final VoidCallback onOpenAudioPlayer;
  final void Function(VaultItem item, List<VaultItem> siblings) onOpenItem;
}

/// Adaptive iPadOS 26 / macOS floating `28pt`-superellipse smoked-crystal
/// Liquid Glass sidebar built on `liquid_glass_suite`:
/// - Top-left combined `[sidebarLeft | gear]` `40pt` nested pill
/// - Top-right `newKey` `40pt` [VaultBoxesMenuButton] (`New Box`, `Open Existing…`, `Lock All N`)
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
    required this.actions,
    this.pinnedLeadingToggle = false,
  });

  final double width;
  final List<BoxSummary> boxes;
  final String? selectedBoxId;
  final bool settingsSelected;
  final int unlockedCount;
  final WorkspaceLayoutActions actions;

  /// When `true`, leaves the `40×40` leading toggle slot empty so an
  /// enclosing split-view workspace can pin a single persistent `sidebarLeft`
  /// button directly on top of the sliding sidebar with zero movement.
  final bool pinnedLeadingToggle;

  @override
  Widget build(BuildContext context) {
    final labelPrimary = GlassTheme.colorsOf(context).labelPrimary;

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
                      onToggleSidebar: actions.onToggleSidebar,
                      onOpenSettings: actions.onOpenSettings,
                    ),
                    const Spacer(),
                    VaultBoxesMenuButton(
                      unlockedCount: unlockedCount,
                      onCreateBox: actions.onCreateBox,
                      onOpenExisting: actions.onOpenExisting,
                      onLockAll: actions.onLockAll,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    context.t.app.appName,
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
                          onTap: () => actions.onSelectBox(box),
                          onOpenBoxSettings: () =>
                              actions.onOpenBoxSettings(box),
                          onLockBox: () => actions.onLockBox(box),
                          onDropItemsToBox: (payload, move) =>
                              actions.onDropItemsToBox(payload, box, move),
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
    final labelPrimary = GlassTheme.colorsOf(context).labelPrimary;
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
              label: context.t.app.common.hideSidebar,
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
            label: context.t.app.common.settings,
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
    final tr = context.t;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = GlassTheme.colorsOf(context);
    final labelPrimary = colors.labelPrimary;
    final labelSecondary = colors.labelSecondary;
    final labelTertiary = colors.labelTertiary;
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
          child: Text(tr.app.common.boxSettings),
        ),
        if (box.isUnlocked)
          GlassContextMenuAction(
            icon: GlassIcon.solidLock(size: 15, color: labelPrimary),
            onPressed: onLockBox,
            child: Text(tr.app.common.lockBox),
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
                    label: tr.workspace.boxOptionsLabel(boxName: box.name),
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
                      title: tr.app.common.boxSettings,
                      icon: GlassIcon.gear(size: 15, color: labelPrimary),
                      onTap: onOpenBoxSettings,
                    ),
                    if (box.isUnlocked)
                      GlassMenuItem(
                        title: tr.app.common.lockBox,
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
