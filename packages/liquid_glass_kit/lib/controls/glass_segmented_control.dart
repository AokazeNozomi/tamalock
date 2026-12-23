import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';

import '../surfaces/glass_container.dart';
import '../theme/glass_presets.dart';
import '../theme/glass_theme.dart';

/// Descriptor for a single segment inside [GlassSegmentedControl].
@immutable
class GlassSegment {
  const GlassSegment({required this.label, this.icon});

  /// Display text for the segment.
  final String label;

  /// Optional leading icon widget.
  final Widget? icon;
}

/// Interactive iOS 26/27 segmented control with a spring-animated gliding
/// capsule that morphs into a clear refractive lens while pressed or dragged.
class GlassSegmentedControl extends StatefulWidget {
  const GlassSegmentedControl({
    super.key,
    required this.segments,
    required this.selectedIndex,
    required this.onSegmentSelected,
    this.height = 42,
    this.padding = const EdgeInsets.all(4),
    this.borderRadius,
    this.surfaceStyle,
    this.useOwnLayer = false,
    this.tintColor,
    this.selectedColor,
    this.backgroundColor,
  }) : assert(segments.length > 0, 'segments must not be empty');

  /// Ordered segment definitions.
  final List<GlassSegment> segments;

  /// Currently active segment index.
  final int selectedIndex;

  /// Called when the user taps or scrubs to a segment.
  final ValueChanged<int> onSegmentSelected;

  /// Overall height of the control track.
  final double height;

  /// Inset between the outer track and the gliding selection pill.
  final EdgeInsets padding;

  /// Optional outer corner radius override; defaults to `height / 2`.
  final double? borderRadius;

  /// Overrides [InheritedGlassSurfaceStyle.of].
  final GlassSurfaceStyle? surfaceStyle;

  /// Forces the outer track onto its own [LiquidGlassLayer] when `glass`.
  final bool useOwnLayer;

  /// Optional outer track tint override.
  final Color? tintColor;

  /// Optional tint for the resting selected capsule.
  final Color? selectedColor;

  /// Optional solid-mode track fill override.
  final Color? backgroundColor;

  @override
  State<GlassSegmentedControl> createState() => _GlassSegmentedControlState();
}

