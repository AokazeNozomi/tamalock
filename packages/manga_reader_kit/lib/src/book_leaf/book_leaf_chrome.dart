import 'dart:ui' as ui;

import 'package:liquid_glass_renderer/liquid_glass_renderer.dart' as lgr;
import 'package:material_ui/material_ui.dart';

import '../../controls/book_leaf_scrubber.dart';
import 'book_leaf_scrub_mixin.dart';

/// Shared `liquid_glass_renderer` optical presets scoped to Book-Leaf scrubbers.
abstract final class BookLeafGlassPresets {
  static final lgr.LiquidGlassSettings bulgingLensGlass =
      lgr.LiquidGlassSettings.ios27Clear(frost: 0.2).copyWith(
        refractionHeight: 11.5,
        refractionAmount: 24,
        refractionFitsShape: false,
        dispersion: -0.05,
        highlight: 1.18,
        contourStrength: 0.64,
        contourDirectionality: 1.0,
      );

  static final lgr.LiquidGlassSettings barGlass =
      lgr.LiquidGlassSettings.ios27Clear(frost: 4.5).copyWith(
        refractionHeight: 20,
        refractionAmount: 62,
        refractionFitsShape: true,
        dispersion: -0.09,
        highlight: 1.04,
        contourStrength: 0.56,
        contourDirectionality: 1.0,
      );
}

/// Shared Compass Pill floating above/beside the magnifying crystal lens.
class BookLeafCompassPill extends StatelessWidget {
  const BookLeafCompassPill({
    super.key,
    required this.width,
    required this.height,
    required this.visibility,
    required this.spreadOut,
    required this.firstPage,
    required this.totalPages,
    required this.progress,
    required this.reversed,
    required this.glassSettings,
  });

  final double width;
  final double height;
  final double visibility;
  final double spreadOut;
  final int firstPage;
  final int totalPages;
  final double progress;
  final bool reversed;
  final lgr.LiquidGlassSettings glassSettings;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final radius = height / 2;
    final tint = isDark
        ? Color.lerp(
            const Color(0x760C0E14),
            const Color(0x880B0D14),
            spreadOut,
          )!
        : Color.lerp(
            const Color(0x82EAECEF),
            const Color(0x94E2E6EE),
            spreadOut,
          )!;
    final f = ((spreadOut - 0.15) / 0.85).clamp(0.0, 1.0);

