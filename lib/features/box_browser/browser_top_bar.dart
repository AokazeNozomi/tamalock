import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../../i18n/strings.g.dart';
import '../../shared/theme.dart';
import 'box_browser_model.dart';
import 'browser_action_platter.dart';
import 'browser_collections_control.dart';

/// Single-row `44pt` fluid Liquid Glass top chrome powered by
/// `liquid_glass_suite` across iPhone, iPhone Duo, iPad, and macOS:
/// - Optional collapsed `sidebarLeft` button
/// - Inside nested folders: HIG Back `[<]` + Folder title & parent breadcrumb
/// - At box root: [BrowserCollectionsControl] (`GlassSegmentedControl` with
///   overflow `⌄` when pane width `>= 540pt`, collapsing to `All ⌄` `< 540pt`)
/// - [BrowserActionPlatter] (`[Filter/Sort | Search | •••]` morphing into the
///   expanded search capsule)
/// - Trailing import menu orb (`Photo Library`, `Camera`, `Files`, `New Folder`)
/// Cohesive action callback bundle for [BrowserTopBar].
@immutable
class BrowserTopBarActions {
  const BrowserTopBarActions({
    this.onShowSidebar,
    required this.onPopFolder,
    required this.onPopToFolderDepth,
    required this.onDropItemsToFolder,
    required this.onDropItemsToCollection,
    required this.onSelectCollection,
    required this.onCreateCollection,
    this.onRenameCollection,
    this.onDeleteCollection,
    required this.onSortChanged,
    required this.onTypeFilterChanged,
    required this.onSearchExpandedChanged,
    required this.onSearchChanged,
    required this.onOpenBoxSettings,
    required this.onLockBox,
    required this.onImportPhotos,
    this.onImportFromCamera,
    required this.onImportFiles,
    this.onPasteFromClipboard,
    required this.onCreateFolder,
    required this.onClearSelection,
  });

  final VoidCallback? onShowSidebar;
  final VoidCallback onPopFolder;
  final ValueChanged<int> onPopToFolderDepth;
  final void Function(VaultDragPayload payload, String? targetFolderId)
  onDropItemsToFolder;
  final void Function(VaultDragPayload payload, String collectionId)
  onDropItemsToCollection;
  final ValueChanged<String?> onSelectCollection;
  final VoidCallback onCreateCollection;
  final ValueChanged<VaultCollection>? onRenameCollection;
  final ValueChanged<VaultCollection>? onDeleteCollection;
  final ValueChanged<BrowserSortMode> onSortChanged;
  final ValueChanged<VaultItemKind?> onTypeFilterChanged;
  final ValueChanged<bool> onSearchExpandedChanged;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onOpenBoxSettings;
  final VoidCallback onLockBox;
  final VoidCallback onImportPhotos;
  final VoidCallback? onImportFromCamera;
  final VoidCallback onImportFiles;
  final VoidCallback? onPasteFromClipboard;
  final VoidCallback onCreateFolder;
  final VoidCallback onClearSelection;
}

class BrowserTopBar extends StatelessWidget {
  const BrowserTopBar({
    super.key,
    required this.state,
    required this.boxId,
    required this.showSidebarButton,
    required this.actions,
    this.supportsPhotoLibrary = true,
    this.supportsCamera = false,
    this.leadingClearance = 0.0,
  });

  final BoxBrowserState state;
  final String boxId;
  final bool showSidebarButton;
  final bool supportsPhotoLibrary;
  final bool supportsCamera;
  final double leadingClearance;
  final BrowserTopBarActions actions;

