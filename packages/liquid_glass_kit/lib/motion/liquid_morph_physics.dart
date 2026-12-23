import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';

/// Semantic phase of the liquid glass morph lifecycle.
enum MorphPhase {
  /// At rest at the origin.
  idle,

  /// Anchor blob shrinks and the platter begins pulling away (`0.0 – 0.4`).
  detaching,

  /// Mid-travel with the teardrop neck near peak stretch (`0.4 – 0.8`).
  travelling,

  /// Approaching destination as the neck retracts (`0.8 – 1.0`).
  arriving,

  /// Fully settled at the destination (`>= 1.0`).
  settled,
}

/// Speed profile scaling the frequency of open/close morph springs while
/// preserving iOS 27 damping ratios.
enum MorphSpeed {
  /// Deliberate morph (`0.65×` frequency).
  slow,

  /// Default native iOS 27 speed (`1.0×` frequency).
  normal,

  /// Snappy morph (`1.35×` frequency).
  fast,

  /// Near-instant transition (`2.5×` frequency) for Reduce Motion or tests.
  instant,
}

/// Pre-computed render state for a single frame of a liquid morph animation.
@immutable
class LiquidMorphState {
  const LiquidMorphState({
    required this.pathT,
    required this.sizeT,
    required this.currentDx,
    required this.currentDy,
    required this.pushDx,
    required this.pushDy,
    required this.anchorScale,
    required this.blend,
    required this.containerScale,
    required this.phase,
    this.triggerPushDx = 0.0,
    this.triggerPushDy = 0.0,
    this.triggerImpactScale = 1.0,
    this.triggerWidthProgress = 1.0,
    this.platterScale = 0.0,
    this.platterOpacity = 0.0,
    this.contentOpacity = 0.0,
    this.contentBlurSigma = 0.0,
    this.isPlatterActive = false,
  });

  /// Position interpolation value driving J-curve overshoot on open.
  final double pathT;

  /// Size interpolation value driving expansion and coupled contraction.
  final double sizeT;

  /// Horizontal displacement of the platter from trigger center (logical px).
  final double currentDx;

  /// Vertical displacement of the platter from trigger center (logical px).
  final double currentDy;

  /// Horizontal recoil displacement applied to the anchor/trigger on close.
  final double pushDx;

  /// Vertical recoil displacement applied to the anchor/trigger on close.
  final double pushDy;

  /// Parallel horizontal recoil displacement for the trigger button on close.
  final double triggerPushDx;

  /// Parallel vertical recoil displacement for the trigger button on close.
  final double triggerPushDy;

  /// Tactile impact compression scale (`~0.96–1.0`) on the trigger on close.
  final double triggerImpactScale;

  /// Centered horizontal width progress for wide/pill triggers (`1.0` at rest,
  /// `0.0` compact circle while open, overshooting `+1.6%` splash on close).
  final double triggerWidthProgress;

  /// Uniform platter scale factor (`1.0 → 0.20` on close, `sizeT` on open).
  final double platterScale;

  /// Glass material visibility factor (`[0.0 – 1.0]`) for the platter.
  /// Apply via `LiquidGlassVisibility`, never via `Opacity` over glass.
  final double platterOpacity;

  /// Content opacity (`[0.0 – 1.0]`) inside the morphing platter.
  final double contentOpacity;

  /// Gaussian blur sigma (logical px) for platter content during close.
  final double contentBlurSigma;

  /// Whether the floating platter is active and should be painted.
  final bool isPlatterActive;

  /// Scale factor for the anchor ghost blob (`[0.0 – 1.0]`).
  final double anchorScale;

  /// Metaball SDF smooth-union blend intensity clamped to `[0.0 – 28.0]`.
  final double blend;

  /// Subtle scale pulse applied to the platter during overshoot/undershoot.
  final double containerScale;

  /// Semantic lifecycle phase for this frame.
  final MorphPhase phase;
}

