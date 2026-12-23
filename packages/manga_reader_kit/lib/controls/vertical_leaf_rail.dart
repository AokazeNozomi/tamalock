import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../src/book_leaf/book_leaf_chrome.dart';
import '../src/book_leaf/book_leaf_scrub_mixin.dart';

/// Companion Vertical / Webtoon right-edge Liquid Glass **Book-Leaf Accordion
/// Rail** matching [LiquidGlassBookLeafScrubber] with resting slim pill →
/// `62pt` stacked book-leaf deck → `76pt` press-and-hold spread-out fine-scrub,
/// D2 Compass Pill, and refined optical Liquid Glass magnifying dome.
class LiquidGlassVerticalBookLeafRail extends StatefulWidget {
  const LiquidGlassVerticalBookLeafRail({
    super.key,
    required this.totalPages,
    required this.currentIndex,
    required this.pagePreviewBuilder,
    required this.onPageChanged,
    this.onScrubbingChanged,
    this.visibility = 1.0,
  });

  final int totalPages;
  final int currentIndex;
  final Widget Function(BuildContext context, int pageIndex) pagePreviewBuilder;
  final ValueChanged<int> onPageChanged;
  final ValueChanged<bool>? onScrubbingChanged;
  final double visibility;

  @override
  State<LiquidGlassVerticalBookLeafRail> createState() =>
      _LiquidGlassVerticalBookLeafRailState();
}

