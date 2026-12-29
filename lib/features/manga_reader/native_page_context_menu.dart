import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:manga_reader_kit/manga_reader_kit.dart';
import 'package:material_ui/material_ui.dart';

import '../../platform/tamalock_platform_bridge.dart';
import '../vault/box_modal_lockout.dart';

/// Instance-scoped registry tracking active single-page screen regions on
/// iOS/iPadOS and syncing them to Apple's native `UIContextMenuInteraction`.
class NativePageContextMenuRegistry {
  TamalockPlatformBridge? _bridge;
  final Map<int, _RegisteredPageRegion> _regions = {};
  bool _syncScheduled = false;
  bool _handlerBound = false;
  bool _suspended = false;

  @visibleForTesting
  int get regionCountForTesting => _regions.length;

  void attachBridge(TamalockPlatformBridge? bridge) {
    if (identical(_bridge, bridge)) return;
    if (_handlerBound && _bridge != null) {
      _bridge?.setPageContextMenuHandler(null);
      _handlerBound = false;
    }
    _bridge = bridge;
    if (_regions.isNotEmpty && bridge != null) {
      _ensureHandler();
      _scheduleSync();
    }
  }

  void setSuspended(bool suspended, {TamalockPlatformBridge? bridge}) {
    if (bridge != null) attachBridge(bridge);
    if (_suspended == suspended) return;
    _suspended = suspended;
    if (suspended) {
      _bridge?.setPageContextMenus(const []);
    } else {
      _scheduleSync();
    }
  }

  void register(
    int pageIndex, {
    required Object token,
    required List<PageContextAction> actions,
    required Rect? Function() resolveRect,
    TamalockPlatformBridge? bridge,
  }) {
    if (bridge != null) attachBridge(bridge);
    _regions[pageIndex] = _RegisteredPageRegion(
      token: token,
      actions: actions,
      resolveRect: resolveRect,
    );
    _ensureHandler();
    _scheduleSync();
  }

  void unregister(int pageIndex, Object token) {
    final cur = _regions[pageIndex];
    if (cur != null && identical(cur.token, token)) {
      _regions.remove(pageIndex);
      _scheduleSync();
    }
  }

  void dispose() {
    _regions.clear();
    if (_handlerBound) {
      _bridge?.setPageContextMenuHandler(null);
      _handlerBound = false;
    }
    _bridge?.setPageContextMenus(const []);
    _bridge = null;
  }

  void _ensureHandler() {
    final bridge = _bridge;
    if (_handlerBound || bridge == null) return;
    _handlerBound = true;
    bridge.setPageContextMenuHandler((pageIndex, actionIndex) {
      if (_suspended) return;
      final region = _regions[pageIndex];
      if (region == null) return;
      if (actionIndex >= 0 && actionIndex < region.actions.length) {
        region.actions[actionIndex].onSelected();
      }
    });
  }

  void _scheduleSync() {
    if (_syncScheduled) return;
    _syncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScheduled = false;
      final bridge = _bridge;
      if (bridge == null) return;
      if (_suspended) {
        bridge.setPageContextMenus(const []);
        return;
      }
      final payload = <Map<String, dynamic>>[];
      for (final entry in _regions.entries) {
        final r = entry.value.resolveRect();
        if (r == null || r.isEmpty) continue;
        payload.add({
          'pageIndex': entry.key,
          'x': r.left,
          'y': r.top,
          'width': r.width,
          'height': r.height,
          'actions': [
            for (final a in entry.value.actions)
              {
                'title': a.label,
                'sfSymbol': _sfSymbolForLabel(a.label),
                'destructive': a.destructive,
              },
          ],
        });
      }
      bridge.setPageContextMenus(payload);
      if (_regions.isEmpty && _handlerBound) {
        bridge.setPageContextMenuHandler(null);
        _handlerBound = false;
      }
    });
  }

  static String _sfSymbolForLabel(String label) {
    final l = label.toLowerCase();
    if (l.contains('remove bookmark')) return 'bookmark.slash';
    if (l.contains('bookmark')) return 'bookmark';
    if (l.contains('wide spread')) return 'rectangle.split.2x1';
    if (l.contains('export')) return 'square.and.arrow.up';
    return 'ellipsis.circle';
  }
}