/// Stateless math engine for iOS 26/27 liquid glass morphing animations.
///
/// Ported from the MIT-licensed `liquid_glass_widgets` calibrated spring and
/// geometry traces (attributed in `NOTICE`).
abstract final class LiquidMorphPhysics {
  /// Opening platter spring (`ω₀ = 17.0 rad/s, ζ ≈ 0.76`).
  static const SpringDescription openSpring = SpringDescription(
    mass: 1.0,
    stiffness: 289.0,
    damping: 25.8,
  );

  /// Closing platter contraction spring (`ω₀ = 18.0 rad/s, ζ ≈ 0.86`).
  static const SpringDescription closeSpring = SpringDescription(
    mass: 1.0,
    stiffness: 324.0,
    damping: 31.0,
  );

  /// Initial velocity hint injected when closing begins.
  static const double closeVelocityHint = 0.0;

  /// Half-saturation travel for near-constant native menu trigger recoil.
  static const double menuRecoilHalfTravelPx = 8.0;

  /// Half-saturation travel for proportional popover/sheet trigger recoil.
  static const double defaultRecoilHalfTravelPx = 75.0;

  static const double _openTriggerWidthOmega0 = 25.0;
  static const double _openTriggerWidthZeta = 0.94;
  static const double _closeTriggerWidthOmega0 = 13.0;
  static const double _closeTriggerWidthZeta = 0.795;

  static const double _recoilUnderOmega0 = 17.0;
  static const double _recoilUnderZeta = 0.70;
  static const double _recoilCritOmega0 = 18.0;
  static const double _recoilRawPeak = 0.139711;
  static const double _maxRecoilPx = 17.5;
  static const double _impactHalfTravelPx = 75.0;

  static const double _backOutAmplitude = 2.5;
  static const double _minBackOutAmplitude = 0.7;
  static const double _adaptiveThresholdTravel = 100.0;
  static const double _anchorEaseDuration = 0.4;
  static const double _blendMultiplier = 150.0;
  static const double _maxBlend = 28.0;
  static const double _closeMaxBlend = 22.0;
  static const double _maxPushTravelPx = 80.0;
  static const double _closeRoundnessExponent = 2.2;
  static const double _closeContentBlurMaxSigma = 8.0;
  static const double _closeHeightEnvelopePx = 400.0;

  /// Computes `√(targetArea / sourceArea)`, returning `1.0` for empty source.
  static double computeScaleDelta({
    required Size sourceSize,
    required Size targetSize,
  }) {
    final sourceArea = sourceSize.width * sourceSize.height;
    final targetArea = targetSize.width * targetSize.height;
    if (sourceArea <= 0.0) return 1.0;
    return math.sqrt(targetArea / sourceArea);
  }

  /// Scales J-curve back-out overshoot inversely for large travel distances.
  static double computeAdaptiveBackOutAmplitude({
    required double finalDy,
    double finalDx = 0.0,
    double baseAmplitude = _backOutAmplitude,
  }) {
    final travel = math.sqrt(finalDx * finalDx + finalDy * finalDy);
    if (travel <= _adaptiveThresholdTravel) return baseAmplitude;
    return (baseAmplitude * _adaptiveThresholdTravel / travel)
        .clamp(_minBackOutAmplitude, baseAmplitude);
  }

  /// Monotonic corner radius bounded by `min(w, h) / 2` and
  /// `max(triggerRadius, targetRadius)`.
  static double computeCornerRadius({
    required Size currentSize,
    required double triggerRadius,
    required double targetRadius,
    required double progress,
  }) {
    final shortestHalf =
        math.max(0.0, math.min(currentSize.width, currentSize.height) / 2.0);
    final t = progress.clamp(0.0, 1.0);
    final interpolated = triggerRadius + (targetRadius - triggerRadius) * t;
    final upperBound = math.max(triggerRadius, targetRadius);
    return math.min(shortestHalf, interpolated.clamp(0.0, upperBound));
  }

