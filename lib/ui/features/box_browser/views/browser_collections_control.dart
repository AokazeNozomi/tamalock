import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import '../../../core/vault_item_action_dialogs.dart';

/// Fluid Collections control in [BrowserTopBar]: renders an inline
/// `GlassSegmentedControl` with automatic overflow menu when pane width permits
/// (`useInlineBar: true`), collapsing cleanly to an `All ⌄` pull-down button on
/// narrow panes.
class BrowserCollectionsControl extends StatelessWidget {
  const BrowserCollectionsControl({
    super.key,
    required this.boxId,
    required this.collections,
    required this.activeCollectionId,
    required this.useInlineBar,
    required this.onSelect,
    required this.onCreateCollection,
    required this.onDropItemsToCollection,
    this.onRenameCollection,
    this.onDeleteCollection,
  });

  final String boxId;
  final List<VaultCollection> collections;
  final String? activeCollectionId;
  final bool useInlineBar;
  final ValueChanged<String?> onSelect;
  final VoidCallback onCreateCollection;
  final void Function(VaultDragPayload payload, String collectionId)
  onDropItemsToCollection;
  final ValueChanged<VaultCollection>? onRenameCollection;
  final ValueChanged<VaultCollection>? onDeleteCollection;

  static double _estimateSegmentWidth(String label) =>
      (label.length * 8.6 + 34.0).clamp(58.0, 160.0);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);
    final activeLabel = activeCollectionId == null
        ? 'All'
        : collections
                  .where((c) => c.id == activeCollectionId)
                  .firstOrNull
                  ?.name ??
              'All';

    return LayoutBuilder(
      builder: (context, constraints) {
        final availW = constraints.maxWidth;
        final visible = <VaultCollection>[];
        if (useInlineBar && collections.isNotEmpty && availW >= 220) {
          var usedW = _estimateSegmentWidth('All') + 12.0;
          // GlassSegmentedControl supports up to 6 fixed segments (All + 5).
          final maxInline = collections.length > 5 ? 5 : collections.length;
          for (var i = 0; i < maxInline; i++) {
            final segW = _estimateSegmentWidth(collections[i].name);
            final hasMoreAfter = i < collections.length - 1;
            final overflowReserve = hasMoreAfter ? 54.0 : 0.0;
            if (usedW + segW + overflowReserve <= availW) {
              visible.add(collections[i]);
              usedW += segW;
            } else {
              break;
            }
          }
        }

        final overflow = collections.skip(visible.length).toList();
        final maxInlineWidth = availW - (overflow.isNotEmpty ? 56.0 : 0.0);
        if (visible.isNotEmpty && maxInlineWidth >= 180.0) {
          // Promote an active overflow collection into the last visible slot so
          // the segmented pill never falsely highlights 'All'.
          if (activeCollectionId != null &&
              !visible.any((c) => c.id == activeCollectionId)) {
            final activeOverflowIdx = overflow.indexWhere(
              (c) => c.id == activeCollectionId,
            );
            if (activeOverflowIdx >= 0) {
              final promoted = overflow.removeAt(activeOverflowIdx);
              overflow.insert(0, visible.removeLast());
              visible.add(promoted);
            }
          }
          final segments = [
            const GlassSegment(label: 'All'),
            for (final c in visible) GlassSegment(label: c.name),
          ];
          final activeVisibleIdx = activeCollectionId == null
              ? -1
              : visible.indexWhere((c) => c.id == activeCollectionId);
          final selectedIdx = activeVisibleIdx >= 0 ? activeVisibleIdx + 1 : 0;

          final segmentWidth = (segments.length * 88.0).clamp(
            180.0,
            maxInlineWidth,
          );

          final activeCollection = activeCollectionId == null
              ? null
              : collections
                    .where((c) => c.id == activeCollectionId)
                    .firstOrNull;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DragTarget<VaultDragPayload>(
                onWillAcceptWithDetails: (details) =>
                    details.data.boxId == boxId &&
                    activeCollectionId != null &&
                    details.data.itemIds.isNotEmpty,
                onAcceptWithDetails: (details) {
                  if (activeCollectionId != null) {
                    onDropItemsToCollection(details.data, activeCollectionId!);
                  }
                },
                builder: (_, candidates, _) {
                  final hovering = candidates.isNotEmpty;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      border: hovering
                          ? Border.all(color: AppTheme.accentBlue, width: 2)
                          : null,
                    ),
                    child: SizedBox(
                      width: segmentWidth,
                      child: GlassSegmentedControl(
                        segments: segments,
                        selectedIndex: selectedIdx,
                        height: 44,
                        onSegmentSelected: (idx) =>
                            onSelect(idx == 0 ? null : visible[idx - 1].id),
                      ),
                    ),
                  );
                },
              ),
              if (overflow.isNotEmpty || activeCollection != null) ...[
                const SizedBox(width: 6),
                GlassMenu(
                  menuWidth: 220,
                  menuBorderRadius: 30,
                  menuAlignment: GlassMenuAlignment.bottomLeft,
                  useRootOverlay: true,
                  triggerBuilder: (_, toggle) => GlassIconButton(
                    semanticLabel: 'More Collections',
                    icon: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: labelPrimary,
                    ),
                    onPressed: toggle,
                  ),
                  items: [
                    for (final c in overflow)
                      GlassMenuItem(
                        title: c.name,
                        icon: GlassIcon.library(size: 16, color: labelPrimary),
                        isSelected: c.id == activeCollectionId,
                        onTap: () => onSelect(c.id),
                      ),
                    if (activeCollection != null && onRenameCollection != null)
                      GlassMenuItem(
                        title: 'Rename "${activeCollection.name}"…',
                        icon: Icon(
                          kVaultRenameIcon,
                          size: 15,
                          color: labelPrimary,
                        ),
                        onTap: () => onRenameCollection!(activeCollection),
                      ),
                    if (activeCollection != null && onDeleteCollection != null)
                      GlassMenuItem(
                        title: 'Delete "${activeCollection.name}"',
                        icon: GlassIcon.trash(
                          size: 15,
                          color: AppTheme.destructive,
                        ),
                        isDestructive: true,
                        onTap: () => onDeleteCollection!(activeCollection),
                      ),
                    GlassMenuItem(
                      title: 'New Collection',
                      icon: const Icon(
                        Icons.add_rounded,
                        size: 17,
                        color: AppTheme.accentBlue,
                      ),
                      onTap: onCreateCollection,
                    ),
                  ],
                ),
              ],
            ],
          );
        }

        // Compact or narrow-pane mode: `All ⌄` morphing glass pull-down pill
        return GlassMenu(
          menuWidth: 224,
          menuBorderRadius: 30,
          menuAlignment: GlassMenuAlignment.bottomLeft,
          useRootOverlay: true,
          triggerBuilder: (_, toggle) => GlassButton.custom(
            height: 44,
            shape: const LiquidRoundedSuperellipse(borderRadius: 22),
            onTap: toggle,
            child: Semantics(
              button: true,
              label: 'Collection: $activeLabel',
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 12, 0),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      activeLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                        color: labelPrimary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 17,
                      color: labelPrimary,
                    ),
                  ],
                ),
              ),
            ),
          ),
          items: [
            GlassMenuItem(
              title: 'All',
              icon: GlassIcon.library(size: 16, color: labelPrimary),
              isSelected: activeCollectionId == null,
              onTap: () => onSelect(null),
            ),
            for (final c in collections)
              GlassMenuItem(
                title: c.name,
                icon: GlassIcon.library(size: 16, color: labelPrimary),
                isSelected: c.id == activeCollectionId,
                onTap: () => onSelect(c.id),
              ),
            GlassMenuItem(
              title: 'New Collection',
              icon: const Icon(
                Icons.add_rounded,
                size: 17,
                color: AppTheme.accentBlue,
              ),
              onTap: onCreateCollection,
            ),
            if (activeCollectionId != null) ...[
              for (final c in collections.where(
                (c) => c.id == activeCollectionId,
              )) ...[
                if (onRenameCollection != null)
                  GlassMenuItem(
                    title: 'Rename "${c.name}"…',
                    icon: Icon(kVaultRenameIcon, size: 15, color: labelPrimary),
                    onTap: () => onRenameCollection!(c),
                  ),
                if (onDeleteCollection != null)
                  GlassMenuItem(
                    title: 'Delete "${c.name}"',
                    icon: GlassIcon.trash(
                      size: 15,
                      color: AppTheme.destructive,
                    ),
                    isDestructive: true,
                    onTap: () => onDeleteCollection!(c),
                  ),
              ],
            ],
          ],
        );
      },
    );
  }
}
