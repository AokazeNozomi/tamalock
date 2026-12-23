import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'fold_geometry.dart';

/// Hinge-aware split container supporting both **Tabletop Pose** (horizontal
/// fold → [primaryPane] on top, [secondaryDeck] below hinge) and **Book Pose**
/// (vertical fold → [primaryPane] on leading half, [secondaryDeck] on trailing
/// half) with automatic hinge-band clearance.
///
/// When the device is flat ([FoldPosture.flat]), displays [primaryPane] alone
/// (or optional [flatFallback]).
class HingeSplitDeckLayout extends StatelessWidget {
  const HingeSplitDeckLayout({
    super.key,
    required this.primaryPane,
    required this.secondaryDeck,
    this.postureOverride,
    this.flatFallback,
    this.hingePadding = 8.0,
    this.swapBookPanes = false,
  });

  final Widget primaryPane;
  final Widget secondaryDeck;

  /// Optional forced geometry (useful for previews, galleries, and tests).
  final FoldPostureGeometry? postureOverride;

  /// Optional custom widget shown when [FoldPosture.flat]; defaults to [primaryPane].
  final Widget? flatFallback;

  /// Extra visual breathing room on each side of the hinge crease.
  final double hingePadding;

  /// When `true` in Book Pose (e.g. RTL layouts), swaps leading & trailing panes.
  final bool swapBookPanes;

  @override
  Widget build(BuildContext context) {
    final geo = postureOverride ?? FoldPostureGeometry.of(context);
    if (geo.isFlat || geo.hingeBounds == null) {
      return flatFallback ?? primaryPane;
    }

    final hinge = geo.hingeBounds!;

    if (geo.isTabletop) {
      final topHeight = math.max(0.0, hinge.top - hingePadding);
      final hingeBand = hinge.height + hingePadding * 2;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: topHeight, width: double.infinity, child: primaryPane),
          SizedBox(height: hingeBand),
          Expanded(child: secondaryDeck),
        ],
      );
    }

    // Book Pose (vertical hinge)
    final leftWidth = math.max(0.0, hinge.left - hingePadding);
    final hingeBand = hinge.width + hingePadding * 2;
    final leading = swapBookPanes ? secondaryDeck : primaryPane;
    final trailing = swapBookPanes ? primaryPane : secondaryDeck;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: leftWidth, height: double.infinity, child: leading),
        SizedBox(width: hingeBand),
        Expanded(child: trailing),
      ],
    );
  }
}

/// Centers [child] across the full area when flat (or in vertical Book Pose),
/// or strictly inside the upright top pane above the horizontal hinge when in
/// **Tabletop Pose** so empty states, locked placeholders, and loaders never
/// straddle the physical fold crease.
class FoldSafeCenter extends StatelessWidget {
  const FoldSafeCenter({
    super.key,
    required this.child,
    this.topClearance = 0,
    this.hingePadding = 8.0,
    this.postureOverride,
  });

  final Widget child;
  final double topClearance;
  final double hingePadding;
  final FoldPostureGeometry? postureOverride;

  @override
  Widget build(BuildContext context) {
    final geo = postureOverride ?? FoldPostureGeometry.of(context);
    final hinge = geo.hingeBounds;
    if (!geo.isTabletop || hinge == null) {
      return Center(child: child);
    }
    final topHeight = math.max(0.0, hinge.top - hingePadding);
    if (topHeight <= topClearance + 120) {
      return Center(child: child);
    }
    return Align(
      alignment: Alignment.topCenter,
      child: SizedBox(
        height: topHeight,
        width: double.infinity,
        child: Padding(
          padding: EdgeInsets.only(top: topClearance),
          child: Center(
            child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
