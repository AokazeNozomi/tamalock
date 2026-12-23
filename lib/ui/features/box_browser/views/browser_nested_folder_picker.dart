import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';

/// Deeply nested collapsible folder tree rendered inside a `GlassPopover` for
/// batch **Move to Folder** actions.
class BrowserNestedFolderPicker extends StatefulWidget {
  const BrowserNestedFolderPicker({
    super.key,
    required this.headerTitle,
    required this.folderTree,
    required this.onSelectFolder,
    required this.onCreateFolder,
  });

  final String headerTitle;
  final List<VaultFolderNode> folderTree;
  final ValueChanged<String?> onSelectFolder;
  final VoidCallback onCreateFolder;

  @override
  State<BrowserNestedFolderPicker> createState() =>
      _BrowserNestedFolderPickerState();
}

class _BrowserNestedFolderPickerState extends State<BrowserNestedFolderPicker> {
  final Set<String> _expandedIds = <String>{'__root__'};

  void _toggle(String id) {
    setState(() {
      if (!_expandedIds.remove(id)) {
        _expandedIds.add(id);
      }
    });
  }

  List<Widget> _flattenNodes(
    BuildContext context,
    List<VaultFolderNode> nodes,
    int depth,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);
    final labelSecondary = isDark
        ? AppTheme.labelSecondary
        : const Color(0xFF6E6E73);
    final rows = <Widget>[];
    for (final node in nodes) {
      final hasChildren = node.children.isNotEmpty;
      final expanded = _expandedIds.contains(node.id);
      rows.add(
        _FolderTreeRow(
          label: node.name,
          depth: depth,
          itemCount: node.itemCount,
          hasChildren: hasChildren,
          expanded: expanded,
          labelPrimary: labelPrimary,
          labelSecondary: labelSecondary,
          onToggleExpand: hasChildren ? () => _toggle(node.id) : null,
          onSelect: () => widget.onSelectFolder(node.id),
        ),
      );
      if (hasChildren && expanded) {
        rows.addAll(_flattenNodes(context, node.children, depth + 1));
      }
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);
    final labelSecondary = isDark
        ? AppTheme.labelSecondary
        : const Color(0xFF6E6E73);
    final rootExpanded = _expandedIds.contains('__root__');

    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
            child: Text(
              widget.headerTitle,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: labelSecondary,
              ),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _FolderTreeRow(
                    label: 'Box Root',
                    depth: 0,
                    itemCount: 0,
                    hasChildren: widget.folderTree.isNotEmpty,
                    expanded: rootExpanded,
                    labelPrimary: labelPrimary,
                    labelSecondary: labelSecondary,
                    onToggleExpand: widget.folderTree.isNotEmpty
                        ? () => _toggle('__root__')
                        : null,
                    onSelect: () => widget.onSelectFolder(null),
                  ),
                  if (rootExpanded) ..._flattenNodes(context, widget.folderTree, 1),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          _PopoverFooterAction(
            icon: Icon(Icons.add_rounded, size: 17, color: AppTheme.accentBlue),
            label: 'New Folder',
            onTap: widget.onCreateFolder,
          ),
        ],
      ),
    );
  }
}

class _FolderTreeRow extends StatelessWidget {
  const _FolderTreeRow({
    required this.label,
    required this.depth,
    required this.itemCount,
    required this.hasChildren,
    required this.expanded,
    required this.labelPrimary,
    required this.labelSecondary,
    required this.onSelect,
    this.onToggleExpand,
  });

  final String label;
  final int depth;
  final int itemCount;
  final bool hasChildren;
  final bool expanded;
  final Color labelPrimary;
  final Color labelSecondary;
  final VoidCallback onSelect;
  final VoidCallback? onToggleExpand;

  @override
  Widget build(BuildContext context) {
    final indent = (depth * 16.0).clamp(0.0, 96.0);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onSelect,
      child: SizedBox(
        height: 40,
        child: Padding(
          padding: EdgeInsets.only(left: 6 + indent, right: 10),
          child: Row(
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: hasChildren
                    ? GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onToggleExpand,
                        child: Center(
                          child: AnimatedRotation(
                            duration: const Duration(milliseconds: 160),
                            turns: expanded ? 0.25 : 0.0,
                            child: Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: labelSecondary,
                            ),
                          ),
                        ),
                      )
                    : null,
              ),
              GlassIcon.folder(size: 15, color: labelPrimary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: labelPrimary,
                  ),
                ),
              ),
              if (itemCount > 0)
                Text(
                  '$itemCount',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: labelSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Multi-select collections menu with leading sapphire checkmarks only (no noisy
/// per-row selection pills, per approved design review).
class BrowserCollectionsMultiSelectPopover extends StatelessWidget {
  const BrowserCollectionsMultiSelectPopover({
    super.key,
    required this.collections,
    required this.selectedIds,
    required this.onToggle,
    required this.onCreateCollection,
  });

  final List<VaultCollection> collections;
  final Set<String> selectedIds;
  final ValueChanged<String> onToggle;
  final VoidCallback onCreateCollection;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);
    final labelSecondary = isDark
        ? AppTheme.labelSecondary
        : const Color(0xFF6E6E73);

    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (collections.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
              child: Text(
                'No collections yet',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: labelSecondary),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final c in collections)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onToggle(c.id),
                        child: SizedBox(
                          height: 42,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 22,
                                  child: selectedIds.contains(c.id)
                                      ? GlassIcon.checkmark(
                                          size: 14,
                                          color: AppTheme.accentBlue,
                                        )
                                      : null,
                                ),
                                Expanded(
                                  child: Text(
                                    c.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: selectedIds.contains(c.id)
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: labelPrimary,
                                    ),
                                  ),
                                ),
                                if (c.itemCount > 0)
                                  Text(
                                    '${c.itemCount}',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: labelSecondary,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 6),
          _PopoverFooterAction(
            icon: Icon(Icons.add_rounded, size: 17, color: AppTheme.accentBlue),
            label: 'New Collection',
            onTap: onCreateCollection,
          ),
        ],
      ),
    );
  }
}

class _PopoverFooterAction extends StatelessWidget {
  const _PopoverFooterAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final Widget icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: isDark ? const Color(0x14FFFFFF) : const Color(0x0D000000),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            icon,
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.accentBlue,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
