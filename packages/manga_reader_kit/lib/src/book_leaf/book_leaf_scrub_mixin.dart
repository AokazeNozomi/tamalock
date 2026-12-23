import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Positioned leaf descriptor computed by [solveBookLeafWing].
final class AnimatedBookLeaf {
  const AnimatedBookLeaf({
    required this.index,
    required this.pos,
    required this.extent,
    required this.isLeadingWing,
  });

  final int index;
  final double pos;
  final double extent;
  final bool isLeadingWing;
}

/// Non-linear magnetic snap curve for the active magnifying aperture preview.
double bookLeafPreviewSnap(double rawSlot) {
  final nearest = rawSlot.roundToDouble();
  final offset = rawSlot - nearest;
  final u = (offset.abs() * 2.0).clamp(0.0, 1.0);
  final snapped = math.pow(u, 3.2).toDouble() * 0.5 * offset.sign;
  return nearest + snapped;
}

/// Shared Book-Leaf Accordion + Physical Page-Spreading layout solver used by
/// both horizontal and vertical Book-Leaf scrubbers.
List<AnimatedBookLeaf> solveBookLeafWing({
  required List<int> wingIndices,
  required double Function(int idx) extentForIndex,
  required double activeCenter,
  required double activeExtent,
  required double barExtent,
  required bool isLeadingWing,
  required double spreadOut,
  required double continuousShift,
  required double riffleFrac,
  int maxWingLeaves = 24,
  int pinnedNear = 7,
  double dividerExtent = 1.5,
}) {
  if (wingIndices.isEmpty) return const [];

  final deckAnchor =
      activeCenter +
      (isLeadingWing ? -activeExtent * 0.44 : activeExtent * 0.44);
  final wingSpan = isLeadingWing
      ? deckAnchor.clamp(0.0, barExtent)
      : (barExtent - deckAnchor).clamp(0.0, barExtent);
  if (wingSpan <= 2.0 && spreadOut < 0.02) return const [];

  double naturalTotal = 0;
  for (var i = 0; i < wingIndices.length; i++) {
    naturalTotal += extentForIndex(wingIndices[i]);
    if (i > 0) naturalTotal += dividerExtent;
  }

  final List<int> picked;
  final List<double> deckPositions;

  if (naturalTotal <= wingSpan + 12.0 && wingIndices.length <= 14) {
    picked = wingIndices;
    deckPositions = <double>[];
    var dist = activeExtent / 2 + dividerExtent;
    for (final idx in picked) {
      final ext = extentForIndex(idx);
      deckPositions.add(
        isLeadingWing ? (activeCenter - dist - ext) : (activeCenter + dist),
      );
      dist += ext + dividerExtent;
    }
  } else {
    final desired = (wingSpan / 16.0).round().clamp(10, maxWingLeaves);
    final targetCount = math.min(
      wingIndices.length,
      math.max(math.min(pinnedNear + 2, wingIndices.length), desired),
    );

    picked = <int>[];
    final nearCount = math.min(pinnedNear, targetCount);
    for (var i = 0; i < nearCount; i++) {
      picked.add(wingIndices[i]);
    }
    final remNeed = targetCount - nearCount;
    final remAvail = wingIndices.length - nearCount;
    if (remNeed > 0 && remAvail > 0) {
      for (var i = 0; i < remNeed; i++) {
        final u = remNeed == 1 ? 1.0 : i / (remNeed - 1);
        final pickIdx =
            nearCount + (u * (remAvail - 1)).round().clamp(0, remAvail - 1);
        picked.add(wingIndices[pickIdx]);
      }
    }

    final firstExt = extentForIndex(picked[0]);
    final firstExposed = math.min(firstExt * 0.74, wingSpan);
    final riffleShift = (riffleFrac - 0.5) * 9.0;
    var outerEdgeDist =
        firstExposed + (isLeadingWing ? -riffleShift : riffleShift);
    outerEdgeDist = outerEdgeDist.clamp(
      math.min(firstExt * 0.44, wingSpan),
      math.min(firstExt, wingSpan + 10.0),
    );

    final weights = <double>[];
    double wSum = 0.0;
    for (var k = 1; k < picked.length; k++) {
      final w = 1.0 / math.pow(1.0 + (k - 1) * 0.36, 1.18);
      weights.add(w);
      wSum += w;
    }

    final targetRem = math.max(0.0, (wingSpan + 4.0) - outerEdgeDist);
    final rawSteps = <double>[];
    for (var k = 1; k < picked.length; k++) {
      final ext = extentForIndex(picked[k]);
      final s = wSum > 0
          ? (targetRem * (weights[k - 1] / wSum)).clamp(7.5, ext * 0.74)
          : 12.0;
      rawSteps.add(s);
    }
    final rawSum = rawSteps.fold<double>(0.0, (a, b) => a + b);
    final normScale = rawSum > 0.1 ? (targetRem / rawSum) : 1.0;

    deckPositions = <double>[];
    deckPositions.add(
      isLeadingWing
          ? (deckAnchor - outerEdgeDist)
          : (deckAnchor + outerEdgeDist - firstExt),
    );
    var cursorEdge = outerEdgeDist;
    for (var k = 1; k < picked.length; k++) {
      final ext = extentForIndex(picked[k]);
      cursorEdge += rawSteps[k - 1] * normScale;
      deckPositions.add(
        isLeadingWing
            ? (deckAnchor - cursorEdge)
            : (deckAnchor + cursorEdge - ext),
      );
    }
  }

  final flatPositions = <double>[];
  var flatCursor = activeExtent / 2 + dividerExtent;
  for (final idx in picked) {
    final ext = extentForIndex(idx);
    final flatPos = isLeadingWing
        ? (activeCenter + continuousShift - flatCursor - ext)
        : (activeCenter + continuousShift + flatCursor);
    flatPositions.add(flatPos);
    flatCursor += ext + dividerExtent;
  }

  final out = <AnimatedBookLeaf>[];
  for (var k = 0; k < picked.length; k++) {
    final ext = extentForIndex(picked[k]);
    final pos = ui.lerpDouble(deckPositions[k], flatPositions[k], spreadOut)!;
    if (pos + ext >= -36.0 && pos <= barExtent + 36.0) {
      out.add(
        AnimatedBookLeaf(
          index: picked[k],
          pos: pos,
          extent: ext,
          isLeadingWing: isLeadingWing,
        ),
      );
    }
  }
  return out;
}