  /// Close-phase corner radius relaxing smoothly toward a circle as the
  /// platter collapses (`ρ(s) = 1 − (1 − ρ₀) · s^2.2`).
  static double computeCloseCornerRadius({
    required Size currentSize,
    required Size restingSize,
    required double targetRadius,
    required double sizeProgress,
  }) {
    final shortestHalf =
        math.max(0.0, math.min(currentSize.width, currentSize.height) / 2.0);
    final restingHalf =
        math.max(1e-3, math.min(restingSize.width, restingSize.height) / 2.0);
    final rho0 = (targetRadius / restingHalf).clamp(0.0, 1.0);
    final s = sizeProgress.clamp(0.0, 1.0);
    final roundness =
        1.0 - (1.0 - rho0) * math.pow(s, _closeRoundnessExponent).toDouble();
    return shortestHalf * roundness.clamp(0.0, 1.0);
  }

  /// Linear content fade during close, normalized by [closeStartProgress].
  static double computeCloseContentOpacity({
    required double rawValue,
    double closeStartProgress = 1.0,
  }) {
    final c = closeStartProgress.clamp(0.05, 1.0);
    return (rawValue / c).clamp(0.0, 1.0);
  }

  /// Gaussian blur sigma applied to closing platter rows (`0.0 – 8.0`).
  static double computeCloseContentBlur({
    required double rawValue,
    double closeStartProgress = 1.0,
  }) {
    final c = closeStartProgress.clamp(0.05, 1.0);
    final u = (rawValue / c).clamp(0.0, 1.0);
    return (28.0 * (1.0 - u)).clamp(0.0, _closeContentBlurMaxSigma);
  }

  /// Uniform scale of [restingRect] around [pivot] by [platterScale].
  static Rect computeClosingPlatterRect({
    required Offset pivot,
    required Rect restingRect,
    required double platterScale,
    double? maxHeight,
  }) {
    final s = platterScale.clamp(0.0, 1.0);
    final fx = restingRect.width > 0.0
        ? (pivot.dx - restingRect.left) / restingRect.width
        : 0.5;
    final fy = restingRect.height > 0.0
        ? (pivot.dy - restingRect.top) / restingRect.height
        : 0.5;
    final w = restingRect.width * s;
    final h = math.min(restingRect.height * s, maxHeight ?? double.infinity);
    return Rect.fromLTWH(pivot.dx - fx * w, pivot.dy - fy * h, w, h);
  }

  /// Absolute height envelope keeping tall closing platters droplet-shaped.
  static double computeCloseHeightEnvelope({
    required double coreHeight,
    required double rawValue,
    double restingHeight = 0.0,
  }) {
    final u = rawValue.clamp(0.0, 1.0);
    final baseEnvelope =
        coreHeight + _closeHeightEnvelopePx * math.pow(u, 1.1).toDouble();
    final extraAboveEnvelope =
        math.max(0.0, restingHeight - (coreHeight + _closeHeightEnvelopePx));
    return baseEnvelope + extraAboveEnvelope * math.pow(u, 2.5).toDouble();
  }

  /// SDF smooth-union strength between the closing platter and trigger blob.
  static double computeCloseBlend({required double rawValue}) {
    final u = rawValue.clamp(0.0, 1.0);
    final rampIn = _smoothstep01((0.97 - u) / 0.20);
    final rampOut = 1.0 - _smoothstep01((0.16 - u) / 0.16);
    return _closeMaxBlend * rampIn * rampOut;
  }

  /// Attenuates SDF blend for large-scale morphs.
  static double computeBlendAttenuation(double scaleDelta) {
    if (scaleDelta <= 3.0) return 1.0;
    return (3.0 / scaleDelta).clamp(0.2, 1.0);
  }

  /// Parallel close trigger recoil offset peaking around `~183 ms`.
  static Offset recoilOffsetForElapsed({
    required Offset travel,
    required double elapsedSeconds,
    double closeStartProgress = 1.0,
    double recoilHalfTravelPx = defaultRecoilHalfTravelPx,
    bool verticalOnlyRecoil = false,
  }) {
    if (elapsedSeconds <= 0.0 || closeStartProgress <= 0.001) {
      return Offset.zero;
    }
    final pulse =
        _recoilPulse(elapsedSeconds) * closeStartProgress.clamp(0.0, 1.0);
    final pureY = verticalOnlyRecoil && travel.dy.abs() > 1.0;
    final effDx = pureY ? 0.0 : travel.dx;
    final effDist = pureY ? travel.dy.abs() : travel.distance;
    final denom = effDist + recoilHalfTravelPx;
    return Offset(
      -(_maxRecoilPx * effDx / denom) * pulse,
      -(_maxRecoilPx * travel.dy / denom) * pulse,
    );
  }

