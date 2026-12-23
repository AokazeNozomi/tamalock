import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../controls/glass_button.dart';
import '../motion/liquid_morph_physics.dart';
import '../theme/glass_theme.dart';
import 'glass_morph_overlay.dart';

/// Programmatic controller for opening, closing, or toggling a [GlassPopover].
class GlassPopoverController extends ChangeNotifier {
  _GlassPopoverState? _state;

  /// Whether the popover is currently open.
  bool get isOpen => _state?._isOpen ?? false;

  /// Opens the popover.
  void open() => _state?._open();

  /// Closes the popover.
  void close() => _state?._close();

  /// Toggles the popover.
  void toggle() => _state?._toggle();

  void _attach(_GlassPopoverState state) {
    _state = state;
  }

  void _detach(_GlassPopoverState state) {
    if (_state == state) _state = null;
  }
}

/// Anchored iOS 26/27 Liquid Glass popover that morphs out of its originating
/// button using the dual-blob SDF metaball engine on `liquid_glass_renderer`.
///
/// Automatically wraps [contentBuilder]'s subtree in
/// `InheritedGlassSurfaceStyle(surfaceStyle: GlassSurfaceStyle.solid)`.
class GlassPopover extends StatefulWidget {
  const GlassPopover({
    super.key,
    this.trigger,
    this.triggerBuilder,
    required this.contentBuilder,
    this.popoverWidth = 280,
    this.popoverHeight,
    this.popoverBorderRadius = 30,
    this.alignment = GlassMenuAlignment.none,
    this.autoAdjustToScreen = true,
    this.screenPadding = const EdgeInsets.all(12),
    this.onClose,
    this.onOpen,
    this.barrierDismissible = true,
    this.semanticLabel,
    this.controller,
    this.inPlaceMorph = true,
    this.morphSourceKey,
    this.onOverlayActiveChanged,
    this.morphPlaceholderBuilder,
    this.morphSpeed = MorphSpeed.normal,
    this.useRootOverlay = true,
  }) : assert(
          trigger != null || triggerBuilder != null,
          'Either trigger or triggerBuilder must be provided.',
        );

  /// Static trigger widget wrapped with a tap gesture.
  final Widget? trigger;

  /// Builder supplying a `toggle` callback to a custom trigger button.
  final Widget Function(BuildContext context, VoidCallback toggle)?
      triggerBuilder;

  /// Builder for popover content receiving a `close` callback.
  final Widget Function(BuildContext context, VoidCallback close)
      contentBuilder;

  /// Target popover width in logical pixels.
  final double popoverWidth;

  /// Optional fixed popover height. When omitted, hugs its intrinsic content
  /// height up to the safe viewport height and scrolls if content is taller.
  final double? popoverHeight;

  /// Continuous superellipse corner radius.
  final double popoverBorderRadius;

  /// Preferred alignment relative to the trigger.
  final GlassMenuAlignment alignment;

  /// Flips and clamps the popover to remain inside the viewport.
  final bool autoAdjustToScreen;

  /// Safe margin around the screen edges.
  final EdgeInsets screenPadding;

  /// Called when the popover closes.
  final VoidCallback? onClose;

  /// Called when the popover opens.
  final VoidCallback? onOpen;

  /// Whether tapping outside dismisses the popover.
  final bool barrierDismissible;

  /// Optional accessibility label for the popover platter.
  final String? semanticLabel;

  /// Optional programmatic controller.
  final GlassPopoverController? controller;

  /// When `true`, expands the popover directly over the originating button's
  /// corner instead of detaching by a gap.
  final bool inPlaceMorph;

  /// Optional key for an enclosing container (such as a grouped pill) used as
  /// the morph origin instead of the trigger button itself.
  final GlobalKey? morphSourceKey;

  /// Called when the popover overlay becomes active (`true` on insert) and
  /// inactive (`false` on removal).
  final ValueChanged<bool>? onOverlayActiveChanged;

  /// Optional builder for the start-of-morph placeholder widget cross-dissolved
  /// inside the morphing surface when [inPlaceMorph] is `true`.
  final WidgetBuilder? morphPlaceholderBuilder;

  /// Spring frequency profile for open/close morphs.
  final MorphSpeed morphSpeed;

  /// Mounts the overlay on the root [Overlay].
  final bool useRootOverlay;

  @override
  State<GlassPopover> createState() => _GlassPopoverState();
}

