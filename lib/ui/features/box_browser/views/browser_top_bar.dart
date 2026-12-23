import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/services.dart';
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
/// - Grouped `[Filter/Sort | Search | •••]` Liquid Glass pill that morphs
///   continuously into the expanded Search capsule (`expandedWidth`) paired
///   with a sliding `44×44` circular `Close search` Liquid Glass button
///   (`inPlaceMorph: true` with `morphSourceKey` so Filter/Sort and More menus
///   morph seamlessly in place from the entire pill) + `8pt` spacer +
///   standalone trailing `photoLibrary` orb (`inPlaceMorph: true`).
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
    this.supportsCamera = false,
    this.onImportFromCamera,
    this.leadingClearance = 0.0,
  });

  final BoxBrowserState state;
  final bool showSidebarButton;
  final bool supportsPhotoLibrary;
  final bool supportsCamera;
  final double leadingClearance;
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
  final VoidCallback? onImportFromCamera;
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
          blendAmount: 0.0,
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
                _BrowserActionPlatter(
                  searchExpanded: state.searchExpanded,
                  searchQuery: state.searchQuery,
                  expandedWidth: paneW < 460
                      ? (paneW - 150.0).clamp(160.0, 260.0)
                      : (paneW * 0.42).clamp(210.0, 300.0),
                  sortMode: state.sortMode,
                  typeFilter: state.typeFilter,
                  onSortChanged: onSortChanged,
                  onTypeFilterChanged: onTypeFilterChanged,
                  onOpenSearch: () => onSearchExpandedChanged(true),
                  onCloseSearch: () {
                    onSearchChanged('');
                    onSearchExpandedChanged(false);
                  },
                  onSearchChanged: onSearchChanged,
                  onOpenBoxSettings: onOpenBoxSettings,
                  onLockBox: onLockBox,
                ),
                if (!state.searchExpanded || paneW >= 460) ...[
                  const SizedBox(width: 8),
                  _ImportMenuButton(
                    supportsPhotoLibrary: supportsPhotoLibrary,
                    supportsCamera: supportsCamera,
                    onImportPhotos: onImportPhotos,
                    onImportFromCamera: onImportFromCamera,
                    onImportFiles: onImportFiles,
                    onCreateFolder: onCreateFolder,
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
          ],
        );
      },
    );
  }
}

class _BrowserActionPlatter extends StatefulWidget {
  const _BrowserActionPlatter({
    required this.searchExpanded,
    required this.searchQuery,
    required this.expandedWidth,
    required this.sortMode,
    required this.typeFilter,
    required this.onSortChanged,
    required this.onTypeFilterChanged,
    required this.onOpenSearch,
    required this.onCloseSearch,
    required this.onSearchChanged,
    required this.onOpenBoxSettings,
    required this.onLockBox,
  });

  final bool searchExpanded;
  final String searchQuery;
  final double expandedWidth;
  final BrowserSortMode sortMode;
  final VaultItemKind? typeFilter;
  final ValueChanged<BrowserSortMode> onSortChanged;
  final ValueChanged<VaultItemKind?> onTypeFilterChanged;
  final VoidCallback onOpenSearch;
  final VoidCallback onCloseSearch;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onOpenBoxSettings;
  final VoidCallback onLockBox;

  @override
  State<_BrowserActionPlatter> createState() => _BrowserActionPlatterState();
}

class _BrowserActionPlatterState extends State<_BrowserActionPlatter> {
  static const double _collapsedPillWidth = 116.0;

  final GlobalKey _pillKey = GlobalKey();
  late final TextEditingController _searchController;
  late final FocusNode _searchFocusNode;
  bool _hasText = false;
  int _activeOverlays = 0;