  /// Tactile trigger impact compression scale (`~0.96–1.0`) during close.
  static double impactScaleForElapsed({
    required Offset travel,
    required double elapsedSeconds,
    double closeStartProgress = 1.0,
  }) {
    if (elapsedSeconds <= 0.0 || closeStartProgress <= 0.001) return 1.0;
    final pulse =
        _recoilPulse(elapsedSeconds) * closeStartProgress.clamp(0.0, 1.0);
    final travelMag = travel.distance;
    final impactDepth =
        0.025 + 0.015 * (travelMag / (travelMag + _impactHalfTravelPx));
    return (1.0 - impactDepth * pulse).clamp(0.92, 1.02);
  }

  /// Wide-trigger centered width re-expansion progress with `+1.6%` splash.
  static double closeTriggerWidthForElapsed(
    double elapsedSeconds, {
    double startWidthProgress = 0.0,
  }) {
    final sWidth = _stepResponse(
      elapsedSeconds,
      _closeTriggerWidthOmega0,
      _closeTriggerWidthZeta,
    );
    final startW = startWidthProgress.clamp(0.0, 1.0);
    return startW + (1.0 - startW) * sWidth;
  }

  /// Computes the full [LiquidMorphState] for one animation frame.
  static LiquidMorphState compute({
    required double rawValue,
    required double finalDx,
    required double finalDy,
    double horizontalOffset = 0.0,
    double verticalOffset = 0.0,
    double scaleDelta = 1.0,
    bool? adaptiveDamping,
    bool isClosing = false,
    double? elapsedSeconds,
    bool hasHandedOff = false,
    bool isSettled = false,
    bool disableAnimations = false,
    double phaseStartTriggerWidth = 1.0,
    double closeStartProgress = 1.0,
    double recoilHalfTravelPx = defaultRecoilHalfTravelPx,
    bool verticalOnlyRecoil = false,
  }) {
    final clampedValue = rawValue.clamp(0.0, 1.0);
    final closeUndershoot = rawValue < 0.0 ? rawValue : 0.0;
    final adaptive = adaptiveDamping ?? (scaleDelta > 1.5);

    final amplitude = adaptive
        ? computeAdaptiveBackOutAmplitude(
            finalDx: finalDx + horizontalOffset,
            finalDy: finalDy + verticalOffset,
          )
        : _backOutAmplitude;

    final pathT = isClosing
        ? clampedValue + closeUndershoot
        : _BackOutCurve(amplitude).transform(clampedValue) + closeUndershoot;

    final double rawSizeT;
    if (isClosing) {
      rawSizeT = clampedValue * (0.62 + 0.38 * clampedValue);
    } else if (adaptive && scaleDelta > 3.0) {
      rawSizeT = _smootherStep(clampedValue);
    } else {
      rawSizeT = Curves.linearToEaseOut.transform(clampedValue);
    }
    final sizeT = rawSizeT + closeUndershoot;

    final travelDx = finalDx + horizontalOffset;
    final travelDy = finalDy + verticalOffset;
    final travelMag = math.sqrt(travelDx * travelDx + travelDy * travelDy);

    double pushDx;
    double pushDy;
    double triggerPushDx;
    double triggerPushDy;
    double triggerImpactScale;

    if (elapsedSeconds != null) {
      if (isClosing &&
          !disableAnimations &&
          !isSettled &&
          closeStartProgress > 0.001) {
        final recoilPulse =
            _recoilPulse(elapsedSeconds) * closeStartProgress.clamp(0.0, 1.0);
        final pureY = verticalOnlyRecoil && travelDy.abs() > 1.0;
        final effDx = pureY ? 0.0 : travelDx;
        final effMag = pureY ? travelDy.abs() : travelMag;
        final denom = effMag + recoilHalfTravelPx;
        triggerPushDx = -(_maxRecoilPx * effDx / denom) * recoilPulse;
        triggerPushDy = -(_maxRecoilPx * travelDy / denom) * recoilPulse;
        pushDx = triggerPushDx;
        pushDy = triggerPushDy;

        final impactDepth =
            0.025 + 0.015 * (travelMag / (travelMag + _impactHalfTravelPx));
        triggerImpactScale =
            (1.0 - impactDepth * recoilPulse).clamp(0.92, 1.02);
      } else {
        pushDx = 0.0;
        pushDy = 0.0;
        triggerPushDx = 0.0;
        triggerPushDy = 0.0;
        triggerImpactScale = 1.0;
      }
    } else {
      final pushFactor = adaptive && travelMag > 0.0
          ? (_maxPushTravelPx / travelMag).clamp(0.0, 1.0)
          : 1.0;
      pushDx = rawValue < 0.0 ? travelDx * rawValue * pushFactor : 0.0;
      pushDy = rawValue < 0.0 ? travelDy * rawValue * pushFactor : 0.0;
      triggerPushDx = pushDx;
      triggerPushDy = pushDy;
      triggerImpactScale =
          rawValue < 0.0 ? (1.0 + rawValue * 0.35).clamp(0.88, 1.0) : 1.0;
    }

    final double triggerWidthProgress;
    if (isClosing) {
      if (disableAnimations || isSettled) {
        triggerWidthProgress = isSettled ? 1.0 : (1.0 - clampedValue);
      } else if (elapsedSeconds != null) {
        final sWidth = _stepResponse(
          elapsedSeconds,
          _closeTriggerWidthOmega0,
          _closeTriggerWidthZeta,
        );
        final startW = phaseStartTriggerWidth.clamp(0.0, 1.0);
        triggerWidthProgress = startW + (1.0 - startW) * sWidth;
      } else {
        triggerWidthProgress = 1.0 - clampedValue - closeUndershoot;
      }
    } else {
      if (clampedValue <= 0.001 &&
          (elapsedSeconds == null || elapsedSeconds <= 0.0)) {
        triggerWidthProgress = 1.0;
      } else if (disableAnimations || isSettled) {
        triggerWidthProgress = clampedValue >= 0.999 ? 0.0 : 1.0 - clampedValue;
      } else if (elapsedSeconds != null) {
        final sWidth = _stepResponse(
          elapsedSeconds,
          _openTriggerWidthOmega0,
          _openTriggerWidthZeta,
        );
        final startW = phaseStartTriggerWidth.clamp(0.0, 1.0);
        triggerWidthProgress = (startW * (1.0 - sWidth)).clamp(0.0, 1.0);
      } else {
        triggerWidthProgress = (1.0 - (clampedValue / 0.55)).clamp(0.0, 1.0);
      }
    }

    final double platterScale;
    final double platterOpacity;
    final double contentOpacity;
    var contentBlurSigma = 0.0;
    final bool isPlatterActive;

    if (isClosing) {
      platterScale = (0.20 + 0.80 * rawValue).clamp(0.18, 1.0);
      final active = !hasHandedOff && !isSettled && rawValue > 0.001;
      isPlatterActive = active;
      platterOpacity = active ? (rawValue / 0.25).clamp(0.0, 1.0) : 0.0;
      contentOpacity = active
          ? computeCloseContentOpacity(
              rawValue: rawValue,
              closeStartProgress: closeStartProgress,
            )
          : 0.0;
      contentBlurSigma = active
          ? computeCloseContentBlur(
              rawValue: rawValue,
              closeStartProgress: closeStartProgress,
            )
          : 0.0;
    } else {
      platterScale = sizeT.clamp(0.0, 1.0);
      isPlatterActive = rawValue > 0.001;
      platterOpacity = isPlatterActive ? 1.0 : 0.0;
      contentOpacity = isPlatterActive
          ? ((platterScale - 0.15) / 0.85).clamp(0.0, 1.0)
          : 0.0;
    }

    final anchorScale =
        (1.0 - (clampedValue / _anchorEaseDuration)).clamp(0.0, 1.0);
    final blendAttenuation = computeBlendAttenuation(scaleDelta);
    final separation = (pathT - sizeT).abs();
    final blend = (separation * _blendMultiplier * blendAttenuation)
        .clamp(0.0, _maxBlend);
    final containerScale = rawValue > 1.0
        ? 1.0 + (rawValue - 1.0) * 0.10
        : rawValue < 0.0
            ? 1.0 + rawValue * 0.55
            : 1.0;

    return LiquidMorphState(
      pathT: pathT,
      sizeT: sizeT,
      currentDx: finalDx * pathT,
      currentDy: finalDy * pathT,
      pushDx: pushDx,
      pushDy: pushDy,
      anchorScale: anchorScale,
      blend: blend,
      containerScale: containerScale,
      phase: _derivePhase(rawValue, clampedValue),
      triggerPushDx: triggerPushDx,
      triggerPushDy: triggerPushDy,
      triggerImpactScale: triggerImpactScale,
      triggerWidthProgress: triggerWidthProgress,
      platterScale: platterScale,
      platterOpacity: platterOpacity,
      contentOpacity: contentOpacity,
      contentBlurSigma: contentBlurSigma,
      isPlatterActive: isPlatterActive,
    );
  }

