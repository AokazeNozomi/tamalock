import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/strings.g.dart';
import '../../shared/theme.dart';
import '../vault/box_catalog_controller.dart';
import 'preferences_controller.dart';
import 'settings_model.dart';
import 'settings_sections.dart';

Future<void> _pickSyncedFolder(BuildContext context, WidgetRef ref) async {
  try {
    final picked = await ref
        .read(boxCatalogControllerProvider.notifier)
        .pickAndConfigureSyncedFolder();
    if (!context.mounted) return;
    if (picked != null && picked.isNotEmpty) {
      await ref
          .read(preferencesControllerProvider.notifier)
          .setSyncedFolderPath(picked);
    }
  } catch (_) {
    // Ignore cancelled or failed folder picker operations gracefully.
  }
}

Future<void> _clearSyncedFolder(BuildContext context, WidgetRef ref) async {
  try {
    await ref
        .read(boxCatalogControllerProvider.notifier)
        .setSyncedFolderPath(null);
    if (!context.mounted) return;
    await ref
        .read(preferencesControllerProvider.notifier)
        .setSyncedFolderPath(null);
  } catch (_) {
    // Ignore transient errors while clearing synced folder preference.
  }
}

/// Adaptive App Settings view (`General`, `Security`, `About`) with
/// Light/Dark parity, HIG top-left Back (`<`), and 2-pane **Tabletop** &
/// **Book-Pose** fold splits.
@RoutePage()
class SettingsView extends ConsumerStatefulWidget {
  const SettingsView({
    super.key,
    this.embedded = false,
    this.onToggleSidebar,
    this.onBack,
    this.onPromoteToEmbedded,
    this.leadingChromeClearance = 0.0,
    this.postureOverride,
  });

  final bool embedded;
  final VoidCallback? onToggleSidebar;
  final VoidCallback? onBack;
  final VoidCallback? onPromoteToEmbedded;
  final double leadingChromeClearance;
  final FoldPostureGeometry? postureOverride;