    return lgr.LiquidGlass.withOwnLayer(
      shape: lgr.LiquidRoundedSuperellipse(borderRadius: radius),
      settings: glassSettings,
      useBackdropGroup: true,
      appearance: lgr.LiquidGlassAppearance.ios27Clear(
        tint: tint,
        visibility: visibility,
      ),
      shadows: [
        BoxShadow(
          color: Color.fromRGBO(0, 0, 0, (isDark ? 0.42 : 0.18) * visibility),
          blurRadius: 16 * visibility,
          offset: Offset(0, 4 * visibility),
        ),
      ],
      child: Opacity(
        opacity: visibility,
        child: SizedBox(
          width: width,
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                BookLeafPageText(firstPage: firstPage, totalPages: totalPages),
                if (f > 0.02)
                  ClipRect(
                    child: Align(
                      alignment: Alignment.topCenter,
                      heightFactor: f,
                      child: Opacity(
                        opacity: f,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: SizedBox(
                            width: 92,
                            height: 5.0,
                            child: _BookLeafCompassTrack(
                              progress: progress,
                              reversed: reversed,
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
      ),
    );
  }
}

class _BookLeafCompassTrack extends StatelessWidget {
  const _BookLeafCompassTrack({required this.progress, required this.reversed});

  final double progress;
  final bool reversed;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final u = (reversed ? (1.0 - progress) : progress).clamp(0.0, 1.0);
        final pipX = (u * (w - 5.0)).clamp(0.0, w - 5.0);
        final fillW = (w * progress).clamp(4.0, w);
        return Stack(
          alignment: Alignment.center,
          children: [
            Container(
              height: 2.5,
              decoration: BoxDecoration(
                color: const Color(0x40FFFFFF),
                borderRadius: BorderRadius.circular(1.5),
              ),
            ),
            Positioned(
              left: reversed ? null : 0,
              right: reversed ? 0 : null,
              width: fillW,
              height: 2.5,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xCCFFFFFF),
                  borderRadius: BorderRadius.circular(1.5),
                ),
              ),
            ),
            Positioned(
              left: pipX,
              width: 5.0,
              height: 5.0,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class BookLeafPageText extends StatelessWidget {
  const BookLeafPageText({
    super.key,
    required this.firstPage,
    required this.totalPages,
  });

  final int firstPage;
  final int totalPages;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Text(
      '$firstPage / $totalPages',
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.visible,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: isDark ? const Color(0xF5FFFFFF) : const Color(0xF51C1C1E),
      ),
    );
  }
}

class BookLeafSinglePageThumb extends StatelessWidget {
  const BookLeafSinglePageThumb({
    super.key,
    required this.pageIndex,
    required this.pageBuilder,
    this.isWide = false,
  });

  final int pageIndex;
  final Widget Function(BuildContext context, int pageIndex) pageBuilder;
  final bool isWide;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.contain,
      child: SizedBox(
        width: isWide ? 683 : 342,
        height: 484,
        child: pageBuilder(context, pageIndex),
      ),
    );
  }
}

class BookLeafSpreadThumb extends StatelessWidget {
  const BookLeafSpreadThumb({
    super.key,
    required this.slot,
    required this.reversed,
    required this.pageBuilder,
  });

  final LiquidGlassBookLeafSlot slot;
  final bool reversed;
  final Widget Function(BuildContext context, int pageIndex) pageBuilder;

  @override
  Widget build(BuildContext context) {
    if (!slot.isDouble) {
      return BookLeafSinglePageThumb(
        pageIndex: slot.primaryIndex,
        pageBuilder: pageBuilder,
        isWide: slot.isWideSpread,
      );
    }
    final leftIdx = reversed ? slot.secondaryIndex! : slot.primaryIndex;
    final rightIdx = reversed ? slot.primaryIndex : slot.secondaryIndex!;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: BookLeafSinglePageThumb(
            pageIndex: leftIdx,
            pageBuilder: pageBuilder,
          ),
        ),
        Container(width: 1.0, color: const Color(0x55000000)),
        Expanded(
          child: BookLeafSinglePageThumb(
            pageIndex: rightIdx,
            pageBuilder: pageBuilder,
          ),
        ),
      ],
    );
  }
}

/// Axis-agnostic animated book-leaf tile with directional shadow and specular
/// page edge highlight.
class BookLeafTile extends StatelessWidget {
  const BookLeafTile({
    super.key,
    required this.axis,
    required this.leaf,
    required this.crossExtent,
    required this.barCrossExtent,
    required this.isRead,
    required this.spreadOut,
    required this.child,
  });

  final Axis axis;
  final AnimatedBookLeaf leaf;
  final double crossExtent;
  final double barCrossExtent;
  final bool isRead;
  final double spreadOut;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shadowDir = leaf.isLeadingWing ? -1.0 : 1.0;
    final deckDepth = (1.0 - spreadOut).clamp(0.0, 1.0);
    final edgeColor = Color.lerp(
      isRead ? const Color(0x96FFFFFF) : const Color(0x42FFFFFF),
      const Color(0x6806080E),
      spreadOut,
    )!;
    final isHorizontal = axis == Axis.horizontal;

