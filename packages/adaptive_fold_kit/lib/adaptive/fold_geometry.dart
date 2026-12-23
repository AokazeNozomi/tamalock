import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Physical fold posture parsed from `MediaQuery.displayFeatures`.
enum FoldPosture {
  /// Flat screen (slab phone, tablet, desktop, or 180° unfolded foldable).
  flat,

  /// Half-folded horizontally (`hinge.width > hinge.height`): tabletop / laptop pose.
  tabletop,

  /// Half-folded vertically (`hinge.height > hinge.width`): open-book pose.
  bookHalfOpened,
}

/// Fold / hinge geometry derived from `MediaQuery.displayFeatures`, with helpers
/// so popovers, modal sheets, and split decks never straddle a physical crease.
@immutable
class FoldPostureGeometry {
  const FoldPostureGeometry({
    required this.posture,
    this.hingeBounds,
  });

  final FoldPosture posture;
  final Rect? hingeBounds;

  bool get isFlat => posture == FoldPosture.flat;
  bool get isHalfOpened => posture != FoldPosture.flat;
  bool get isTabletop => posture == FoldPosture.tabletop;
  bool get isBookHalfOpened => posture == FoldPosture.bookHalfOpened;

  static FoldPostureGeometry of(BuildContext context) {
    return fromDisplayFeatures(MediaQuery.displayFeaturesOf(context));
  }

  static FoldPostureGeometry fromMediaQuery(MediaQueryData mq) =>
      fromDisplayFeatures(mq.displayFeatures);

  static FoldPostureGeometry fromDisplayFeatures(
    List<ui.DisplayFeature> features,
  ) {
    for (final feature in features) {
      final isFoldOrHinge =
          feature.type == ui.DisplayFeatureType.fold ||
          feature.type == ui.DisplayFeatureType.hinge;
      if (!isFoldOrHinge) continue;

      if (feature.state == ui.DisplayFeatureState.postureHalfOpened) {
        final bounds = feature.bounds;
        final isHorizontal = bounds.width > bounds.height;
        return FoldPostureGeometry(
          posture: isHorizontal
              ? FoldPosture.tabletop
              : FoldPosture.bookHalfOpened,
          hingeBounds: bounds,
        );
      }
    }
    return const FoldPostureGeometry(posture: FoldPosture.flat);
  }

  /// Returns the safe display pane [Rect] containing [anchorCenter] so morphed
  /// menus and overlays never cross a bent horizontal or vertical hinge.
  Rect safePaneForAnchor(Size screenSize, Offset anchorCenter) {
    final hinge = hingeBounds;
    if (hinge == null || !isHalfOpened) {
      return Offset.zero & screenSize;
    }
    if (isTabletop) {
      if (anchorCenter.dy < hinge.center.dy) {
        return Rect.fromLTRB(0, 0, screenSize.width, hinge.top);
      }
      return Rect.fromLTRB(0, hinge.bottom, screenSize.width, screenSize.height);
    }
    // Book pose (vertical hinge)
    if (anchorCenter.dx < hinge.center.dx) {
      return Rect.fromLTRB(0, 0, hinge.left, screenSize.height);
    }
    return Rect.fromLTRB(hinge.right, 0, screenSize.width, screenSize.height);
  }

  /// Secondary (input/control) pane for Tabletop (bottom half) or Book Pose (right half).
  Rect primaryControlPane(Size screenSize) {
    final hinge = hingeBounds;
    if (hinge == null || !isHalfOpened) return Offset.zero & screenSize;
    if (isTabletop) {
      return Rect.fromLTRB(0, hinge.bottom, screenSize.width, screenSize.height);
    }
    return Rect.fromLTRB(hinge.right, 0, screenSize.width, screenSize.height);
  }

  /// Primary (display/preview) pane for Tabletop (top half) or Book Pose (left half).
  Rect primaryDisplayPane(Size screenSize) {
    final hinge = hingeBounds;
    if (hinge == null || !isHalfOpened) return Offset.zero & screenSize;
    if (isTabletop) {
      return Rect.fromLTRB(0, 0, screenSize.width, hinge.top);
    }
    return Rect.fromLTRB(0, 0, hinge.left, screenSize.height);
  }

  @override
  bool operator ==(Object other) =>
      other is FoldPostureGeometry &&
      other.posture == posture &&
      other.hingeBounds == hingeBounds;

  @override
  int get hashCode => Object.hash(posture, hingeBounds);
}