  static MorphPhase _derivePhase(double rawValue, double clampedValue) {
    if (rawValue < 0.0) return MorphPhase.detaching;
    if (clampedValue < 0.001) return MorphPhase.idle;
    if (clampedValue < 0.4) return MorphPhase.detaching;
    if (clampedValue < 0.8) return MorphPhase.travelling;
    if (clampedValue < 0.999) return MorphPhase.arriving;
    return MorphPhase.settled;
  }

  static double _stepResponse(double t, double omega0, double zeta) {
    if (t <= 0.0) return 0.0;
    if (zeta < 1.0 - 1e-6) {
      final r = zeta * omega0;
      final w = omega0 * math.sqrt(1.0 - zeta * zeta);
      return 1.0 +
          math.exp(-r * t) * (-math.cos(w * t) - (r / w) * math.sin(w * t));
    }
    if (zeta > 1.0 + 1e-6) {
      final s = math.sqrt(zeta * zeta - 1.0);
      final r1 = -omega0 * (zeta - s);
      final r2 = -omega0 * (zeta + s);
      final c2 = r1 / (r2 - r1);
      final c1 = -1.0 - c2;
      return 1.0 + c1 * math.exp(r1 * t) + c2 * math.exp(r2 * t);
    }
    return 1.0 - (1.0 + omega0 * t) * math.exp(-omega0 * t);
  }

