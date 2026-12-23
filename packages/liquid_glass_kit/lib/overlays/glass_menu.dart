import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../controls/glass_button.dart';
import '../motion/liquid_morph_physics.dart';
import '../theme/glass_theme.dart';
import 'glass_morph_overlay.dart';

export 'glass_morph_overlay.dart' show GlassMenuAlignment;

/// Inherited hook allowing [GlassMenuItem] to dismiss its enclosing [GlassMenu]
/// automatically on tap while also functioning standalone inside popovers.
class _GlassMenuScope extends InheritedWidget {
  const _GlassMenuScope({
    required this.onItemActivated,
    required super.child,
  });

  final VoidCallback onItemActivated;

  static _GlassMenuScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<_GlassMenuScope>();
  }

  @override
  bool updateShouldNotify(_GlassMenuScope oldWidget) =>
      onItemActivated != oldWidget.onItemActivated;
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
    this.height = 10,
    this.indent = 12,
    this.endIndent = 12,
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
          color: isDark ? const Color(0x26FFFFFF) : const Color(0x16000000),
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
    this.borderRadius = 18,
  });

  /// Primary row label.
  final String title;

  /// Optional leading icon widget.
  final Widget? icon;

  /// Optional trailing accessory (checkmark, chevron, shortcut glyph).
  final Widget? trailing;

  /// Marks the item as active/selected with subtle highlight and checkmark.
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
  bool _hovered = false;
  bool _pressed = false;

  bool get _interactive => widget.enabled && widget.onTap != null;

  void _handleTap() {
    if (!_interactive) return;
    final menuScope = _GlassMenuScope.maybeOf(context);
    final callback = widget.onTap;
    menuScope?.onItemActivated();
    callback?.call();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = GlassTheme.of(context);
    const destructiveColor = Color(0xFFFF453A);
    final baseFg = widget.isDestructive
        ? destructiveColor
        : (isDark ? const Color(0xFFF5F5F7) : const Color(0xFF14161B));
    final fg = widget.enabled ? baseFg : baseFg.withValues(alpha: 0.42);
    final highlightColor = (_pressed && _interactive)
        ? (isDark ? const Color(0x28FFFFFF) : const Color(0x18000000))
        : (_hovered && _interactive)
            ? (isDark ? const Color(0x18FFFFFF) : const Color(0x0F000000))
            : (widget.isSelected
                ? (isDark ? const Color(0x16FFFFFF) : const Color(0x0C000000))
                : Colors.transparent);

    final effectiveTrailing = widget.trailing ??
        (widget.isSelected
            ? Icon(
                Icons.check_rounded,
                size: 16,
                color: widget.isDestructive ? destructiveColor : theme.accentColor,
              )
            : null);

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
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
                ],
                Expanded(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight:
                          widget.isSelected ? FontWeight.w600 : FontWeight.w500,
                      letterSpacing: -0.15,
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
    this.menuBorderRadius = 26,
    this.itemBorderRadius = 18,
    this.menuPadding = const EdgeInsets.all(12),
    this.onClose,
    this.controller,
    this.showDismissBarrier = true,
    this.morphFromZero = false,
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
  Rect _triggerRect = Rect.zero;
  Rect _targetRect = Rect.zero;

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
    widget.controller?._detach(this);
    _removeOverlay();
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
      if (item is GlassMenuDivider) {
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
    if (_isOpen) {
      _close();
    } else {
      _open();
    }
  }

  void _open() {
    final box = _triggerKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final overlay = Overlay.of(context, rootOverlay: widget.useRootOverlay);
    final overlayBox = overlay.context.findRenderObject() as RenderBox?;
    if (overlayBox == null || !overlayBox.hasSize) return;

    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlayBox);
    _triggerRect = topLeft & box.size;

    final screenPadding = MediaQuery.paddingOf(context) + const EdgeInsets.all(12);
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
    );

    _morph.setDisableAnimations(GlassTheme.reduceMotionOf(context));
    _isOpen = true;

    _removeOverlay();
    _overlayEntry = OverlayEntry(builder: _buildOverlay);
    overlay.insert(_overlayEntry!);

    _morph.open();
    if (mounted) setState(() {});
  }

  void _close() {
    if (!_isOpen && _overlayEntry == null) return;
    _isOpen = false;
    _morph.setDisableAnimations(GlassTheme.reduceMotionOf(context));
    _morph.close();
    if (!_morph.isShowing) {
      _removeOverlay();
    }
    widget.onClose?.call();
    if (mounted) setState(() {});
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  Widget _buildOverlay(BuildContext overlayContext) {
    final menuContent = _GlassMenuScope(
      onItemActivated: _close,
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
      semanticLabel: widget.menuSemanticLabel ?? widget.semanticLabel,
      child: menuContent,
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget trigger = widget.triggerBuilder != null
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

    if (_overlayEntry != null && !widget.morphFromZero) {
      final finalDx = _targetRect.center.dx - _triggerRect.center.dx;
      final finalDy = _targetRect.center.dy - _triggerRect.center.dy;
      final state = _morph.computeState(finalDx: finalDx, finalDy: finalDy);
      final showInline = !_isOpen && _morph.hasHandedOff;
      trigger = Transform.translate(
        offset: Offset(state.triggerPushDx, state.triggerPushDy),
        child: Transform.scale(
          scale: state.triggerImpactScale,
          child: Visibility(
            visible: showInline,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: trigger,
          ),
        ),
      );
    }

    return KeyedSubtree(key: _triggerKey, child: trigger);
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
    this.menuBorderRadius = 26,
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
