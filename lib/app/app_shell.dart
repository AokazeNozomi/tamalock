import 'dart:async';
import 'dart:math' as math;

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../features/settings/preferences_controller.dart';
import '../features/vault/box_catalog_controller.dart';
import '../features/vault/vault_providers.dart';
import '../features/workspace/workspace_item_router.dart';
import '../platform/tamalock_platform_bridge.dart';
import 'app_router.dart';
import '../i18n/strings.g.dart';
import '../shared/theme.dart';

/// Root application widget initializing preferences, vault catalog, and pending
/// share-target batches once on startup.
class TamalockApp extends ConsumerStatefulWidget {
  const TamalockApp({
    super.key,
    this.autoInitialize = true,
    this.themeModeOverride,
    this.glassOpticalProfileOverride,
  });

  final bool autoInitialize;
  final ThemeMode? themeModeOverride;
  final GlassOpticalProfile? glassOpticalProfileOverride;

  @override
  ConsumerState<TamalockApp> createState() => _TamalockAppState();
}

class _TamalockAppState extends ConsumerState<TamalockApp> {
  @override
  void initState() {
    super.initState();
    if (widget.autoInitialize) {
      unawaited(_initializeSafely());
    }
  }

  Future<void> _initializeSafely() async {
    try {
      await ref.read(preferencesControllerProvider.notifier).load();
      if (!mounted) return;
      final prefs = ref.read(preferencesControllerProvider);
      await ref
          .read(boxCatalogControllerProvider.notifier)
          .initialize(
            initialSyncedFolderPath: prefs.syncedFolderPath,
            syncedFolderDisabled: prefs.syncedFolderDisabled,
          );
      if (!mounted) return;
      await ref.read(shareTargetServiceProvider).drainPendingOnStartup();
    } catch (_) {
      // Errors are surfaced via BoxCatalogState.errorMessage / WorkspaceView.
    }
  }

  @override
  Widget build(BuildContext context) {
    return TamalockMaterialShell(
      themeModeOverride: widget.themeModeOverride,
      glassOpticalProfileOverride: widget.glassOpticalProfileOverride,
    );
  }
}

/// Root Liquid Glass + Fold Continuity + `auto_route` shell for [TamalockApp].
///
/// When [home] is omitted, mounts `MaterialApp.router` backed by
/// [appRouterConfigProvider] with typed `auto_route` routes,
/// [BoxUnlockedGuard], [RouterLockoutEffect], and [BoxModalLockoutObserver].
class TamalockMaterialShell extends ConsumerWidget {
  const TamalockMaterialShell({
    super.key,
    this.home,
    this.themeModeOverride,
    this.glassOpticalProfileOverride,
    this.title,
  });

  final Widget? home;
  final ThemeMode? themeModeOverride;
  final GlassOpticalProfile? glassOpticalProfileOverride;
  final String? title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(
      preferencesControllerProvider.select(
        (p) => (
          themeMode: p.themeMode,
          glassOpticalProfile: p.glassOpticalProfile,
        ),
      ),
    );
    final glassProfile =
        glassOpticalProfileOverride ??
        appearance.glassOpticalProfile.toGlassOpticalProfile();
    final modalObserver = ref.watch(boxModalLockoutObserverProvider);

    Widget wrapBuilder(BuildContext context, Widget? child) {
      return MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(platformBrightness: Theme.of(context).brightness),
        child: WorkspaceNavigationScope(
          navigation: home == null
              ? const AutoRouteWorkspaceNavigation()
              : const NavigatorWorkspaceNavigation(),
          child: child!,
        ),
      );
    }

    Widget buildShell(BuildContext shellContext) {
      final resolvedTitle = title ?? shellContext.t.app.appName;
      final locale = TranslationProvider.of(shellContext).flutterLocale;
      final Widget app;
      if (home == null) {
        final routerConfig = ref.watch(appRouterConfigProvider);
        app = MaterialApp.router(
          title: resolvedTitle,
          debugShowCheckedModeBanner: false,
          locale: locale,
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          themeMode:
              themeModeOverride ?? appearance.themeMode.toFlutterThemeMode(),
          theme: AppTheme.lightTheme(),
          darkTheme: AppTheme.darkTheme(),
          routerConfig: routerConfig,
          builder: wrapBuilder,
        );
      } else {
        app = MaterialApp(
          title: resolvedTitle,
          debugShowCheckedModeBanner: false,
          locale: locale,
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          themeMode:
              themeModeOverride ?? appearance.themeMode.toFlutterThemeMode(),
          theme: AppTheme.lightTheme(),
          darkTheme: AppTheme.darkTheme(),
          navigatorObservers: [modalObserver],
          builder: wrapBuilder,
          home: home,
        );
      }

      return GlassTheme(
        data: GlassThemeData(
          profile: glassProfile,
          respectSystemAccessibility: true,
          accentColor: AppTheme.accentBlue,
        ),
        child: FoldContinuityObserver(child: app),
      );
    }

    final hasProvider =
        context
            .dependOnInheritedWidgetOfExactType<
              InheritedLocaleData<AppLocale, Translations>
            >() !=
        null;
    if (!hasProvider) {
      return TranslationProvider(child: Builder(builder: buildShell));
    }
    return buildShell(context);
  }
}