  bool get _overlayActive => _activeOverlays > 0;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: widget.searchQuery);
    _hasText = _searchController.text.isNotEmpty;
    _searchController.addListener(_onSearchControllerChanged);
    _searchFocusNode = FocusNode();
    if (widget.searchExpanded) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.searchExpanded) {
          _searchFocusNode.requestFocus();
        }
      });
    }
  }

  @override
  void didUpdateWidget(_BrowserActionPlatter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searchExpanded && !oldWidget.searchExpanded) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.searchExpanded) {
          _searchFocusNode.requestFocus();
        }
      });
    } else if (!widget.searchExpanded && oldWidget.searchExpanded) {
      _searchFocusNode.unfocus();
      if (_searchController.text.isNotEmpty) {
        _searchController.clear();
      }
    }
    if (widget.searchQuery != _searchController.text &&
        !(widget.searchExpanded && _searchFocusNode.hasFocus)) {
      _searchController.value = TextEditingValue(
        text: widget.searchQuery,
        selection: TextSelection.collapsed(
          offset: widget.searchQuery.length,
        ),
      );
    }
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchControllerChanged);
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _onSearchControllerChanged() {
    final hasText = _searchController.text.isNotEmpty;
    if (hasText != _hasText && mounted) {
      setState(() => _hasText = hasText);
    }
  }

  void _handleClearSearch() {
    _searchController.clear();
    widget.onSearchChanged('');
    _searchFocusNode.requestFocus();
  }

  void _handleCloseSearch() {
    _searchFocusNode.unfocus();
    _searchController.clear();
    widget.onCloseSearch();
  }

  void _onOverlayActiveChanged(bool active) {
    final next = (_activeOverlays + (active ? 1 : -1)).clamp(0, 2);
    if (next != _activeOverlays && mounted) {
      setState(() => _activeOverlays = next);
    }
  }

  static const _filterOptions = <(VaultItemKind?, String)>[
    (null, 'All'),
    (VaultItemKind.photo, 'Photos'),
    (VaultItemKind.video, 'Videos'),
    (VaultItemKind.audio, 'Audio'),
    (VaultItemKind.comic, 'Comics'),
    (VaultItemKind.file, 'Files'),
  ];

  static Widget _sortIcon(BrowserSortMode mode, Color color) => switch (mode) {
    BrowserSortMode.newest => Icon(
      Icons.schedule_rounded,
      size: 16,
      color: color,
    ),
    BrowserSortMode.oldest => Icon(
      Icons.history_rounded,
      size: 16,
      color: color,
    ),
    BrowserSortMode.nameAsc || BrowserSortMode.nameDesc => Icon(
      Icons.sort_by_alpha_rounded,
      size: 16,
      color: color,
    ),
    BrowserSortMode.largest => Icon(
      Icons.storage_rounded,
      size: 16,
      color: color,
    ),
    BrowserSortMode.manual => Icon(
      Icons.pan_tool_alt_rounded,
      size: 16,
      color: color,
    ),
  };

  static Widget _filterIcon(VaultItemKind? kind, Color color) => switch (kind) {
    null => Icon(Icons.apps_rounded, size: 16, color: color),
    VaultItemKind.photo => GlassIcon.photoLibrary(size: 16, color: color),
    VaultItemKind.video => Icon(
      Icons.videocam_outlined,
      size: 16,
      color: color,
    ),
    VaultItemKind.audio => GlassIcon.waveform(size: 16, color: color),
    VaultItemKind.comic => GlassIcon.library(size: 16, color: color),
    VaultItemKind.file || VaultItemKind.folder => GlassIcon.document(
      size: 16,
      color: color,
    ),
  };

  Widget _buildIconsPlaceholder(Color iconColor, Color filterIconColor) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 36,
              height: 36,
              child: Center(
                child: GlassIcon.filterSort(size: 17, color: filterIconColor),
              ),
            ),
            SizedBox(
              width: 36,
              height: 36,
              child: Center(
                child: GlassIcon.search(size: 17, color: iconColor),
              ),
            ),
            SizedBox(
              width: 36,
              height: 36,
              child: Center(
                child: GlassIcon.ellipsis(size: 17, color: iconColor),
              ),
            ),
          ],
        ),
      );

  Widget _buildSearchFieldRow({
    required Color labelPrimary,
    required Color labelSecondary,
  }) {
    return Padding(
      key: const ValueKey('search-field'),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          GlassIcon.search(size: 17, color: labelSecondary),
          const SizedBox(width: 8),
          Expanded(
            child: Material(
              type: MaterialType.transparency,
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape):
                      _handleCloseSearch,
                },
                child: TextField(
                  controller: _searchController,
                  focusNode: _searchFocusNode,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onChanged: widget.onSearchChanged,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w400,
                    letterSpacing: -0.2,
                    color: labelPrimary,
                  ),
                  cursorColor: AppTheme.accentBlue,
                  decoration: InputDecoration(
                    isDense: true,
                    filled: false,
                    fillColor: Colors.transparent,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                    hintText: 'Search box…',
                    hintStyle: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w400,
                      letterSpacing: -0.2,
                      color: labelSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_hasText)
            Semantics(
              button: true,
              label: 'Clear search',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _handleClearSearch,
                child: Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Icon(
                    Icons.cancel_rounded,
                    size: 17,
                    color: labelSecondary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildActionIconsRow({
    required Color labelPrimary,
    required Color filterColor,
    required List<Widget> filterSortItems,
    required List<Widget> moreItems,
  }) {
    return Padding(
      key: const ValueKey('action-icons'),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Opacity(
        opacity: _overlayActive ? 0.0 : 1.0,
        child: IgnorePointer(
          ignoring: _overlayActive,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassMenu(
                inPlaceMorph: true,
                morphSourceKey: _pillKey,
                onOverlayActiveChanged: _onOverlayActiveChanged,
                morphPlaceholderBuilder: (_) =>
                    _buildIconsPlaceholder(labelPrimary, filterColor),
                menuWidth: 236,
                menuBorderRadius: 30,
                menuAlignment: GlassMenuAlignment.bottomRight,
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
                          color: filterColor,
                        ),
                      ),
                    ),
                  ),
                ),
                items: filterSortItems,
              ),
              Semantics(
                button: true,
                label: 'Search',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onOpenSearch,
                  child: SizedBox(
                    width: 36,
                    height: 36,
                    child: Center(
                      child: GlassIcon.search(
                        size: 17,
                        color: labelPrimary,
                      ),
                    ),
                  ),
                ),
              ),
              GlassMenu(
                inPlaceMorph: true,
                morphSourceKey: _pillKey,
                onOverlayActiveChanged: _onOverlayActiveChanged,
                morphPlaceholderBuilder: (_) =>
                    _buildIconsPlaceholder(labelPrimary, filterColor),
                menuWidth: 214,
                menuBorderRadius: 30,
                menuAlignment: GlassMenuAlignment.bottomRight,
                useRootOverlay: true,
                semanticLabel: 'More',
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
                        child: GlassIcon.ellipsis(
                          size: 17,
                          color: labelPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
                items: moreItems,
              ),
            ],
          ),
        ),
      ),
    );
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

    final isFilteredOrSorted =
        widget.typeFilter != null || widget.sortMode != BrowserSortMode.newest;
    final filterColor = isFilteredOrSorted ? AppTheme.accentBlue : labelPrimary;

    final filterSortItems = <Widget>[
      const GlassMenuSectionHeader(title: 'Sort'),
      for (final mode in BrowserSortMode.values)
        GlassMenuItem(
          title: mode.label,
          icon: _sortIcon(mode, labelPrimary),
          isSelected: widget.sortMode == mode,
          onTap: () => widget.onSortChanged(mode),
        ),
      const GlassMenuDivider(),
      const GlassMenuSectionHeader(title: 'Filter'),
      for (final (kind, label) in _filterOptions)
        GlassMenuItem(
          title: label,
          icon: _filterIcon(kind, labelPrimary),
          isSelected: widget.typeFilter == kind,
          onTap: () => widget.onTypeFilterChanged(kind),
        ),
    ];

    final moreItems = [
      GlassMenuItem(
        title: 'Box Settings',
        icon: GlassIcon.gear(size: 16, color: labelPrimary),
        onTap: widget.onOpenBoxSettings,
      ),
      GlassMenuItem(
        title: 'Lock Box',
        icon: GlassIcon.solidLock(size: 15, color: labelPrimary),
        onTap: widget.onLockBox,
      ),
    ];

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedContainer(
          key: _pillKey,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          width: widget.searchExpanded
              ? widget.expandedWidth
              : _collapsedPillWidth,
          height: 44,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (!_overlayActive)
                const Positioned.fill(
                  child: GlassContainer(
                    key: ValueKey('browser-action-pill-glass'),
                    height: 44,
                    shape: LiquidRoundedSuperellipse(borderRadius: 22),
                    child: SizedBox.expand(),
                  ),
                ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                child: widget.searchExpanded
                    ? _buildSearchFieldRow(
                        labelPrimary: labelPrimary,
                        labelSecondary: labelSecondary,
                      )
                    : _buildActionIconsRow(
                        labelPrimary: labelPrimary,
                        filterColor: filterColor,
                        filterSortItems: filterSortItems,
                        moreItems: moreItems,
                      ),
              ),
            ],
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          alignment: Alignment.centerLeft,
          child: widget.searchExpanded
              ? Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: GlassIconButton(
                    size: 44,
                    semanticLabel: 'Close search',
                    icon: GlassIcon.close(size: 16, color: labelPrimary),
                    onPressed: _handleCloseSearch,
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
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
    required this.onCreateFolder,
  });

  final bool supportsPhotoLibrary;
  final bool supportsCamera;
  final VoidCallback onImportPhotos;
  final VoidCallback? onImportFromCamera;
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
      menuBorderRadius: 30,
      menuAlignment: GlassMenuAlignment.bottomRight,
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
        if (supportsCamera && onImportFromCamera != null)
          GlassMenuItem(
            title: 'Camera',
            icon: GlassIcon.camera(size: 17, color: labelPrimary),
            onTap: onImportFromCamera!,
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