  @override
  Widget build(BuildContext context) {
    final labelPrimary = GlassTheme.colorsOf(context).labelPrimary;

    return LayoutBuilder(
      builder: (context, constraints) {
        final paneW = constraints.maxWidth;
        final useInlineCollections = paneW >= 540;

        return GlassLayer(
          role: GlassSurfaceRole.chrome,
          blendAmount: 0.0,
          useBackdropGroup: true,
          child: Row(
            children: [
              if (showSidebarButton && actions.onShowSidebar != null) ...[
                GlassIconButton(
                  semanticLabel: context.t.app.common.showSidebar,
                  icon: GlassIcon.sidebarLeft(size: 18, color: labelPrimary),
                  onPressed: actions.onShowSidebar,
                ),
                const SizedBox(width: 6),
              ] else if (leadingClearance > 0) ...[
                AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  width: leadingClearance,
                ),
              ],
              if (state.isSelectionMode) ...[
                Expanded(
                  child: Text(
                    context.t.boxBrowser.selectedCount(
                      count: state.selectedIds.length,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                      color: labelPrimary,
                    ),
                  ),
                ),
                GlassIconButton(
                  semanticLabel: context.t.app.common.done,
                  icon: GlassIcon.close(size: 16, color: labelPrimary),
                  onPressed: actions.onClearSelection,
                ),
              ] else ...[
                if (state.currentFolder != null)
                  Expanded(
                    child: _FolderBreadcrumbLeading(
                      boxId: boxId,
                      folderStack: state.folderStack,
                      onBack: actions.onPopFolder,
                      onPopToDepth: actions.onPopToFolderDepth,
                      onDropItemsToFolder: actions.onDropItemsToFolder,
                    ),
                  )
                else
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: BrowserCollectionsControl(
                        boxId: boxId,
                        collections: state.collections,
                        activeCollectionId: state.activeCollectionId,
                        useInlineBar: useInlineCollections,
                        onSelect: actions.onSelectCollection,
                        onCreateCollection: actions.onCreateCollection,
                        onRenameCollection: actions.onRenameCollection,
                        onDeleteCollection: actions.onDeleteCollection,
                        onDropItemsToCollection:
                            actions.onDropItemsToCollection,
                      ),
                    ),
                  ),
                const SizedBox(width: 10),
                BrowserActionPlatter(
                  searchExpanded: state.searchExpanded,
                  searchQuery: state.searchQuery,
                  expandedWidth: paneW < 460
                      ? (paneW - 150.0).clamp(160.0, 260.0)
                      : (paneW * 0.42).clamp(210.0, 300.0),
                  sortMode: state.sortMode,
                  typeFilter: state.typeFilter,
                  onSortChanged: actions.onSortChanged,
                  onTypeFilterChanged: actions.onTypeFilterChanged,
                  onOpenSearch: () => actions.onSearchExpandedChanged(true),
                  onCloseSearch: () {
                    actions.onSearchChanged('');
                    actions.onSearchExpandedChanged(false);
                  },
                  onSearchChanged: actions.onSearchChanged,
                  onOpenBoxSettings: actions.onOpenBoxSettings,
                  onLockBox: actions.onLockBox,
                ),
                if (!state.searchExpanded || paneW >= 460) ...[
                  const SizedBox(width: 8),
                  _ImportMenuButton(
                    supportsPhotoLibrary: supportsPhotoLibrary,
                    supportsCamera: supportsCamera,
                    onImportPhotos: actions.onImportPhotos,
                    onImportFromCamera: actions.onImportFromCamera,
                    onImportFiles: actions.onImportFiles,
                    onPasteFromClipboard: actions.onPasteFromClipboard,
                    onCreateFolder: actions.onCreateFolder,
                  ),
                ],
              ],
            ],
          ),
        );
      },
    );
  }
}

class _FolderBreadcrumbLeading extends StatelessWidget {
  const _FolderBreadcrumbLeading({
    required this.boxId,
    required this.folderStack,
    required this.onBack,
    required this.onPopToDepth,
    required this.onDropItemsToFolder,
  });

  final String boxId;
  final List<FolderCrumb> folderStack;
  final VoidCallback onBack;
  final ValueChanged<int> onPopToDepth;
  final void Function(VaultDragPayload payload, String? targetFolderId)
  onDropItemsToFolder;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final labelPrimary = colors.labelPrimary;
    final labelSecondary = colors.labelSecondary;
    final current = folderStack.last;

