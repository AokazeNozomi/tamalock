import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/preferences_repository.dart';
import '../../../../domain/repositories/vault_repository.dart';
import '../../../../theme/app_theme.dart';
import '../view_models/settings_view_model.dart';
import 'settings_sections.dart';

/// Adaptive App Settings view implementing Option A (`General`, `Security`,
/// `About`) with Light/Dark parity, HIG top-left Back (`<`), and 2-pane
/// **Tabletop** & **Book-Pose** fold splits.
class SettingsView extends StatefulWidget {
  const SettingsView({
    super.key,
    required this.preferencesRepository,
    required this.vaultRepository,
    this.embedded = false,
    this.onToggleSidebar,
    this.leadingChromeClearance = 0.0,
    this.postureOverride,
  });

  final PreferencesRepository preferencesRepository;
  final VaultRepository vaultRepository;
  final bool embedded;
  final VoidCallback? onToggleSidebar;
  final double leadingChromeClearance;
  final FoldPostureGeometry? postureOverride;

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  late final SettingsViewModel _vm;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _vm = SettingsViewModel(
      preferencesRepository: widget.preferencesRepository,
      vaultRepository: widget.vaultRepository,
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fold = widget.postureOverride ?? FoldPostureGeometry.of(context);
    return ListenableBuilder(
      listenable: _vm,
      builder: (context, _) {
        final body = fold.isHalfOpened
            ? _FoldSplitSettingsBody(
                fold: fold,
                vm: _vm,
                embedded: widget.embedded,
                onToggleSidebar: widget.onToggleSidebar,
                leadingChromeClearance: widget.leadingChromeClearance,
              )
            : _SinglePaneSettingsBody(
                vm: _vm,
                embedded: widget.embedded,
                onToggleSidebar: widget.onToggleSidebar,
                leadingChromeClearance: widget.leadingChromeClearance,
                scrollController: _scrollController,
              );

        if (widget.embedded) {
          return Scaffold(backgroundColor: Colors.transparent, body: body);
        }

        return Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          body: Stack(
            fit: StackFit.expand,
            children: [const StudioAdaptiveBackdrop(), body],
          ),
        );
      },
    );
  }
}

class _SettingsHeaderBar extends StatelessWidget {
  const _SettingsHeaderBar({
    required this.embedded,
    this.onToggleSidebar,
    this.leadingChromeClearance = 0.0,
  });

  final bool embedded;
  final VoidCallback? onToggleSidebar;
  final double leadingChromeClearance;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);

    return Row(
      children: [
        if (embedded && onToggleSidebar != null) ...[
          GlassIconButton(
            semanticLabel: 'Show Sidebar',
            useOwnLayer: true,
            icon: GlassIcon.sidebarLeft(size: 18, color: labelPrimary),
            onPressed: onToggleSidebar,
          ),
          const SizedBox(width: 12),
        ] else if (embedded && leadingChromeClearance > 0) ...[
          AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            width: leadingChromeClearance,
          ),
        ] else if (!embedded) ...[
          GlassIconButton(
            semanticLabel: 'Back',
            useOwnLayer: true,
            icon: GlassIcon.chevronLeft(size: 18, color: labelPrimary),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 12),
        ],
        Text(
          'Settings',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.65,
            color: labelPrimary,
          ),
        ),
      ],
    );
  }
}

class _SinglePaneSettingsBody extends StatelessWidget {
  const _SinglePaneSettingsBody({
    required this.vm,
    required this.embedded,
    required this.scrollController,
    this.onToggleSidebar,
    this.leadingChromeClearance = 0.0,
  });

