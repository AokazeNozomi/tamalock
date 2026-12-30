import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../core/models/vault_models.dart';
import '../features/box_settings/box_settings_view.dart';
import '../features/file_viewer/file_viewer_view.dart';
import '../features/manga_reader/manga_reader_view.dart';
import '../features/media_gallery/media_gallery_view.dart';
import '../features/media_playback/audio_player/audio_player_view.dart';
import '../features/media_playback/video_player/video_player_view.dart';
import '../features/vault/media_viewer_backdrop.dart';
import '../features/photo_viewer/photo_viewer_view.dart';
import '../features/settings/settings_view.dart';
import '../features/vault/box_catalog_controller.dart';
import '../features/vault/box_modal_lockout.dart';
import '../features/workspace/workspace_controller.dart';
import '../features/workspace/workspace_item_router.dart';
import 'app_router.gr.dart';

export '../features/vault/box_modal_lockout.dart';
export 'app_router.gr.dart';

part 'app_router.g.dart';

/// Maps a generated route's args object to its owning [BoxRouteScope], or
/// `null` for routes that are not gated on an unlocked box (such as
/// `WorkspaceRoute`, `SettingsRoute`, and `BoxSettingsRoute`).
BoxRouteScope? boxRouteScopeForArgs(Object? args) {
  return switch (args) {
    PhotoViewerRouteArgs(:final boxId) => BoxRouteScope.single(boxId),
    MediaGalleryRouteArgs(:final boxId) => BoxRouteScope.single(boxId),
    VideoPlayerRouteArgs(:final boxId) => BoxRouteScope.single(boxId),
    AudioPlayerRouteArgs(:final boxId) => BoxRouteScope.single(boxId),
    MangaReaderRouteArgs(:final boxId) => BoxRouteScope.single(boxId),
    FileViewerRouteArgs(:final boxId) => BoxRouteScope.single(boxId),
    _ => null,
  };
}

/// Entry-only `auto_route` guard preventing navigation into decrypted viewer
/// or player routes when their owning box is locked.
class BoxUnlockedGuard extends AutoRouteGuard {
  const BoxUnlockedGuard({required this.isBoxUnlocked});

  final bool Function(String boxId) isBoxUnlocked;

  @override
  void onNavigation(NavigationResolver resolver, StackRouter router) {
    final scope = boxRouteScopeForArgs(resolver.route.args);
    if (scope == null || scope.boxIds.every(isBoxUnlocked)) {
      resolver.next(true);
    } else {
      resolver.next(false);
    }
  }
}

/// Root typed `auto_route` router for Tamalock.
@AutoRouterConfig(replaceInRouteName: 'View,Route')
class AppRouter extends RootStackRouter {
  AppRouter({required this.boxUnlockedGuard, super.navigatorKey});

  final BoxUnlockedGuard boxUnlockedGuard;

  @override
  RouteType get defaultRouteType => const RouteType.adaptive();

  @override
  List<AutoRoute> get routes => [
    AutoRoute(page: WorkspaceRoute.page, path: '/', initial: true),
    AutoRoute(page: SettingsRoute.page, path: '/settings'),
    AutoRoute(page: BoxSettingsRoute.page, path: '/box-settings'),
    CustomRoute<bool>(
      page: PhotoViewerRoute.page,
      path: '/photo-viewer',
      guards: [boxUnlockedGuard],
      opaque: false,
      barrierColor: Colors.transparent,
      duration: const Duration(milliseconds: 300),
      reverseDuration: const Duration(milliseconds: 260),
      transitionsBuilder: buildMediaViewerRouteTransition,
    ),
    CustomRoute<bool>(
      page: MediaGalleryRoute.page,
      path: '/media-gallery',
      guards: [boxUnlockedGuard],
      opaque: false,
      barrierColor: Colors.transparent,
      duration: const Duration(milliseconds: 300),
      reverseDuration: const Duration(milliseconds: 260),
      transitionsBuilder: buildMediaViewerRouteTransition,
    ),
    AutoRoute(
      page: VideoPlayerRoute.page,
      path: '/video-player',
      guards: [boxUnlockedGuard],
    ),
    AutoRoute(
      page: AudioPlayerRoute.page,
      path: '/audio-player',
      guards: [boxUnlockedGuard],
    ),
    AutoRoute(
      page: MangaReaderRoute.page,
      path: '/manga-reader',
      guards: [boxUnlockedGuard],
    ),
    AutoRoute(
      page: FileViewerRoute.page,
      path: '/file-viewer',
      guards: [boxUnlockedGuard],
    ),
  ];
}

