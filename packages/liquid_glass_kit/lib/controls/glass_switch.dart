import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/glass_presets.dart';
import '../theme/glass_theme.dart';

/// iOS 26/27 Liquid Glass toggle switch whose elongated pill thumb morphs into
/// a clear refractive magnifying lens while pressed or dragged.
class GlassSwitch extends StatefulWidget {
  const GlassSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.width = 58,
    this.height = 28,
    this.activeColor,
    this.inactiveColor,
    this.thumbColor = Colors.white,
    this.semanticLabel,
    this.enableHaptics = true,
  });

  /// Current on/off state.
  final bool value;

  /// Called when toggled. `null` disables the switch.
  final ValueChanged<bool>? onChanged;

  /// Track width in logical pixels.
  final double width;

  /// Track height in logical pixels.
  final double height;

  /// Active track fill color; defaults to iOS system green (`#34C759`).
  final Color? activeColor;

  /// Inactive track fill color.
  final Color? inactiveColor;

  /// Resting pill thumb color.
  final Color thumbColor;

  /// Accessibility label for screen readers.
  final String? semanticLabel;

  /// Emits light haptic impact on toggle.
  final bool enableHaptics;

  @override
  State<GlassSwitch> createState() => _GlassSwitchState();
}

class _GlassSwitchState extends State<GlassSwitch>
    with TickerProviderStateMixin {
  static const SpringDescription _toggleSpring = SpringDescription(
    mass: 1.0,
    stiffness: 420.0,
    damping: 30.0,
  );
  static const Color _defaultActiveGreen = Color(0xFF34C759);

  late final AnimationController _posController;
  late final AnimationController _lensController;
  bool _isDragging = false;
  bool _dragStartValue = false;

  bool get _enabled => widget.onChanged != null;

  @override
  void initState() {
    super.initState();
    _posController = AnimationController.unbounded(
      vsync: this,
      value: widget.value ? 1.0 : 0.0,
    );
    _lensController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 140),
      reverseDuration: const Duration(milliseconds: 220),
    );
  }

  @override
  void didUpdateWidget(GlassSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isDragging && oldWidget.value != widget.value) {
      _animateTo(widget.value ? 1.0 : 0.0);
    }
  }

  @override
  void dispose() {
    _posController.dispose();
    _lensController.dispose();
    super.dispose();
  }

  void _animateTo(double target, {double velocity = 0.0}) {
    if (GlassTheme.reduceMotionOf(context)) {
      _posController.value = target;
      return;
    }
    _posController.animateWith(
      SpringSimulation(_toggleSpring, _posController.value, target, velocity),
    );
  }

  void _setLens(bool active) {
    if (!_enabled) return;
    if (GlassTheme.reduceMotionOf(context)) {
      _lensController.value = active ? 1.0 : 0.0;
      return;
    }
    if (active) {
      _lensController.forward();
    } else {
      _lensController.reverse();
    }
  }

  void _toggle() {
    if (!_enabled) return;
    if (widget.enableHaptics) HapticFeedback.lightImpact();
    widget.onChanged!(!widget.value);
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final reduceTransparency = GlassTheme.reduceTransparencyOf(context);
    final activeColor = widget.activeColor ?? _defaultActiveGreen;
    final inactiveColor = widget.inactiveColor ??
        (isDark ? const Color(0x38787880) : const Color(0x2E787880));

    final inset = (widget.height * 0.09).clamp(2.0, 3.0);
    final thumbHeight = (widget.height - inset * 2).clamp(10.0, widget.height);
    final thumbWidth = (thumbHeight * 1.44).clamp(
      thumbHeight,
      widget.width * 0.62,
    );
    final travel = (widget.width - inset * 2 - thumbWidth).clamp(0.0, widget.width);

    final lensSpec = GlassPresets.resolve(
      brightness: brightness,
      profile: GlassTheme.of(context).profile,
      role: GlassSurfaceRole.clearLens,
      reduceTransparency: reduceTransparency,
    );

    Widget control = Semantics(
      toggled: widget.value,
      enabled: _enabled,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _enabled ? _toggle : null,
        onTapDown: _enabled ? (_) => _setLens(true) : null,
        onTapUp: _enabled ? (_) => _setLens(false) : null,
        onTapCancel: _enabled ? () => _setLens(false) : null,
        onHorizontalDragStart: _enabled
            ? (_) {
                _isDragging = true;
                _dragStartValue = widget.value;
                _posController.stop();
                _setLens(true);
              }
            : null,
        onHorizontalDragUpdate: _enabled
            ? (details) {
                if (travel <= 0) return;
                final next =
                    (_posController.value + details.delta.dx / travel)
                        .clamp(0.0, 1.0);
                _posController.value = next;
              }
            : null,
        onHorizontalDragEnd: _enabled
            ? (details) {
                _isDragging = false;
                _setLens(false);
                final vx = details.velocity.pixelsPerSecond.dx;
                final nextVal = vx.abs() > 140
                    ? vx > 0
                    : _posController.value >= 0.5;
                _animateTo(nextVal ? 1.0 : 0.0, velocity: (vx / 240).clamp(-5.0, 5.0));
                if (nextVal != _dragStartValue) {
                  if (widget.enableHaptics) HapticFeedback.lightImpact();
                  widget.onChanged!(nextVal);
                }
              }
            : null,
        onHorizontalDragCancel: _enabled
            ? () {
                _isDragging = false;
                _setLens(false);
                _animateTo(widget.value ? 1.0 : 0.0);
              }
            : null,
        child: SizedBox(
          width: widget.width,
          height: widget.height,
          child: AnimatedBuilder(
            animation: Listenable.merge([_posController, _lensController]),
            builder: (context, _) {
              final t = _posController.value.clamp(0.0, 1.0);
              final lensT = Curves.easeOutCubic.transform(_lensController.value);
              final trackColor = Color.lerp(inactiveColor, activeColor, t)!;
              final thumbLeft = inset + travel * t;
              final thumbScale = ui.lerpDouble(1.0, 1.12, lensT)!;
              final thumbRadius = thumbHeight / 2;
              final pillShape = LiquidRoundedSuperellipse(
                borderRadius: thumbRadius,
              );

              final solidAlpha = (1.0 - lensT * 0.9).clamp(0.0, 1.0);
              Widget thumb = DecoratedBox(
                decoration: ShapeDecoration(
                  shape: pillShape,
                  color: widget.thumbColor.withValues(alpha: solidAlpha),
                  shadows: [
                    BoxShadow(
                      color: const Color(0x30000000)
                          .withValues(alpha: 0.18 * solidAlpha),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              );

              if (lensT > 0.01) {
                thumb = Stack(
                  fit: StackFit.expand,
                  children: [
                    thumb,
                    LiquidGlassVisibility(
                      visibility: lensT,
                      child: LiquidGlass.withOwnLayer(
                        shape: pillShape,
                        settings: lensSpec.settings,
                        appearance: lensSpec.appearance,
                        shadows: lensSpec.shadows,
                        fake: reduceTransparency,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ],
                );
              }

              return Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.centerLeft,
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: trackColor,
                        borderRadius: BorderRadius.circular(widget.height / 2),
                      ),
                    ),
                  ),
                  Positioned(
                    left: thumbLeft,
                    top: inset,
                    width: thumbWidth,
                    height: thumbHeight,
                    child: Transform.scale(
                      scaleX: thumbScale,
                      scaleY: ui.lerpDouble(1.0, 1.14, lensT)!,
                      child: thumb,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );

    if (!_enabled) {
      control = Opacity(opacity: 0.5, child: control);
    }
    return control;
  }
}