  final SettingsViewModel vm;
  final bool embedded;
  final VoidCallback? onToggleSidebar;
  final double leadingChromeClearance;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) {
    final topSafe = AppTheme.topChromeSafeInset(context);
    final topChromeH = topSafe + 68.0;

    return SafeArea(
      top: false,
      left: !embedded,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: GlassScrollEdgeEffect(
                style: GlassScrollEdgeStyle.blur,
                fadeBottom: false,
                topFadeHeight: topChromeH + 18,
                maxSigma: 12,
                child: ListView(
                  controller: scrollController,
                  padding: EdgeInsets.fromLTRB(20, topChromeH + 14, 20, 36),
                  children: [
                    for (final cat in SettingsCategory.values) ...[
                      SettingsCategoryCards(
                        category: cat,
                        preferences: vm.preferences,
                        capabilities: vm.capabilities,
                        onThemeModeChanged: vm.setThemeMode,
                        onGlassOpticalProfileChanged: vm.setGlassOpticalProfile,
                        onDeleteOriginalsChanged:
                            vm.setDeleteOriginalsByDefault,
                        onAutoLockBackgroundChanged: vm.setAutoLockOnBackground,
                        onLockOnFoldChanged: vm.setLockOnFold,
                        onBlockScreenCaptureChanged: vm.setBlockScreenCapture,
                        onShowMediaInfoChanged:
                            vm.setShowMediaInfoOnLockScreen,
                        onPickSyncedFolder: vm.pickSyncedFolder,
                        onClearSyncedFolder: vm.clearSyncedFolder,
                      ),
                      const SizedBox(height: 22),
                    ],
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: topSafe,
            left: 0,
            right: 0,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: _SettingsHeaderBar(
                embedded: embedded,
                onToggleSidebar: onToggleSidebar,
                leadingChromeClearance: leadingChromeClearance,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tabletop (categories above hinge, active card below) & Book-Pose (categories
/// left of hinge, active card right) 2-pane Settings split.
class _FoldSplitSettingsBody extends StatelessWidget {
  const _FoldSplitSettingsBody({
    required this.fold,
    required this.vm,
    required this.embedded,
    this.onToggleSidebar,
    this.leadingChromeClearance = 0.0,
  });

  final FoldPostureGeometry fold;
  final SettingsViewModel vm;
  final bool embedded;
  final VoidCallback? onToggleSidebar;
  final double leadingChromeClearance;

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
        ? const Color(0x28FFFFFF)
        : const Color(0x16000000);
    final pad = MediaQuery.paddingOf(context);
    final topSafe = AppTheme.topChromeSafeInset(context);

    final categoriesPane = Padding(
      padding: EdgeInsets.fromLTRB(20, topSafe + 12, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SettingsHeaderBar(
            embedded: embedded,
            onToggleSidebar: onToggleSidebar,
            leadingChromeClearance: leadingChromeClearance,
          ),
          const SizedBox(height: 16),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                for (final cat in SettingsCategory.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Semantics(
                      button: true,
                      selected: vm.selectedCategory == cat,
                      label: cat.label,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => vm.selectCategory(cat),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 140),
                          height: 46,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: BoxDecoration(
                            color: vm.selectedCategory == cat
                                ? selectedFill
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  cat.label,
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: vm.selectedCategory == cat
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: vm.selectedCategory == cat
                                        ? labelPrimary
                                        : labelSecondary,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: labelTertiary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    final detailPane = SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        fold.isBookHalfOpened ? topSafe + 16 : 16,
        20,
        pad.bottom + 20,
      ),
      child: SettingsCategoryCards(
        category: vm.selectedCategory,
        preferences: vm.preferences,
        capabilities: vm.capabilities,
        onThemeModeChanged: vm.setThemeMode,
        onGlassOpticalProfileChanged: vm.setGlassOpticalProfile,
        onDeleteOriginalsChanged: vm.setDeleteOriginalsByDefault,
        onAutoLockBackgroundChanged: vm.setAutoLockOnBackground,
        onLockOnFoldChanged: vm.setLockOnFold,
        onBlockScreenCaptureChanged: vm.setBlockScreenCapture,
        onShowMediaInfoChanged: vm.setShowMediaInfoOnLockScreen,
        onPickSyncedFolder: vm.pickSyncedFolder,
        onClearSyncedFolder: vm.clearSyncedFolder,
      ),
    );

    return HingeSplitDeckLayout(
      postureOverride: fold,
      primaryPane: categoriesPane,
      secondaryDeck: detailPane,
    );
  }
}