class _RegisteredPageRegion {
  const _RegisteredPageRegion({
    required this.token,
    required this.actions,
    required this.resolveRect,
  });

  final Object token;
  final List<PageContextAction> actions;
  final Rect? Function() resolveRect;
}

/// Bridges `manga_reader_kit`'s [PageContextMenuBuilder] to:
/// - **iOS / iPadOS**: Genuine native `UIContextMenuInteraction` single-page
///   lift animation + SF-Symbol `UIMenu` via [TamalockPlatformBridge]
/// - **macOS / Desktop / Android**: Pointer-anchored smoked-crystal right-click
///   & long-press Liquid Glass context menu ([showGlassConfirmationDialog]).
Widget buildNativeMangaPageContextMenu(
  BuildContext context,
  int pageIndex,
  List<PageContextAction> actions,
  Widget child, {
  required String boxId,
  required NativePageContextMenuRegistry registry,
  TamalockPlatformBridge? platformBridge,
}) {
  return _NativePageContextMenuWrapper(
    boxId: boxId,
    pageIndex: pageIndex,
    actions: actions,
    registry: registry,
    platformBridge: platformBridge,
    child: child,
  );
}

class _NativePageContextMenuWrapper extends StatefulWidget {
  const _NativePageContextMenuWrapper({
    required this.boxId,
    required this.pageIndex,
    required this.actions,
    required this.registry,
    required this.child,
    this.platformBridge,
  });

  final String boxId;
  final int pageIndex;
  final List<PageContextAction> actions;
  final NativePageContextMenuRegistry registry;
  final Widget child;
  final TamalockPlatformBridge? platformBridge;

  @override
  State<_NativePageContextMenuWrapper> createState() =>
      _NativePageContextMenuWrapperState();
}

class _NativePageContextMenuWrapperState
    extends State<_NativePageContextMenuWrapper> {
  final Object _token = Object();
  final GlobalKey _boundsKey = GlobalKey();

  bool get _useIosNativeLift =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    _syncRegion();
  }

  @override
  void didUpdateWidget(covariant _NativePageContextMenuWrapper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.pageIndex != widget.pageIndex ||
            oldWidget.registry != widget.registry) &&
        _useIosNativeLift) {
      oldWidget.registry.unregister(oldWidget.pageIndex, _token);
    }
    _syncRegion();
  }

  @override
  void dispose() {
    if (_useIosNativeLift) {
      widget.registry.unregister(widget.pageIndex, _token);
    }
    super.dispose();
  }

  void _syncRegion() {
    if (!_useIosNativeLift) return;
    widget.registry.register(
      widget.pageIndex,
      token: _token,
      actions: widget.actions,
      resolveRect: _currentGlobalRect,
      bridge: widget.platformBridge,
    );
  }

  Rect? _currentGlobalRect() {
    final render = _boundsKey.currentContext?.findRenderObject();
    if (render is! RenderBox || !render.hasSize) return null;
    final topLeft = render.localToGlobal(Offset.zero);
    return topLeft & render.size;
  }

  Future<void> _openGlassContextMenu(Offset globalPos) async {
    final fg = GlassTheme.colorsOf(context).labelPrimary;
    await showBoxScopedDialog<void>(
      context: context,
      boxIds: {widget.boxId},
      show: () => showGlassConfirmationDialog(
        context: context,
        actions: [
          for (final a in widget.actions)
            GlassConfirmationDialogAction(
              icon: a.icon ?? GlassIcon.ellipsis(size: 16, color: fg),
              label: a.label,
              isDestructive: a.destructive,
              onPressed: a.onSelected,
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_useIosNativeLift) {
      return KeyedSubtree(key: _boundsKey, child: widget.child);
    }

    return GestureDetector(
      key: _boundsKey,
      behavior: HitTestBehavior.translucent,
      onSecondaryTapDown: (d) => _openGlassContextMenu(d.globalPosition),
      onLongPressStart: (d) => _openGlassContextMenu(d.globalPosition),
      child: widget.child,
    );
  }
}
