import 'dart:ui' as ui;

import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/glass_presets.dart';
import '../theme/glass_theme.dart';

/// Continuous iOS 26/27 Liquid Glass slider whose pill thumb transforms into a
/// clear refractive magnifying lens while pressed or dragged.
class GlassSlider extends StatefulWidget {
  const GlassSlider({
    super.key,
    required this.value,
    this.min = 0.0,
    this.max = 1.0,
    required this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
    this.activeColor,
    this.inactiveColor,
    this.trackHeight = 6,
    this.thumbWidth = 34,
    this.thumbHeight = 22,
    this.semanticLabel,
  }) : assert(max >= min, 'max must be >= min');

  /// Current slider value, clamped to `[min, max]`.
  final double value;

  /// Minimum value.
  final double min;

  /// Maximum value.
  final double max;

  /// Called continuously while scrubbing or tapping the track. `null` disables.
  final ValueChanged<double>? onChanged;

  /// Called when scrubbing starts.
  final ValueChanged<double>? onChangeStart;

  /// Called when scrubbing ends.
  final ValueChanged<double>? onChangeEnd;

  /// Elapsed track fill color; defaults to [GlassThemeData.accentColor].
  final Color? activeColor;

  /// Remaining track fill color.
  final Color? inactiveColor;

  /// Track thickness in logical pixels.
  final double trackHeight;

  /// Pill thumb width in logical pixels.
  final double thumbWidth;

  /// Pill thumb height in logical pixels.
  final double thumbHeight;

  /// Accessibility label for screen readers.
  final String? semanticLabel;

  @override
  State<GlassSlider> createState() => _GlassSliderState();
}

class _GlassSliderState extends State<GlassSlider>
    with SingleTickerProviderStateMixin {
  late final AnimationController _lensController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 140),
    reverseDuration: const Duration(milliseconds: 220),
  );

  bool get _enabled => widget.onChanged != null;

  double get _normalized {
    final span = widget.max - widget.min;
    if (span <= 0) return 0.0;
    return ((widget.value - widget.min) / span).clamp(0.0, 1.0);
  }

  @override
  void dispose() {
    _lensController.dispose();
    super.dispose();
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

  double _valueForLocalX(double localX, double width) {
    final halfThumb = widget.thumbWidth / 2;
    final usable = (width - widget.thumbWidth).clamp(1.0, double.infinity);
    final t = ((localX - halfThumb) / usable).clamp(0.0, 1.0);
    return widget.min + (widget.max - widget.min) * t;
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final theme = GlassTheme.of(context);
    final reduceTransparency = GlassTheme.reduceTransparencyOf(context);
    final activeColor = widget.activeColor ?? theme.accentColor;
    final inactiveColor = widget.inactiveColor ??
        (isDark ? const Color(0x30FFFFFF) : const Color(0x1F000000));

    final lensSpec = GlassPresets.resolve(
      brightness: brightness,
      profile: theme.profile,
      role: GlassSurfaceRole.clearLens,
      reduceTransparency: reduceTransparency,
    );

    final controlHeight =
        widget.thumbHeight > 32 ? widget.thumbHeight + 6 : 32.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : 220.0;
        final usableWidth =
            (totalWidth - widget.thumbWidth).clamp(0.0, totalWidth);
        final t = _normalized;

        Widget slider = Semantics(
          slider: true,
          enabled: _enabled,
          label: widget.semanticLabel,
          value: '${(t * 100).round()}%',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: _enabled
                ? (d) {
                    _setLens(true);
                    final next = _valueForLocalX(d.localPosition.dx, totalWidth);
                    widget.onChangeStart?.call(next);
                    widget.onChanged!(next);
                  }
                : null,
            onTapUp: _enabled
                ? (d) {
                    _setLens(false);
                    widget.onChangeEnd?.call(
                      _valueForLocalX(d.localPosition.dx, totalWidth),
                    );
                  }
                : null,
            onTapCancel: _enabled ? () => _setLens(false) : null,
            onHorizontalDragStart: _enabled
                ? (d) {
                    _setLens(true);
                    final next = _valueForLocalX(d.localPosition.dx, totalWidth);
                    widget.onChangeStart?.call(next);
                    widget.onChanged!(next);
                  }
                : null,
            onHorizontalDragUpdate: _enabled
                ? (d) {
                    final next = _valueForLocalX(d.localPosition.dx, totalWidth);
                    widget.onChanged!(next);
                  }
                : null,
            onHorizontalDragEnd: _enabled
                ? (_) {
                    _setLens(false);
                    widget.onChangeEnd?.call(widget.value);
                  }
                : null,
            onHorizontalDragCancel: _enabled ? () => _setLens(false) : null,
            child: SizedBox(
              width: totalWidth,
              height: controlHeight,
              child: AnimatedBuilder(
                animation: _lensController,
                builder: (context, _) {
                  final lensT =
                      Curves.easeOutCubic.transform(_lensController.value);
                  final thumbScale = ui.lerpDouble(1.0, 1.14, lensT)!;
                  final thumbLeft = usableWidth * t;
                  final thumbCenterX = thumbLeft + widget.thumbWidth / 2;
                  final trackTop = (controlHeight - widget.trackHeight) / 2;
                  final thumbTop = (controlHeight - widget.thumbHeight) / 2;
                  final pillShape = LiquidRoundedSuperellipse(
                    borderRadius: widget.thumbHeight / 2,
                  );

                  final solidAlpha = (1.0 - lensT * 0.9).clamp(0.0, 1.0);
                  Widget thumb = DecoratedBox(
                    decoration: ShapeDecoration(
                      shape: pillShape,
                      color: Colors.white.withValues(alpha: solidAlpha),
                      shadows: [
                        BoxShadow(
                          color: const Color(0x36000000)
                              .withValues(alpha: 0.22 * solidAlpha),
                          blurRadius: 7,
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
                    children: [
                      Positioned(
                        left: 0,
                        right: 0,
                        top: trackTop,
                        height: widget.trackHeight,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: inactiveColor,
                            borderRadius: BorderRadius.circular(
                              widget.trackHeight / 2,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        top: trackTop,
                        width: thumbCenterX.clamp(0.0, totalWidth),
                        height: widget.trackHeight,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: activeColor,
                            borderRadius: BorderRadius.circular(
                              widget.trackHeight / 2,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: thumbLeft,
                        top: thumbTop,
                        width: widget.thumbWidth,
                        height: widget.thumbHeight,
                        child: Transform.scale(
                          scale: thumbScale,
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
          slider = Opacity(opacity: 0.45, child: slider);
        }
        return slider;
      },
    );
  }
}
