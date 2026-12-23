import 'package:liquid_glass_renderer/liquid_glass_renderer.dart' as lgr;
import 'package:material_ui/material_ui.dart';

import '../../utils/media_time_format.dart';

/// Edge-to-edge Netflix-style trickplay conveyor carousel shown above
/// [LiquidGlassVideoScrubber] during active scrubbing.
class VideoTrickplayCarousel extends StatelessWidget {
  const VideoTrickplayCarousel({
    super.key,
    required this.fullWidth,
    required this.progress,
    required this.elapsedSeconds,
    required this.scrubSpeed,
    required this.sampleCount,
    required this.dragOpacity,
    required this.visibility,
    required this.centerFrameWidth,
    required this.centerFrameHeight,
    required this.sideFrameWidth,
    required this.sideFrameHeight,
    required this.frameGap,
    required this.glassSettings,
    required this.frameBuilder,
  });

  final double fullWidth;
  final double progress;
  final int elapsedSeconds;
  final double scrubSpeed;
  final int sampleCount;
  final double dragOpacity;
  final double visibility;
  final double centerFrameWidth;
  final double centerFrameHeight;
  final double sideFrameWidth;
  final double sideFrameHeight;
  final double frameGap;
  final lgr.LiquidGlassSettings glassSettings;
  final Widget Function(BuildContext context, double progress) frameBuilder;

  @override
  Widget build(BuildContext context) {
    final visAlpha = (dragOpacity * visibility).clamp(0.0, 1.0);
    final timeLabel = scrubSpeed < 1.0
        ? '${MediaTimeFormat.format(elapsedSeconds)} · ${scrubSpeed == 0.25 ? 'Fine' : 'Half'}'
        : MediaTimeFormat.format(elapsedSeconds);

    return IgnorePointer(
      child: Transform.scale(
        scale: 0.94 + 0.06 * dragOpacity,
        alignment: Alignment.bottomCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: fullWidth,
              height: centerFrameHeight + 14.0,
              child: LayoutBuilder(
                builder: (ctx, box) => Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: _TrickplaySideRibbon(
                        ribbonWidth: box.maxWidth,
                        ribbonHeight: centerFrameHeight + 14.0,
                        progress: progress,
                        sampleCount: sampleCount,
                        visAlpha: visAlpha,
                        centerFrameWidth: centerFrameWidth,
                        sideFrameWidth: sideFrameWidth,
                        sideFrameHeight: sideFrameHeight,
                        frameGap: frameGap,
                        frameBuilder: frameBuilder,
                      ),
                    ),
                    Positioned(
                      left: box.maxWidth / 2 - (centerFrameWidth + 10.0) / 2,
                      top: 2.0,
                      child: _TrickplayCenterFrame(
                        width: centerFrameWidth,
                        height: centerFrameHeight,
                        progress: progress,
                        visAlpha: visAlpha,
                        glassSettings: glassSettings,
                        frameBuilder: frameBuilder,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Opacity(
              opacity: visAlpha,
              child: Text(
                timeLabel,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.1,
                  color: Colors.white,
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
            ),
          ],
        ),
      ),
    );
  }
}

class _TrickplaySideRibbon extends StatelessWidget {
  const _TrickplaySideRibbon({
    required this.ribbonWidth,
    required this.ribbonHeight,
    required this.progress,
    required this.sampleCount,
    required this.visAlpha,
    required this.centerFrameWidth,
    required this.sideFrameWidth,
    required this.sideFrameHeight,
    required this.frameGap,
    required this.frameBuilder,
  });

  final double ribbonWidth;
  final double ribbonHeight;
  final double progress;
  final int sampleCount;
  final double visAlpha;
  final double centerFrameWidth;
  final double sideFrameWidth;
  final double sideFrameHeight;
  final double frameGap;
  final Widget Function(BuildContext context, double progress) frameBuilder;

  @override
  Widget build(BuildContext context) {
    final focusX = ribbonWidth / 2;
    final continuousIdx = progress * (sampleCount - 1);
    final stride = sideFrameWidth + frameGap;
    final centerGapExtra = (centerFrameWidth + 10.0 - sideFrameWidth) / 2;
    final maxVisibleRadius = (ribbonWidth / 2 / stride).ceil() + 1;
    final nearestIdx = continuousIdx.round();
    final startIdx = (nearestIdx - maxVisibleRadius).clamp(0, sampleCount - 1);
    final endIdx = (nearestIdx + maxVisibleRadius).clamp(0, sampleCount - 1);

    final sideItems = <Widget>[];
    for (var idx = startIdx; idx <= endIdx; idx++) {
      final delta = idx - continuousIdx;
      final absDelta = delta.abs();
      if (absDelta < 0.55) continue;
      final centerPos = focusX + delta * stride + delta.sign * centerGapExtra;
      final scale = (1.0 - (absDelta - 1.0).clamp(0.0, 3.0) * 0.07).clamp(
        0.82,
        1.0,
      );
      final w = sideFrameWidth * scale;
      final h = sideFrameHeight * scale;
      final opacity =
          (0.84 * (1.0 - (absDelta - 1.0).clamp(0.0, 3.0) * 0.16) * visAlpha)
              .clamp(0.0, 1.0);
      if (opacity <= 0.02) continue;

      sideItems.add(
        Positioned(
          left: centerPos - w / 2,
          top: (ribbonHeight - h) / 2,
          child: Opacity(
            opacity: opacity,
            child: Container(
              width: w,
              height: h,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: const Color(0x30FFFFFF),
                  width: 0.65,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10.35),
                child: frameBuilder(context, idx / (sampleCount - 1)),
              ),
            ),
          ),
        ),
      );
    }

    return ShaderMask(
      shaderCallback: (bounds) => const LinearGradient(
        colors: [
          Colors.transparent,
          Colors.white,
          Colors.white,
          Colors.transparent,
        ],
        stops: [0.0, 0.05, 0.95, 1.0],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: Stack(clipBehavior: Clip.hardEdge, children: sideItems),
    );
  }
}

class _TrickplayCenterFrame extends StatelessWidget {
  const _TrickplayCenterFrame({
    required this.width,
    required this.height,
    required this.progress,
    required this.visAlpha,
    required this.glassSettings,
    required this.frameBuilder,
  });

  final double width;
  final double height;
  final double progress;
  final double visAlpha;
  final lgr.LiquidGlassSettings glassSettings;
  final Widget Function(BuildContext context, double progress) frameBuilder;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return lgr.LiquidGlass.withOwnLayer(
      shape: const lgr.LiquidRoundedSuperellipse(borderRadius: 20),
      settings: glassSettings,
      useBackdropGroup: true,
      appearance: lgr.LiquidGlassAppearance.ios27Clear(
        tint: isDark ? const Color(0x720C0E14) : const Color(0x72E4E8F0),
        visibility: visAlpha,
      ),
      shadows: [
        BoxShadow(
          color: Color.fromRGBO(0, 0, 0, (isDark ? 0.58 : 0.28) * visAlpha),
          blurRadius: 26 * visAlpha,
          offset: Offset(0, 8 * visAlpha),
        ),
      ],
      child: Opacity(
        opacity: visAlpha,
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(15),
            child: SizedBox(
              width: width,
              height: height,
              child: frameBuilder(context, progress),
            ),
          ),
        ),
      ),
    );
  }
}
