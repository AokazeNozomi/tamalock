import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controls/glass_button.dart';
import '../motion/liquid_morph_physics.dart';
import '../theme/glass_theme.dart';
import 'glass_morph_overlay.dart';

export 'glass_morph_overlay.dart' show GlassMenuAlignment;

class _MenuItemEntry {
  const _MenuItemEntry({
    required this.token,
    required this.context,
    required this.isInteractive,
    required this.activate,
  });

  final Object token;
  final BuildContext context;
  final bool Function() isInteractive;
  final VoidCallback activate;
}

/// Inherited hook allowing [GlassMenuItem] to dismiss its enclosing [GlassMenu]
/// automatically on tap, register for press-and-drag selection, and align
/// leading checkmark/icon columns cleanly, while also functioning standalone
/// inside popovers.
class _GlassMenuScope extends InheritedWidget {
  const _GlassMenuScope({
    required this.onItemActivated,
    required this.hasSelectionColumn,
    required this.hasIconColumn,
    required this.highlightedItemToken,
    required this.registerItem,
    required this.unregisterItem,
    required super.child,
  });

  final VoidCallback onItemActivated;
  final bool hasSelectionColumn;
  final bool hasIconColumn;
  final ValueListenable<Object?> highlightedItemToken;
  final void Function(_MenuItemEntry entry) registerItem;
  final void Function(Object token) unregisterItem;

  static _GlassMenuScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<_GlassMenuScope>();
  }

  @override
  bool updateShouldNotify(_GlassMenuScope oldWidget) =>
      onItemActivated != oldWidget.onItemActivated ||
      hasSelectionColumn != oldWidget.hasSelectionColumn ||
      hasIconColumn != oldWidget.hasIconColumn ||
      highlightedItemToken != oldWidget.highlightedItemToken ||
      registerItem != oldWidget.registerItem ||
      unregisterItem != oldWidget.unregisterItem;
}

/// Programmatic controller for opening, closing, or toggling a [GlassMenu].
class GlassMenuController extends ChangeNotifier {
  _GlassMenuState? _state;

  /// Whether the menu is currently open or opening.
  bool get isOpen => _state?._isOpen ?? false;

  /// Opens the menu if attached and closed.
  void open() => _state?._open();

  /// Closes the menu if attached and open.
  void close() => _state?._close();

  /// Toggles the menu open/closed state.
  void toggle() => _state?._toggle();

  void _attach(_GlassMenuState state) {
    _state = state;
  }

  void _detach(_GlassMenuState state) {
    if (_state == state) _state = null;
  }
}

/// Hairline separator rendered between groups of [GlassMenuItem] rows.
class GlassMenuDivider extends StatelessWidget {
  const GlassMenuDivider({
    super.key,
    this.height = 12,
    this.indent = 14,
    this.endIndent = 14,
  });

  final double height;
  final double indent;
  final double endIndent;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      height: height,
      child: Center(
        child: Container(
          height: 0.5,
          margin: EdgeInsets.only(left: indent, right: endIndent),
          color: isDark ? const Color(0x1EFFFFFF) : const Color(0x14000000),
        ),
      ),
    );
  }
}

/// Quiet translucent section header rendered inside [GlassMenu] matching
/// Apple's native iOS 27.2 `UIMenu` header anatomy.
class GlassMenuSectionHeader extends StatelessWidget {
  const GlassMenuSectionHeader({
    super.key,
    required this.title,
    this.height = 28,
    this.indentForSelectionColumn = true,
  });

  /// Section title label.
  final String title;

  /// Row height in logical pixels.
  final double height;

  /// Aligns the title with menu item titles when a leading selection column is
  /// present.
  final bool indentForSelectionColumn;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      height: height,
      child: Padding(
        padding: EdgeInsets.only(
          left: indentForSelectionColumn ? 34 : 16,
          right: 14,
          top: 6,
          bottom: 2,
        ),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.1,
              color: isDark ? const Color(0x8CFFFFFF) : const Color(0x78000000),
            ),
          ),
        ),
      ),
    );
  }
}

