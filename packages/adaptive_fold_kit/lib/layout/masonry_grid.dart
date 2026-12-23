import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../components/pinch_column_zoom.dart';
import '../theme/adaptive_glass_colors.dart';

@immutable
class _MasonryPlacement {
  const _MasonryPlacement({
    required this.index,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final int index;
  final double left;
  final double top;
  final double width;
  final double height;

  double get bottom => top + height;
}

/// Pure-Flutter **viewport-virtualized** Minimalist Masonry Grid (`16pt`
/// continuous corners, balanced shortest-column packing) with optional
/// two-finger pinch-to-zoom column density (`minColumns..maxColumns`).
class MinimalistMasonryGrid extends StatefulWidget {
  const MinimalistMasonryGrid({
    super.key,
    required this.itemCount,
    required this.itemAspectRatio,
    required this.itemBuilder,
    this.columns = 4,
    this.minColumns = 2,
    this.maxColumns = 8,
    this.onColumnsChanged,
    this.spacing = 12,
    this.cacheExtent = 320,
    this.padding = EdgeInsets.zero,
    this.controller,
    this.physics,
  });

  final int itemCount;
  final double Function(int index) itemAspectRatio;
  final Widget Function(BuildContext context, int index) itemBuilder;
  final int columns;
  final int minColumns;
  final int maxColumns;
  final ValueChanged<int>? onColumnsChanged;
  final double spacing;
  final double cacheExtent;
  final EdgeInsetsGeometry padding;
  final ScrollController? controller;
  final ScrollPhysics? physics;

  @override
  State<MinimalistMasonryGrid> createState() => _MinimalistMasonryGridState();
}

class _MinimalistMasonryGridState extends State<MinimalistMasonryGrid> {
  ScrollController? _internalController;

  ScrollController get _controller =>
      widget.controller ?? (_internalController ??= ScrollController());

  @override
  void didUpdateWidget(covariant MinimalistMasonryGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == null && widget.controller != null) {
      _internalController?.dispose();
      _internalController = null;
    }
  }

  @override
  void dispose() {
    _internalController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cols = widget.columns.clamp(widget.minColumns, widget.maxColumns);
    final resolvedPadding = widget.padding.resolve(Directionality.of(context));

    final grid = LayoutBuilder(
      builder: (context, constraints) {
        final usableWidth = math.max(
          1.0,
          constraints.maxWidth - resolvedPadding.horizontal,
        );
        final colWidth = (usableWidth - widget.spacing * (cols - 1)) / cols;
        final viewportHeight = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height;

        final columnHeights = List<double>.filled(cols, 0.0);
        final placements = List<_MasonryPlacement>.generate(
          widget.itemCount,
          (i) {
            var shortest = 0;
            for (var c = 1; c < cols; c++) {
              if (columnHeights[c] < columnHeights[shortest]) shortest = c;
            }
            final aspect = widget.itemAspectRatio(i).clamp(0.35, 3.0);
            final itemH = colWidth / aspect;
            final top = columnHeights[shortest];
            columnHeights[shortest] = top + itemH + widget.spacing;
            return _MasonryPlacement(
              index: i,
              left: shortest * (colWidth + widget.spacing),
              top: top,
              width: colWidth,
              height: itemH,
            );
          },
          growable: false,
        );

        var totalContentHeight = 0.0;
        for (final h in columnHeights) {
          if (h > totalContentHeight) totalContentHeight = h;
        }
        if (totalContentHeight > 0) {
          totalContentHeight = math.max(
            0.0,
            totalContentHeight - widget.spacing,
          );
        }

        final ctrl = _controller;

        return SingleChildScrollView(
          controller: ctrl,
          physics: widget.physics ?? const BouncingScrollPhysics(),
          padding: resolvedPadding,
          child: _VirtualizedMasonryContent(
            controller: ctrl,
            placements: placements,
            usableWidth: usableWidth,
            totalContentHeight: totalContentHeight,
            viewportHeight: viewportHeight,
            topPadding: resolvedPadding.top,
            cacheExtent: widget.cacheExtent,
            itemBuilder: widget.itemBuilder,
          ),
        );
      },
    );

    return GlassPinchColumnZoom(
      columns: cols,
      minColumns: widget.minColumns,
      maxColumns: widget.maxColumns,
      onColumnsChanged: widget.onColumnsChanged,
      child: grid,
    );
  }
}

class _VirtualizedMasonryContent extends StatefulWidget {
  const _VirtualizedMasonryContent({
    required this.controller,
    required this.placements,
    required this.usableWidth,
    required this.totalContentHeight,
    required this.viewportHeight,
    required this.topPadding,
    required this.cacheExtent,
    required this.itemBuilder,
  });

