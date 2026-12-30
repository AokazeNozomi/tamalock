import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../../i18n/strings.g.dart';
import '../../shared/localized_labels.dart';
import '../../shared/theme.dart';

/// Grouped `[Filter/Sort | Search | •••]` Liquid Glass pill that morphs
/// continuously into an expanded search capsule paired with a sliding close
/// button.
class BrowserActionPlatter extends StatefulWidget {
  const BrowserActionPlatter({
    super.key,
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
  State<BrowserActionPlatter> createState() => _BrowserActionPlatterState();
}

class _BrowserActionPlatterState extends State<BrowserActionPlatter> {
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
  void didUpdateWidget(BrowserActionPlatter oldWidget) {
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
        selection: TextSelection.collapsed(offset: widget.searchQuery.length),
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

  static const _filterKinds = <VaultItemKind?>[
    null,
    VaultItemKind.photo,
    VaultItemKind.video,
    VaultItemKind.audio,
    VaultItemKind.comic,
    VaultItemKind.file,
  ];

  static String _filterLabel(VaultItemKind? kind, Translations t) =>
      switch (kind) {
        null => t.app.common.all,
        VaultItemKind.photo => t.boxBrowser.filters.photos,
        VaultItemKind.video => t.boxBrowser.filters.videos,
        VaultItemKind.audio => t.boxBrowser.filters.audio,
        VaultItemKind.comic => t.boxBrowser.filters.comics,
        VaultItemKind.file || VaultItemKind.folder => t.app.common.files,
      };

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
    BrowserSortMode.recentlyViewed => Icon(
      Icons.visibility_outlined,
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
    VaultItemKind.file ||
    VaultItemKind.folder => GlassIcon.document(size: 16, color: color),
  };

  Widget _buildIconsPlaceholder(
    Color iconColor,
    Color filterIconColor,
  ) => Padding(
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
          child: Center(child: GlassIcon.search(size: 17, color: iconColor)),
        ),
        SizedBox(
          width: 36,
          height: 36,
          child: Center(child: GlassIcon.ellipsis(size: 17, color: iconColor)),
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
                    hintText: context.t.boxBrowser.search.hint,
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
              label: context.t.boxBrowser.search.clear,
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
                semanticLabel: context.t.boxBrowser.filterAndSort,
                triggerBuilder: (_, toggle) => Semantics(
                  button: true,
                  label: context.t.boxBrowser.filterAndSort,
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
                label: context.t.boxBrowser.search.label,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onOpenSearch,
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
                inPlaceMorph: true,
                morphSourceKey: _pillKey,
                onOverlayActiveChanged: _onOverlayActiveChanged,
                morphPlaceholderBuilder: (_) =>
                    _buildIconsPlaceholder(labelPrimary, filterColor),
                menuWidth: 214,
                menuBorderRadius: 30,
                menuAlignment: GlassMenuAlignment.bottomRight,
                useRootOverlay: true,
                semanticLabel: context.t.boxBrowser.more,
                triggerBuilder: (_, toggle) => Semantics(
                  button: true,
                  label: context.t.boxBrowser.more,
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
    final colors = GlassTheme.colorsOf(context);
    final labelPrimary = colors.labelPrimary;
    final labelSecondary = colors.labelSecondary;

    final isFilteredOrSorted =
        widget.typeFilter != null || widget.sortMode != BrowserSortMode.newest;
    final filterColor = isFilteredOrSorted ? AppTheme.accentBlue : labelPrimary;

    final filterSortItems = <Widget>[
      GlassMenuSectionHeader(title: context.t.boxBrowser.sortHeader),
      for (final mode in BrowserSortMode.values)
        GlassMenuItem(
          title: mode.localizedLabel(context.t),
          icon: _sortIcon(mode, labelPrimary),
          isSelected: widget.sortMode == mode,
          onTap: () => widget.onSortChanged(mode),
        ),
      const GlassMenuDivider(),
      GlassMenuSectionHeader(title: context.t.boxBrowser.filterHeader),
      for (final kind in _filterKinds)
        GlassMenuItem(
          title: _filterLabel(kind, context.t),
          icon: _filterIcon(kind, labelPrimary),
          isSelected: widget.typeFilter == kind,
          onTap: () => widget.onTypeFilterChanged(kind),
        ),
    ];

    final moreItems = [
      GlassMenuItem(
        title: context.t.app.common.boxSettings,
        icon: GlassIcon.gear(size: 16, color: labelPrimary),
        onTap: widget.onOpenBoxSettings,
      ),
      GlassMenuItem(
        title: context.t.app.common.lockBox,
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
                    semanticLabel: context.t.boxBrowser.search.close,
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
