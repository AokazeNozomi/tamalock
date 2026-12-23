import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Composable two-finger pinch gesture wrapper that steps grid column counts
/// up or down with smooth hysteresis thresholds.
///
/// Pinching outward (`scale >= expandThreshold`) expands tiles by decreasing
/// the column count by [step]; pinching inward (`scale <= shrinkThreshold`)
/// increases density by adding [step] columns.
class GlassPinchColumnZoom extends StatefulWidget {
  const GlassPinchColumnZoom({
    super.key,
    required this.columns,
    required this.minColumns,
    required this.maxColumns,
    required this.onColumnsChanged,
    required this.child,
    this.step = 1,
    this.expandThreshold = 1.18,
    this.shrinkThreshold = 0.84,
  }) : assert(step >= 1),
       assert(minColumns <= maxColumns);

  final int columns;
  final int minColumns;
  final int maxColumns;
  final ValueChanged<int>? onColumnsChanged;
  final Widget child;
  final int step;
  final double expandThreshold;
  final double shrinkThreshold;

  @override
  State<GlassPinchColumnZoom> createState() => _GlassPinchColumnZoomState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(IntProperty('columns', columns));
    properties.add(IntProperty('minColumns', minColumns));
    properties.add(IntProperty('maxColumns', maxColumns));
    properties.add(IntProperty('step', step, defaultValue: 1));
  }
}

class _GlassPinchColumnZoomState extends State<GlassPinchColumnZoom> {
  double _pinchBaseScale = 1.0;
  int _pinchStartCols = 4;

  @override
  Widget build(BuildContext context) {
    final onChanged = widget.onColumnsChanged;
    if (onChanged == null) return widget.child;

    final clampedCols = widget.columns.clamp(
      widget.minColumns,
      widget.maxColumns,
    );

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onScaleStart: (_) {
        _pinchBaseScale = 1.0;
        _pinchStartCols = clampedCols;
      },
      onScaleUpdate: (details) {
        if (details.pointerCount < 2) return;
        final ratio = details.scale / _pinchBaseScale;
        var next = _pinchStartCols;
        if (ratio >= widget.expandThreshold) {
          next = (_pinchStartCols - widget.step).clamp(
            widget.minColumns,
            widget.maxColumns,
          );
        } else if (ratio <= widget.shrinkThreshold) {
          next = (_pinchStartCols + widget.step).clamp(
            widget.minColumns,
            widget.maxColumns,
          );
        }
        if (next != clampedCols) {
          _pinchStartCols = next;
          _pinchBaseScale = details.scale;
          onChanged(next);
        }
      },
      child: widget.child,
    );
  }
}