  static double _recoilPulse(double t) {
    if (t <= 0.0) return 0.0;
    final sUnder = _stepResponse(t, _recoilUnderOmega0, _recoilUnderZeta);
    final sCrit = _stepResponse(t, _recoilCritOmega0, 1.0);
    return (sUnder - sCrit) / _recoilRawPeak;
  }

  static double _smoothstep01(double x) {
    final c = x.clamp(0.0, 1.0);
    return c * c * (3.0 - 2.0 * c);
  }

  static double _smootherStep(double t) {
    final tc = t.clamp(0.0, 1.0);
    return tc * tc * tc * (tc * (tc * 6.0 - 15.0) + 10.0);
  }
}

class _BackOutCurve extends Curve {
  const _BackOutCurve(this.amplitude);
  final double amplitude;

  @override
  double transformInternal(double t) {
    final u = t - 1.0;
    return u * u * ((amplitude + 1.0) * u + amplitude) + 1.0;
  }
}

/// Controller driving calibrated iOS 26/27 liquid glass morph springs.
class GlassMorphController extends ChangeNotifier {
  GlassMorphController({
    required TickerProvider vsync,
    this.speed = MorphSpeed.normal,
  }) : _animationController = AnimationController.unbounded(vsync: vsync) {
    _animationController.addListener(_onTick);
    _animationController.addStatusListener((_) => notifyListeners());
  }

  final AnimationController _animationController;
  bool _isClosing = false;
  bool _hasHandedOff = false;
  bool _disableAnimations = false;
  double _lastElapsedSeconds = 0.0;
  double _phaseStartTriggerWidth = 1.0;
  double _openStartProgress = 0.0;
  double _closeStartProgress = 0.0;