    return Positioned(
      left: isHorizontal ? leaf.pos : (barCrossExtent - crossExtent) / 2,
      top: isHorizontal ? (barCrossExtent - crossExtent) / 2 : leaf.pos,
      width: isHorizontal ? leaf.extent : crossExtent,
      height: isHorizontal ? crossExtent : leaf.extent,
      child: DecoratedBox(
        decoration: BoxDecoration(
          boxShadow: deckDepth > 0.02
              ? [
                  BoxShadow(
                    color: Color.fromRGBO(
                      0,
                      0,
                      0,
                      (isRead ? 0.40 : 0.54) * deckDepth,
                    ),
                    blurRadius: 6.5 * deckDepth,
                    offset: isHorizontal
                        ? Offset(shadowDir * 3.0 * deckDepth, 0)
                        : Offset(0, shadowDir * 3.0 * deckDepth),
                  ),
                ]
              : const [],
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            child,
            if (isHorizontal)
              Positioned(
                top: 0,
                bottom: 0,
                left: leaf.isLeadingWing ? 0 : null,
                right: leaf.isLeadingWing ? null : 0,
                width: ui.lerpDouble(1.0, 1.4, spreadOut)!,
                child: ColoredBox(color: edgeColor),
              )
            else
              Positioned(
                left: 0,
                right: 0,
                top: leaf.isLeadingWing ? 0 : null,
                bottom: leaf.isLeadingWing ? null : 0,
                height: ui.lerpDouble(1.0, 1.4, spreadOut)!,
                child: ColoredBox(color: edgeColor),
              ),
          ],
        ),
      ),
    );
  }
}

/// Shared morphing translucent Liquid Glass container shell for Book-Leaf bars.
class BookLeafGlassBarShell extends StatelessWidget {
  const BookLeafGlassBarShell({
    super.key,
    required this.borderRadius,
    required this.visibility,
    required this.tint,
    required this.child,
    this.width,
    this.height,
  });

  final double borderRadius;
  final double visibility;
  final Color tint;
  final Widget child;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final inner = ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: child,
    );

    return lgr.LiquidStretch(
      interactionScale: 1.008,
      child: lgr.LiquidGlass.withOwnLayer(
        shape: lgr.LiquidRoundedSuperellipse(borderRadius: borderRadius),
        settings: BookLeafGlassPresets.barGlass,
        useBackdropGroup: true,
        appearance: lgr.LiquidGlassAppearance.ios27Clear(
          tint: tint,
          visibility: visibility,
        ),
        shadows: [
          BoxShadow(
            color: Color.fromRGBO(0, 0, 0, 0.45 * visibility),
            blurRadius: 28 * visibility,
            offset: Offset(0, 10 * visibility),
          ),
        ],
        child: lgr.GlassGlow(
          child: Opacity(
            opacity: visibility,
            child: (width != null || height != null)
                ? SizedBox(width: width, height: height, child: inner)
                : inner,
          ),
        ),
      ),
    );
  }
}

/// Shared specular rim bevel + read/unread gradient wash layered over expanded
/// Book-Leaf thumbnails.
class BookLeafSpecularOverlay extends StatelessWidget {
  const BookLeafSpecularOverlay({
    super.key,
    required this.axis,
    required this.borderRadius,
    required this.barExtent,
    required this.fillExtent,
    this.reversed = false,
  });

  final Axis axis;
  final double borderRadius;
  final double barExtent;
  final double fillExtent;
  final bool reversed;

  @override
  Widget build(BuildContext context) {
    final isHorizontal = axis == Axis.horizontal;
    final unreadOffset = (fillExtent - 14.0).clamp(0.0, barExtent);
    final readSpan = (fillExtent + 16.0).clamp(0.0, barExtent);

    return Stack(
      children: [
        if (isHorizontal) ...[
          Positioned(
            top: 0,
            bottom: 0,
            left: reversed ? 0 : unreadOffset,
            right: reversed ? unreadOffset : 0,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: reversed
                        ? Alignment.centerLeft
                        : Alignment.centerRight,
                    end: reversed
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    colors: const [
                      Color(0x9C06080E),
                      Color(0x8806080E),
                      Color(0x0006080E),
                    ],
                    stops: const [0.0, 0.88, 1.0],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            bottom: 0,
            left: reversed ? null : 0,
            right: reversed ? 0 : null,
            width: readSpan,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: reversed
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    end: reversed
                        ? Alignment.centerLeft
                        : Alignment.centerRight,
                    colors: const [
                      Color(0x18FFFFFF),
                      Color(0x36FFFFFF),
                      Color(0x00FFFFFF),
                    ],
                    stops: const [0.0, 0.84, 1.0],
                  ),
                ),
              ),
            ),
          ),
        ] else ...[
          Positioned(
            top: unreadOffset,
            left: 0,
            right: 0,
            bottom: 0,
            child: const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x0006080E),
                      Color(0x8806080E),
                      Color(0x9C06080E),
                    ],
                    stops: [0.0, 0.14, 1.0],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: readSpan,
            child: const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x18FFFFFF),
                      Color(0x36FFFFFF),
                      Color(0x00FFFFFF),
                    ],
                    stops: [0.0, 0.84, 1.0],
                  ),
                ),
              ),
            ),
          ),
        ],
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(borderRadius),
                gradient: LinearGradient(
                  begin: isHorizontal
                      ? Alignment.topCenter
                      : Alignment.centerLeft,
                  end: isHorizontal
                      ? Alignment.bottomCenter
                      : Alignment.centerRight,
                  colors: const [
                    Color(0x60FFFFFF),
                    Color(0x18FFFFFF),
                    Color(0x00FFFFFF),
                    Color(0x12000000),
                    Color(0x3EFFFFFF),
                  ],
                  stops: const [0.0, 0.16, 0.48, 0.86, 1.0],
                ),
                border: Border.all(color: const Color(0x6AFFFFFF), width: 1.1),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shared bulging optical `LiquidGlass` magnifying dome with fine-scrub grip
