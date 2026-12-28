import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:manga_reader_kit/manga_reader_kit.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/services/tamalock_platform_bridge.dart';

/// Tracks active single-page screen regions on iOS/iPadOS and syncs them to
/// Apple's native `UIContextMenuInteraction` (so tapping and holding any single
/// portrait half in double-page mode triggers genuine Apple spring lift + haptic
/// + native `UIMenu` with SF Symbols).
class _NativePageContextMenuRegistry {
  static TamalockPlatformBridge? _bridge;
  static final Map<int, _RegisteredPageRegion> _regions = {};
  static bool _syncScheduled = false;
  static bool _handlerBound = false;
  static bool _suspended = false;

  static void attachBridge(TamalockPlatformBridge? bridge) {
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

  static void setSuspended(bool suspended, {TamalockPlatformBridge? bridge}) {
    if (bridge != null) attachBridge(bridge);
    if (_suspended == suspended) return;
    _suspended = suspended;
    if (suspended) {
      _bridge?.setPageContextMenus(const []);
    } else {
      _scheduleSync();
    }
  }

  static void register(
    int pageIndex,
    _RegisteredPageRegion region, {
    TamalockPlatformBridge? bridge,
  }) {
    if (bridge != null) attachBridge(bridge);
    _regions[pageIndex] = region;
    _ensureHandler();
    _scheduleSync();
  }

  static void unregister(int pageIndex, Object token) {
    final cur = _regions[pageIndex];
    if (cur != null && identical(cur.token, token)) {
      _regions.remove(pageIndex);
      _scheduleSync();
    }
  }

  static void _ensureHandler() {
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

  static void _scheduleSync() {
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

/// Suspends or resumes iOS native `UIContextMenuInteraction` page regions
/// (e.g., while VisionKit overlays or zoom/drag interactions are active).
void setNativeMangaPageContextMenuSuspended(
  bool suspended, {
  TamalockPlatformBridge? platformBridge,
}) {
  _NativePageContextMenuRegistry.setSuspended(
    suspended,
    bridge: platformBridge,
  );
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
  TamalockPlatformBridge? platformBridge,
}) {
  return _NativePageContextMenuWrapper(
    pageIndex: pageIndex,
    actions: actions,
    platformBridge: platformBridge,
    child: child,
  );
}

class _NativePageContextMenuWrapper extends StatefulWidget {
  const _NativePageContextMenuWrapper({
    required this.pageIndex,
    required this.actions,
    required this.child,
    this.platformBridge,
  });

  final int pageIndex;
  final List<PageContextAction> actions;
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
    if (oldWidget.pageIndex != widget.pageIndex && _useIosNativeLift) {
      _NativePageContextMenuRegistry.unregister(oldWidget.pageIndex, _token);
    }
    _syncRegion();
  }

  @override
  void dispose() {
    if (_useIosNativeLift) {
      _NativePageContextMenuRegistry.unregister(widget.pageIndex, _token);
    }
    super.dispose();
  }

  void _syncRegion() {
    if (!_useIosNativeLift) return;
    _NativePageContextMenuRegistry.register(
      widget.pageIndex,
      _RegisteredPageRegion(
        token: _token,
        actions: widget.actions,
        resolveRect: _currentGlobalRect,
      ),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF1C1C1E);
    await showGlassConfirmationDialog(
      context: context,
      morphFromRect: Rect.fromCenter(center: globalPos, width: 4, height: 4),
      actions: [
        for (final a in widget.actions)
          GlassConfirmationDialogAction(
            icon: a.icon ?? GlassIcon.ellipsis(size: 16, color: fg),
            label: a.label,
            isDestructive: a.destructive,
            onPressed: a.onSelected,
          ),
      ],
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