/// Single interactive row usable inside [GlassMenu] or standalone inside
/// custom [GlassPopover] columns.
class GlassMenuItem extends StatefulWidget {
  const GlassMenuItem({
    super.key,
    required this.title,
    this.icon,
    this.trailing,
    this.isSelected = false,
    this.isDestructive = false,
    this.enabled = true,
    this.onTap,
    this.height = 42,
    this.borderRadius = 21,
  });

  /// Primary row label.
  final String title;

  /// Optional leading icon widget.
  final Widget? icon;

  /// Optional trailing accessory (chevron, shortcut glyph).
  final Widget? trailing;

  /// Marks the item as active/selected with a leading checkmark inside
  /// [GlassMenu] or a trailing checkmark when used standalone.
  final bool isSelected;

  /// Styles the row in system destructive red.
  final bool isDestructive;

  /// Whether taps and hover states are active.
  final bool enabled;

  /// Action executed when tapped.
  final VoidCallback? onTap;

  /// Row height in logical pixels.
  final double height;

  /// Hover/press capsule corner radius.
  final double borderRadius;

  @override
  State<GlassMenuItem> createState() => _GlassMenuItemState();
}

class _GlassMenuItemState extends State<GlassMenuItem> {
  final Object _itemToken = Object();
  _GlassMenuScope? _menuScope;
  bool _hovered = false;
  bool _pressed = false;
  bool _dragHighlighted = false;