/// Live mid-session lockout effect removing **only** stacked routes whose
/// [BoxRouteScope] intersects the locked box (never popping unrelated routes
/// stacked above a viewer).
class RouterLockoutEffect {
  RouterLockoutEffect({
    required this._router,
    required Stream<String?> onBoxLocking,
  }) {
    _sub = onBoxLocking.listen(_handleLock);
  }

  final AppRouter _router;
  late final StreamSubscription<String?> _sub;

  void _handleLock(String? lockedBoxId) {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _removeLockedRoutes(lockedBoxId);
      });
    } else {
      _removeLockedRoutes(lockedBoxId);
    }
  }

  void _removeLockedRoutes(String? lockedBoxId) {
    _router.removeWhere((routeData) {
      if (routeData.name == WorkspaceRoute.name) return false;
      final scope = boxRouteScopeForArgs(routeData.args);
      return scope != null && scope.intersects(lockedBoxId);
    });
  }

  void dispose() {
    unawaited(_sub.cancel());
  }
}

/// App-scoped Riverpod [AppRouter] wired with entry [BoxUnlockedGuard] and
/// live [RouterLockoutEffect] (subscribing after [boxModalLockoutObserverProvider]
/// so box-scoped modals evict before stacked pages).
@Riverpod(keepAlive: true)
AppRouter appRouter(Ref ref) {
  // Ensure modal observer attaches to onBoxLocking before page eviction.
  ref.watch(boxModalLockoutObserverProvider);
  final catalog = ref.watch(boxCatalogControllerProvider.notifier);
  final router = AppRouter(
    boxUnlockedGuard: BoxUnlockedGuard(
      isBoxUnlocked: (boxId) {
        final target = boxId.toLowerCase();
        return ref
            .read(boxCatalogControllerProvider)
            .boxes
            .any((b) => b.id.toLowerCase() == target && b.isUnlocked);
      },
    ),
  );
  final effect = RouterLockoutEffect(
    router: router,
    onBoxLocking: catalog.onBoxLocking,
  );
  ref.onDispose(() {
    effect.dispose();
    router.dispose();
  });
  return router;
}

/// Stable `RouterConfig` surviving theme/glass-profile changes.
@Riverpod(keepAlive: true)
RouterConfig<UrlState> appRouterConfig(Ref ref) {
  final router = ref.watch(appRouterProvider);
  return router.config(
    navigatorObservers: () => [ref.read(boxModalLockoutObserverProvider)],
  );
}

/// Typed `auto_route` implementation of [WorkspaceNavigation] injected into
/// the widget tree by `TamalockMaterialShell`.
class AutoRouteWorkspaceNavigation implements WorkspaceNavigation {
  const AutoRouteWorkspaceNavigation();

  @override
  void openSettings(BuildContext context) {
    final router = StackRouterScope.of(context)?.controller;
    if (router == null) return;
    if (router.stack.any((r) => r.name == SettingsRoute.name)) return;
    final workspace = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(workspaceControllerProvider.notifier);
    unawaited(
      router.push(
        SettingsRoute(onPromoteToEmbedded: workspace.openEmbeddedSettings),
      ),
    );
  }

  @override
  void removeSettingsIfPresent(BuildContext context) {
    final router = StackRouterScope.of(context)?.controller;
    if (router == null) return;
    router.removeWhere((r) => r.name == SettingsRoute.name);
  }

  @override
  void openBoxSettings(BuildContext context, BoxSummary box) {
    final router = StackRouterScope.of(context)?.controller;
    if (router == null) return;
    unawaited(router.push(BoxSettingsRoute(box: box)));
  }

  @override
  Future<void> openMediaGallery(
    BuildContext context, {
    required String boxId,
    required List<VaultItem> items,
    required int initialIndex,
  }) async {
    final router = StackRouterScope.of(context)?.controller;
    if (router == null) return;
    await router.push<bool>(
      MediaGalleryRoute(boxId: boxId, items: items, initialIndex: initialIndex),
    );
  }

  @override
  Future<void> openPhotoViewer(
    BuildContext context, {
    required String boxId,
    required List<VaultItem> photos,
    required int initialIndex,
  }) async {
    final router = StackRouterScope.of(context)?.controller;
    if (router == null) return;
    await router.push<bool>(
      PhotoViewerRoute(
        boxId: boxId,
        photos: photos,
        initialIndex: initialIndex,
      ),
    );
  }

