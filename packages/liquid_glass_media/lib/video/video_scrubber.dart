import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart' as lgr;
import 'package:material_ui/material_ui.dart';

import '../src/video/video_scrubber_chrome.dart';
import '../src/video/video_trickplay_carousel.dart';
import '../utils/media_time_format.dart';

/// A saved timestamp point marker or A–B clip range displayed flush inside
/// [LiquidGlassVideoScrubber]'s slim crystal track.
class LiquidGlassVideoClipMarker {
  const LiquidGlassVideoClipMarker({
    required this.startFraction,
    this.endFraction,
    this.isLooping = false,
  });

  final double startFraction;
  final double? endFraction;
  final bool isLooping;

  bool get isRange => endFraction != null && endFraction! > startFraction;
}

/// Approved Apple iOS 26 Liquid Glass Video Scrubber:
/// - **Resting**: Slim `10pt` crystal track + clear refractive pill handle +
///   borderless tabular elapsed/total timestamp.
/// - **Scrubbing**: Smoothly morphs into an edge-to-edge Netflix-style
///   trickplay conveyor carousel with centered hero crystal frame.
/// - **Vertical-Drag Fine Scrubbing**: Pulling upward away from the track
///   smoothly shifts scrub speed `1× → 0.5× (Half) → 0.25× (Fine)` without
///   jumping.
/// - **Selected-Clip-Only Highlight**: Pass [selectedClip] to highlight only
///   the currently selected/looping clip on the progress bar (keeping the track
///   clean and uncluttered).
class LiquidGlassVideoScrubber extends StatefulWidget {
  const LiquidGlassVideoScrubber({
    super.key,
    required this.progress,
    required this.totalSeconds,
    required this.frameBuilder,
    required this.onChanged,
    this.onScrubbingChanged,
    this.sampleCount = 26,
    this.visibility = 1.0,
    this.selectedClip,
    this.clipMarkers = const [],
    this.activeLoopLabel,
  });

  final double progress;
  final int totalSeconds;
  final Widget Function(BuildContext context, double progress) frameBuilder;
  final ValueChanged<double> onChanged;
  final ValueChanged<bool>? onScrubbingChanged;
  final int sampleCount;
  final double visibility;

  /// The single active/selected clip highlight to render on the progress track.
  /// Preferred over [clipMarkers] so unselected clips never clutter the bar.
  final LiquidGlassVideoClipMarker? selectedClip;

  /// Optional legacy marker list (ignored when [selectedClip] is provided).
  final List<LiquidGlassVideoClipMarker> clipMarkers;
  final String? activeLoopLabel;

  static String formatTime(int totalSeconds) =>
      MediaTimeFormat.format(totalSeconds);

  @override
  State<LiquidGlassVideoScrubber> createState() =>
      _LiquidGlassVideoScrubberState();
}