  bool get _interactive => widget.enabled && widget.onTap != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextScope = _GlassMenuScope.maybeOf(context);
    if (nextScope != _menuScope) {
      _menuScope?.highlightedItemToken.removeListener(_onDragHighlightChanged);
      _menuScope?.unregisterItem(_itemToken);
      _menuScope = nextScope;
      _menuScope?.highlightedItemToken.addListener(_onDragHighlightChanged);
      _dragHighlighted = _menuScope?.highlightedItemToken.value == _itemToken;
    }
    _menuScope?.registerItem(
      _MenuItemEntry(
        token: _itemToken,
        context: context,
        isInteractive: () => mounted && _interactive,
        activate: _handleTap,
      ),
    );
  }

  @override
  void dispose() {
    _menuScope?.highlightedItemToken.removeListener(_onDragHighlightChanged);
    _menuScope?.unregisterItem(_itemToken);
    super.dispose();
  }

  void _onDragHighlightChanged() {
    final next = _menuScope?.highlightedItemToken.value == _itemToken;
    if (next != _dragHighlighted && mounted) {
      setState(() => _dragHighlighted = next);
    }
  }

  void _handleTap() {
    if (!_interactive) return;
    final menuScope = _menuScope ?? _GlassMenuScope.maybeOf(context);
    final callback = widget.onTap;
    menuScope?.onItemActivated();
    callback?.call();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = GlassTheme.of(context);
    final menuScope = _menuScope;
    const destructiveColor = Color(0xFFFF453A);
    final baseFg = widget.isDestructive
        ? destructiveColor
        : (isDark ? const Color(0xFFF5F5F7) : const Color(0xFF14161B));
    final fg = widget.enabled ? baseFg : baseFg.withValues(alpha: 0.42);
    final highlightColor = ((_pressed || _dragHighlighted) && _interactive)
        ? (isDark ? const Color(0x26FFFFFF) : const Color(0x16000000))
        : (_hovered && _interactive)
            ? (isDark ? const Color(0x16FFFFFF) : const Color(0x0D000000))
            : Colors.transparent;

    final effectiveTrailing = menuScope != null
        ? widget.trailing
        : (widget.trailing ??
            (widget.isSelected
                ? Icon(
                    Icons.check_rounded,
                    size: 16,
                    color:
                        widget.isDestructive ? destructiveColor : theme.accentColor,
                  )
                : null));

    return MouseRegion(
      cursor: _interactive ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) {
        if (_interactive) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
      child: Semantics(
        button: true,
        enabled: _interactive,
        selected: widget.isSelected,
        label: widget.title,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _interactive ? _handleTap : null,
          onTapDown:
              _interactive ? (_) => setState(() => _pressed = true) : null,
          onTapUp:
              _interactive ? (_) => setState(() => _pressed = false) : null,
          onTapCancel:
              _interactive ? () => setState(() => _pressed = false) : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            constraints: BoxConstraints(minHeight: widget.height),
            padding: EdgeInsets.symmetric(
              horizontal: menuScope != null ? 8 : 12,
              vertical: 8,
            ),
            decoration: ShapeDecoration(
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.all(
                  Radius.circular(widget.borderRadius),
                ),
              ),
              color: highlightColor,
            ),
            child: Row(
              children: [
                if (menuScope != null && menuScope.hasSelectionColumn) ...[
                  SizedBox(
                    width: 20,
                    child: widget.isSelected
                        ? Center(
                            child: Icon(
                              Icons.check_rounded,
                              size: 15,
                              color: widget.isDestructive
                                  ? destructiveColor
                                  : fg,
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(width: 6),
                ],
                if (widget.icon != null) ...[
                  SizedBox(
                    width: 22,
                    child: Center(
                      child: IconTheme.merge(
                        data: IconThemeData(size: 17, color: fg),
                        child: widget.icon!,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ] else if (menuScope != null && menuScope.hasIconColumn) ...[
                  const SizedBox(width: 32),
                ],
                Expanded(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w400,
                      letterSpacing: -0.2,
                      color: fg,
                    ),
                  ),
                ),
                if (effectiveTrailing != null) ...[
                  const SizedBox(width: 8),
                  effectiveTrailing,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Anchored iOS 26/27 Liquid Glass menu that morphs out of its originating
/// trigger via a dual-blob SDF metaball animation on `liquid_glass_renderer`.
class GlassMenu extends StatefulWidget {
  const GlassMenu({
    super.key,
    this.trigger,
    this.triggerBuilder,
    required this.items,
    this.menuAlignment = GlassMenuAlignment.none,
    this.autoAdjustToScreen = true,
    this.menuWidth = 220,
    this.menuHeight,
    this.menuBorderRadius = 30,
    this.itemBorderRadius = 21,
    this.menuPadding = const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
    this.onClose,
    this.controller,
    this.showDismissBarrier = true,
    this.morphFromZero = false,
    this.inPlaceMorph = true,
    this.morphSourceKey,
    this.onOverlayActiveChanged,
    this.morphPlaceholderBuilder,
    this.morphSpeed = MorphSpeed.normal,
    this.useRootOverlay = true,
    this.semanticLabel,
    this.menuSemanticLabel,
  }) : assert(
          trigger != null || triggerBuilder != null,
          'Either trigger or triggerBuilder must be provided.',
        );

  /// Static trigger widget wrapped automatically with a tap detector.
  final Widget? trigger;

  /// Builder supplying a `toggle` callback directly to a custom trigger button.
  final Widget Function(BuildContext context, VoidCallback toggle)?
      triggerBuilder;

  /// Ordered menu items and dividers.
  final List<Widget> items;

  /// Preferred placement relative to the trigger.
  final GlassMenuAlignment menuAlignment;

  /// Automatically flips and clamps the menu inside the viewport.
  final bool autoAdjustToScreen;

  /// Target menu platter width.
  final double menuWidth;

  /// Optional explicit menu platter height.
  final double? menuHeight;

  /// Continuous superellipse corner radius of the menu platter.
  final double menuBorderRadius;

  /// Default row corner radius hint (items can also specify their own).
  final double itemBorderRadius;

  /// Inner padding around menu rows.
  final EdgeInsets menuPadding;

  /// Called when the menu closes.
  final VoidCallback? onClose;

  /// Optional external controller.
  final GlassMenuController? controller;

  /// Whether tapping outside dismisses the menu.
  final bool showDismissBarrier;

  /// When `true`, morphs outward from a tiny droplet instead of trigger ghost.
  final bool morphFromZero;

  /// When `true`, expands the menu directly over the originating button's
  /// corner (matching Apple's native iOS 27.2 `UIMenu`).
  final bool inPlaceMorph;

  /// Optional key for an enclosing container (such as a grouped pill) used as
  /// the morph origin instead of the trigger button itself.
  final GlobalKey? morphSourceKey;

  /// Called when the menu overlay becomes active (`true` on insert) and
  /// inactive (`false` on removal).
  final ValueChanged<bool>? onOverlayActiveChanged;

  /// Optional builder for the start-of-morph placeholder widget cross-dissolved
  /// inside the morphing surface when [inPlaceMorph] is `true`.
  final WidgetBuilder? morphPlaceholderBuilder;

  /// Spring frequency profile for open/close morphs.
  final MorphSpeed morphSpeed;

  /// Mounts the morphing overlay on the root [Overlay].
  final bool useRootOverlay;

  /// Optional accessibility label for the trigger.
  final String? semanticLabel;

  /// Optional accessibility label for the open menu platter.
  final String? menuSemanticLabel;

  @override
  State<GlassMenu> createState() => _GlassMenuState();
}

class _GlassMenuState extends State<GlassMenu>
    with SingleTickerProviderStateMixin {
  final GlobalKey _triggerKey = GlobalKey();
  late final GlassMorphController _morph = GlassMorphController(
    vsync: this,
    speed: widget.morphSpeed,
  )..recoilHalfTravelPx = LiquidMorphPhysics.menuRecoilHalfTravelPx;

  OverlayEntry? _overlayEntry;
  bool _isOpen = false;
  bool _reportedOverlayActive = false;
  bool _disposed = false;
  Rect _triggerRect = Rect.zero;
  Rect _targetRect = Rect.zero;
  Widget? _capturedTriggerIcon;
  Widget? _capturedTriggerPlaceholder;

  int? _activePointer;
  Offset _pointerDownPos = Offset.zero;
  Offset _lastPointerPos = Offset.zero;
  Timer? _holdTimer;
  bool _openedByHoldOrDrag = false;
  bool _draggedOutsideTrigger = false;
  bool _suppressNextToggle = false;
  final ValueNotifier<Object?> _dragHighlightedToken =
      ValueNotifier<Object?>(null);
  final Map<Object, _MenuItemEntry> _registeredItems = {};

  void _registerItem(_MenuItemEntry entry) {
    _registeredItems[entry.token] = entry;
  }

  void _unregisterItem(Object token) {
    _registeredItems.remove(token);
  }

  _MenuItemEntry? _hitTestRegisteredItem(Offset globalPos) {
    for (final entry in _registeredItems.values) {
      if (!entry.context.mounted || !entry.isInteractive()) continue;
      final rb = entry.context.findRenderObject() as RenderBox?;
      if (rb != null && rb.hasSize) {
        final rect = rb.localToGlobal(Offset.zero) & rb.size;
        if (rect.contains(globalPos)) return entry;
      }
    }
    return null;
  }

  void _updateDragHighlight(Offset globalPos) {
    final hit = _hitTestRegisteredItem(globalPos);
    final nextToken = hit?.token;
    if (nextToken != _dragHighlightedToken.value) {
      _dragHighlightedToken.value = nextToken;
      if (nextToken != null) {
        HapticFeedback.selectionClick();
      }
    }
  }

  void _handlePointerDown(PointerDownEvent e) {
    if (_isOpen ||
        (e.kind == PointerDeviceKind.mouse && e.buttons != kPrimaryButton)) {
      return;
    }
    _activePointer = e.pointer;
    _pointerDownPos = e.position;
    _lastPointerPos = e.position;
    _openedByHoldOrDrag = false;
    _draggedOutsideTrigger = false;
    _holdTimer?.cancel();
    _holdTimer = Timer(const Duration(milliseconds: 180), () {
      if (!mounted || _activePointer != e.pointer || _isOpen) return;
      _openedByHoldOrDrag = true;
      HapticFeedback.lightImpact();
      _open();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _activePointer != null && _draggedOutsideTrigger) {
          _updateDragHighlight(_lastPointerPos);
        }
      });
    });
  }

  void _handlePointerMove(PointerMoveEvent e) {
    if (e.pointer != _activePointer) return;
    _lastPointerPos = e.position;
    final dist = (e.position - _pointerDownPos).distance;
    if (dist >= 10.0) {
      _draggedOutsideTrigger = true;
    }
    if (!_isOpen && dist >= 10.0) {
      _holdTimer?.cancel();
      _holdTimer = null;
      _openedByHoldOrDrag = true;
      HapticFeedback.lightImpact();
      _open();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _activePointer != null && _draggedOutsideTrigger) {
          _updateDragHighlight(_lastPointerPos);
        }
      });
      return;
    }
    if (_isOpen && _openedByHoldOrDrag && _draggedOutsideTrigger) {
      _updateDragHighlight(e.position);
    }
  }

  void _handlePointerUp(PointerUpEvent e) {
    if (e.pointer != _activePointer) return;
    _holdTimer?.cancel();
    _holdTimer = null;
    _activePointer = null;
    if (!_openedByHoldOrDrag) {
      return;
    }
    _suppressNextToggle = true;
    scheduleMicrotask(() => _suppressNextToggle = false);
    final dragged = _draggedOutsideTrigger;
    _dragHighlightedToken.value = null;
    _openedByHoldOrDrag = false;
    _draggedOutsideTrigger = false;
    if (dragged) {
      final hit = _hitTestRegisteredItem(e.position);
      if (hit != null) {
        hit.activate();
      } else {
        _close();
      }
    }
  }

  void _handlePointerCancel(PointerCancelEvent e) {
    if (e.pointer != _activePointer) return;
    _holdTimer?.cancel();
    _holdTimer = null;
    _activePointer = null;
    _dragHighlightedToken.value = null;
    _openedByHoldOrDrag = false;
    _draggedOutsideTrigger = false;
  }

  @override
  void initState() {
    super.initState();
    widget.controller?._attach(this);
    _morph.addListener(_onMorphTick);
  }

  @override
  void didUpdateWidget(GlassMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._detach(this);
      widget.controller?._attach(this);
    }
    _morph.speed = widget.morphSpeed;
    if (_overlayEntry != null && _isOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isOpen) {
          _overlayEntry?.markNeedsBuild();
        }
      });
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _holdTimer?.cancel();
    _holdTimer = null;
    widget.controller?._detach(this);
    _removeOverlay();
    _registeredItems.clear();
    _dragHighlightedToken.dispose();
    _morph.removeListener(_onMorphTick);
    _morph.dispose();
    super.dispose();
  }

  void _onMorphTick() {
    if (_morph.isClosing && !_morph.isShowing && _overlayEntry != null) {
      _removeOverlay();
      if (mounted) setState(() {});
    }
    if (mounted && _overlayEntry != null) {
      setState(() {});
    }
  }

  double _estimateMenuHeight(double maxAllowedHeight) {
    if (widget.menuHeight != null) {
      return math.min(widget.menuHeight!, maxAllowedHeight);
    }
    var rowsHeight = 0.0;
    for (final item in widget.items) {
      if (item is GlassMenuSectionHeader) {
        rowsHeight += item.height;
      } else if (item is GlassMenuDivider) {
        rowsHeight += item.height;
      } else if (item is GlassMenuItem) {
        rowsHeight += item.height;
      } else {
        rowsHeight += 42.0;
      }
    }
    final total = rowsHeight + widget.menuPadding.vertical;
    return math.min(total, maxAllowedHeight);
  }

  void _toggle() {
    if (_suppressNextToggle) {
      _suppressNextToggle = false;
      return;
    }
    if (_isOpen) {
      _close();
    } else {
      _open();
    }
  }

  void _open() {
    final sourceBox =
        widget.morphSourceKey?.currentContext?.findRenderObject() as RenderBox?;
    final box = (sourceBox != null && sourceBox.hasSize)
        ? sourceBox
        : _triggerKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final overlay = Overlay.of(context, rootOverlay: widget.useRootOverlay);
    final overlayBox = overlay.context.findRenderObject() as RenderBox?;
    if (overlayBox == null || !overlayBox.hasSize) return;

    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlayBox);
    _triggerRect = topLeft & box.size;

    final screenPadding = MediaQuery.paddingOf(context) +
        (widget.inPlaceMorph
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6)
            : const EdgeInsets.all(12));
    final viewportSize = overlayBox.size;
    final maxH = math.max(80.0, viewportSize.height - screenPadding.vertical);
    final estH = _estimateMenuHeight(maxH);

    _targetRect = resolveMorphTargetRect(
      triggerRect: _triggerRect,
      viewportSize: viewportSize,
      width: widget.menuWidth,
      height: estH,
      screenPadding: screenPadding,
      alignment: widget.menuAlignment,
      autoAdjustToScreen: widget.autoAdjustToScreen,
      gap: 10.0,
      inPlace: widget.inPlaceMorph,
    );

    _morph.setDisableAnimations(GlassTheme.reduceMotionOf(context));
    _isOpen = true;

    _removeOverlay(notify: false);
    _overlayEntry = OverlayEntry(builder: _buildOverlay);
    overlay.insert(_overlayEntry!);
    if (!_reportedOverlayActive) {
      _reportedOverlayActive = true;
      widget.onOverlayActiveChanged?.call(true);
    }

    _morph.open();
    if (mounted) setState(() {});
  }

  void _close() {
    if (!_isOpen && _overlayEntry == null) return;
    _isOpen = false;
    _dragHighlightedToken.value = null;
    _morph.setDisableAnimations(GlassTheme.reduceMotionOf(context));
    _morph.close();
    if (!_morph.isShowing) {
      _removeOverlay();
    }
    widget.onClose?.call();
    if (mounted) setState(() {});
  }

  void _removeOverlay({bool notify = true}) {
    final hadOverlay = _overlayEntry != null;
    _overlayEntry?.remove();
    _overlayEntry = null;
    if (hadOverlay && notify && _reportedOverlayActive) {
      _reportedOverlayActive = false;
      if (mounted && !_disposed) {
        widget.onOverlayActiveChanged?.call(false);
      }
    }
  }

  Widget _buildOverlay(BuildContext overlayContext) {
    final hasSelectionColumn = widget.items.any(
      (item) => item is GlassMenuItem && item.isSelected,
    );
    final hasIconColumn = widget.items.any(
      (item) => item is GlassMenuItem && item.icon != null,
    );
    final menuContent = _GlassMenuScope(
      onItemActivated: _close,
      hasSelectionColumn: hasSelectionColumn,
      hasIconColumn: hasIconColumn,
      highlightedItemToken: _dragHighlightedToken,
      registerItem: _registerItem,
      unregisterItem: _unregisterItem,
      child: SingleChildScrollView(
        padding: widget.menuPadding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: widget.items,
        ),
      ),
    );

    return GlassMorphOverlayFrame(
      morphController: _morph,
      triggerRect: _triggerRect,
      targetRect: _targetRect,
      targetBorderRadius: widget.menuBorderRadius,
      onDismiss: _close,
      showDismissBarrier: widget.showDismissBarrier,
      morphFromZero: widget.morphFromZero,
      inPlace: widget.inPlaceMorph,
      triggerIcon: _capturedTriggerIcon,
      triggerPlaceholder: widget.morphPlaceholderBuilder?.call(overlayContext) ??
          _capturedTriggerPlaceholder,
      semanticLabel: widget.menuSemanticLabel ?? widget.semanticLabel,
      child: menuContent,
    );
  }

  static Widget? _extractTriggerIcon(Widget? widget) {
    if (widget is GlassIconButton) return widget.icon;
    return null;
  }

  static Widget? _extractTriggerPlaceholder(Widget? widget) {
    if (widget is GlassButton && widget.child != null) return widget.child;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final Widget rawTrigger = widget.triggerBuilder != null
        ? widget.triggerBuilder!(context, _toggle)
        : Semantics(
            button: true,
            label: widget.semanticLabel,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggle,
              child: widget.trigger,
            ),
          );
    _capturedTriggerIcon = _extractTriggerIcon(rawTrigger);
    _capturedTriggerPlaceholder = _extractTriggerPlaceholder(rawTrigger);

    Widget trigger = rawTrigger;

    if (_overlayEntry != null && !widget.morphFromZero) {
      if (widget.inPlaceMorph) {
        if (widget.morphSourceKey == null) {
          // Unmount the inline GlassIconButton completely while the morph
          // overlay owns this orb; Opacity(0) / Visibility(maintainSize) does
          // NOT unregister LiquidGlass.grouped shapes from the ancestor
          // LiquidGlassLayer, which would leave a ghost button circle behind
          // the open menu.
          trigger = SizedBox.fromSize(size: _triggerRect.size);
        }
      } else {
        // Detached menu originating from inside a shared pill group (Safari
        // Page Menu style): keep the icon intact inside the pill while the
        // menu pulls cleanly out below with tactile recoil on close.
        final finalDx = _targetRect.center.dx - _triggerRect.center.dx;
        final finalDy = _targetRect.center.dy - _triggerRect.center.dy;
        final state = _morph.computeState(finalDx: finalDx, finalDy: finalDy);
        trigger = Transform.translate(
          offset: Offset(state.triggerPushDx, state.triggerPushDy),
          child: Transform.scale(
            scale: state.triggerImpactScale,
            child: trigger,
          ),
        );
      }
    }

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handlePointerDown,
      onPointerMove: _handlePointerMove,
      onPointerUp: _handlePointerUp,
      onPointerCancel: _handlePointerCancel,
      child: KeyedSubtree(key: _triggerKey, child: trigger),
    );
  }
}