  @override
  Future<void> openVideoPlayer(
    BuildContext context, {
    required String boxId,
    required VaultItem item,
    required List<VaultItem> siblingVideos,
  }) async {
    final router = StackRouterScope.of(context)?.controller;
    if (router == null) return;
    await router.push<void>(
      VideoPlayerRoute(boxId: boxId, item: item, siblingVideos: siblingVideos),
    );
  }

  @override
  Future<void> openAudioPlayer(
    BuildContext context, {
    required String boxId,
    required VaultItem item,
    required List<VaultItem> siblingAudioItems,
  }) async {
    final router = StackRouterScope.of(context)?.controller;
    if (router == null) return;
    await router.push<void>(
      AudioPlayerRoute(
        boxId: boxId,
        item: item,
        siblingAudioItems: siblingAudioItems,
      ),
    );
  }

  @override
  Future<void> openMangaReader(
    BuildContext context, {
    required String boxId,
    required VaultItem item,
  }) async {
    final router = StackRouterScope.of(context)?.controller;
    if (router == null) return;
    await router.push<void>(MangaReaderRoute(boxId: boxId, item: item));
  }

  @override
  Future<void> openFileViewer(
    BuildContext context, {
    required String boxId,
    required VaultItem item,
  }) async {
    final router = StackRouterScope.of(context)?.controller;
    if (router == null) return;
    await router.push<bool>(FileViewerRoute(boxId: boxId, item: item));
  }
}

/// `Navigator`-backed implementation of [WorkspaceNavigation] used when
/// `TamalockMaterialShell(home: ...)` runs without `MaterialApp.router`.
class NavigatorWorkspaceNavigation implements WorkspaceNavigation {
  const NavigatorWorkspaceNavigation();

  PageRoute<T> _mediaViewerRoute<T>(WidgetBuilder builder) {
    return PageRouteBuilder<T>(
      opaque: false,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (context, animation, secondaryAnimation) => builder(context),
      transitionsBuilder: buildMediaViewerRouteTransition,
    );
  }

  @override
  void openSettings(BuildContext context) {
    unawaited(
      Navigator.of(context)
          .push<void>(MaterialPageRoute(builder: (_) => const SettingsView())),
    );
  }

  @override
  void removeSettingsIfPresent(BuildContext context) {}

  @override
  void openBoxSettings(BuildContext context, BoxSummary box) {
    unawaited(
      Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => BoxSettingsView(box: box)),
      ),
    );
  }

  @override
  Future<void> openMediaGallery(
    BuildContext context, {
    required String boxId,
    required List<VaultItem> items,
    required int initialIndex,
  }) => Navigator.of(context).push<bool>(
    _mediaViewerRoute<bool>(
      (_) => MediaGalleryView(
        boxId: boxId,
        items: items,
        initialIndex: initialIndex,
      ),
    ),
  );

  @override
  Future<void> openPhotoViewer(
    BuildContext context, {
    required String boxId,
    required List<VaultItem> photos,
    required int initialIndex,
  }) => Navigator.of(context).push<bool>(
    _mediaViewerRoute<bool>(
      (_) => PhotoViewerView(
        boxId: boxId,
        photos: photos,
        initialIndex: initialIndex,
      ),
    ),
  );

  @override
  Future<void> openVideoPlayer(
    BuildContext context, {
    required String boxId,
    required VaultItem item,
    required List<VaultItem> siblingVideos,
  }) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => VideoPlayerView(
        boxId: boxId,
        item: item,
        siblingVideos: siblingVideos,
      ),
    ),
  );

  @override
  Future<void> openAudioPlayer(
    BuildContext context, {
    required String boxId,
    required VaultItem item,
    required List<VaultItem> siblingAudioItems,
  }) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => AudioPlayerView(
        boxId: boxId,
        item: item,
        siblingAudioItems: siblingAudioItems,
      ),
    ),
  );

  @override
  Future<void> openMangaReader(
    BuildContext context, {
    required String boxId,
    required VaultItem item,
  }) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => MangaReaderView(boxId: boxId, item: item),
    ),
  );

  @override
  Future<void> openFileViewer(
    BuildContext context, {
    required String boxId,
    required VaultItem item,
  }) => Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => FileViewerView(boxId: boxId, item: item),
    ),
  );
}
