import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:liquid_glass_renderer/liquid_glass_renderer.dart' as lgr;
import 'package:material_ui/material_ui.dart';

import '../../video/video_scrubber.dart';

/// Resting timestamp and optional active A–B loop indicator hovering above
/// [LiquidGlassVideoScrubber]'s slim crystal track.
class VideoScrubberRestingStatus extends StatelessWidget {
  const VideoScrubberRestingStatus({
    super.key,
    required this.restingLabel,
    required this.progress,
    required this.opacity,
    this.activeLoopLabel,
  });

  final String restingLabel;
  final double progress;
  final double opacity;
  final String? activeLoopLabel;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Opacity(
        opacity: opacity,
        child: Row(
          mainAxisAlignment: activeLoopLabel != null
              ? MainAxisAlignment.spaceBetween
              : (progress >= 0.42
                    ? MainAxisAlignment.start
                    : MainAxisAlignment.end),
          children: [
            if (activeLoopLabel != null && progress < 0.42)
              _InlineLoopIndicator(label: activeLoopLabel!),
            Text(
              restingLabel,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.1,
                color: Color(0xEAFFFFFF),
                fontFeatures: [FontFeature.tabularFigures()],
                shadows: [
                  Shadow(
                    color: Color(0x99000000),
                    blurRadius: 8,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
            ),
            if (activeLoopLabel != null && progress >= 0.42)
              _InlineLoopIndicator(label: activeLoopLabel!),
          ],
        ),
      ),
    );
  }
}

class _InlineLoopIndicator extends StatelessWidget {
  const _InlineLoopIndicator({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.repeat_rounded,
          size: 13.5,
          color: Color(0xFF7EC4FF),
          shadows: [
            Shadow(color: Color(0xAA000000), blurRadius: 8, offset: Offset(0, 1)),
          ],
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
            color: Color(0xFF9CD4FF),
            fontFeatures: [FontFeature.tabularFigures()],
            shadows: [
              Shadow(
                color: Color(0xAA000000),
                blurRadius: 8,
                offset: Offset(0, 1),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Crystal Liquid Glass progress track with luminous elapsed fill and optional
/// selected clip / point marker overlays.
class VideoScrubberTrackBar extends StatelessWidget {
  const VideoScrubberTrackBar({
    super.key,
    required this.width,
    required this.height,
    required this.centerX,
    required this.edgePad,
    required this.visibility,
    required this.glassSettings,
    required this.markers,
  });

  final double width;
  final double height;
  final double centerX;
  final double edgePad;
  final double visibility;
  final lgr.LiquidGlassSettings glassSettings;
  final List<LiquidGlassVideoClipMarker> markers;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final radius = height / 2;
    return lgr.LiquidStretch(
      interactionScale: 1.008,
      child: lgr.LiquidGlass.withOwnLayer(
        shape: lgr.LiquidRoundedSuperellipse(borderRadius: radius),
        settings: glassSettings,
        useBackdropGroup: true,
        appearance: lgr.LiquidGlassAppearance.ios27Clear(
          tint: isDark ? const Color(0x52090B10) : const Color(0x52DCE0E8),
          visibility: visibility,
        ),
        shadows: [
          BoxShadow(
            color: Color.fromRGBO(0, 0, 0, (isDark ? 0.45 : 0.22) * visibility),
            blurRadius: 24 * visibility,
            offset: Offset(0, 8 * visibility),
          ),
        ],
        child: lgr.GlassGlow(
          child: Opacity(
            opacity: visibility,
            child: SizedBox(
              width: width,
              height: height,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: isDark
                              ? const [
                                  Color(0x5206080D),
                                  Color(0x7004060A),
                                  Color(0x4C06080D),
                                ]
                              : const [
                                  Color(0x48D0D5DF),
                                  Color(0x62C6CCD8),
                                  Color(0x42D0D5DF),
                                ],
                        ),
                      ),
                    ),
                    Positioned(
                      top: 0,
                      bottom: 0,
                      left: 0,
                      width: (centerX + 12.0).clamp(0.0, width),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: isDark
                                ? const [
                                    Color(0x78EAEFF8),
                                    Color(0xB4FFFFFF),
                                    Color(0xA4FFFFFF),
                                    Color(0x00FFFFFF),
                                  ]
                                : const [
                                    Color(0x991C1C1E),
                                    Color(0xCC1C1C1E),
                                    Color(0xB41C1C1E),
                                    Color(0x001C1C1E),
                                  ],
                            stops: const [0.0, 0.78, 0.90, 1.0],
                          ),
                        ),
                      ),
                    ),
                    for (final marker in markers)
                      _VideoClipMarkerOverlay(
                        marker: marker,
                        barWidth: width,
                        edgePad: edgePad,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VideoClipMarkerOverlay extends StatelessWidget {
  const _VideoClipMarkerOverlay({
    required this.marker,
    required this.barWidth,
    required this.edgePad,
  });

  final LiquidGlassVideoClipMarker marker;
  final double barWidth;
  final double edgePad;

  double _xForFraction(double fraction) => ui.lerpDouble(
    edgePad,
    math.max(edgePad, barWidth - edgePad),
    fraction.clamp(0.0, 1.0),
  )!;

  @override
  Widget build(BuildContext context) {
    final startX = _xForFraction(marker.startFraction);
    if (!marker.isRange) {
      return Positioned(
        top: 1.5,
        bottom: 1.5,
        left: startX - 1.25,
        width: 2.5,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xE69CD4FF),
            borderRadius: BorderRadius.circular(1.5),
          ),
        ),
      );
    }

    final endX = _xForFraction(marker.endFraction!);
    return Positioned(
      top: 0,
      bottom: 0,
      left: startX,
      width: math.max(4.0, endX - startX),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: marker.isLooping
              ? const Color(0x8A0A84FF)
              : const Color(0x48409CFF),
          border: Border.symmetric(
            vertical: BorderSide(
              color: marker.isLooping
                  ? const Color(0xFF8CD0FF)
                  : const Color(0x998CD0FF),
              width: 1.6,
            ),
          ),
        ),
      ),
    );
  }
}

/// Clear refractive pill handle tracking the active playhead position.
class VideoScrubberLensHandle extends StatelessWidget {
  const VideoScrubberLensHandle({
    super.key,
    required this.radius,
    required this.visibility,
    required this.glassSettings,
  });

  final double radius;
  final double visibility;
  final lgr.LiquidGlassSettings glassSettings;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return IgnorePointer(
      child: lgr.LiquidGlass.withOwnLayer(
        shape: lgr.LiquidRoundedSuperellipse(borderRadius: radius),
        settings: glassSettings,
        useBackdropGroup: true,
        appearance: lgr.LiquidGlassAppearance.ios27Clear(
          tint: isDark ? const Color(0x20FFFFFF) : const Color(0x50FFFFFF),
          visibility: visibility,
        ),
        shadows: [
          BoxShadow(
            color: Color.fromRGBO(0, 0, 0, (isDark ? 0.42 : 0.22) * visibility),
            blurRadius: 14 * visibility,
            offset: Offset(0, 4 * visibility),
          ),
        ],
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: isDark
                  ? Color.fromRGBO(255, 255, 255, 0.62 * visibility)
                  : Color.fromRGBO(0, 0, 0, 0.22 * visibility),
              width: 0.9,
            ),
          ),
        ),
      ),
    );
  }
}
