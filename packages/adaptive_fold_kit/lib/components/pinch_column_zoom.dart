import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Composable pinch gesture wrapper (touchscreen two-finger pinch + macOS /
/// desktop trackpad pan-zoom pinch) that steps grid column counts up or down
/// with smooth hysteresis thresholds.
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

  void _handleScale(double scale, int clampedCols, ValueChanged<int> onChanged) {
    final ratio = scale / _pinchBaseScale;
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
      _pinchBaseScale = scale;
      HapticFeedback.selectionClick();
      onChanged(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final onChanged = widget.onColumnsChanged;
    if (onChanged == null) return widget.child;

    final clampedCols = widget.columns.clamp(
      widget.minColumns,
      widget.maxColumns,
    );

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerPanZoomStart: (_) {
        _pinchBaseScale = 1.0;
        _pinchStartCols = clampedCols;
      },
      onPointerPanZoomUpdate: (event) {
        if ((event.scale - 1.0).abs() <= 1e-3 && _pinchBaseScale == 1.0) {
          return;
        }
        _handleScale(event.scale, clampedCols, onChanged);
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onScaleStart: (_) {
          _pinchBaseScale = 1.0;
          _pinchStartCols = clampedCols;
        },
        onScaleUpdate: (details) {
          if (details.pointerCount < 2) return;
          _handleScale(details.scale, clampedCols, onChanged);
        },
        child: widget.child,
      ),
    );
  }
}
