import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import 'browser_nested_folder_picker.dart';

/// Floating bottom Liquid Glass multi-select dock built on `liquid_glass_widgets`
/// with morphing `GlassPopover` **Move to Folder** (deeply nested folder tree),
/// **Collections** (leading sapphire checkmarks only), **Export**, and **Delete**.
class BrowserSelectionDock extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);

    return GlassContainer(
      shape: const LiquidRoundedSuperellipse(borderRadius: 26),
      quality: GlassQuality.premium,
      useOwnLayer: true,
      child: InheritedGlassSurfaceStyle(
        surfaceStyle: GlassSurfaceStyle.solid,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassPopover(
                popoverWidth: 276,
                popoverBorderRadius: 28,
                triggerBuilder: (_, toggle) => Semantics(
                  button: true,
                  label: 'Move selected items',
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
                          GlassIcon.folder(size: 16, color: labelPrimary),
                          const SizedBox(width: 6),
                          Text(
                            'Move',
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
                  headerTitle:
                      'Move $selectedCount ${selectedCount == 1 ? 'Item' : 'Items'}',
                  folderTree: folderTree,
                  onSelectFolder: (folderId) {
                    close();
                    onMoveToFolder(folderId);
                  },
                  onCreateFolder: () {
                    close();
                    onCreateFolder();
                  },
                ),
              ),
              GlassPopover(
                popoverWidth: 248,
                popoverBorderRadius: 26,
                triggerBuilder: (_, toggle) => Semantics(
                  button: true,
                  label: 'Assign collections',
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
                          GlassIcon.library(size: 16, color: labelPrimary),
                          const SizedBox(width: 6),
                          Text(
                            'Collections',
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
                      collections: collections,
                      selectedIds: selectedCollectionIds,
                      onToggle: onToggleCollection,
                      onCreateCollection: () {
                        close();
                        onCreateCollection();
                      },
                    ),
              ),
              Semantics(
                button: true,
                label: 'Export selected',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onExport,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: GlassIcon.share(size: 16, color: labelPrimary),
                  ),
                ),
              ),
              Semantics(
                button: true,
                label: 'Delete selected',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onDelete,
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
    );
  }
}