class _LiquidGlassVerticalBookLeafRailState
    extends State<LiquidGlassVerticalBookLeafRail>
    with TickerProviderStateMixin, BookLeafScrubMixin {
  @override
  int get scrubItemCount => widget.totalPages;
  @override
  int get scrubActiveIndex => widget.currentIndex;
  @override
  double get macroEdgePad => 58.0;
  @override
  double get fineStepExtent => 76.0 / (1200.0 / 1700.0) + 1.5;
  @override
  void onScrubIndexChanged(int index) => widget.onPageChanged(index);
  @override
  ValueChanged<bool>? get onScrubActiveChanged => widget.onScrubbingChanged;

  @override
  Widget build(BuildContext context) {
    final vis = widget.visibility.clamp(0.0, 1.0);
    if (vis <= 0.001 || widget.totalPages <= 0) return const SizedBox.shrink();

    final maxIdx = (widget.totalPages - 1).clamp(1, 9999);
    final contPage = (continuousIndex ?? widget.currentIndex.toDouble()).clamp(
      0.0,
      maxIdx.toDouble(),
    );
    final activeIdx = contPage.round().clamp(0, widget.totalPages - 1);
    final lo = contPage.floor().clamp(0, widget.totalPages - 1);
    final hi = contPage.ceil().clamp(0, widget.totalPages - 1);
    final frac = contPage - lo;
    final progress = widget.totalPages <= 1
        ? 0.0
        : (contPage / (widget.totalPages - 1)).clamp(0.0, 1.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final railH = constraints.maxHeight;
        lastTrackExtent = railH;

        return AnimatedBuilder(
          animation: scrubAnimationListenable,
          builder: (context, _) {
            final t = morph.value;
            final f = fine.value;
            final snapPop = math.sin(snapPopCtrl.value * math.pi);

            const portraitAspect = 1200.0 / 1700.0;
            const dividerH = 1.5;

            final expandedRailW = ui.lerpDouble(62.0, 76.0, f)!;
            final railW = ui.lerpDouble(32.0, expandedRailW, t)!;
            final railRadius = railW / 2;
            final restingOpacity = (1.0 - t * 2.4).clamp(0.0, 1.0);
            final expandedOpacity = ((t - 0.14) / 0.86).clamp(0.0, 1.0);

            final thumbW = expandedRailW;
            final thumbH = thumbW / portraitAspect;

            final macroCenterY = ui.lerpDouble(
              macroEdgePad,
              math.max(macroEdgePad, railH - macroEdgePad),
              progress,
            )!;
            final activeCenterY = fineMode ? finePointerCoord : macroCenterY;
            final continuousShift = (activeIdx - contPage) * (thumbH + dividerH);

            const restHandleW = 38.0;
            const restHandleH = 58.0;
            const lensLip = 9.0;
            final chargeScale = 1.0 + 0.045 * chargeCtrl.value * (1.0 - f);
            final snapScale = 1.0 + 0.016 * snapPop * (1.0 - f);
            final expandedApertureW =
                ui.lerpDouble(68.0, 82.0, f)! * chargeScale * snapScale;
            final expandedLensW = expandedApertureW + lensLip * 2;
            final expandedLensH =
                expandedApertureW / portraitAspect + lensLip * 2;
            final lensW = ui.lerpDouble(restHandleW, expandedLensW, t)!;
            final lensH = ui.lerpDouble(restHandleH, expandedLensH, t)!;
            final lensRadius = ui.lerpDouble(restHandleW / 2, 30.0, t)!;

            return Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) =>
                  handleScrubPointerDown(e.pointer, e.localPosition.dy),
              onPointerMove: (e) =>
                  handleScrubPointerMove(e.pointer, e.localPosition.dy),
              onPointerUp: (e) =>
                  handleScrubPointerEnd(e.pointer, e.localPosition.dy),
              onPointerCancel: (e) => handleScrubPointerEnd(e.pointer, null),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragStart: (_) {},
                child: SizedBox(
                  width: railW + 144,
                  height: railH,
                  child: BackdropGroup(
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                      if (f > 0.05)
                        Positioned(
                          right: railW + ((lensW - railW) / 2) + 10,
                          top: (activeCenterY - ui.lerpDouble(15.0, 21.0, f)!)
                              .clamp(8.0, math.max(8.0, railH - 46.0)),
                          child: BookLeafCompassPill(
                            width: ui.lerpDouble(96.0, 130.0, f)!,
                            height: ui.lerpDouble(30.0, 42.0, f)!,
                            visibility: vis,
                            spreadOut: f,
                            firstPage: activeIdx + 1,
                            totalPages: widget.totalPages,
                            progress: progress,
                            reversed: false,
                            glassSettings: BookLeafGlassPresets.barGlass,
                          ),
                        ),
                      Positioned(
                        right: 0,
                        top: 0,
                        bottom: 0,
                        width: railW,
                        child: BookLeafGlassBarShell(
                          borderRadius: railRadius,
                          visibility: vis,
                          tint: Theme.of(context).brightness == Brightness.dark
                              ? const Color(0x4A090B10)
                              : const Color(0x4ADCE0E8),
                          child: Stack(
                            children: [
                              if (restingOpacity > 0.01)
                                _VerticalRestingLayer(
                                  railH: railH,
                                  activeCenterY: activeCenterY,
                                  restingOpacity: restingOpacity,
                                ),
                              if (expandedOpacity > 0.01)
                                _VerticalExpandedDeck(
                                  totalPages: widget.totalPages,
                                  activeIdx: activeIdx,
                                  activeCenterY: activeCenterY,
                                  railW: railW,
                                  railH: railH,
                                  railRadius: railRadius,
                                  thumbW: thumbW,
                                  thumbH: thumbH,
                                  expandedOpacity: expandedOpacity,
                                  spreadOut: f,
                                  continuousShift: continuousShift,
                                  riffleFrac: frac,
                                  pagePreviewBuilder: widget.pagePreviewBuilder,
                                ),
                            ],
                          ),
                        ),
                      ),
                      AnimatedPositioned(
                        duration: pointerActive
                            ? Duration.zero
                            : const Duration(milliseconds: 190),
                        curve: Curves.easeOutCubic,
                        right: (railW - lensW) / 2,
                        top: activeCenterY - lensH / 2,
                        width: lensW,
                        height: lensH,
                        child: BookLeafMagnifyingLensShell(
                          axis: Axis.vertical,
                          lensRadius: lensRadius,
                          visibility: vis,
                          expandedOpacity: expandedOpacity,
                          spreadOut: f,
                          apertureChild: _VerticalLensAperture(
                            totalPages: widget.totalPages,
                            apMinP: (lo - 2).clamp(0, widget.totalPages - 1),
                            apMaxP: (hi + 2).clamp(0, widget.totalPages - 1),
                            contPage: contPage,
                            spreadOut: f,
                            pagePreviewBuilder: widget.pagePreviewBuilder,
                          ),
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

class _VerticalRestingLayer extends StatelessWidget {
  const _VerticalRestingLayer({
    required this.railH,
    required this.activeCenterY,
    required this.restingOpacity,
  });

  final double railH;
  final double activeCenterY;
  final double restingOpacity;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Positioned.fill(child: ColoredBox(color: Color(0x6006080D))),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: (activeCenterY + 18.0).clamp(0.0, railH),
          child: Opacity(
            opacity: restingOpacity,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x64EAEFF8),
                    Color(0x9CFFFFFF),
                    Color(0x98FFFFFF),
                    Color(0x00FFFFFF),
                  ],
                  stops: [0.0, 0.78, 0.90, 1.0],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _VerticalExpandedDeck extends StatelessWidget {
  const _VerticalExpandedDeck({
    required this.totalPages,
    required this.activeIdx,
    required this.activeCenterY,
    required this.railW,
    required this.railH,
    required this.railRadius,
    required this.thumbW,
    required this.thumbH,
    required this.expandedOpacity,
    required this.spreadOut,
    required this.continuousShift,
    required this.riffleFrac,
    required this.pagePreviewBuilder,
  });

  final int totalPages;
  final int activeIdx;
  final double activeCenterY;
  final double railW;
  final double railH;
  final double railRadius;
  final double thumbW;
  final double thumbH;
  final double expandedOpacity;
  final double spreadOut;
  final double continuousShift;
  final double riffleFrac;
  final Widget Function(BuildContext context, int pageIndex) pagePreviewBuilder;

  @override
  Widget build(BuildContext context) {
    final aboveLeaves = solveBookLeafWing(
      wingIndices: [for (var p = activeIdx - 1; p >= 0; p--) p],
      extentForIndex: (_) => thumbH,
      activeCenter: activeCenterY,
      activeExtent: thumbH,
      barExtent: railH,
      isLeadingWing: true,
      spreadOut: spreadOut,
      continuousShift: continuousShift,
      riffleFrac: riffleFrac,
      pinnedNear: 6,
    );
    final belowLeaves = solveBookLeafWing(
      wingIndices: [for (var p = activeIdx + 1; p < totalPages; p++) p],
      extentForIndex: (_) => thumbH,
      activeCenter: activeCenterY,
      activeExtent: thumbH,
      barExtent: railH,
      isLeadingWing: false,
      spreadOut: spreadOut,
      continuousShift: continuousShift,
      riffleFrac: riffleFrac,
      pinnedNear: 6,
    );

    return Positioned.fill(
      child: Opacity(
        opacity: expandedOpacity,
        child: Stack(
          children: [
            for (final leaf in aboveLeaves.reversed)
              BookLeafTile(
                axis: Axis.vertical,
                leaf: leaf,
                crossExtent: thumbW,
                barCrossExtent: railW,
                isRead: true,
                spreadOut: spreadOut,
                child: BookLeafSinglePageThumb(
                  pageIndex: leaf.index,
                  pageBuilder: pagePreviewBuilder,
                ),
              ),
            for (final leaf in belowLeaves.reversed)
              BookLeafTile(
                axis: Axis.vertical,
                leaf: leaf,
                crossExtent: thumbW,
                barCrossExtent: railW,
                isRead: false,
                spreadOut: spreadOut,
                child: BookLeafSinglePageThumb(
                  pageIndex: leaf.index,
                  pageBuilder: pagePreviewBuilder,
                ),
              ),
            Positioned(
              top: activeCenterY - thumbH / 2 + continuousShift * spreadOut,
              left: (railW - thumbW) / 2,
              width: thumbW,
              height: thumbH,
              child: BookLeafSinglePageThumb(
                pageIndex: activeIdx,
                pageBuilder: pagePreviewBuilder,
              ),
            ),
            BookLeafSpecularOverlay(
              axis: Axis.vertical,
              borderRadius: railRadius,
              barExtent: railH,
              fillExtent: activeCenterY,
            ),
          ],
        ),
      ),
    );
  }
}

class _VerticalLensAperture extends StatelessWidget {
  const _VerticalLensAperture({
    required this.totalPages,
    required this.apMinP,
    required this.apMaxP,
    required this.contPage,
    required this.spreadOut,
    required this.pagePreviewBuilder,
  });

  final int totalPages;
  final int apMinP;
  final int apMaxP;
  final double contPage;
  final double spreadOut;
  final Widget Function(BuildContext context, int pageIndex) pagePreviewBuilder;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (ctx, apBox) {
        final apW = apBox.maxWidth;
        final apH = apBox.maxHeight;
        final stepH = apH + 1.5;
        final macroSnapped = bookLeafPreviewSnap(contPage).clamp(
          0.0,
          (totalPages - 1).toDouble(),
        );
        final lensPagePos = ui.lerpDouble(macroSnapped, contPage, spreadOut)!;

        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            for (var p = apMinP; p <= apMaxP; p++)
              Positioned(
                left: 0,
                top: (p - lensPagePos) * stepH,
                width: apW,
                height: apH,
                child: BookLeafSinglePageThumb(
                  pageIndex: p,
                  pageBuilder: pagePreviewBuilder,
                ),
              ),
          ],
        );
      },
    );
  }
}
