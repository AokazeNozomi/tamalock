import 'package:material_ui/material_ui.dart';

import 'fold_geometry.dart';

/// Continuous viewport size classes across Phone, Fold (iPhone Duo / Android Fold),
/// Tablet (iPad), and Desktop.
enum GlassSizeClass {
  /// `< 600pt`: Slab phones (`402×874`), iPhone Duo Folded Cover (`466×678`), narrow split.
  compact,

  /// `600–899pt`: iPhone Duo Unfolded (`626×890`, `890×626`), Z Fold inner, iPad mini.
  medium,

  /// `>= 900pt`: iPad Air/Pro (`1024–1366pt`), macOS, Windows, Linux.
  expanded,
}

/// Unified navigation chrome rule:
/// - **Portrait phones, foldables, and portrait tablets** (`< 840pt` wide, or
///   portrait `< 1200pt`): Thumb-reachable floating bottom Liquid Glass dock
///   (full-width `< 600pt`, centered `360–380pt` pill on medium/expanded
///   portrait canvases, svelte `48pt` height on short covers).
/// - **Landscape tablets, Desktop, and Book Pose** (`(w >= 840 && w >= h)`,
///   `w >= 1200`, or `fold.isBookHalfOpened`): Full-height collapsible floating
///   Liquid Glass sidebar (`236pt` → `264pt`).
enum GlassNavChromeMode { bottomDock, pinnedSidebar }

/// Single source of truth for adaptive geometry across Phone, Fold, Tablet, and Desktop.
@immutable
class AdaptiveLayoutSpec {
  const AdaptiveLayoutSpec({
    required this.size,
    required this.sizeClass,
    required this.fold,
    required this.navMode,
    required this.isShortHeight,
    required this.showInlineCollections,
    required this.gridColumns,
    required this.compactTileColumns,
    required this.sidebarWidth,
    required this.bottomDockHeight,
    required this.centeredBottomDock,
    required this.centeredModals,
    required this.autoDoublePageSpread,
    required this.twoPaneStage,
  });

  final Size size;
  final GlassSizeClass sizeClass;
  final FoldPostureGeometry fold;
  final GlassNavChromeMode navMode;
  final bool isShortHeight;
  final bool showInlineCollections;
  final int gridColumns;
  final int compactTileColumns;
  final double sidebarWidth;
  final double bottomDockHeight;
  final bool centeredBottomDock;
  final bool centeredModals;
  final bool autoDoublePageSpread;
  final bool twoPaneStage;

  bool get usesSidebar => navMode == GlassNavChromeMode.pinnedSidebar;
  bool get usesBottomDock => navMode == GlassNavChromeMode.bottomDock;

  static AdaptiveLayoutSpec of(BuildContext context) {
    return AdaptiveLayoutSpec.fromSize(
      MediaQuery.sizeOf(context),
      fold: FoldPostureGeometry.of(context),
    );
  }

  factory AdaptiveLayoutSpec.fromSize(
    Size size, {
    FoldPostureGeometry fold = const FoldPostureGeometry(
      posture: FoldPosture.flat,
    ),
  }) {
    final w = size.width;
    final h = size.height;
    final aspect = h > 0 ? w / h : 1.0;

    final GlassSizeClass sizeClass;
    if (w < 600) {
      sizeClass = GlassSizeClass.compact;
    } else if (w < 900) {
      sizeClass = GlassSizeClass.medium;
    } else {
      sizeClass = GlassSizeClass.expanded;
    }

    final isShortHeight = h < 720;

    // Book-Pose vertical half-fold pins the sidebar cleanly left of the hinge.
    // Otherwise use the full-height floating sidebar on landscape / desktop
    // canvases, keeping tall portrait iPads full-bleed with the centered bottom
    // Liquid Glass dock.
    final navMode =
        (fold.isBookHalfOpened || (w >= 840 && w >= h) || w >= 1200)
        ? GlassNavChromeMode.pinnedSidebar
        : GlassNavChromeMode.bottomDock;

    final sidebarWidth = fold.isBookHalfOpened && fold.hingeBounds != null
        ? (fold.hingeBounds!.left - 12).clamp(220.0, 420.0)
        : (w >= 1024 ? 264.0 : 236.0);

    final contentWidth = navMode == GlassNavChromeMode.pinnedSidebar
        ? (w - sidebarWidth - 12).clamp(320.0, w)
        : w;

    final int gridColumns;
    if (contentWidth >= 960) {
      gridColumns = 5;
    } else if (contentWidth >= 680) {
      gridColumns = 4;
    } else if (contentWidth >= 440) {
      gridColumns = 3;
    } else {
      gridColumns = 2;
    }

    final compactTileColumns = (gridColumns + 1).clamp(3, 6);
    final showInlineCollections = contentWidth >= 540;
    final bottomDockHeight = isShortHeight ? 48.0 : 52.0;
    final centeredBottomDock = sizeClass != GlassSizeClass.compact;
    final centeredModals = w >= 600;
    final autoDoublePageSpread =
        fold.isBookHalfOpened || (w >= 760 && aspect >= 1.15);
    final twoPaneStage =
        fold.isBookHalfOpened || (w >= 780 && aspect >= 1.15);

    return AdaptiveLayoutSpec(
      size: size,
      sizeClass: sizeClass,
      fold: fold,
      navMode: navMode,
      isShortHeight: isShortHeight,
      showInlineCollections: showInlineCollections,
      gridColumns: gridColumns,
      compactTileColumns: compactTileColumns,
      sidebarWidth: sidebarWidth,
      bottomDockHeight: bottomDockHeight,
      centeredBottomDock: centeredBottomDock,
      centeredModals: centeredModals,
      autoDoublePageSpread: autoDoublePageSpread,
      twoPaneStage: twoPaneStage,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AdaptiveLayoutSpec &&
      other.size == size &&
      other.sizeClass == sizeClass &&
      other.fold == fold &&
      other.navMode == navMode &&
      other.isShortHeight == isShortHeight &&
      other.showInlineCollections == showInlineCollections &&
      other.gridColumns == gridColumns &&
      other.compactTileColumns == compactTileColumns &&
      other.sidebarWidth == sidebarWidth &&
      other.bottomDockHeight == bottomDockHeight &&
      other.centeredBottomDock == centeredBottomDock &&
      other.centeredModals == centeredModals &&
      other.autoDoublePageSpread == autoDoublePageSpread &&
      other.twoPaneStage == twoPaneStage;

  @override
  int get hashCode => Object.hash(
    size,
    sizeClass,
    fold,
    navMode,
    isShortHeight,
    showInlineCollections,
    gridColumns,
    compactTileColumns,
    sidebarWidth,
    bottomDockHeight,
    centeredBottomDock,
    centeredModals,
    autoDoublePageSpread,
    twoPaneStage,
  );
}
