import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../theme/app_theme.dart';
import '../view_models/file_viewer_view_model.dart';

/// Zoomable SVG canvas with dark, light, or transparency checkerboard backdrop.
class FileViewerSvgCanvas extends StatelessWidget {
  const FileViewerSvgCanvas({
    super.key,
    required this.backdrop,
    required this.zoomController,
    required this.svgBytes,
  });

  final SvgBackdropStyle backdrop;
  final ZoomableMediaViewportController zoomController;
  final Uint8List svgBytes;

  @override
  Widget build(BuildContext context) {
    final bg = switch (backdrop) {
      SvgBackdropStyle.dark => const Color(0xFF101218),
      SvgBackdropStyle.light => const Color(0xFFF6F7F9),
      SvgBackdropStyle.checkerboard => const Color(0xFFE5E7EC),
    };
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(18),
      child: DecoratedBox(
        decoration: BoxDecoration(color: bg),
        child: CustomPaint(
          painter: backdrop == SvgBackdropStyle.checkerboard
              ? const _CheckerboardPainter()
              : null,
          child: ZoomableMediaViewport(
            controller: zoomController,
            minScale: 0.5,
            maxScale: 8.0,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: SvgPicture.memory(svgBytes, fit: BoxFit.contain),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CheckerboardPainter extends CustomPainter {
  const _CheckerboardPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const cell = 14.0;
    final paint = Paint()..color = const Color(0x14000000);
    for (var y = 0.0; y < size.height; y += cell) {
      final row = (y / cell).floor();
      for (var x = (row.isEven ? 0.0 : cell); x < size.width; x += cell * 2) {
        canvas.drawRect(Rect.fromLTWH(x, y, cell, cell), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Scrollable tabular viewer for CSV/TSV files.
class FileViewerCsvTableView extends StatelessWidget {
  const FileViewerCsvTableView({
    super.key,
    required this.rows,
    required this.topPadding,
    required this.bottomPadding,
  });

  final List<List<String>> rows;
  final double topPadding;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final header = rows.first;
    final bodyRows = rows.skip(1).toList(growable: false);
    final colCount = header.length;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, topPadding, 16, bottomPadding),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingTextStyle: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: colors.labelPrimary,
          ),
          dataTextStyle: TextStyle(
            fontSize: 13,
            color: colors.labelPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          columns: [for (final h in header) DataColumn(label: Text(h))],
          rows: [
            for (final r in bodyRows)
              DataRow(
                cells: [
                  for (var c = 0; c < colCount; c++)
                    DataCell(Text(c < r.length ? r[c] : '')),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Selectable monospace code/plain-text viewer with find-match highlighting.
class FileViewerCodeTextView extends StatelessWidget {
  const FileViewerCodeTextView({
    super.key,
    required this.text,
    required this.wordWrap,
    required this.query,
    required this.activeMatchOffset,
    required this.topPadding,
    required this.bottomPadding,
  });

  final String text;
  final bool wordWrap;
  final String query;
  final int? activeMatchOffset;
  final double topPadding;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final baseStyle = TextStyle(
      fontFamily: 'monospace',
      fontSize: 13.5,
      height: 1.5,
      color: colors.labelPrimary,
    );

    final trimmed = query.trim();
    final content = trimmed.isEmpty
        ? SelectableText(text, style: baseStyle)
        : SelectableText.rich(
            _buildHighlightedSpan(
              text: text,
              query: trimmed,
              activeOffset: activeMatchOffset,
              baseStyle: baseStyle,
            ),
          );

    final padded = Padding(
      padding: EdgeInsets.fromLTRB(18, topPadding, 18, bottomPadding),
      child: content,
    );

    return SingleChildScrollView(
      child: wordWrap
          ? padded
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: padded,
            ),
    );
  }

  TextSpan _buildHighlightedSpan({
    required String text,
    required String query,
    required int? activeOffset,
    required TextStyle baseStyle,
  }) {
    final lowerText = text.toLowerCase();
    final lowerQuery = query.toLowerCase();
    final spans = <InlineSpan>[];
    var cursor = 0;
    var hits = 0;
    while (cursor < text.length && hits < 500) {
      final hit = lowerText.indexOf(lowerQuery, cursor);
      if (hit < 0) {
        spans.add(TextSpan(text: text.substring(cursor)));
        break;
      }
      if (hit > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, hit)));
      }
      final isActive = hit == activeOffset;
      spans.add(
        TextSpan(
          text: text.substring(hit, hit + query.length),
          style: baseStyle.copyWith(
            backgroundColor: isActive
                ? AppTheme.accentBlue.withValues(alpha: 0.45)
                : AppTheme.accentBlue.withValues(alpha: 0.2),
            fontWeight: isActive ? FontWeight.w700 : null,
          ),
        ),
      );
      cursor = hit + query.length;
      hits++;
    }
    if (cursor >= text.length && spans.isEmpty) {
      spans.add(TextSpan(text: text));
    }
    return TextSpan(style: baseStyle, children: spans);
  }
}
