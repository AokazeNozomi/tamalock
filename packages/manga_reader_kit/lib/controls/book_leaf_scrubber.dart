import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../src/book_leaf/book_leaf_chrome.dart';
import '../src/book_leaf/book_leaf_scrub_mixin.dart';

/// Lightweight spread/page descriptor consumed by [LiquidGlassBookLeafScrubber].
class LiquidGlassBookLeafSlot {
  const LiquidGlassBookLeafSlot({
    required this.primaryIndex,
    this.secondaryIndex,
    this.isWideSpread = false,
  });

  final int primaryIndex;
  final int? secondaryIndex;
  final bool isWideSpread;

  bool get isDouble => secondaryIndex != null;
}

/// Approved Apple iPadOS 26 Liquid Glass **Book-Leaf Accordion Deck** horizontal
/// reader scrubber with **Press-and-Hold Page-Spreading Fine-Scrub** and
/// **D2 Compass Pill** (WWDC25 Principles #1–#7).
class LiquidGlassBookLeafScrubber extends StatefulWidget {
  const LiquidGlassBookLeafScrubber({
    super.key,
    required this.totalPages,
    required this.slots,
    required this.activeSlotIndex,
    required this.pagePreviewBuilder,
    required this.onSlotChanged,
    this.onScrubbingChanged,
    this.reversed = false,
    this.visibility = 1.0,
  });

  final int totalPages;
  final List<LiquidGlassBookLeafSlot> slots;
  final int activeSlotIndex;
  final Widget Function(BuildContext context, int pageIndex) pagePreviewBuilder;
  final ValueChanged<int> onSlotChanged;
  final ValueChanged<bool>? onScrubbingChanged;
  final bool reversed;
  final double visibility;

  @override
  State<LiquidGlassBookLeafScrubber> createState() =>
      _LiquidGlassBookLeafScrubberState();
}

