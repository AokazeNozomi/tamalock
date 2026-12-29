import 'dart:async';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'box_catalog_controller.dart';

part 'box_modal_lockout.g.dart';

/// Immutable set of box IDs (normalized lowercase) owning a route or modal.
@immutable
class BoxRouteScope {
  BoxRouteScope(Iterable<String> boxIds)
    : boxIds = Set<String>.unmodifiable(boxIds.map((id) => id.toLowerCase()));

  factory BoxRouteScope.single(String boxId) => BoxRouteScope([boxId]);

  factory BoxRouteScope.many(Iterable<String> boxIds) => BoxRouteScope(boxIds);

  final Set<String> boxIds;

  /// Returns `true` if locking [lockedBoxId] (`null` = lock all) should close
  /// a route owned by this scope.
  bool intersects(String? lockedBoxId) {
    if (boxIds.isEmpty) return false;
    if (lockedBoxId == null) return true;
    return boxIds.contains(lockedBoxId.toLowerCase());
  }
}

/// Tracks pageless modal/dialog routes pushed within a [BoxRouteScope] and
/// removes **only** matching routes synchronously when a box locks.
class BoxModalLockoutObserver extends AutoRouterObserver {
  final Map<Route<dynamic>, BoxRouteScope> _scopedRoutes = {};
  final List<BoxRouteScope> _pendingScopeStack = [];

  int get scopedRouteCount => _scopedRoutes.length;

  /// Runs [action] with [scope] active so any route pushed synchronously by
  /// [action] is bound to [scope] in [didPush].
  T runInScope<T>(BoxRouteScope scope, T Function() action) {
    _pendingScopeStack.add(scope);
    try {
      return action();
    } finally {
      _pendingScopeStack.removeLast();
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    if (_pendingScopeStack.isNotEmpty) {
      _scopedRoutes[route] = _pendingScopeStack.last;
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _scopedRoutes.remove(route);
    super.didPop(route, previousRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _scopedRoutes.remove(route);
    super.didRemove(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final transferred = oldRoute != null
        ? _scopedRoutes.remove(oldRoute)
        : null;
    if (newRoute != null && transferred != null) {
      _scopedRoutes[newRoute] = transferred;
    }
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }

  /// Removes every active non-root tracked route whose scope intersects
  /// [lockedBoxId] (`null` = all boxes). Returns the number removed.
  int evictForBox(String? lockedBoxId) {
    final matches = <Route<dynamic>>[
      for (final entry in _scopedRoutes.entries)
        if (entry.value.intersects(lockedBoxId)) entry.key,
    ];
    var removed = 0;
    for (final route in matches) {
      _scopedRoutes.remove(route);
      if (route.isActive && !route.isFirst) {
        route.navigator?.removeRoute(route);
        removed++;
      }
    }
    return removed;
  }

  void clear() {
    _scopedRoutes.clear();
    _pendingScopeStack.clear();
  }
}

/// App-scoped observer dismissing box-owned dialogs, context menus, and modal
/// sheets synchronously when their owning box locks.
@Riverpod(keepAlive: true)
BoxModalLockoutObserver boxModalLockoutObserver(Ref ref) {
  final observer = BoxModalLockoutObserver();
  final catalog = ref.watch(boxCatalogControllerProvider.notifier);
  final sub = catalog.onBoxLocking.listen((lockedBoxId) {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        observer.evictForBox(lockedBoxId);
      });
    } else {
      observer.evictForBox(lockedBoxId);
    }
  });
  ref.onDispose(() {
    unawaited(sub.cancel());
    observer.clear();
  });
  return observer;
}

BoxModalLockoutObserver? _maybeModalLockoutObserver(BuildContext context) {
  try {
    return ProviderScope.containerOf(
      context,
      listen: false,
    ).read(boxModalLockoutObserverProvider);
  } on StateError {
    return null;
  }
}

/// Presents a fold-aware Liquid Glass modal sheet automatically dismissed if
/// any box in [boxIds] locks.
Future<T?> showBoxScopedModal<T>({
  required BuildContext context,
  required Set<String> boxIds,
  required WidgetBuilder builder,
  WidgetBuilder? secondaryFoldPaneBuilder,
  FoldPostureGeometry? postureOverride,
  double maxWidth = 408,
  double borderRadius = 38,
  bool dismissible = true,
  bool showDragIndicator = true,
  EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(22, 18, 22, 22),
}) {
  Future<T?> present() => showFoldAwareGlassModal<T>(
    context: context,
    builder: builder,
    secondaryFoldPaneBuilder: secondaryFoldPaneBuilder,
    postureOverride: postureOverride,
    maxWidth: maxWidth,
    borderRadius: borderRadius,
    dismissible: dismissible,
    showDragIndicator: showDragIndicator,
    padding: padding,
  );

  final observer = _maybeModalLockoutObserver(context);
  if (observer == null || boxIds.isEmpty) {
    return present();
  }
  return observer.runInScope(BoxRouteScope.many(boxIds), present);
}

/// Runs a dialog/sheet presenter inside a [BoxRouteScope] so its pushed route
/// is automatically dismissed when any box in [boxIds] locks.
Future<T?> showBoxScopedDialog<T>({
  required BuildContext context,
  required Set<String> boxIds,
  required Future<T?> Function() show,
}) {
  final observer = _maybeModalLockoutObserver(context);
  if (observer == null || boxIds.isEmpty) {
    return show();
  }
  return observer.runInScope(BoxRouteScope.many(boxIds), show);
}
