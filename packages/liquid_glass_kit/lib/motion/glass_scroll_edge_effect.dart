import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Rendering style for scroll-edge feathering behind floating glass chrome.
enum GlassScrollEdgeStyle {
  /// Multi-band graduated backdrop blur paired with a subtle theme feather.
  blur,

  /// Lightweight theme-aware gradient feather with no backdrop blur pass.
  soft,
}

/// Applies scroll-edge feathering that is strictly invisible at scroll offset
/// `0` and ramps smoothly over the first ~28 pt of scroll.
class GlassScrollEdgeEffect extends StatefulWidget {
  const GlassScrollEdgeEffect({
    super.key,
    required this.child,
    this.style = GlassScrollEdgeStyle.blur,
    this.fadeTop = true,
    this.fadeBottom = true,
    this.topFadeHeight = 80,
    this.bottomFadeHeight = 80,
    this.maxSigma = 12,
    this.rampDistance = 28.0,
  });

  /// Scrollable content subtree.
  final Widget child;

  /// Blur + feather or soft feather only.
  final GlassScrollEdgeStyle style;

  /// Enables top scroll-edge effect when scrolled below top.
  final bool fadeTop;

  /// Enables bottom scroll-edge effect when content remains below viewport.
  final bool fadeBottom;

  /// Height of the top edge feather zone in logical pixels.
  final double topFadeHeight;

  /// Height of the bottom edge feather zone in logical pixels.
  final double bottomFadeHeight;

  /// Peak blur sigma at the outer edge when scrolled past [rampDistance].
  final double maxSigma;

  /// Scroll distance (logical px) over which edge intensity ramps `0 → 1`.
  final double rampDistance;

  @override
  State<GlassScrollEdgeEffect> createState() => _GlassScrollEdgeEffectState();
}

class _GlassScrollEdgeEffectState extends State<GlassScrollEdgeEffect> {
  double _topFactor = 0.0;
  double _bottomFactor = 0.0;

  double _ramp(double distance) {
    final t = (distance / widget.rampDistance).clamp(0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
  }

  bool _handleScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    final metrics = notification.metrics;
    final nextTop =
        widget.fadeTop ? _ramp(metrics.pixels - metrics.minScrollExtent) : 0.0;
    final nextBottom = widget.fadeBottom
        ? _ramp(metrics.maxScrollExtent - metrics.pixels)
        : 0.0;
    if ((nextTop - _topFactor).abs() > 0.005 ||
        (nextBottom - _bottomFactor).abs() > 0.005) {
      setState(() {
        _topFactor = nextTop;
        _bottomFactor = nextBottom;
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tint = isDark ? const Color(0xFF000000) : const Color(0xFFFFFFFF);
    final showTop = widget.fadeTop && _topFactor > 0.001;
    final showBottom = widget.fadeBottom && _bottomFactor > 0.001;

    return NotificationListener<ScrollNotification>(
      onNotification: _handleScroll,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          if (showTop)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: widget.topFadeHeight,
              child: IgnorePointer(
                child: _ScrollEdgeStrip(
                  isTop: true,
                  factor: _topFactor,
                  style: widget.style,
                  maxSigma: widget.maxSigma,
                  tint: tint,
                  isDark: isDark,
                ),
              ),
            ),
          if (showBottom)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              height: widget.bottomFadeHeight,
              child: IgnorePointer(
                child: _ScrollEdgeStrip(
                  isTop: false,
                  factor: _bottomFactor,
                  style: widget.style,
                  maxSigma: widget.maxSigma,
                  tint: tint,
                  isDark: isDark,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ScrollEdgeStrip extends StatelessWidget {
  const _ScrollEdgeStrip({
    required this.isTop,
    required this.factor,
    required this.style,
    required this.maxSigma,
    required this.tint,
    required this.isDark,
  });

  final bool isTop;
  final double factor;
  final GlassScrollEdgeStyle style;
  final double maxSigma;
  final Color tint;
  final bool isDark;

  static const int _bandCount = 5;

  @override
  Widget build(BuildContext context) {
    final peakAlpha = (isDark ? 0.34 : 0.42) * factor;
    final gradient = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: isTop ? Alignment.topCenter : Alignment.bottomCenter,
          end: isTop ? Alignment.bottomCenter : Alignment.topCenter,
          colors: [
            tint.withValues(alpha: peakAlpha),
            tint.withValues(alpha: peakAlpha * 0.45),
            tint.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.55, 1.0],
        ),
      ),
    );

    if (style == GlassScrollEdgeStyle.soft || maxSigma <= 0) {
      return gradient;
    }

    // Stepped non-overlapping horizontal BackdropFilter bands avoid ShaderMask
    // backdrop incompatibilities on Impeller while staying shader-free.
    final bands = <Widget>[
      for (var i = 0; i < _bandCount; i++)
        Expanded(
          child: ClipRect(
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(
                sigmaX: _sigmaForBand(i),
                sigmaY: _sigmaForBand(i),
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
    ];

    return Stack(
      fit: StackFit.expand,
      children: [
        Column(
          children: isTop ? bands : bands.reversed.toList(),
        ),
        gradient,
      ],
    );
  }

  double _sigmaForBand(int index) {
    final t = 1.0 - (index / _bandCount);
    return maxSigma * factor * t * t;
  }
}