/// Shared optical glass presets and axis-agnostic Book-Leaf scrub state machine
/// (4 animation controllers, 700ms hold-still dwell timer, snap-pop pulse, and
/// vsync delta-scaled edge-pan ticker).
mixin BookLeafScrubMixin<T extends StatefulWidget>
    on State<T>, TickerProviderStateMixin<T> {
  static const _dwellChargeDelay = Duration(milliseconds: 360);
  static const _dwellDuration = Duration(milliseconds: 700);
  static const _dwellTolerancePx = 4.0;

  late final AnimationController morphCtrl;
  late final CurvedAnimation morph;
  late final AnimationController fineCtrl;
  late final CurvedAnimation fine;
  late final AnimationController chargeCtrl;
  late final AnimationController snapPopCtrl;

  bool pointerActive = false;
  int? _activePointerId;
  bool fineMode = false;
  double? continuousIndex;
  double _fineAnchorIndex = 0.0;
  double _fineAnchorCoord = 0.0;
  double finePointerCoord = 0.0;
  double _dwellAnchorCoord = 0.0;
  double _lastPointerCoord = 0.0;
  double lastTrackExtent = 1.0;
  DateTime? _pointerDownTime;
  double _pointerDownCoord = 0.0;
  Timer? _dwellPreTimer;
  Timer? _dwellTriggerTimer;
  Ticker? _edgePanTicker;
  Duration _lastEdgeTick = Duration.zero;

  int get scrubItemCount;
  int get scrubActiveIndex;
  bool get scrubReversed => false;
  double get macroEdgePad;
  double get fineStepExtent;
  void onScrubIndexChanged(int index);
  ValueChanged<bool>? get onScrubActiveChanged;

  Listenable get scrubAnimationListenable =>
      Listenable.merge([morph, fine, chargeCtrl, snapPopCtrl]);

  @override
  void initState() {
    super.initState();
    morphCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 290),
      reverseDuration: const Duration(milliseconds: 240),
    );
    morph = CurvedAnimation(
      parent: morphCtrl,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    fineCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 440),
      reverseDuration: const Duration(milliseconds: 320),
    );
    fine = CurvedAnimation(
      parent: fineCtrl,
      curve: Curves.easeOutQuart,
      reverseCurve: Curves.easeInOutCubic,
    );
    chargeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
      reverseDuration: const Duration(milliseconds: 140),
    );
    snapPopCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 110),
    );
  }

  @override
  void dispose() {
    _cancelDwellTimers();
    _edgePanTicker?.dispose();
    _edgePanTicker = null;
    morph.dispose();
    fine.dispose();
    snapPopCtrl.dispose();
    chargeCtrl.dispose();
    fineCtrl.dispose();
    morphCtrl.dispose();
    super.dispose();
  }

  void _triggerSnapPop() => snapPopCtrl.forward(from: 0.0);

  void _cancelDwellTimers() {
    _dwellPreTimer?.cancel();
    _dwellPreTimer = null;
    _dwellTriggerTimer?.cancel();
    _dwellTriggerTimer = null;
    if (chargeCtrl.value > 0) {
      chargeCtrl.reverse();
    }
  }

  void _armDwellTimer() {
    _cancelDwellTimers();
    if (fineMode || !pointerActive) return;
    _dwellPreTimer = Timer(_dwellChargeDelay, () {
      if (pointerActive && !fineMode && mounted) {
        chargeCtrl.forward();
      }
    });
    _dwellTriggerTimer = Timer(_dwellDuration, _activateFineScrub);
  }

  void _activateFineScrub() {
    if (!pointerActive || fineMode || !mounted) return;
    _cancelDwellTimers();
    HapticFeedback.mediumImpact();
    final clamped = _lastPointerCoord
        .clamp(
          macroEdgePad,
          math.max(macroEdgePad, lastTrackExtent - macroEdgePad),
        )
        .toDouble();
    setState(() {
      fineMode = true;
      _fineAnchorIndex = (continuousIndex ?? scrubActiveIndex.toDouble())
          .roundToDouble();
      _fineAnchorCoord = clamped;
      finePointerCoord = clamped;
      continuousIndex = _fineAnchorIndex;
    });
    morphCtrl.forward();
    fineCtrl.forward();
  }

  void _updateEdgePan(double localCoord) {
    const edgeZone = 52.0;
    final nearStart = localCoord < edgeZone;
    final nearEnd = localCoord > lastTrackExtent - edgeZone;
    if (!nearStart && !nearEnd) {
      _edgePanTicker?.stop();
      _lastEdgeTick = Duration.zero;
      return;
    }
    _edgePanTicker ??= createTicker((elapsed) {
      if (!pointerActive || !fineMode || !mounted) {
        _edgePanTicker?.stop();
        _lastEdgeTick = Duration.zero;
        return;
      }
      final dtMs = _lastEdgeTick == Duration.zero
          ? 16.0
          : (elapsed - _lastEdgeTick).inMicroseconds / 1000.0;
      _lastEdgeTick = elapsed;
      final scale = (dtMs / 16.667).clamp(0.25, 2.5);
      final coord = _lastPointerCoord;
      double speed = 0.0;
      if (coord < edgeZone) {
        speed = ((edgeZone - coord) / edgeZone).clamp(0.0, 1.0) * 6.5 * scale;
      } else if (coord > lastTrackExtent - edgeZone) {
        speed =
            -((coord - (lastTrackExtent - edgeZone)) / edgeZone).clamp(
              0.0,
              1.0,
            ) *
            6.5 *
            scale;
      }
      if (speed == 0.0) return;
      _fineAnchorCoord += speed;
      _updateFineFromCoord(coord);
    });
    if (!_edgePanTicker!.isActive) {
      _lastEdgeTick = Duration.zero;
      _edgePanTicker!.start();
    }
  }

  void _updateMacroFromCoord(double localCoord) {
    if (scrubItemCount <= 1 || lastTrackExtent <= 0) return;
    final usable = (lastTrackExtent - macroEdgePad * 2).clamp(
      1.0,
      lastTrackExtent,
    );
    final raw = ((localCoord - macroEdgePad) / usable).clamp(0.0, 1.0);
    final directed = scrubReversed ? (1.0 - raw) : raw;
    final maxIdx = (scrubItemCount - 1).toDouble();
    final fracIdx = directed * maxIdx;
    final nextIdx = fracIdx.round().clamp(0, scrubItemCount - 1);
    setState(() => continuousIndex = fracIdx);
    if (nextIdx != scrubActiveIndex) {
      HapticFeedback.selectionClick();
      _triggerSnapPop();
      onScrubIndexChanged(nextIdx);
    }
  }

  void _updateFineFromCoord(double localCoord) {
    if (scrubItemCount <= 1) return;
    final clamped = localCoord
        .clamp(
          macroEdgePad,
          math.max(macroEdgePad, lastTrackExtent - macroEdgePad),
        )
        .toDouble();
    final deltaCoord = clamped - _fineAnchorCoord;
    final deltaItems =
        (scrubReversed ? -deltaCoord : deltaCoord) / fineStepExtent;
    final maxIdx = (scrubItemCount - 1).toDouble();
    final rawIdx = (_fineAnchorIndex + deltaItems).clamp(0.0, maxIdx);
    final nextIdx = rawIdx.round().clamp(0, scrubItemCount - 1);
    setState(() {
      finePointerCoord = clamped;
      continuousIndex = rawIdx;
    });
    if (nextIdx != scrubActiveIndex) {
      HapticFeedback.selectionClick();
      onScrubIndexChanged(nextIdx);
    }
  }

  void handleScrubPointerDown(int pointerId, double coord) {
    if (_activePointerId != null) return;
    _activePointerId = pointerId;
    _pointerDownTime = DateTime.now();
    _pointerDownCoord = coord;
    _dwellAnchorCoord = coord;
    _lastPointerCoord = coord;
    setState(() {
      pointerActive = true;
      fineMode = false;
      continuousIndex = scrubActiveIndex.toDouble();
    });
    onScrubActiveChanged?.call(true);
    morphCtrl.forward();
    _updateMacroFromCoord(coord);
    _armDwellTimer();
  }

  void handleScrubPointerMove(int pointerId, double coord) {
    if (pointerId != _activePointerId) return;
    _lastPointerCoord = coord;
    if (fineMode) {
      _updateFineFromCoord(coord);
      _updateEdgePan(coord);
      return;
    }
    if ((coord - _dwellAnchorCoord).abs() > _dwellTolerancePx) {
      _dwellAnchorCoord = coord;
      _armDwellTimer();
    }
    _updateMacroFromCoord(coord);
  }

  void handleScrubPointerEnd(int pointerId, double? finalCoord) {
    if (pointerId != _activePointerId) return;
    _cancelDwellTimers();
    _edgePanTicker?.stop();
    _lastEdgeTick = Duration.zero;
    _activePointerId = null;

    if (!fineMode && finalCoord != null && _pointerDownTime != null) {
      final elapsed = DateTime.now().difference(_pointerDownTime!);
      if (elapsed.inMilliseconds < 210 &&
          (finalCoord - _pointerDownCoord).abs() < 10.0) {
        _updateMacroFromCoord(finalCoord);
      }
    }

    setState(() {
      pointerActive = false;
      fineMode = false;
      continuousIndex = null;
    });
    onScrubActiveChanged?.call(false);
    fineCtrl.reverse();
    morphCtrl.reverse();
  }
}
