import 'package:flutter/widgets.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';

import '../theme/glass_theme.dart';

/// Which side of the iOS 26 materialize choreography a subtree is playing.
enum GlassMaterializeProfile {
  /// Glass resolves first (`0.0 – 0.92`); content sharpens last (`0.35 – 1.0`).
  entrance,

  /// Content leaves first (`1.0 → 0.45`); glass dissolves after (`1.0 → 0.0`).
  exit,
}

/// Calibrated staggered sub-curves matching iOS 26 `glassEffectTransition`.
abstract final class GlassMaterializeChoreography {
  static const Interval entranceGlass = Interval(0.0, 0.92);
  static const Interval entranceContent = Interval(0.35, 1.0);
  static const Interval exitGlass = Interval(0.0, 1.0);
  static const Interval exitContent = Interval(0.45, 1.0);
}

/// Inherited content opacity and blur sigma propagated by [GlassMaterialize]
/// without wrapping glass surfaces in an `Opacity` saveLayer.
class GlassMaterializeContentScope extends InheritedWidget {
  const GlassMaterializeContentScope({
    super.key,
    required this.contentOpacity,
    required this.contentSigma,
    required super.child,
  });

  /// Current content opacity multiplier (`0.0 – 1.0`).
  final double contentOpacity;

  /// Current content Gaussian blur sigma in logical pixels (`>= 0.0`).
  final double contentSigma;

  /// Returns the nearest [GlassMaterializeContentScope], if any.
  static GlassMaterializeContentScope? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<GlassMaterializeContentScope>();
  }

  /// Returns the nearest content scope, defaulting to full sharpness/opacity.
  static ({double opacity, double sigma}) of(BuildContext context) {
    final scope = maybeOf(context);
    return (
      opacity: scope?.contentOpacity ?? 1.0,
      sigma: scope?.contentSigma ?? 0.0,
    );
  }

  @override
  bool updateShouldNotify(GlassMaterializeContentScope oldWidget) {
    return contentOpacity != oldWidget.contentOpacity ||
        contentSigma != oldWidget.contentSigma;
  }
}

/// Animation-driven iOS 26 glass materialize transition.
///
/// Never wraps glass in `Opacity` or `AnimatedOpacity` — drives optical
/// dissolve natively through [LiquidGlassVisibility] and exposes staggered
/// content sharpening via [GlassMaterializeContentScope].
class GlassMaterializeTransition extends StatelessWidget {
  const GlassMaterializeTransition({
    super.key,
    required this.animation,
    required this.child,
    this.alignment = Alignment.center,
    this.scaleFrom = 1.15,
    this.contentSigma = 8.0,
  });

  /// Drives the transition: `0.0` fully dematerialized, `1.0` at rest.
  final Animation<double> animation;

  /// Subtree containing glass surfaces to materialize.
  final Widget child;

  /// Origin alignment for the subtle swell/settle scale.
  final Alignment alignment;

  /// Scale at full dematerialization (`1.15` matches native iOS 26).
  final double scaleFrom;

  /// Peak Gaussian blur sigma for inner content, in logical pixels.
  final double contentSigma;

  /// Convenience builder for [AnimatedSwitcher.transitionBuilder].
  static Widget switcherBuilder(Widget child, Animation<double> animation) =>
      GlassMaterializeTransition(animation: animation, child: child);

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final t = animation.value.clamp(0.0, 1.0);
        final reduceMotion = GlassTheme.reduceMotionOf(context);
        final profile = animation.status == AnimationStatus.reverse
            ? GlassMaterializeProfile.exit
            : GlassMaterializeProfile.entrance;

        final double glass;
        final double content;
        final double sigma;
        final double scale;

        if (reduceMotion) {
          glass = t;
          content = t;
          sigma = 0.0;
          scale = 1.0;
        } else {
          switch (profile) {
            case GlassMaterializeProfile.entrance:
              glass = GlassMaterializeChoreography.entranceGlass.transform(t);
              content =
                  GlassMaterializeChoreography.entranceContent.transform(t);
            case GlassMaterializeProfile.exit:
              glass = GlassMaterializeChoreography.exitGlass.transform(t);
              content = GlassMaterializeChoreography.exitContent.transform(t);
          }
          sigma = contentSigma * (1.0 - content);
          scale = scaleFrom + (1.0 - scaleFrom) * glass;
        }

        return Transform.scale(
          scale: scale,
          alignment: alignment,
          child: LiquidGlassVisibility(
            visibility: glass,
            child: GlassMaterializeContentScope(
              contentOpacity: content,
              contentSigma: sigma,
              child: child!,
            ),
          ),
        );
      },
    );
  }
}

/// Boolean-driven widget that shows or hides a glass subtree with the iOS 26
/// materialize choreography.
class GlassMaterialize extends StatefulWidget {
  const GlassMaterialize({
    super.key,
    required this.visible,
    required this.child,
    this.duration = const Duration(milliseconds: 320),
    this.exitDuration = const Duration(milliseconds: 400),
    this.alignment = Alignment.center,
    this.scaleFrom = 1.15,
    this.contentSigma = 8.0,
    this.maintainState = true,
    this.onEnd,
  });

  /// Whether the glass subtree is visible.
  final bool visible;

  /// Subtree containing glass surfaces.
  final Widget child;

  /// Entrance animation duration.
  final Duration duration;

  /// Exit animation duration (slightly longer than entrance on iOS 26).
  final Duration exitDuration;

  /// Scale origin alignment.
  final Alignment alignment;

  /// Scale at full dematerialization.
  final double scaleFrom;

  /// Peak content Gaussian blur sigma in logical pixels.
  final double contentSigma;

  /// When `false`, unmounts [child] once the exit finishes.
  final bool maintainState;

  /// Called when an entrance or exit settles.
  final VoidCallback? onEnd;

  @override
  State<GlassMaterialize> createState() => _GlassMaterializeState();
}

class _GlassMaterializeState extends State<GlassMaterialize>
    with SingleTickerProviderStateMixin {
  static const Duration _reduceMotionDuration = Duration(milliseconds: 160);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: widget.visible ? 1.0 : 0.0,
  );

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener(_handleStatusChange);
  }

  @override
  void didUpdateWidget(GlassMaterialize oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible != oldWidget.visible) {
      final reduceMotion = GlassTheme.reduceMotionOf(context);
      if (widget.visible) {
        _controller.animateTo(
          1.0,
          duration: reduceMotion ? _reduceMotionDuration : widget.duration,
        );
      } else {
        _controller.animateBack(
          0.0,
          duration: reduceMotion ? _reduceMotionDuration : widget.exitDuration,
        );
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleStatusChange(AnimationStatus status) {
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      widget.onEnd?.call();
      if (!widget.maintainState && mounted) {
        setState(() {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.maintainState &&
        !widget.visible &&
        _controller.value <= 0.0 &&
        _controller.status == AnimationStatus.dismissed) {
      return const SizedBox.shrink();
    }
    return GlassMaterializeTransition(
      animation: _controller,
      alignment: widget.alignment,
      scaleFrom: widget.scaleFrom,
      contentSigma: widget.contentSigma,
      child: widget.child,
    );
  }
}