class _LiquidGlassVideoScrubberState extends State<LiquidGlassVideoScrubber>
    with SingleTickerProviderStateMixin {
  static const _barSideInset = 20.0;
  static const _edgePad = 22.0;
  static const _restBarH = 10.0;
  static const _expandedBarH = 15.0;
  static const _restHandleW = 34.0;
  static const _restHandleH = 20.0;

  late final AnimationController _morphCtrl;
  late final CurvedAnimation _morph;
  int? _activePointerId;
  double _barWidth = 1.0;
  double _anchorDx = 0.0;
  double _anchorDy = 0.0;
  double _anchorProgress = 0.0;
  double _scrubSpeed = 1.0;

  static final lgr.LiquidGlassSettings _barGlass =
      lgr.LiquidGlassSettings.ios27Clear(frost: 4.5).copyWith(
        refractionHeight: 18,
        refractionAmount: 54,
        refractionFitsShape: true,
        dispersion: -0.07,
        highlight: 1.05,
        contourStrength: 0.56,
      );

  static final lgr.LiquidGlassSettings _lensGlass =
      lgr.LiquidGlassSettings.ios27Clear(frost: 0.2).copyWith(
        refractionHeight: 10.5,
        refractionAmount: 22,
        refractionFitsShape: false,
        dispersion: -0.05,
        highlight: 1.18,
        contourStrength: 0.64,
      );

  @override
  void initState() {
    super.initState();
    _morphCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      reverseDuration: const Duration(milliseconds: 210),
    );
    _morph = CurvedAnimation(
      parent: _morphCtrl,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
  }

  @override
  void dispose() {
    _morph.dispose();
    _morphCtrl.dispose();
    super.dispose();
  }

  void _updateFromPointer(double dx, double dy) {
    final usable = (_barWidth - _edgePad * 2).clamp(1.0, _barWidth);
    final verticalLift = (_anchorDy - dy).clamp(0.0, 200.0);
    final nextSpeed = verticalLift > 110
        ? 0.25
        : (verticalLift > 55 ? 0.5 : 1.0);
    if (nextSpeed != _scrubSpeed) {
      HapticFeedback.selectionClick();
      _anchorDx = dx;
      _anchorProgress = widget.progress;
      setState(() => _scrubSpeed = nextSpeed);
    }
    if (_scrubSpeed == 1.0) {
      widget.onChanged(((dx - _edgePad) / usable).clamp(0.0, 1.0));
    } else {
      final deltaP = ((dx - _anchorDx) / usable) * _scrubSpeed;
      widget.onChanged((_anchorProgress + deltaP).clamp(0.0, 1.0));
    }
  }

  void _handlePointerDown(PointerDownEvent e) {
    if (_activePointerId != null) return;
    _activePointerId = e.pointer;
    _anchorDx = e.localPosition.dx - _barSideInset;
    _anchorDy = e.localPosition.dy;
    _anchorProgress = widget.progress;
    _scrubSpeed = 1.0;
    widget.onScrubbingChanged?.call(true);
    _morphCtrl.forward();
    _updateFromPointer(_anchorDx, _anchorDy);
  }

  void _handlePointerMove(PointerMoveEvent e) {
    if (e.pointer != _activePointerId) return;
    _updateFromPointer(e.localPosition.dx - _barSideInset, e.localPosition.dy);
  }

  void _handlePointerEnd(int pointerId) {
    if (pointerId != _activePointerId) return;
    _activePointerId = null;
    _scrubSpeed = 1.0;
    widget.onScrubbingChanged?.call(false);
    _morphCtrl.reverse();
  }

  @override
  Widget build(BuildContext context) {
    final vis = widget.visibility.clamp(0.0, 1.0);
    final p = widget.progress.clamp(0.0, 1.0);
    final elapsed = (widget.totalSeconds * p).round();
    final restingLabel =
        '${LiquidGlassVideoScrubber.formatTime(elapsed)} / ${LiquidGlassVideoScrubber.formatTime(widget.totalSeconds)}';
    final sampleCount = widget.sampleCount < 2 ? 2 : widget.sampleCount;
    final visibleMarkers = widget.selectedClip != null
        ? [widget.selectedClip!]
        : widget.clipMarkers;

    return LayoutBuilder(
      builder: (context, constraints) {
        final fullW = constraints.maxWidth;
        final barW = (fullW - _barSideInset * 2).clamp(120.0, fullW);
        _barWidth = barW;

        final isWideBar = fullW >= 600;
        final centerFrameW = isWideBar ? 204.0 : 126.0;
        final centerFrameH = centerFrameW / (16 / 9);
        final sideFrameW = isWideBar ? 142.0 : 80.0;
        final sideFrameH = sideFrameW / (16 / 9);
        final frameGap = isWideBar ? 8.0 : 6.0;
        final ribbonH = centerFrameH + 38.0;

        return AnimatedBuilder(
          animation: _morph,
          builder: (context, _) {
            final t = _morph.value;
            final restOpacity = (1.0 - t * 2.4).clamp(0.0, 1.0);
            final dragOpacity = ((t - 0.14) / 0.86).clamp(0.0, 1.0);

            final barH = ui.lerpDouble(_restBarH, _expandedBarH, t)!;
            final centerX = ui.lerpDouble(
              _edgePad,
              math.max(_edgePad, barW - _edgePad),
              p,
            )!;
            final handleW = ui.lerpDouble(_restHandleW, 42.0, t)!;
            final handleH = ui.lerpDouble(_restHandleH, 26.0, t)!;
            final handleBottom = (barH - handleH) / 2;
            final carouselBottom =
                barH + math.max(0.0, (handleH - barH) / 2) + 14.0;
            final stackH = math.max(52.0, carouselBottom + ribbonH + 4.0);

            return Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _handlePointerDown,
              onPointerMove: _handlePointerMove,
              onPointerUp: (e) => _handlePointerEnd(e.pointer),
              onPointerCancel: (e) => _handlePointerEnd(e.pointer),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (_) {},
                child: SizedBox(
                  width: fullW,
                  height: stackH,
                  child: BackdropGroup(
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.bottomCenter,
                      children: [
                      if (restOpacity > 0.01)
                        Positioned(
                          left: _barSideInset + 4,
                          right: _barSideInset + 4,
                          bottom: _restHandleH + 6.0,
                          child: VideoScrubberRestingStatus(
                            restingLabel: restingLabel,
                            progress: p,
                            opacity: restOpacity * vis,
                            activeLoopLabel: widget.activeLoopLabel,
                          ),
                        ),
                      if (dragOpacity > 0.02)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: carouselBottom,
                          child: VideoTrickplayCarousel(
                            fullWidth: fullW,
                            progress: p,
                            elapsedSeconds: elapsed,
                            scrubSpeed: _scrubSpeed,
                            sampleCount: sampleCount,
                            dragOpacity: dragOpacity,
                            visibility: vis,
                            centerFrameWidth: centerFrameW,
                            centerFrameHeight: centerFrameH,
                            sideFrameWidth: sideFrameW,
                            sideFrameHeight: sideFrameH,
                            frameGap: frameGap,
                            glassSettings: _barGlass,
                            frameBuilder: widget.frameBuilder,
                          ),
                        ),
                      Positioned(
                        bottom: 0,
                        child: VideoScrubberTrackBar(
                          width: barW,
                          height: barH,
                          centerX: centerX,
                          edgePad: _edgePad,
                          visibility: vis,
                          glassSettings: _barGlass,
                          markers: visibleMarkers,
                        ),
                      ),
                      Positioned(
                        left: _barSideInset + centerX - handleW / 2,
                        bottom: handleBottom,
                        width: handleW,
                        height: handleH,
                        child: VideoScrubberLensHandle(
                          radius: handleH / 2,
                          visibility: vis,
                          glassSettings: _lensGlass,
                        ),
                      ),
                    ],
                  ),
                ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