class _GlassSegmentedControlState extends State<GlassSegmentedControl>
    with TickerProviderStateMixin {
  static const SpringDescription _slideSpring = SpringDescription(
    mass: 1.0,
    stiffness: 380.0,
    damping: 29.0,
  );

  late final AnimationController _positionController;
  late final AnimationController _lensController;
  bool _isDragging = false;
  bool _isPressed = false;
  int _lastHapticIndex = 0;
  double _velocityX = 0.0;

  @override
  void initState() {
    super.initState();
    final clamped = _clampedIndex(widget.selectedIndex);
    _lastHapticIndex = clamped;
    _positionController = AnimationController.unbounded(
      vsync: this,
      value: clamped.toDouble(),
    );
    _lensController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      reverseDuration: const Duration(milliseconds: 240),
    );
  }

  @override
  void didUpdateWidget(GlassSegmentedControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextIndex = _clampedIndex(widget.selectedIndex);
    if (!_isDragging &&
        (oldWidget.selectedIndex != widget.selectedIndex ||
            oldWidget.segments.length != widget.segments.length)) {
      _lastHapticIndex = nextIndex;
      _animateToIndex(nextIndex.toDouble());
    }
  }

  @override
  void dispose() {
    _positionController.dispose();
    _lensController.dispose();
    super.dispose();
  }

  int _clampedIndex(int index) {
    if (widget.segments.isEmpty) return 0;
    return index.clamp(0, widget.segments.length - 1);
  }

  void _animateToIndex(double target, {double velocity = 0.0}) {
    if (GlassTheme.reduceMotionOf(context)) {
      _positionController.value = target;
      return;
    }
    _positionController.animateWith(
      SpringSimulation(_slideSpring, _positionController.value, target, velocity),
    );
  }

  void _setLensActive(bool active) {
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

  int _indexForLocalX(double localX, double trackWidth) {
    final innerWidth =
        (trackWidth - widget.padding.horizontal).clamp(1.0, double.infinity);
    final segWidth = innerWidth / widget.segments.length;
    final raw = ((localX - widget.padding.left) / segWidth).floor();
    return _clampedIndex(raw);
  }

  void _handlePanStart(DragStartDetails details, double trackWidth) {
    final idx = _indexForLocalX(details.localPosition.dx, trackWidth);
    setState(() {
      _isDragging = true;
      _isPressed = true;
      _velocityX = 0.0;
      _lastHapticIndex = idx;
    });
    _setLensActive(true);
    _positionController.stop();
  }

  void _handlePanUpdate(DragUpdateDetails details, double trackWidth) {
    final count = widget.segments.length;
    if (count <= 1) return;
    final innerWidth =
        (trackWidth - widget.padding.horizontal).clamp(1.0, double.infinity);
    final segWidth = innerWidth / count;
    final nextPos = (_positionController.value + details.delta.dx / segWidth)
        .clamp(0.0, (count - 1).toDouble());
    _positionController.value = nextPos;
    _velocityX = details.delta.dx;

    final nearest = _clampedIndex(nextPos.round());
    if (nearest != _lastHapticIndex) {
      _lastHapticIndex = nearest;
      HapticFeedback.selectionClick();
    }
  }

  void _handlePanEnd(DragEndDetails details) {
    final velocitySegs = details.velocity.pixelsPerSecond.dx / 240.0;
    final target = _clampedIndex(
      (_positionController.value + velocitySegs * 0.14).round(),
    );
    setState(() {
      _isDragging = false;
      _isPressed = false;
      _velocityX = 0.0;
    });
    _setLensActive(false);
    _animateToIndex(target.toDouble(), velocity: velocitySegs.clamp(-6.0, 6.0));
    if (target != widget.selectedIndex) {
      HapticFeedback.selectionClick();
      widget.onSegmentSelected(target);
    }
  }

  void _handleTap(int index) {
    HapticFeedback.selectionClick();
    _animateToIndex(index.toDouble());
    if (index != widget.selectedIndex) {
      widget.onSegmentSelected(index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final effectiveStyle =
        widget.surfaceStyle ?? InheritedGlassSurfaceStyle.of(context);
    final reduceTransparency = GlassTheme.reduceTransparencyOf(context);
    final radius = widget.borderRadius ?? widget.height / 2;
    final innerRadius =
        (radius - widget.padding.top).clamp(4.0, radius);
    final count = widget.segments.length;

    final restingFill = widget.selectedColor ??
        (isDark ? const Color(0x28FFFFFF) : const Color(0xD8FFFFFF));
    final activeLabelColor = isDark ? Colors.white : const Color(0xFF111318);
    final inactiveLabelColor =
        isDark ? const Color(0xB8FFFFFF) : const Color(0xA6111318);

    final lensSpec = GlassPresets.resolve(
      brightness: brightness,
      profile: GlassTheme.of(context).profile,
      role: GlassSurfaceRole.clearLens,
      reduceTransparency: reduceTransparency,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : count * 92.0 + widget.padding.horizontal;
        final innerWidth =
            (totalWidth - widget.padding.horizontal).clamp(0.0, double.infinity);
        final segWidth = count > 0 ? innerWidth / count : 0.0;
        final pillHeight =
            (widget.height - widget.padding.vertical).clamp(0.0, widget.height);

        final interactive = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (d) => _handlePanStart(d, totalWidth),
          onHorizontalDragUpdate: (d) => _handlePanUpdate(d, totalWidth),
          onHorizontalDragEnd: _handlePanEnd,
          onHorizontalDragCancel: () {
            setState(() {
              _isDragging = false;
              _isPressed = false;
              _velocityX = 0.0;
            });
            _setLensActive(false);
            _animateToIndex(_clampedIndex(widget.selectedIndex).toDouble());
          },
          onTapDown: (_) {
            setState(() => _isPressed = true);
            _setLensActive(true);
          },
          onTapUp: (_) {
            setState(() => _isPressed = false);
            _setLensActive(false);
          },
          onTapCancel: () {
            setState(() => _isPressed = false);
            _setLensActive(false);
          },
          child: SizedBox(
            width: totalWidth,
            height: widget.height,
            child: AnimatedBuilder(
              animation: Listenable.merge([
                _positionController,
                _lensController,
              ]),
              builder: (context, _) {
                final pos = _positionController.value.clamp(
                  -0.08,
                  (count - 1) + 0.08,
                );
                final lensT = Curves.easeOutCubic.transform(_lensController.value);
                final scale = ui.lerpDouble(1.0, 1.04, lensT)!;
                final squash = (_velocityX.abs() / 60.0).clamp(0.0, 0.06) * lensT;
                final pillLeft = widget.padding.left + pos * segWidth;
                final activeIdx = _clampedIndex(pos.round());

                final pillShape = LiquidRoundedSuperellipse(
                  borderRadius: innerRadius,
                );

                final restingAlpha = (1.0 - lensT * 0.85).clamp(0.0, 1.0);
                Widget indicator = DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: pillShape,
                    color: restingFill.withValues(
                      alpha: restingFill.a * restingAlpha,
                    ),
                    shadows: [
                      BoxShadow(
                        color: (isDark
                                ? const Color(0x40000000)
                                : const Color(0x18000000))
                            .withValues(
                              alpha: (isDark ? 0.25 : 0.09) * restingAlpha,
                            ),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                );

                if (lensT > 0.01) {
                  indicator = Stack(
                    fit: StackFit.expand,
                    children: [
                      indicator,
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

                if (_isDragging || _isPressed || lensT > 0.01) {
                  indicator = Transform.scale(
                    scaleX: scale + squash,
                    scaleY: scale - squash * 0.5,
                    child: indicator,
                  );
                }

                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: pillLeft,
                      top: widget.padding.top,
                      width: segWidth,
                      height: pillHeight,
                      child: IgnorePointer(child: indicator),
                    ),
                    Positioned.fill(
                      child: Padding(
                        padding: widget.padding,
                        child: Row(
                          children: [
                            for (var i = 0; i < count; i++)
                              Expanded(
                                child: Semantics(
                                  button: true,
                                  selected: i == activeIdx,
                                  label: widget.segments[i].label,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => _handleTap(i),
                                    child: Center(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                        ),
                                        child: _SegmentLabel(
                                          segment: widget.segments[i],
                                          color: i == activeIdx
                                              ? activeLabelColor
                                              : inactiveLabelColor,
                                          isSelected: i == activeIdx,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );

        final trackShape = LiquidRoundedSuperellipse(borderRadius: radius);
        if (effectiveStyle == GlassSurfaceStyle.solid) {
          final trackFill = widget.backgroundColor ??
              widget.tintColor ??
              (isDark ? const Color(0x16FFFFFF) : const Color(0x12000000));
          final borderColor =
              isDark ? const Color(0x1AFFFFFF) : const Color(0x12000000);
          return DecoratedBox(
            decoration: ShapeDecoration(
              shape: trackShape.copyWith(
                side: BorderSide(color: borderColor, width: 0.5),
              ),
              color: trackFill,
            ),
            child: interactive,
          );
        }

        return GlassContainer(
          shape: trackShape,
          role: GlassSurfaceRole.chrome,
          tintColor: widget.tintColor ?? widget.backgroundColor,
          useOwnLayer: widget.useOwnLayer,
          surfaceStyle: GlassSurfaceStyle.glass,
          clipBehavior: Clip.none,
          child: interactive,
        );
      },
    );
  }
}

class _SegmentLabel extends StatelessWidget {
  const _SegmentLabel({
    required this.segment,
    required this.color,
    required this.isSelected,
  });

  final GlassSegment segment;
  final Color color;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (segment.icon != null) ...[
          IconTheme.merge(
            data: IconThemeData(size: 16, color: color),
            child: segment.icon!,
          ),
          if (segment.label.isNotEmpty) const SizedBox(width: 5),
        ],
        if (segment.label.isNotEmpty)
          Flexible(
            child: Text(
              segment.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                letterSpacing: -0.15,
                color: color,
              ),
            ),
          ),
      ],
    );
  }
}