  /// Half-saturation travel (px) of close trigger recoil.
  double recoilHalfTravelPx = LiquidMorphPhysics.defaultRecoilHalfTravelPx;

  /// When `true`, restricts close trigger recoil to the vertical axis.
  bool verticalOnlyRecoil = false;

  /// Current speed profile.
  MorphSpeed speed;

  /// Raw unclamped spring simulation value.
  double get value => _animationController.value;

  /// Instantaneous spring velocity.
  double get velocity => _animationController.velocity;

  /// Current animation status.
  AnimationStatus get status => _animationController.status;

  /// Underlying animation controller.
  AnimationController get animation => _animationController;

  /// Frequency multiplier for [speed].
  double get speedMultiplier {
    if (_disableAnimations) return 2.5;
    return switch (speed) {
      MorphSpeed.slow => 0.65,
      MorphSpeed.normal => 1.0,
      MorphSpeed.fast => 1.35,
      MorphSpeed.instant => 2.5,
    };
  }

  /// Speed-scaled elapsed seconds in the current phase.
  double get phaseElapsedSeconds =>
      _disableAnimations ? 0.0 : _lastElapsedSeconds * speedMultiplier;

  /// Trigger width progress captured at the start of the current phase.
  double get phaseStartTriggerWidth => _phaseStartTriggerWidth;

  /// Progress captured at the start of the current [open] phase.
  double get openStartProgress => _openStartProgress;

  /// Progress captured at the start of the current [close] phase.
  double get closeStartProgress => _closeStartProgress;

  /// Whether the morph lifecycle (including closing recoil) is active.
  bool get isShowing =>
      _animationController.value > 0.001 || (_isClosing && !_hasSettled);

  /// Whether the controller is currently closing.
  bool get isClosing => _isClosing;

  /// Whether the closing platter has finished collapsing into the trigger.
  bool get hasHandedOff => _hasHandedOff;

  /// Whether reduced-motion override is enabled.
  bool get disableAnimations => _disableAnimations;

  /// Updates the reduced-motion override.
  void setDisableAnimations(bool disableAnimations) {
    _disableAnimations = disableAnimations;
  }

  /// Opens the morph spring toward `1.0`.
  void open() {
    final inFlight =
        _animationController.value > 0.001 && !(_isClosing && _hasHandedOff);
    _openStartProgress =
        inFlight ? _animationController.value.clamp(0.0, 1.0) : 0.0;
    _phaseStartTriggerWidth = _currentTriggerWidthProgress().clamp(0.0, 1.0);
    _isClosing = false;
    _hasHandedOff = false;
    _lastElapsedSeconds = 0.0;
    _runSpring(
      1.0,
      velocityHint: 0.0,
      tolerance:
          _isInstantProfile ? _instantSettleTolerance : _openSettleTolerance,
    );
  }

  /// Closes the morph spring toward `0.0` with parallel trigger recoil.
  void close() {
    _closeStartProgress = _animationController.value.clamp(0.0, 1.0);
    _phaseStartTriggerWidth = _currentTriggerWidthProgress().clamp(0.0, 1.0);
    _isClosing = true;
    _lastElapsedSeconds = 0.0;
    if (_animationController.value <= 0.0 && _closeStartProgress <= 0.001) {
      _hasHandedOff = true;
    }
    _runSpring(
      0.0,
      velocityHint: LiquidMorphPhysics.closeVelocityHint,
      tolerance:
          _isInstantProfile ? _instantSettleTolerance : _closeSettleTolerance,
    );
  }

  /// Immediately resets to resting closed state (`0.0`).
  void reset() {
    _animationController.stop();
    _isClosing = false;
    _hasHandedOff = false;
    _lastElapsedSeconds = 0.0;
    _phaseStartTriggerWidth = 1.0;
    _openStartProgress = 0.0;
    _closeStartProgress = 0.0;
    _animationController.value = 0.0;
    notifyListeners();
  }