    return Row(
      children: [
        GlassIconButton(
          semanticLabel: context.t.app.common.back,
          icon: GlassIcon.chevronLeft(size: 18, color: labelPrimary),
          onPressed: onBack,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _DroppableCrumb(
                      label: context.t.boxBrowser.boxRoot,
                      boxId: boxId,
                      targetFolderId: null,
                      textColor: labelSecondary,
                      onTap: () => onPopToDepth(0),
                      onDrop: onDropItemsToFolder,
                    ),
                    for (var i = 0; i < folderStack.length - 1; i++) ...[
                      Text(
                        context.t.app.common.breadcrumbSeparator,
                        style: TextStyle(fontSize: 11.5, color: labelSecondary),
                      ),
                      _DroppableCrumb(
                        label: folderStack[i].name,
                        boxId: boxId,
                        targetFolderId: folderStack[i].id,
                        textColor: labelSecondary,
                        onTap: () => onPopToDepth(i + 1),
                        onDrop: onDropItemsToFolder,
                      ),
                    ],
                  ],
                ),
              ),
              Text(
                current.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.35,
                  color: labelPrimary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DroppableCrumb extends StatelessWidget {
  const _DroppableCrumb({
    required this.label,
    required this.boxId,
    required this.targetFolderId,
    required this.textColor,
    required this.onTap,
    required this.onDrop,
  });

  final String label;
  final String boxId;
  final String? targetFolderId;
  final Color textColor;
  final VoidCallback onTap;
  final void Function(VaultDragPayload payload, String? targetFolderId) onDrop;

  @override
  Widget build(BuildContext context) {
    return DragTarget<VaultDragPayload>(
      onWillAcceptWithDetails: (details) =>
          details.data.boxId == boxId &&
          details.data.itemIds.isNotEmpty &&
          (targetFolderId == null ||
              !details.data.itemIds.contains(targetFolderId)),
      onAcceptWithDetails: (details) => onDrop(details.data, targetFolderId),
      builder: (_, candidates, _) {
        final hovering = candidates.isNotEmpty;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: EdgeInsets.symmetric(
              horizontal: hovering ? 6 : 2,
              vertical: 1,
            ),
            decoration: BoxDecoration(
              color: hovering
                  ? AppTheme.accentBlue.withValues(alpha: 0.2)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: hovering ? FontWeight.w700 : FontWeight.w500,
                color: hovering ? AppTheme.accentBlue : textColor,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ImportMenuButton extends StatelessWidget {
  const _ImportMenuButton({
    required this.supportsPhotoLibrary,
    this.supportsCamera = false,
    required this.onImportPhotos,
    this.onImportFromCamera,
    required this.onImportFiles,
    this.onPasteFromClipboard,
    required this.onCreateFolder,
  });

  final bool supportsPhotoLibrary;
  final bool supportsCamera;
  final VoidCallback onImportPhotos;
  final VoidCallback? onImportFromCamera;
  final VoidCallback onImportFiles;
  final VoidCallback? onPasteFromClipboard;
  final VoidCallback onCreateFolder;

  @override
  Widget build(BuildContext context) {
    final labelPrimary = GlassTheme.colorsOf(context).labelPrimary;

    return GlassMenu(
      menuWidth: 214,
      menuBorderRadius: 30,
      menuAlignment: GlassMenuAlignment.bottomRight,
      useRootOverlay: true,
      triggerBuilder: (_, toggle) => GlassIconButton(
        semanticLabel: context.t.boxBrowser.importOrNewFolder,
        icon: GlassIcon.photoLibrary(size: 18, color: labelPrimary),
        onPressed: toggle,
      ),
      items: [
        if (supportsPhotoLibrary)
          GlassMenuItem(
            title: context.t.app.common.photoLibrary,
            icon: GlassIcon.photoLibrary(size: 17, color: labelPrimary),
            onTap: onImportPhotos,
          ),
        if (supportsCamera && onImportFromCamera != null)
          GlassMenuItem(
            title: context.t.app.common.camera,
            icon: GlassIcon.camera(size: 17, color: labelPrimary),
            onTap: onImportFromCamera!,
          ),
        GlassMenuItem(
          title: context.t.app.common.files,
          icon: GlassIcon.document(size: 17, color: labelPrimary),
          onTap: onImportFiles,
        ),
        if (onPasteFromClipboard != null)
          GlassMenuItem(
            title: context.t.boxBrowser.paste,
            icon: Icon(
              Icons.content_paste_rounded,
              size: 17,
              color: labelPrimary,
            ),
            onTap: onPasteFromClipboard!,
          ),
        GlassMenuItem(
          title: context.t.app.common.newFolder,
          icon: GlassIcon.folder(size: 17, color: labelPrimary),
          onTap: onCreateFolder,
        ),
      ],
    );
  }
}
