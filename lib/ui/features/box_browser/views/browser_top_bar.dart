import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_kit/liquid_glass_kit.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import '../view_models/box_browser_view_model.dart';

/// Single-row `44pt` fluid Liquid Glass top chrome powered by
/// `liquid_glass_kit` across iPhone, iPhone Duo, iPad, and macOS:
/// - Optional collapsed `sidebarLeft` button
/// - Inside nested folders: HIG Back `[<]` + Folder title & parent breadcrumb
/// - At box root: fluid Collections (`GlassSegmentedControl` with automatic
///   overflow `⌄` when pane width `>= 540pt`, collapsing smoothly to `All ⌄`
///   `GlassPullDownButton` `< 540pt`)
/// - `GlassSearchBar` + grouped `[Filter/Sort | Search | •••]` `GlassButtonGroup`
///   + `10pt` spacer + trailing `photoLibrary` `GlassPullDownButton`.
class BrowserTopBar extends StatelessWidget {
  const BrowserTopBar({
    super.key,
    required this.state,
    required this.showSidebarButton,
    required this.onShowSidebar,
    required this.onPopFolder,
    required this.onSelectCollection,
    required this.onCreateCollection,
    required this.onSortChanged,
    required this.onTypeFilterChanged,
    required this.onSearchExpandedChanged,
    required this.onSearchChanged,
    required this.onOpenBoxSettings,
    required this.onLockBox,
    required this.onImportPhotos,
    required this.onImportFiles,
    required this.onCreateFolder,
    required this.onClearSelection,
    this.supportsPhotoLibrary = true,
  });