class _GlassPopoverState extends State<GlassPopover>
    with SingleTickerProviderStateMixin {
  final GlobalKey _triggerKey = GlobalKey();
  late final GlassMorphController _morph = GlassMorphController(
    vsync: this,
    speed: widget.morphSpeed,
  );

  OverlayEntry? _overlayEntry;
  bool _isOpen = false;
  bool _reportedOverlayActive = false;
  bool _disposed = false;
  Rect _triggerRect = Rect.zero;
  Rect _targetRect = Rect.zero;
  Size _viewportSize = Size.zero;
  EdgeInsets _safePadding = EdgeInsets.zero;
  double _maxContentHeight = 420.0;
  double? _lastMeasuredHeight;
  bool _measureUpdateScheduled = false;
  Widget? _capturedTriggerIcon;
  Widget? _capturedTriggerPlaceholder;

  @override
  void initState() {
    super.initState();
    widget.controller?._attach(this);
    _morph.addListener(_onMorphTick);
  }

  @override
  void didUpdateWidget(GlassPopover oldWidget) {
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

  void _toggle() {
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

    final safePadding = MediaQuery.paddingOf(context) +
        (widget.inPlaceMorph
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6)
            : widget.screenPadding);
    final viewportSize = overlayBox.size;
    final maxH = math.max(96.0, viewportSize.height - safePadding.vertical);
    final desiredH = widget.popoverHeight ?? math.min(420.0, maxH * 0.72);

    _safePadding = safePadding;
    _viewportSize = viewportSize;
    _maxContentHeight = maxH;
    _lastMeasuredHeight = null;

    _targetRect = resolveMorphTargetRect(
      triggerRect: _triggerRect,
      viewportSize: viewportSize,
      width: widget.popoverWidth,
      height: math.min(desiredH, maxH),
      screenPadding: safePadding,
      alignment: widget.alignment,
      autoAdjustToScreen: widget.autoAdjustToScreen,
      gap: 8.0,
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
    widget.onOpen?.call();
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

  void _onContentMeasured(double rawHeight) {
    if (widget.popoverHeight != null || !mounted || !_isOpen || _overlayEntry == null) {
      return;
    }
    final clampedH = math.min(math.max(40.0, rawHeight), _maxContentHeight);
    if (_lastMeasuredHeight != null &&
        (clampedH - _lastMeasuredHeight!).abs() <= 0.5) {
      return;
    }
    _lastMeasuredHeight = clampedH;
    if (_measureUpdateScheduled) return;
    _measureUpdateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureUpdateScheduled = false;
      if (!mounted || !_isOpen || _overlayEntry == null || widget.popoverHeight != null) {
        return;
      }
      final desired = _lastMeasuredHeight;
      if (desired == null) return;
      final nextRect = resolveMorphTargetRect(
        triggerRect: _triggerRect,
        viewportSize: _viewportSize,
        width: widget.popoverWidth,
        height: desired,
        screenPadding: _safePadding,
        alignment: widget.alignment,
        autoAdjustToScreen: widget.autoAdjustToScreen,
        gap: 8.0,
        inPlace: widget.inPlaceMorph,
      );
      if ((nextRect.height - _targetRect.height).abs() <= 0.5 &&
          (nextRect.top - _targetRect.top).abs() <= 0.5 &&
          (nextRect.left - _targetRect.left).abs() <= 0.5) {
        return;
      }
      _targetRect = nextRect;
      _overlayEntry?.markNeedsBuild();
      setState(() {});
    });
  }

  void _removeOverlay({bool notify = true}) {
    final hadOverlay = _overlayEntry != null;
    _overlayEntry?.remove();
    _overlayEntry = null;
    _lastMeasuredHeight = null;
    if (hadOverlay && notify && _reportedOverlayActive) {
      _reportedOverlayActive = false;
      if (mounted && !_disposed) {
        widget.onOverlayActiveChanged?.call(false);
      }
    }
  }

  Widget _buildOverlay(BuildContext overlayContext) {
    final contentChild = Builder(
      builder: (innerCtx) => widget.contentBuilder(innerCtx, _close),
    );
    final content = SingleChildScrollView(
      child: widget.popoverHeight == null
          ? _MeasurePopoverSize(
              onMeasured: (size) => _onContentMeasured(size.height),
              child: contentChild,
            )
          : contentChild,
    );

    return GlassMorphOverlayFrame(
      morphController: _morph,
      triggerRect: _triggerRect,
      targetRect: _targetRect,
      targetBorderRadius: widget.popoverBorderRadius,
      onDismiss: widget.barrierDismissible ? _close : () {},
      showDismissBarrier: widget.barrierDismissible,
      inPlace: widget.inPlaceMorph,
      triggerIcon: _capturedTriggerIcon,
      triggerPlaceholder: widget.morphPlaceholderBuilder?.call(overlayContext) ??
          _capturedTriggerPlaceholder,
      semanticLabel: widget.semanticLabel,
      fitContentHeight: widget.popoverHeight == null,
      contentMaxHeight: widget.popoverHeight == null ? _maxContentHeight : null,
      child: content,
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

    if (_overlayEntry != null) {
      if (widget.inPlaceMorph) {
        if (widget.morphSourceKey == null) {
          // Unmount the inline LiquidGlass trigger completely so its SDF shape
          // is unregistered from the ancestor LiquidGlassLayer while open.
          trigger = SizedBox.fromSize(size: _triggerRect.size);
        }
      } else {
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

    return KeyedSubtree(key: _triggerKey, child: trigger);
  }
}

class _MeasurePopoverSize extends SingleChildRenderObjectWidget {
  const _MeasurePopoverSize({
    required this.onMeasured,
    required super.child,
  });

  final ValueChanged<Size> onMeasured;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasurePopoverSize(onMeasured);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMeasurePopoverSize renderObject,
  ) {
    renderObject.onMeasured = onMeasured;
  }
}

class _RenderMeasurePopoverSize extends RenderProxyBox {
  _RenderMeasurePopoverSize(this.onMeasured);

  ValueChanged<Size> onMeasured;
  Size? _lastSize;

  @override
  void performLayout() {
    super.performLayout();
    final nextSize = hasSize ? size : Size.zero;
    if (_lastSize == null ||
        (nextSize.height - _lastSize!.height).abs() > 0.5 ||
        (nextSize.width - _lastSize!.width).abs() > 0.5) {
      _lastSize = nextSize;
      onMeasured(nextSize);
    }
  }
}