  @override
  ConsumerState<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends ConsumerState<SettingsView> {
  final ScrollController _scrollController = ScrollController();
  bool _promotingToEmbedded = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _maybePromoteToEmbedded(BuildContext context, FoldPostureGeometry fold) {
    final onPromoteToEmbedded = widget.onPromoteToEmbedded;
    if (widget.embedded ||
        _promotingToEmbedded ||
        onPromoteToEmbedded == null) {
      return;
    }
    final router = StackRouterScope.of(context)?.controller;
    final routeName = context
        .dependOnInheritedWidgetOfExactType<RouteDataScope>()
        ?.routeData
        .name;
    if (router == null || routeName == null) return;
    if (!Navigator.of(context).canPop()) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
    final spec = AdaptiveLayoutSpec.fromSize(
      MediaQuery.sizeOf(context),
      fold: fold,
    );
    final hasBoxes = ref.read(boxCatalogControllerProvider).boxes.isNotEmpty;
    if ((spec.usesSidebar || fold.isBookHalfOpened) && hasBoxes) {
      _promotingToEmbedded = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        onPromoteToEmbedded();
        router.removeWhere((r) => r.name == routeName);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final fold = widget.postureOverride ?? FoldPostureGeometry.of(context);
    _maybePromoteToEmbedded(context, fold);
    final body = fold.isHalfOpened
        ? _FoldSplitSettingsBody(
            fold: fold,
            embedded: widget.embedded,
            onToggleSidebar: widget.onToggleSidebar,
            onBack: widget.onBack,
            leadingChromeClearance: widget.leadingChromeClearance,
          )
        : _SinglePaneSettingsBody(
            embedded: widget.embedded,
            onToggleSidebar: widget.onToggleSidebar,
            onBack: widget.onBack,
            leadingChromeClearance: widget.leadingChromeClearance,
            scrollController: _scrollController,
          );

    if (widget.embedded) {
      return Scaffold(backgroundColor: Colors.transparent, body: body);
    }

    final isApple =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.iOS);
    return CallbackShortcuts(
      bindings: {
        SingleActivator(
          LogicalKeyboardKey.comma,
          meta: isApple,
          control: !isApple,
        ): () {},
      },
      child: Focus(
        autofocus: true,
        child: Semantics(
          explicitChildNodes: true,
          child: Scaffold(
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            body: Stack(
              fit: StackFit.expand,
              children: [const StudioAdaptiveBackdrop(), body],
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingsHeaderBar extends StatelessWidget {
  const _SettingsHeaderBar({
    required this.embedded,
    this.onToggleSidebar,
    this.onBack,
    this.leadingChromeClearance = 0.0,
  });

  final bool embedded;
  final VoidCallback? onToggleSidebar;
  final VoidCallback? onBack;
  final double leadingChromeClearance;

  @override
  Widget build(BuildContext context) {
    final labelPrimary = GlassTheme.colorsOf(context).labelPrimary;

    return Row(
      children: [
        if (embedded && onToggleSidebar != null) ...[
          GlassIconButton(
            semanticLabel: context.t.app.common.showSidebar,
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
            semanticLabel: context.t.app.common.back,
            useOwnLayer: true,
            icon: GlassIcon.chevronLeft(size: 18, color: labelPrimary),
            onPressed: onBack ?? () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 12),
        ],
        Text(
          context.t.app.common.settings,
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

class _SinglePaneSettingsBody extends ConsumerWidget {
  const _SinglePaneSettingsBody({
    required this.embedded,
    required this.scrollController,
    this.onToggleSidebar,
    this.onBack,
    this.leadingChromeClearance = 0.0,
  });

  final bool embedded;
  final VoidCallback? onToggleSidebar;
  final VoidCallback? onBack;
  final double leadingChromeClearance;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(preferencesControllerProvider);
    final caps = ref.watch(vaultCapabilitiesProvider);
    final prefsController = ref.read(preferencesControllerProvider.notifier);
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
                        preferences: prefs,
                        capabilities: caps,
                        onThemeModeChanged: prefsController.setThemeMode,
                        onGlassOpticalProfileChanged:
                            prefsController.setGlassOpticalProfile,
                        onDeleteOriginalsChanged:
                            prefsController.setDeleteOriginalsByDefault,
                        onAutoLockBackgroundChanged:
                            prefsController.setAutoLockOnBackground,
                        onLockOnFoldChanged: prefsController.setLockOnFold,
                        onBlockScreenCaptureChanged:
                            prefsController.setBlockScreenCapture,
                        onShowMediaInfoChanged:
                            prefsController.setShowMediaInfoOnLockScreen,
                        onPickSyncedFolder: () =>
                            _pickSyncedFolder(context, ref),
                        onClearSyncedFolder: () =>
                            _clearSyncedFolder(context, ref),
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
                onBack: onBack,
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
class _FoldSplitSettingsBody extends ConsumerStatefulWidget {
  const _FoldSplitSettingsBody({
    required this.fold,
    required this.embedded,
    this.onToggleSidebar,
    this.onBack,
    this.leadingChromeClearance = 0.0,
  });

  final FoldPostureGeometry fold;
  final bool embedded;
  final VoidCallback? onToggleSidebar;
  final VoidCallback? onBack;
  final double leadingChromeClearance;

  @override
  ConsumerState<_FoldSplitSettingsBody> createState() =>
      _FoldSplitSettingsBodyState();
}

class _FoldSplitSettingsBodyState
    extends ConsumerState<_FoldSplitSettingsBody> {
  SettingsCategory _selectedCategory = SettingsCategory.general;

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(preferencesControllerProvider);
    final caps = ref.watch(vaultCapabilitiesProvider);
    final prefsController = ref.read(preferencesControllerProvider.notifier);

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = GlassTheme.colorsOf(context);
    final labelPrimary = colors.labelPrimary;
    final labelSecondary = colors.labelSecondary;
    final labelTertiary = colors.labelTertiary;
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
            embedded: widget.embedded,
            onToggleSidebar: widget.onToggleSidebar,
            onBack: widget.onBack,
            leadingChromeClearance: widget.leadingChromeClearance,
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
                      selected: _selectedCategory == cat,
                      label: cat.localizedLabel(context.t),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          if (_selectedCategory == cat) return;
                          setState(() => _selectedCategory = cat);
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 140),
                          height: 46,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: BoxDecoration(
                            color: _selectedCategory == cat
                                ? selectedFill
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  cat.localizedLabel(context.t),
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: _selectedCategory == cat
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: _selectedCategory == cat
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
        widget.fold.isBookHalfOpened ? topSafe + 16 : 16,
        20,
        pad.bottom + 20,
      ),
      child: SettingsCategoryCards(
        category: _selectedCategory,
        preferences: prefs,
        capabilities: caps,
        onThemeModeChanged: prefsController.setThemeMode,
        onGlassOpticalProfileChanged: prefsController.setGlassOpticalProfile,
        onDeleteOriginalsChanged: prefsController.setDeleteOriginalsByDefault,
        onAutoLockBackgroundChanged: prefsController.setAutoLockOnBackground,
        onLockOnFoldChanged: prefsController.setLockOnFold,
        onBlockScreenCaptureChanged: prefsController.setBlockScreenCapture,
        onShowMediaInfoChanged: prefsController.setShowMediaInfoOnLockScreen,
        onPickSyncedFolder: () => _pickSyncedFolder(context, ref),
        onClearSyncedFolder: () => _clearSyncedFolder(context, ref),
      ),
    );

    return HingeSplitDeckLayout(
      postureOverride: widget.fold,
      primaryPane: categoriesPane,
      secondaryDeck: detailPane,
    );
  }
}