  final ScrollController controller;
  final List<_MasonryPlacement> placements;
  final double usableWidth;
  final double totalContentHeight;
  final double viewportHeight;
  final double topPadding;
  final double cacheExtent;
  final Widget Function(BuildContext context, int index) itemBuilder;

  @override
  State<_VirtualizedMasonryContent> createState() =>
      _VirtualizedMasonryContentState();
}

class _VirtualizedMasonryContentState
    extends State<_VirtualizedMasonryContent> {
  List<int> _visibleIndices = const [];

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScroll);
    _visibleIndices = _computeVisibleIndices();
  }

  @override
  void didUpdateWidget(covariant _VirtualizedMasonryContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onScroll);
      widget.controller.addListener(_onScroll);
    }
    _visibleIndices = _computeVisibleIndices();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScroll);
    super.dispose();
  }

  List<int> _computeVisibleIndices() {
    final scrollOffset = widget.controller.hasClients
        ? widget.controller.offset
        : 0.0;
    final minY = scrollOffset - widget.topPadding - widget.cacheExtent;
    final maxY =
        scrollOffset -
        widget.topPadding +
        widget.viewportHeight +
        widget.cacheExtent;
    final out = <int>[];
    final placements = widget.placements;
    for (var i = 0; i < placements.length; i++) {
      final p = placements[i];
      if (p.bottom >= minY && p.top <= maxY) {
        out.add(i);
      }
    }
    return out;
  }

  static bool _indicesEqual(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _onScroll() {
    final next = _computeVisibleIndices();
    if (!_indicesEqual(_visibleIndices, next)) {
      setState(() => _visibleIndices = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final placements = widget.placements;
    return SizedBox(
      width: widget.usableWidth,
      height: widget.totalContentHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final idx in _visibleIndices)
            if (idx < placements.length)
              Positioned(
                key: ValueKey<int>(placements[idx].index),
                left: placements[idx].left,
                top: placements[idx].top,
                width: placements[idx].width,
                height: placements[idx].height,
                child: widget.itemBuilder(context, placements[idx].index),
              ),
        ],
      ),
    );
  }
}

/// Fanned folder card (`16pt` continuous corners, subtle top-right item count
/// pill, bottom scrim title).
class FannedFolderCard extends StatelessWidget {
  const FannedFolderCard({
    super.key,
    required this.title,
    required this.itemCount,
    required this.frontPreview,
    this.onTap,
    this.aspectRatio = 0.86,
  });

  final String title;
  final int itemCount;
  final Widget frontPreview;
  final VoidCallback? onTap;
  final double aspectRatio;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AdaptiveGlassColors.of(context);

    final card = AspectRatio(
      aspectRatio: aspectRatio,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: colors.cardBorder, width: 0.75),
          boxShadow: [
            BoxShadow(
              color: isDark
                  ? const Color(0x55000000)
                  : const Color(0x1E000000),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            frontPreview,
            Positioned(
              right: 8,
              top: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.54),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$itemCount',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(10, 22, 10, 9),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0xB8000000)],
                  ),
                ),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.15,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    if (onTap == null) {
      return Semantics(label: '$title, $itemCount items', child: card);
    }
    return Semantics(
      button: true,
      label: '$title, $itemCount items',
      child: GestureDetector(onTap: onTap, child: card),
    );
  }
}

/// Clean Apple Photos-style selection halo (`2.5pt` crisp sapphire ring +
/// corner checkmark circle) wrapping any tile during multi-select mode.
class GlassSelectionHalo extends StatelessWidget {
  const GlassSelectionHalo({
    super.key,
    required this.selected,
    required this.selectionMode,
    required this.child,
    this.borderRadius = 16,
  });

  final bool selected;
  final bool selectionMode;
  final Widget child;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final accent = AdaptiveGlassColors.of(context).accent;
    return AnimatedScale(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      scale: selected ? 0.96 : 1.0,
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(borderRadius),
            child: child,
          ),
          if (selected)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(borderRadius),
                    border: Border.all(color: accent, width: 2.5),
                  ),
                ),
              ),
            ),
          if (selectionMode)
            Positioned(
              right: 8,
              bottom: 8,
              child: IgnorePointer(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected
                        ? accent
                        : Colors.black.withValues(alpha: 0.42),
                    border: Border.all(
                      color: Colors.white.withValues(
                        alpha: selected ? 0.9 : 0.7,
                      ),
                      width: 1.5,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: selected
                      ? const Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: Colors.white,
                        )
                      : null,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