class _LiquidGlassBookLeafScrubberState
    extends State<LiquidGlassBookLeafScrubber>
    with TickerProviderStateMixin, BookLeafScrubMixin {
  @override
  int get scrubItemCount => widget.slots.length;
  @override
  int get scrubActiveIndex => widget.activeSlotIndex;
  @override
  bool get scrubReversed => widget.reversed;
  @override
  double get macroEdgePad => 62.0;
  @override
  double get fineStepExtent => (2400.0 / 1700.0) * 86.0 + 1.5;
  @override
  void onScrubIndexChanged(int index) => widget.onSlotChanged(index);
  @override
  ValueChanged<bool>? get onScrubActiveChanged => widget.onScrubbingChanged;

  @override
  Widget build(BuildContext context) {
    final vis = widget.visibility.clamp(0.0, 1.0);
    final slots = widget.slots;
    if (vis <= 0.001 || slots.isEmpty) return const SizedBox.shrink();

    final maxSlot = (slots.length - 1).clamp(1, 9999);
    final continuousSlot = (continuousIndex ?? widget.activeSlotIndex.toDouble())
        .clamp(0.0, maxSlot.toDouble());
    final activeIdx = continuousSlot.round().clamp(0, slots.length - 1);
    final activeSlot = slots[activeIdx];
    final firstPageNum = activeSlot.primaryIndex + 1;
    final totalPages = widget.totalPages < 1 ? 1 : widget.totalPages;
    final progress = slots.length <= 1
        ? 0.0
        : (continuousSlot / (slots.length - 1)).clamp(0.0, 1.0);
    final visualIndices = widget.reversed
        ? List<int>.generate(slots.length, (i) => slots.length - 1 - i)
        : List<int>.generate(slots.length, (i) => i);

    return LayoutBuilder(
      builder: (context, constraints) {
        final fullWidth = constraints.maxWidth;
        lastTrackExtent = fullWidth;

        return AnimatedBuilder(
          animation: scrubAnimationListenable,
          builder: (context, _) {
            final t = morph.value;
            final f = fine.value;
            final snapPop = math.sin(snapPopCtrl.value * math.pi);

            const singleAspect = 1200.0 / 1700.0;
            const doubleAspect = 2400.0 / 1700.0;
            const dividerW = 1.5;

            final expandedBarH = ui.lerpDouble(72.0, 86.0, f)!;
            final barH = ui.lerpDouble(38.0, expandedBarH, t)!;
            final barRadius = barH / 2;
            final restingOpacity = (1.0 - t * 2.4).clamp(0.0, 1.0);
            final expandedOpacity = ((t - 0.14) / 0.86).clamp(0.0, 1.0);

            final continuousVisualPos = widget.reversed
                ? (slots.length - 1 - continuousSlot)
                : continuousSlot;
            final lo = continuousVisualPos.floor().clamp(0, slots.length - 1);
            final hi = continuousVisualPos.ceil().clamp(0, slots.length - 1);
            final frac = continuousVisualPos - lo;
            final activeVisualIdx = continuousVisualPos.round().clamp(
              0,
              visualIndices.length - 1,
            );

            double aspectForSlot(int sIdx) {
              final s = slots[sIdx];
              return (s.isDouble || s.isWideSpread)
                  ? doubleAspect
                  : singleAspect;
            }

            final activeAspect = ui.lerpDouble(
              aspectForSlot(visualIndices[lo]),
              aspectForSlot(visualIndices[hi]),
              frac,
            )!;
            final activeSlotW = activeAspect * expandedBarH;

            final u = widget.reversed ? (1.0 - progress) : progress;
            final macroCenterX = ui.lerpDouble(
              macroEdgePad,
              math.max(macroEdgePad, fullWidth - macroEdgePad),
              u,
            )!;
            final activeCenterX = fineMode ? finePointerCoord : macroCenterX;

            const restHandleW = 66.0;
            const restHandleH = 44.0;
            const lensLip = 9.0;
            final chargeScale = 1.0 + 0.045 * chargeCtrl.value * (1.0 - f);
            final snapScale = 1.0 + 0.016 * snapPop * (1.0 - f);
            final expandedLensH =
                ui.lerpDouble(96.0, 110.0, f)! * chargeScale * snapScale;
            final expandedLensW =
                activeAspect * (expandedLensH - lensLip * 2) + lensLip * 2;
            final lensW = ui.lerpDouble(restHandleW, expandedLensW, t)!;
            final lensH = ui.lerpDouble(restHandleH, expandedLensH, t)!;
            final lensRadius = ui.lerpDouble(restHandleH / 2, 30.0, t)!;

            final fillWidthInBar = widget.reversed
                ? (fullWidth - activeCenterX).clamp(0.0, fullWidth)
                : activeCenterX.clamp(0.0, fullWidth);

            final pillW = ui.lerpDouble(96.0, 130.0, f)!;
            final pillH = ui.lerpDouble(30.0, 42.0, f)!;
            final pillLeft = (activeCenterX - pillW / 2)
                .clamp(8.0, math.max(8.0, fullWidth - pillW - 8.0))
                .toDouble();
            final pillBottom = barH + ((lensH - barH) / 2) + 8.0;
            final stackHeight = pillBottom + pillH + 4.0;

            final continuousShift =
                (activeVisualIdx - continuousVisualPos) *
                (activeSlotW + dividerW);

            return Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) =>
                  handleScrubPointerDown(e.pointer, e.localPosition.dx),
              onPointerMove: (e) =>
                  handleScrubPointerMove(e.pointer, e.localPosition.dx),
              onPointerUp: (e) =>
                  handleScrubPointerEnd(e.pointer, e.localPosition.dx),
              onPointerCancel: (e) => handleScrubPointerEnd(e.pointer, null),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (_) {},
                child: SizedBox(
                  width: fullWidth,
                  height: stackHeight,
                  child: BackdropGroup(
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.bottomCenter,
                      children: [
                      if (t > 0.05)
                        AnimatedPositioned(
                          duration: pointerActive
                              ? Duration.zero
                              : const Duration(milliseconds: 180),
                          curve: Curves.easeOutCubic,
                          left: pillLeft,
                          bottom: pillBottom,
                          child: BookLeafCompassPill(
                            width: pillW,
                            height: pillH,
                            visibility: vis,
                            spreadOut: f,
                            firstPage: firstPageNum,
                            totalPages: totalPages,
                            progress: progress,
                            reversed: widget.reversed,
                            glassSettings: BookLeafGlassPresets.barGlass,
                          ),
                        ),
                      Positioned(
                        bottom: 0,
                        child: BookLeafGlassBarShell(
                          width: fullWidth,
                          height: barH,
                          borderRadius: barRadius,
                          visibility: vis,
                          tint: Theme.of(context).brightness == Brightness.dark
                              ? const Color(0x52090B10)
                              : const Color(0x52DCE0E8),
                          child: Stack(
                            children: [
                              if (restingOpacity > 0.01)
                                _HorizontalRestingLayer(
                                  barW: fullWidth,
                                  fillWidthInBar: fillWidthInBar,
                                  restingOpacity: restingOpacity,
                                  reversed: widget.reversed,
                                  progress: progress,
                                  firstPageNum: firstPageNum,
                                  totalPages: totalPages,
                                ),
                              if (expandedOpacity > 0.01)
                                _HorizontalExpandedDeck(
                                  slots: slots,
                                  visualIndices: visualIndices,
                                  activeIdx: activeIdx,
                                  activeVisualIdx: activeVisualIdx,
                                  activeCenterX: activeCenterX,
                                  activeSlotW: activeSlotW,
                                  barW: fullWidth,
                                  barH: barH,
                                  expandedBarH: expandedBarH,
                                  barRadius: barRadius,
                                  fillWidthInBar: fillWidthInBar,
                                  expandedOpacity: expandedOpacity,
                                  spreadOut: f,
                                  continuousShift: continuousShift,
                                  riffleFrac: frac,
                                  reversed: widget.reversed,
                                  aspectForSlot: aspectForSlot,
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
                        left: activeCenterX - lensW / 2,
                        bottom: (barH - lensH) / 2,
                        width: lensW,
                        height: lensH,
                        child: BookLeafMagnifyingLensShell(
                          axis: Axis.horizontal,
                          lensRadius: lensRadius,
                          visibility: vis,
                          expandedOpacity: expandedOpacity,
                          spreadOut: f,
                          apertureChild: _HorizontalLensAperture(
                            slots: slots,
                            visualIndices: visualIndices,
                            apMinV: (lo - 2).clamp(0, visualIndices.length - 1),
                            apMaxV: (hi + 2).clamp(0, visualIndices.length - 1),
                            continuousVisualPos: continuousVisualPos,
                            spreadOut: f,
                            reversed: widget.reversed,
                            aspectForSlot: aspectForSlot,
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

class _HorizontalRestingLayer extends StatelessWidget {
  const _HorizontalRestingLayer({
    required this.barW,
    required this.fillWidthInBar,
    required this.restingOpacity,
    required this.reversed,
    required this.progress,
    required this.firstPageNum,
    required this.totalPages,
  });

  final double barW;
  final double fillWidthInBar;
  final double restingOpacity;
  final bool reversed;
  final double progress;
  final int firstPageNum;
  final int totalPages;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x5206080D),
                  Color(0x7004060A),
                  Color(0x4C06080D),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          top: 0,
          bottom: 0,
          left: reversed ? null : 0,
          right: reversed ? 0 : null,
          width: (fillWidthInBar + 18.0).clamp(0.0, barW),
          child: Opacity(
            opacity: restingOpacity,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: reversed
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  end: reversed ? Alignment.centerLeft : Alignment.centerRight,
                  colors: const [
                    Color(0x64EAEFF8),
                    Color(0x9CFFFFFF),
                    Color(0x98FFFFFF),
                    Color(0x00FFFFFF),
                  ],
                  stops: const [0.0, 0.78, 0.90, 1.0],
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: Opacity(
            opacity: restingOpacity,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                mainAxisAlignment: (reversed ? progress < 0.42 : progress >= 0.42)
                    ? MainAxisAlignment.start
                    : MainAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0x7A0A0C12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: BookLeafPageText(
                      firstPage: firstPageNum,
                      totalPages: totalPages,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _HorizontalExpandedDeck extends StatelessWidget {
  const _HorizontalExpandedDeck({
    required this.slots,
    required this.visualIndices,
    required this.activeIdx,
    required this.activeVisualIdx,
    required this.activeCenterX,
    required this.activeSlotW,
    required this.barW,
    required this.barH,
    required this.expandedBarH,
    required this.barRadius,
    required this.fillWidthInBar,
    required this.expandedOpacity,
    required this.spreadOut,
    required this.continuousShift,
    required this.riffleFrac,
    required this.reversed,
    required this.aspectForSlot,
    required this.pagePreviewBuilder,
  });

  final List<LiquidGlassBookLeafSlot> slots;
  final List<int> visualIndices;
  final int activeIdx;
  final int activeVisualIdx;
  final double activeCenterX;
  final double activeSlotW;
  final double barW;
  final double barH;
  final double expandedBarH;
  final double barRadius;
  final double fillWidthInBar;
  final double expandedOpacity;
  final double spreadOut;
  final double continuousShift;
  final double riffleFrac;
  final bool reversed;
  final double Function(int slotIndex) aspectForSlot;
  final Widget Function(BuildContext context, int pageIndex) pagePreviewBuilder;

  @override
  Widget build(BuildContext context) {
    double widthForSlot(int sIdx) => aspectForSlot(sIdx) * expandedBarH;
    final leftLeaves = solveBookLeafWing(
      wingIndices: [
        for (var v = activeVisualIdx - 1; v >= 0; v--) visualIndices[v],
      ],
      extentForIndex: widthForSlot,
      activeCenter: activeCenterX,
      activeExtent: activeSlotW,
      barExtent: barW,
      isLeadingWing: true,
      spreadOut: spreadOut,
      continuousShift: continuousShift,
      riffleFrac: riffleFrac,
    );
    final rightLeaves = solveBookLeafWing(
      wingIndices: [
        for (var v = activeVisualIdx + 1; v < visualIndices.length; v++)
          visualIndices[v],
      ],
      extentForIndex: widthForSlot,
      activeCenter: activeCenterX,
      activeExtent: activeSlotW,
      barExtent: barW,
      isLeadingWing: false,
      spreadOut: spreadOut,
      continuousShift: continuousShift,
      riffleFrac: riffleFrac,
    );

    return Positioned.fill(
      child: Opacity(
        opacity: expandedOpacity,
        child: Stack(
          children: [
            for (final leaf in leftLeaves.reversed)
              BookLeafTile(
                axis: Axis.horizontal,
                leaf: leaf,
                crossExtent: expandedBarH,
                barCrossExtent: barH,
                isRead: leaf.index <= activeIdx,
                spreadOut: spreadOut,
                child: BookLeafSpreadThumb(
                  slot: slots[leaf.index],
                  reversed: reversed,
                  pageBuilder: pagePreviewBuilder,
                ),
              ),
            for (final leaf in rightLeaves.reversed)
              BookLeafTile(
                axis: Axis.horizontal,
                leaf: leaf,
                crossExtent: expandedBarH,
                barCrossExtent: barH,
                isRead: leaf.index <= activeIdx,
                spreadOut: spreadOut,
                child: BookLeafSpreadThumb(
                  slot: slots[leaf.index],
                  reversed: reversed,
                  pageBuilder: pagePreviewBuilder,
                ),
              ),
            Positioned(
              left: activeCenterX - activeSlotW / 2 + continuousShift * spreadOut,
              top: (barH - expandedBarH) / 2,
              width: activeSlotW,
              height: expandedBarH,
              child: BookLeafSpreadThumb(
                slot: slots[activeIdx],
                reversed: reversed,
                pageBuilder: pagePreviewBuilder,
              ),
            ),
            BookLeafSpecularOverlay(
              axis: Axis.horizontal,
              borderRadius: barRadius,
              barExtent: barW,
              fillExtent: fillWidthInBar,
              reversed: reversed,
            ),
          ],
        ),
      ),
    );
  }
}

class _HorizontalLensAperture extends StatelessWidget {
  const _HorizontalLensAperture({
    required this.slots,
    required this.visualIndices,
    required this.apMinV,
    required this.apMaxV,
    required this.continuousVisualPos,
    required this.spreadOut,
    required this.reversed,
    required this.aspectForSlot,
    required this.pagePreviewBuilder,
  });

  final List<LiquidGlassBookLeafSlot> slots;
  final List<int> visualIndices;
  final int apMinV;
  final int apMaxV;
  final double continuousVisualPos;
  final double spreadOut;
  final bool reversed;
  final double Function(int slotIndex) aspectForSlot;
  final Widget Function(BuildContext context, int pageIndex) pagePreviewBuilder;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (ctx, apBox) {
        final apW = apBox.maxWidth;
        final apH = apBox.maxHeight;
        final apWidths = [
          for (var v = apMinV; v <= apMaxV; v++)
            aspectForSlot(visualIndices[v]) * apH,
        ];
        final apLefts = <double>[];
        final apCenters = <double>[];
        var cursor = 0.0;
        for (final w in apWidths) {
          apLefts.add(cursor);
          apCenters.add(cursor + w / 2);
          cursor += w + 1.5;
        }
        final macroSnapped = bookLeafPreviewSnap(continuousVisualPos).clamp(
          0.0,
          (visualIndices.length - 1).toDouble(),
        );
        final lensVisualPos = ui.lerpDouble(
          macroSnapped,
          continuousVisualPos,
          spreadOut,
        )!;
        final sLo = lensVisualPos.floor().clamp(apMinV, apMaxV);
        final sHi = lensVisualPos.ceil().clamp(apMinV, apMaxV);
        final centerPos = ui.lerpDouble(
          apCenters[sLo - apMinV],
          apCenters[sHi - apMinV],
          lensVisualPos - sLo,
        )!;

        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            for (var i = 0; i < apWidths.length; i++)
              Positioned(
                left: apW / 2 + apLefts[i] - centerPos,
                top: 0,
                width: apWidths[i],
                height: apH,
                child: BookLeafSpreadThumb(
                  slot: slots[visualIndices[apMinV + i]],
                  reversed: reversed,
                  pageBuilder: pagePreviewBuilder,
                ),
              ),
          ],
        );
      },
    );
  }
}
