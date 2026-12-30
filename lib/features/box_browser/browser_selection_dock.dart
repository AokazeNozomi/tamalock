import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../../i18n/strings.g.dart';
import '../../shared/theme.dart';
import '../vault/vault_organization_pickers.dart';

/// Floating bottom Liquid Glass multi-select dock built on `liquid_glass_suite`
/// with morphing `GlassPopover` **Move to Folder** (deeply nested folder tree),
/// **Collections** (leading sapphire checkmarks only), **Export**, and **Delete**.
class BrowserSelectionDock extends StatefulWidget {
  const BrowserSelectionDock({
    super.key,
    required this.selectedCount,
    required this.folderTree,
    required this.collections,
    required this.selectedCollectionIds,
    required this.onMoveToFolder,
    required this.onCreateFolder,
    required this.onToggleCollection,
    required this.onCreateCollection,
    required this.onExport,
    required this.onDelete,
  });

  final int selectedCount;
  final List<VaultFolderNode> folderTree;
  final List<VaultCollection> collections;
  final Set<String> selectedCollectionIds;
  final ValueChanged<String?> onMoveToFolder;
  final VoidCallback onCreateFolder;
  final ValueChanged<String> onToggleCollection;
  final VoidCallback onCreateCollection;
  final VoidCallback onExport;
  final VoidCallback onDelete;

  @override
  State<BrowserSelectionDock> createState() => _BrowserSelectionDockState();
}

class _BrowserSelectionDockState extends State<BrowserSelectionDock> {
  final GlobalKey _dockKey = GlobalKey();
  int _activeOverlays = 0;

  bool get _overlayActive => _activeOverlays > 0;

  void _onOverlayActiveChanged(bool active) {
    final next = (_activeOverlays + (active ? 1 : -1)).clamp(0, 2);
    if (next != _activeOverlays && mounted) {
      setState(() => _activeOverlays = next);
    }
  }

  Widget _buildDockPlaceholder(Color labelPrimary) => Material(
    type: MaterialType.transparency,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GlassIcon.folder(size: 16, color: labelPrimary),
                const SizedBox(width: 6),
                Text(
                  context.t.app.common.move,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: labelPrimary,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GlassIcon.library(size: 16, color: labelPrimary),
                const SizedBox(width: 6),
                Text(
                  context.t.app.common.collections,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: labelPrimary,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: GlassIcon.share(size: 16, color: labelPrimary),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: GlassIcon.trash(size: 16, color: AppTheme.destructive),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final labelPrimary = GlassTheme.colorsOf(context).labelPrimary;

    return SizedBox(
      key: _dockKey,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (!_overlayActive)
            const Positioned.fill(
              child: GlassContainer(
                key: ValueKey('selection-dock-glass'),
                shape: LiquidRoundedSuperellipse(borderRadius: 26),
                useOwnLayer: true,
                child: SizedBox.expand(),
              ),
            ),
          InheritedGlassSurfaceStyle(
            surfaceStyle: GlassSurfaceStyle.solid,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Opacity(
                opacity: _overlayActive ? 0.0 : 1.0,
                child: IgnorePointer(
                  ignoring: _overlayActive,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GlassPopover(
                        inPlaceMorph: true,
                        morphSourceKey: _dockKey,
                        onOverlayActiveChanged: _onOverlayActiveChanged,
                        morphPlaceholderBuilder: (_) =>
                            _buildDockPlaceholder(labelPrimary),
                        popoverWidth: 276,
                        popoverBorderRadius: 30,
                        alignment: GlassMenuAlignment.topCenter,
                        triggerBuilder: (_, toggle) => Semantics(
                          button: true,
                          label: context.t.boxBrowser.moveSelectedItems,
                          excludeSemantics: true,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: toggle,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  GlassIcon.folder(
                                    size: 16,
                                    color: labelPrimary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    context.t.app.common.move,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: labelPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        contentBuilder: (_, close) => BrowserNestedFolderPicker(
                          headerTitle: context.t.boxBrowser.moveItemsHeader(
                            count: widget.selectedCount,
                          ),
                          folderTree: widget.folderTree,
                          onSelectFolder: (folderId) {
                            close();
                            widget.onMoveToFolder(folderId);
                          },
                          onCreateFolder: () {
                            close();
                            widget.onCreateFolder();
                          },
                        ),
                      ),
                      GlassPopover(
                        inPlaceMorph: true,
                        morphSourceKey: _dockKey,
                        onOverlayActiveChanged: _onOverlayActiveChanged,
                        morphPlaceholderBuilder: (_) =>
                            _buildDockPlaceholder(labelPrimary),
                        popoverWidth: 276,
                        popoverBorderRadius: 30,
                        alignment: GlassMenuAlignment.topCenter,
                        triggerBuilder: (_, toggle) => Semantics(
                          button: true,
                          label: context.t.boxBrowser.assignCollections,
                          excludeSemantics: true,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: toggle,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  GlassIcon.library(
                                    size: 16,
                                    color: labelPrimary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    context.t.app.common.collections,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: labelPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        contentBuilder: (_, close) =>
                            BrowserCollectionsMultiSelectPopover(
                              collections: widget.collections,
                              selectedIds: widget.selectedCollectionIds,
                              onToggle: widget.onToggleCollection,
                              onCreateCollection: () {
                                close();
                                widget.onCreateCollection();
                              },
                            ),
                      ),
                      Semantics(
                        button: true,
                        label: context.t.boxBrowser.exportSelected,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: widget.onExport,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            child: GlassIcon.share(
                              size: 16,
                              color: labelPrimary,
                            ),
                          ),
                        ),
                      ),
                      Semantics(
                        button: true,
                        label: context.t.boxBrowser.deleteSelected,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: widget.onDelete,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            child: GlassIcon.trash(
                              size: 16,
                              color: AppTheme.destructive,
                            ),
                          ),
                        ),
                      ),
                    ],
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