  final BoxBrowserState state;
  final bool showSidebarButton;
  final bool supportsPhotoLibrary;
  final VoidCallback? onShowSidebar;
  final VoidCallback onPopFolder;
  final ValueChanged<String?> onSelectCollection;
  final VoidCallback onCreateCollection;
  final ValueChanged<BrowserSortMode> onSortChanged;
  final ValueChanged<VaultItemKind?> onTypeFilterChanged;
  final ValueChanged<bool> onSearchExpandedChanged;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onOpenBoxSettings;
  final VoidCallback onLockBox;
  final VoidCallback onImportPhotos;
  final VoidCallback onImportFiles;
  final VoidCallback onCreateFolder;
  final VoidCallback onClearSelection;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);

    return LayoutBuilder(
      builder: (context, constraints) {
        final paneW = constraints.maxWidth;
        final useInlineCollections = paneW >= 540;

        return GlassLayer(
          role: GlassSurfaceRole.chrome,
          blendAmount: 24.0,
          useBackdropGroup: true,
          child: Row(
            children: [
              if (showSidebarButton && onShowSidebar != null) ...[
                GlassIconButton(
                  semanticLabel: 'Show Sidebar',
                  icon: GlassIcon.sidebarLeft(size: 18, color: labelPrimary),
                  onPressed: onShowSidebar,
                ),
                const SizedBox(width: 6),
              ],
              if (state.isSelectionMode) ...[
                Expanded(
                  child: Text(
                    '${state.selectedIds.length} Selected',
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
                  semanticLabel: 'Done',
                  icon: GlassIcon.close(size: 16, color: labelPrimary),
                  onPressed: onClearSelection,
                ),
              ] else ...[
                if (state.currentFolder != null)
                  Expanded(
                    child: _FolderBreadcrumbLeading(
                      folder: state.currentFolder!,
                      parent: state.parentFolder,
                      onBack: onPopFolder,
                    ),
                  )
                else
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _FluidCollectionsControl(
                        collections: state.collections,
                        activeCollectionId: state.activeCollectionId,
                        useInlineBar: useInlineCollections,
                        onSelect: onSelectCollection,
                        onCreateCollection: onCreateCollection,
                      ),
                    ),
                  ),
                const SizedBox(width: 10),
                if (state.searchExpanded) ...[
                  SizedBox(
                    width: (paneW * 0.36).clamp(160.0, 250.0),
                    child: GlassSearchBar(
                      placeholder: 'Search box…',
                      autofocus: true,
                      showsCancelButton: true,
                      cancelButtonAlwaysVisible: true,
                      height: 44,
                      onChanged: onSearchChanged,
                      onCancel: () {
                        onSearchChanged('');
                        onSearchExpandedChanged(false);
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                ] else ...[
                  _BrowserActionPlatter(
                    sortMode: state.sortMode,
                    typeFilter: state.typeFilter,
                    onSortChanged: onSortChanged,
                    onTypeFilterChanged: onTypeFilterChanged,
                    onOpenSearch: () => onSearchExpandedChanged(true),
                    onOpenBoxSettings: onOpenBoxSettings,
                    onLockBox: onLockBox,
                  ),
                  const SizedBox(width: 6),
                ],
                _ImportMenuButton(
                  supportsPhotoLibrary: supportsPhotoLibrary,
                  onImportPhotos: onImportPhotos,
                  onImportFiles: onImportFiles,
                  onCreateFolder: onCreateFolder,
                ),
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
    required this.folder,
    this.parent,
    required this.onBack,
  });

  final FolderCrumb folder;
  final FolderCrumb? parent;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);
    final labelSecondary = isDark
        ? AppTheme.labelSecondary
        : const Color(0xFF6E6E73);

    return Row(
      children: [
        GlassIconButton(
          semanticLabel: 'Back',
          icon: GlassIcon.chevronLeft(size: 18, color: labelPrimary),
          onPressed: onBack,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (parent != null)
                Text(
                  parent!.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: labelSecondary,
                  ),
                ),
              Text(
                folder.name,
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

class _FluidCollectionsControl extends StatelessWidget {
  const _FluidCollectionsControl({
    required this.collections,
    required this.activeCollectionId,
    required this.useInlineBar,
    required this.onSelect,
    required this.onCreateCollection,
  });

  final List<VaultCollection> collections;
  final String? activeCollectionId;
  final bool useInlineBar;
  final ValueChanged<String?> onSelect;
  final VoidCallback onCreateCollection;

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
        if (visible.isNotEmpty) {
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
            availW - (overflow.isNotEmpty ? 56.0 : 0.0),
          );

          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: segmentWidth,
                child: GlassSegmentedControl(
                  segments: segments,
                  selectedIndex: selectedIdx,
                  height: 44,
                  onSegmentSelected: (idx) =>
                      onSelect(idx == 0 ? null : visible[idx - 1].id),
                ),
              ),
              if (overflow.isNotEmpty) ...[
                const SizedBox(width: 6),
                GlassMenu(
                  menuWidth: 210,
                  menuBorderRadius: 24,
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
          menuBorderRadius: 26,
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
          ],
        );
      },
    );
  }
}

class _BrowserActionPlatter extends StatelessWidget {
  const _BrowserActionPlatter({
    required this.sortMode,
    required this.typeFilter,
    required this.onSortChanged,
    required this.onTypeFilterChanged,
    required this.onOpenSearch,
    required this.onOpenBoxSettings,
    required this.onLockBox,
  });

  final BrowserSortMode sortMode;
  final VaultItemKind? typeFilter;
  final ValueChanged<BrowserSortMode> onSortChanged;
  final ValueChanged<VaultItemKind?> onTypeFilterChanged;
  final VoidCallback onOpenSearch;
  final VoidCallback onOpenBoxSettings;
  final VoidCallback onLockBox;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);

    final isFilteredOrSorted =
        typeFilter != null || sortMode != BrowserSortMode.newest;

    final moreItems = [
      GlassMenuItem(
        title: 'Box Settings',
        icon: GlassIcon.gear(size: 16, color: labelPrimary),
        onTap: onOpenBoxSettings,
      ),
      GlassMenuItem(
        title: 'Lock Box',
        icon: GlassIcon.solidLock(size: 15, color: labelPrimary),
        onTap: onLockBox,
      ),
    ];

    return GlassContainer(
      height: 44,
      shape: const LiquidRoundedSuperellipse(borderRadius: 22),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GlassPopover(
            popoverWidth: 256,
            popoverBorderRadius: 32,
            alignment: GlassMenuAlignment.bottomCenter,
            useRootOverlay: true,
            semanticLabel: 'Filter & Sort',
            triggerBuilder: (_, toggle) => Semantics(
              button: true,
              label: 'Filter & Sort',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: toggle,
                child: SizedBox(
                  width: 36,
                  height: 36,
                  child: Center(
                    child: GlassIcon.filterSort(
                      size: 17,
                      color: isFilteredOrSorted
                          ? AppTheme.accentBlue
                          : labelPrimary,
                    ),
                  ),
                ),
              ),
            ),
            contentBuilder: (ctx, close) => _FilterSortPopoverContent(
              sortMode: sortMode,
              typeFilter: typeFilter,
              onSortChanged: (mode) {
                onSortChanged(mode);
                close();
              },
              onTypeFilterChanged: (kind) {
                onTypeFilterChanged(kind);
                close();
              },
            ),
          ),
          Semantics(
            button: true,
            label: 'Search',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onOpenSearch,
              child: SizedBox(
                width: 36,
                height: 36,
                child: Center(
                  child: GlassIcon.search(size: 17, color: labelPrimary),
                ),
              ),
            ),
          ),
          GlassMenu(
            menuWidth: 214,
            menuBorderRadius: 24,
            useRootOverlay: true,
            triggerBuilder: (_, toggle) => Semantics(
              button: true,
              label: 'More',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: toggle,
                child: SizedBox(
                  width: 36,
                  height: 36,
                  child: Center(
                    child: GlassIcon.ellipsis(size: 17, color: labelPrimary),
                  ),
                ),
              ),
            ),
            items: moreItems,
          ),
        ],
      ),
    );
  }
}