  /// Computes the current [LiquidMorphState] for the given layout geometry.
  LiquidMorphState computeState({
    required double finalDx,
    required double finalDy,
    double horizontalOffset = 0.0,
    double verticalOffset = 0.0,
    double scaleDelta = 1.0,
    bool? adaptiveDamping,
    bool? isClosing,
  }) {
    final effectiveClosing = isClosing ?? _isClosing;
    final settled = !_animationController.isAnimating &&
        (effectiveClosing
            ? _animationController.value <= 0.001
            : _animationController.value >= 0.999);
    return LiquidMorphPhysics.compute(
      rawValue: _animationController.value,
      finalDx: finalDx,
      finalDy: finalDy,
      horizontalOffset: horizontalOffset,
      verticalOffset: verticalOffset,
      scaleDelta: scaleDelta,
      adaptiveDamping: adaptiveDamping,
      isClosing: effectiveClosing,
      elapsedSeconds: phaseElapsedSeconds,
      hasHandedOff: _hasHandedOff,
      isSettled: settled,
      disableAnimations: _disableAnimations,
      phaseStartTriggerWidth: _phaseStartTriggerWidth,
      closeStartProgress: _closeStartProgress,
      recoilHalfTravelPx: recoilHalfTravelPx,
      verticalOnlyRecoil: verticalOnlyRecoil,
    );
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  bool get _isInstantProfile =>
      _disableAnimations || speed == MorphSpeed.instant;

  bool get _hasSettled =>
      !_animationController.isAnimating && _animationController.value <= 0.001;

  double _currentTriggerWidthProgress() {
    if (!_animationController.isAnimating &&
        !_isClosing &&
        _animationController.value <= 0.001) {
      return 1.0;
    }
    return computeState(finalDx: 0.0, finalDy: 0.0).triggerWidthProgress;
  }

  SpringDescription get _effectiveSpring {
    if (_isInstantProfile) {
      return const SpringDescription(
        mass: 1.0,
        stiffness: 1800.0,
        damping: 80.0,
      );
    }
    return switch (speed) {
      MorphSpeed.slow => _isClosing
          ? const SpringDescription(mass: 1.0, stiffness: 137.0, damping: 20.2)
          : const SpringDescription(mass: 1.0, stiffness: 122.0, damping: 16.8),
      MorphSpeed.normal => _isClosing
          ? LiquidMorphPhysics.closeSpring
          : LiquidMorphPhysics.openSpring,
      MorphSpeed.fast => _isClosing
          ? const SpringDescription(mass: 1.0, stiffness: 590.0, damping: 41.9)
          : const SpringDescription(mass: 1.0, stiffness: 527.0, damping: 34.8),
      MorphSpeed.instant => const SpringDescription(
          mass: 1.0,
          stiffness: 1800.0,
          damping: 80.0,
        ),
    };
  }

  static const Tolerance _openSettleTolerance =
      Tolerance(distance: 0.004, velocity: 0.10);
  static const Tolerance _closeSettleTolerance =
      Tolerance(distance: 0.0003, velocity: 0.008);
  static const Tolerance _instantSettleTolerance =
      Tolerance(distance: 0.002, velocity: 0.05);
  static const double _settledElapsedSeconds = 10.0;

  void _runSpring(
    double target, {
    required double velocityHint,
    required Tolerance tolerance,
  }) {
    _animationController.animateWith(
      SpringSimulation(
        _effectiveSpring,
        _animationController.value,
        target,
        velocityHint,
        snapToEnd: true,
        tolerance: tolerance,
      ),
    );
  }

  void _onTick() {
    final elapsed = _animationController.lastElapsedDuration;
    if (elapsed != null) {
      _lastElapsedSeconds =
          elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    } else if (!_animationController.isAnimating &&
        (_isClosing
            ? _animationController.value <= 0.001
            : _animationController.value >= 0.999)) {
      _lastElapsedSeconds = math.max(
        _lastElapsedSeconds,
        _settledElapsedSeconds,
      );
    }
    if (_isClosing && _animationController.value <= 0.0 && !_hasHandedOff) {
      _hasHandedOff = true;
    }
    notifyListeners();
  }
}