/// Convenience pull-down button wrapping [GlassMenu] with a standard
/// [GlassIconButton] or labeled [GlassButton].
class GlassPullDownButton extends StatelessWidget {
  const GlassPullDownButton({
    super.key,
    required this.items,
    this.buttonBuilder,
    this.icon,
    this.label,
    this.menuWidth = 220,
    this.menuBorderRadius = 30,
    this.menuAlignment = GlassMenuAlignment.none,
    this.semanticLabel,
    this.buttonSize = 44,
    this.useOwnLayer = false,
    this.surfaceStyle,
  }) : assert(
          buttonBuilder != null || icon != null || label != null,
          'Provide buttonBuilder, icon, or label.',
        );

  final List<Widget> items;
  final Widget Function(BuildContext context, VoidCallback toggle)?
      buttonBuilder;
  final Widget? icon;
  final String? label;
  final double menuWidth;
  final double menuBorderRadius;
  final GlassMenuAlignment menuAlignment;
  final String? semanticLabel;
  final double buttonSize;
  final bool useOwnLayer;
  final GlassSurfaceStyle? surfaceStyle;

  @override
  Widget build(BuildContext context) {
    return GlassMenu(
      items: items,
      menuWidth: menuWidth,
      menuBorderRadius: menuBorderRadius,
      menuAlignment: menuAlignment,
      semanticLabel: semanticLabel ?? label,
      triggerBuilder: buttonBuilder ??
          (_, toggle) {
            if (label != null) {
              return GlassButton(
                label: label,
                icon: icon,
                onTap: toggle,
                useOwnLayer: useOwnLayer,
                surfaceStyle: surfaceStyle,
                semanticLabel: semanticLabel ?? label,
              );
            }
            return GlassIconButton(
              icon: icon!,
              size: buttonSize,
              onPressed: toggle,
              useOwnLayer: useOwnLayer,
              surfaceStyle: surfaceStyle,
              semanticLabel: semanticLabel,
            );
          },
    );
  }
}