class _FilterSortPopoverContent extends StatelessWidget {
  const _FilterSortPopoverContent({
    required this.sortMode,
    required this.typeFilter,
    required this.onSortChanged,
    required this.onTypeFilterChanged,
  });

  final BrowserSortMode sortMode;
  final VaultItemKind? typeFilter;
  final ValueChanged<BrowserSortMode> onSortChanged;
  final ValueChanged<VaultItemKind?> onTypeFilterChanged;

  static const _filterOptions = <(VaultItemKind?, String)>[
    (null, 'All'),
    (VaultItemKind.photo, 'Photos'),
    (VaultItemKind.video, 'Videos'),
    (VaultItemKind.audio, 'Audio'),
    (VaultItemKind.comic, 'Comics'),
    (VaultItemKind.file, 'Files'),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AdaptiveGlassColors.of(context);
    final headerShadow = Shadow(
      color: isDark ? const Color(0x66000000) : const Color(0x28FFFFFF),
      blurRadius: 4,
      offset: const Offset(0, 0.5),
    );

    return InheritedGlassSurfaceStyle(
      surfaceStyle: GlassSurfaceStyle.solid,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 6),
              child: Text(
                'Sort',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.labelPrimary.withValues(alpha: 0.72),
                  shadows: [headerShadow],
                ),
              ),
            ),
            for (final mode in BrowserSortMode.values)
              _SortModeRow(
                label: mode.label,
                selected: sortMode == mode,
                isDark: isDark,
                colors: colors,
                onTap: () => onSortChanged(mode),
              ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 8),
              child: Text(
                'Filter',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.labelPrimary.withValues(alpha: 0.72),
                  shadows: [headerShadow],
                ),
              ),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (kind, label) in _filterOptions)
                  _FilterCapsulePill(
                    label: label,
                    selected: typeFilter == kind,
                    isDark: isDark,
                    colors: colors,
                    onTap: () => onTypeFilterChanged(kind),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SortModeRow extends StatelessWidget {
  const _SortModeRow({
    required this.label,
    required this.selected,
    required this.isDark,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool isDark;
  final AdaptiveGlassColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textShadow = Shadow(
      color: isDark ? const Color(0x66000000) : const Color(0x28FFFFFF),
      blurRadius: 4,
      offset: const Offset(0, 0.5),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: ShapeDecoration(
            color: selected ? colors.selectedFill : Colors.transparent,
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    letterSpacing: -0.15,
                    color: colors.labelPrimary,
                    shadows: [textShadow],
                  ),
                ),
              ),
              if (selected)
                GlassIcon.checkmark(size: 14, color: AppTheme.accentBlue),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterCapsulePill extends StatelessWidget {
  const _FilterCapsulePill({
    required this.label,
    required this.selected,
    required this.isDark,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool isDark;
  final AdaptiveGlassColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fillColor = selected
        ? AppTheme.accentBlue.withValues(alpha: isDark ? 0.78 : 0.88)
        : colors.trackFill;
    final textColor = selected ? Colors.white : colors.labelPrimary;
    final textShadow = Shadow(
      color: isDark ? const Color(0x66000000) : const Color(0x28FFFFFF),
      blurRadius: 4,
      offset: const Offset(0, 0.5),
    );

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: ShapeDecoration(
            color: fillColor,
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          child: Center(
            widthFactor: 1.0,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                letterSpacing: -0.1,
                color: textColor,
                shadows: selected ? null : [textShadow],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ImportMenuButton extends StatelessWidget {
  const _ImportMenuButton({
    required this.supportsPhotoLibrary,
    required this.onImportPhotos,
    required this.onImportFiles,
    required this.onCreateFolder,
  });

  final bool supportsPhotoLibrary;
  final VoidCallback onImportPhotos;
  final VoidCallback onImportFiles;
  final VoidCallback onCreateFolder;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);

    return GlassMenu(
      menuWidth: 214,
      menuBorderRadius: 26,
      useRootOverlay: true,
      triggerBuilder: (_, toggle) => GlassIconButton(
        semanticLabel: 'Import or New Folder',
        icon: GlassIcon.photoLibrary(size: 18, color: labelPrimary),
        onPressed: toggle,
      ),
      items: [
        if (supportsPhotoLibrary)
          GlassMenuItem(
            title: 'Photo Library',
            icon: GlassIcon.photoLibrary(size: 17, color: labelPrimary),
            onTap: onImportPhotos,
          ),
        GlassMenuItem(
          title: 'Files',
          icon: GlassIcon.document(size: 17, color: labelPrimary),
          onTap: onImportFiles,
        ),
        GlassMenuItem(
          title: 'New Folder',
          icon: GlassIcon.folder(size: 17, color: labelPrimary),
          onTap: onCreateFolder,
        ),
      ],
    );
  }
}