/// Observes application lifecycle, OS session lock events, and foldable window
/// metric transitions across all 6 platforms:
/// - **Background auto-lock**: Locks all boxes when entering background/hidden
///   if `preferences.autoLockOnBackground` is enabled.
/// - **OS Session Lock**: Locks all boxes immediately on Windows `Win+L`
///   (`WM_WTSSESSION_CHANGE`) or Linux D-Bus `login1`/`ScreenSaver` lock.
/// - **Live CRDT resume sync**: Calls `syncUnlockedBoxes()` on resume to merge
///   any `.tmm` ops written by Share/Files extensions or sync.
/// - **Lock on Fold**: Detects unfolded -> folded-cover transitions (including
///   tall Android foldables like Galaxy Z Fold where cover height > 720dp) and
///   native hinge-closed events, immediately locking all boxes when
///   `preferences.lockOnFold` is enabled.
class FoldContinuityObserver extends ConsumerStatefulWidget {
  const FoldContinuityObserver({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<FoldContinuityObserver> createState() =>
      _FoldContinuityObserverState();
}

class _FoldContinuityObserverState extends ConsumerState<FoldContinuityObserver>
    with WidgetsBindingObserver {
  TamalockPlatformBridge? _boundBridge;
  double? _prevMinDim;
  double? _prevMaxDim;
  bool _prevWasHalfOpened = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual<TamalockPlatformBridge>(platformBridgeProvider, (
      prev,
      next,
    ) {
      _unbindNativeEvents(prev);
      _bindNativeEvents(next);
    }, fireImmediately: true);
  }

  void _bindNativeEvents(TamalockPlatformBridge bridge) {
    _boundBridge = bridge;
    bridge.setHingeFoldedHandler(() {
      if (!mounted) return;
      if (ref.read(preferencesControllerProvider).lockOnFold &&
          ref.read(hasAnyUnlockedBoxProvider)) {
        unawaited(
          ref
              .read(boxCatalogControllerProvider.notifier)
              .lockAllBoxes()
              .catchError((Object _) {}),
        );
      }
    });
    bridge.setOsSessionLockedHandler(() {
      if (!mounted) return;
      if (ref.read(hasAnyUnlockedBoxProvider)) {
        unawaited(
          ref
              .read(boxCatalogControllerProvider.notifier)
              .lockAllBoxes()
              .catchError((Object _) {}),
        );
      }
    });
  }

  void _unbindNativeEvents(TamalockPlatformBridge? bridge) {
    bridge?.setHingeFoldedHandler(null);
    bridge?.setOsSessionLockedHandler(null);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.maybeOf(context);
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _evaluateFoldTransition(MediaQuery.maybeOf(context));
    });
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _evaluateFoldTransition(MediaQuery.maybeOf(context));
    });
  }

  void _evaluateFoldTransition(MediaQueryData? mq) {
    if (mq == null) return;
    // Never trigger metric-based lockAllBoxes() on macOS, Windows, Linux, or
    // non-foldable devices (e.g. desktop window resizes or iPad Slide Over).
    if (!ref.read(vaultCapabilitiesProvider).supportsFoldPostures) {
      _prevMinDim = null;
      _prevMaxDim = null;
      _prevWasHalfOpened = false;
      return;
    }

    final fold = FoldPostureGeometry.fromMediaQuery(mq);
    final currMinDim = math.min(mq.size.width, mq.size.height);
    final currMaxDim = math.max(mq.size.width, mq.size.height);

    final prevMin = _prevMinDim;
    final prevMax = _prevMaxDim;
    final prevHalfOpened = _prevWasHalfOpened;

    _prevMinDim = currMinDim;
    _prevMaxDim = currMaxDim;
    _prevWasHalfOpened = fold.isHalfOpened;

    if (prevMin == null || prevMax == null) return;

    // Reject 90° orientation swaps (e.g. phone landscape 852x393 -> portrait
    // 393x852) where (minDim, maxDim) remain unchanged.
    final isOrientationSwap =
        (currMinDim - prevMin).abs() < 1.0 &&
        (currMaxDim - prevMax).abs() < 1.0 &&
        fold.isHalfOpened == prevHalfOpened;
    if (isOrientationSwap) return;

    // Genuine fold-shut collapse: physical inner screen contracted down to a
    // narrow cover screen (< 500dp short side), or exited half-opened posture
    // into a narrow cover screen.
    final unfoldedCollapsed =
        prevMin >= 560.0 && !fold.isHalfOpened && currMinDim < 500.0;
    final halfOpenedCollapsed =
        prevHalfOpened && !fold.isHalfOpened && currMinDim < 500.0;

    if ((unfoldedCollapsed || halfOpenedCollapsed) &&
        ref.read(preferencesControllerProvider).lockOnFold &&
        ref.read(hasAnyUnlockedBoxProvider)) {
      unawaited(
        ref
            .read(boxCatalogControllerProvider.notifier)
            .lockAllBoxes()
            .catchError((Object _) {}),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    final prefs = ref.read(preferencesControllerProvider);
    if ((state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden) &&
        prefs.autoLockOnBackground &&
        ref.read(hasAnyUnlockedBoxProvider)) {
      unawaited(
        ref
            .read(boxCatalogControllerProvider.notifier)
            .lockAllBoxes()
            .catchError((Object _) {}),
      );
    } else if (state == AppLifecycleState.resumed &&
        ref.read(boxCatalogControllerProvider).isInitialized) {
      unawaited(
        ref
            .read(boxCatalogControllerProvider.notifier)
            .syncUnlockedBoxes()
            .catchError((Object _) {}),
      );
    }
  }

  @override
  void dispose() {
    _unbindNativeEvents(_boundBridge);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