/// ticks (horizontal left/right ticks OR vertical top/bottom ticks).
class BookLeafMagnifyingLensShell extends StatelessWidget {
  const BookLeafMagnifyingLensShell({
    super.key,
    required this.axis,
    required this.lensRadius,
    required this.visibility,
    required this.expandedOpacity,
    required this.spreadOut,
    required this.apertureChild,
  });

  final Axis axis;
  final double lensRadius;
  final double visibility;
  final double expandedOpacity;
  final double spreadOut;
  final Widget apertureChild;

  @override
  Widget build(BuildContext context) {
    final isHorizontal = axis == Axis.horizontal;
    final gripOpacity = (spreadOut * visibility).clamp(0.0, 1.0);

    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (expandedOpacity > 0.08)
            Opacity(
              opacity: (expandedOpacity * visibility).clamp(0.0, 1.0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(lensRadius),
                child: apertureChild,
              ),
            ),
          lgr.LiquidGlass.withOwnLayer(
            shape: lgr.LiquidRoundedSuperellipse(borderRadius: lensRadius),
            settings: BookLeafGlassPresets.bulgingLensGlass,
            useBackdropGroup: true,
            appearance: lgr.LiquidGlassAppearance.ios27Clear(
              tint: Color.lerp(
                const Color(0x16FFFFFF),
                const Color(0x22FFFFFF),
                spreadOut,
              )!,
              visibility: visibility,
            ),
            shadows: [
              BoxShadow(
                color: Color.fromRGBO(0, 0, 0, 0.54 * visibility),
                blurRadius: 21 * visibility,
                offset: Offset(0, 6 * visibility),
              ),
              BoxShadow(
                color: Color.fromRGBO(255, 255, 255, 0.25 * visibility),
                blurRadius: 10 * visibility,
                spreadRadius: -1,
              ),
            ],
            child: spreadOut > 0.05
                ? _LensGripTicks(
                    isHorizontal: isHorizontal,
                    opacity: gripOpacity,
                  )
                : const SizedBox.expand(),
          ),
        ],
      ),
    );
  }
}

class _LensGripTicks extends StatelessWidget {
  const _LensGripTicks({required this.isHorizontal, required this.opacity});

  final bool isHorizontal;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final tick = Opacity(
      opacity: opacity,
      child: Container(
        width: isHorizontal ? 2.5 : 24,
        height: isHorizontal ? 24 : 2.5,
        decoration: BoxDecoration(
          color: const Color(0xE8FFFFFF),
          borderRadius: BorderRadius.circular(1.5),
          boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 4)],
        ),
      ),
    );
    if (isHorizontal) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Positioned(left: 4.5, top: 0, bottom: 0, child: Center(child: tick)),
          Positioned(right: 4.5, top: 0, bottom: 0, child: Center(child: tick)),
        ],
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(top: 4.5, left: 0, right: 0, child: Center(child: tick)),
        Positioned(bottom: 4.5, left: 0, right: 0, child: Center(child: tick)),
      ],
    );
  }
}
