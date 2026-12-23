import 'package:material_ui/material_ui.dart';

import '../../layout/spread_layout_engine.dart';

class DiagonalFilterLozengePainter extends CustomPainter {
  const DiagonalFilterLozengePainter({required this.filter});
  final ReaderPageFilter filter;

  @override
  void paint(Canvas canvas, Size size) {
    final (Color primary, Color secondary, double topX, double botX) =
        switch (filter) {
          ReaderPageFilter.off => (
            const Color(0xFFC2C7D0),
            const Color(0xFF666E7B),
            0.58,
            0.38,
          ),
          ReaderPageFilter.highContrast => (
            const Color(0xFFFFFFFF),
            const Color(0xFF060608),
            0.78,
            0.62,
          ),
          ReaderPageFilter.sepia => (
            const Color(0xFFEAD2AA),
            const Color(0xFF6A4B2B),
            0.58,
            0.38,
          ),
          ReaderPageFilter.invert => (
            const Color(0xFF060608),
            const Color(0xFFF5F5F7),
            0.78,
            0.62,
          ),
        };

    final highAlpha =
        filter == ReaderPageFilter.highContrast ||
        filter == ReaderPageFilter.invert;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = primary.withValues(alpha: highAlpha ? 0.94 : 0.88),
    );
    final diag = Path()
      ..moveTo(size.width * topX, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width * botX, size.height)
      ..close();
    canvas.drawPath(
      diag,
      Paint()..color = secondary.withValues(alpha: highAlpha ? 0.94 : 0.88),
    );
  }

  @override
  bool shouldRepaint(covariant DiagonalFilterLozengePainter oldDelegate) =>
      oldDelegate.filter != filter;
}

// ---------------------------------------------------------------------------
// Apple HIG / SF-Symbol-Compliant Connected Vector Icons & Schematics
// ---------------------------------------------------------------------------

class SfDirectionIconPainter extends CustomPainter {
  const SfDirectionIconPainter({required this.mode, required this.color});

  final int mode;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final fg = color;
    final stroke = Paint()
      ..color = fg
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (mode == 0 || mode == 1) {
      final frame = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.04, h * 0.08, w * 0.92, h * 0.84),
        const Radius.circular(2.8),
      );
      canvas.drawRRect(frame, stroke);
      canvas.drawLine(
        Offset(w * 0.50, h * 0.12),
        Offset(w * 0.50, h * 0.88),
        Paint()
          ..color = fg.withValues(alpha: 0.34)
          ..strokeWidth = 1.0,
      );
      final cy = h * 0.50;
      if (mode == 0) {
        canvas.drawPath(
          Path()
            ..moveTo(w * 0.76, cy)
            ..lineTo(w * 0.24, cy)
            ..moveTo(w * 0.40, h * 0.30)
            ..lineTo(w * 0.24, cy)
            ..lineTo(w * 0.40, h * 0.70),
          stroke,
        );
      } else {
        canvas.drawPath(
          Path()
            ..moveTo(w * 0.24, cy)
            ..lineTo(w * 0.76, cy)
            ..moveTo(w * 0.60, h * 0.30)
            ..lineTo(w * 0.76, cy)
            ..lineTo(w * 0.60, h * 0.70),
          stroke,
        );
      }
    } else {
      final frame = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.22, h * 0.04, w * 0.56, h * 0.92),
        const Radius.circular(2.6),
      );
      canvas.drawRRect(frame, stroke);
      final cx = w * 0.50;
      canvas.drawPath(
        Path()
          ..moveTo(cx, h * 0.24)
          ..lineTo(cx, h * 0.76)
          ..moveTo(w * 0.37, h * 0.58)
          ..lineTo(cx, h * 0.76)
          ..lineTo(w * 0.63, h * 0.58),
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant SfDirectionIconPainter oldDelegate) =>
      oldDelegate.mode != mode || oldDelegate.color != color;
}

class SfPageLayoutIconPainter extends CustomPainter {
  const SfPageLayoutIconPainter({
    required this.isDouble,
    required this.color,
  });

  final bool isDouble;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final fg = color;
    final stroke = Paint()
      ..color = fg
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (isDouble) {
      final spread = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.06, h * 0.10, w * 0.88, h * 0.80),
        const Radius.circular(3.0),
      );
      canvas.drawRRect(spread, stroke);
      canvas.drawLine(
        Offset(w * 0.50, h * 0.10),
        Offset(w * 0.50, h * 0.90),
        stroke,
      );
    } else {
      final page = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.26, h * 0.06, w * 0.48, h * 0.88),
        const Radius.circular(3.0),
      );
      canvas.drawRRect(page, stroke);
    }
  }

  @override
  bool shouldRepaint(covariant SfPageLayoutIconPainter oldDelegate) =>
      oldDelegate.isDouble != isDouble || oldDelegate.color != color;
}

class SfPageTurnIconPainter extends CustomPainter {
  const SfPageTurnIconPainter({required this.mode, required this.color});

  final int mode;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final fg = color;
    final stroke = Paint()
      ..color = fg
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (mode == 0) {
      final frame = Path()
        ..moveTo(w * 0.62, h * 0.24)
        ..lineTo(w * 0.62, h * 0.14)
        ..quadraticBezierTo(w * 0.62, h * 0.08, w * 0.54, h * 0.08)
        ..lineTo(w * 0.18, h * 0.08)
        ..quadraticBezierTo(w * 0.10, h * 0.08, w * 0.10, h * 0.16)
        ..lineTo(w * 0.10, h * 0.84)
        ..quadraticBezierTo(w * 0.10, h * 0.92, w * 0.18, h * 0.92)
        ..lineTo(w * 0.54, h * 0.92)
        ..quadraticBezierTo(w * 0.62, h * 0.92, w * 0.62, h * 0.86)
        ..lineTo(w * 0.62, h * 0.76);
      canvas.drawPath(frame, stroke);
      canvas.drawPath(
        Path()
          ..moveTo(w * 0.36, h * 0.50)
          ..lineTo(w * 0.90, h * 0.50)
          ..moveTo(w * 0.72, h * 0.32)
          ..lineTo(w * 0.90, h * 0.50)
          ..lineTo(w * 0.72, h * 0.68),
        stroke,
      );
    } else if (mode == 1) {
      final trail2 = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.10, h * 0.14, w * 0.44, h * 0.72),
        const Radius.circular(2.2),
      );
      final trail1 = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.28, h * 0.14, w * 0.44, h * 0.72),
        const Radius.circular(2.2),
      );
      final front = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.46, h * 0.14, w * 0.44, h * 0.72),
        const Radius.circular(2.2),
      );
      canvas.drawRRect(trail2, Paint()..color = fg.withValues(alpha: 0.18));
      canvas.drawRRect(trail1, Paint()..color = fg.withValues(alpha: 0.44));
      canvas.drawRRect(front, Paint()..color = fg.withValues(alpha: 0.92));
    } else {
      final bolt = Path()
        ..moveTo(w * 0.58, h * 0.06)
        ..lineTo(w * 0.22, h * 0.54)
        ..lineTo(w * 0.50, h * 0.54)
        ..lineTo(w * 0.42, h * 0.94)
        ..lineTo(w * 0.78, h * 0.44)
        ..lineTo(w * 0.50, h * 0.44)
        ..close();
      canvas.drawPath(bolt, Paint()..color = fg);
    }
  }

  @override
  bool shouldRepaint(covariant SfPageTurnIconPainter oldDelegate) =>
      oldDelegate.mode != mode || oldDelegate.color != color;
}

class PillarboxVisualAidPainter extends CustomPainter {
  const PillarboxVisualAidPainter({
    required this.level,
    required this.color,
  });

  final int level;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final frame = RRect.fromRectAndRadius(rect, const Radius.circular(2.2));
    canvas.save();
    canvas.clipRRect(frame);
    final inset = level == 0 ? 0.0 : (level == 1 ? 0.18 : 0.30);
    canvas.drawRect(
      Rect.fromLTRB(
        rect.left + rect.width * inset,
        rect.top,
        rect.right - rect.width * inset,
        rect.bottom,
      ),
      Paint()..color = color.withValues(alpha: 0.62),
    );
    canvas.restore();
    canvas.drawRRect(
      frame,
      Paint()
        ..color = color.withValues(alpha: 0.80)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.95,
    );
  }

  @override
  bool shouldRepaint(covariant PillarboxVisualAidPainter oldDelegate) =>
      oldDelegate.level != level || oldDelegate.color != color;
}

class TapZoneSchematicPainter extends CustomPainter {
  const TapZoneSchematicPainter({
    required this.preset,
    required this.selected,
    required this.mirrored,
    this.isDark = true,
  });

  final int preset;
  final bool selected;
  final bool mirrored;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(5.5));
    canvas.save();
    canvas.clipRRect(rrect);
    if (mirrored) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }

    final nextFill = Paint()
      ..color = selected
          ? (isDark ? const Color(0x845EB0FF) : const Color(0x99007AFF))
          : (isDark ? const Color(0x465EB0FF) : const Color(0x55007AFF));
    final prevFill = Paint()
      ..color = selected
          ? (isDark ? const Color(0x46FFFFFF) : const Color(0x361C1C1E))
          : (isDark ? const Color(0x26FFFFFF) : const Color(0x1E1C1C1E));
    final menuFill = Paint()
      ..color = isDark ? const Color(0x26000000) : const Color(0x10000000);

    canvas.drawRect(rect, menuFill);

    if (preset == 0) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width * 0.34, size.height),
        nextFill,
      );
      canvas.drawRect(
        Rect.fromLTWH(size.width * 0.66, 0, size.width * 0.34, size.height),
        prevFill,
      );
    } else if (preset == 1) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width * 0.30, size.height),
        nextFill,
      );
      canvas.drawRect(
        Rect.fromLTWH(0, size.height * 0.66, size.width, size.height * 0.34),
        nextFill,
      );
      canvas.drawRect(
        Rect.fromLTWH(
          size.width * 0.66,
          0,
          size.width * 0.34,
          size.height * 0.66,
        ),
        prevFill,
      );
    } else if (preset == 2) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width * 0.20, size.height),
        nextFill,
      );
      canvas.drawRect(
        Rect.fromLTWH(size.width * 0.80, 0, size.width * 0.20, size.height),
        prevFill,
      );
    } else {
      canvas.drawLine(
        Offset(size.width * 0.28, size.height * 0.72),
        Offset(size.width * 0.72, size.height * 0.28),
        Paint()
          ..color = isDark ? const Color(0x9EFFFFFF) : const Color(0x881C1C1E)
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round,
      );
    }

    canvas.restore();
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = selected
            ? (isDark ? const Color(0x74FFFFFF) : const Color(0x661C1C1E))
            : (isDark ? const Color(0x3CFFFFFF) : const Color(0x331C1C1E))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85,
    );
  }

  @override
  bool shouldRepaint(covariant TapZoneSchematicPainter oldDelegate) =>
      oldDelegate.preset != preset ||
      oldDelegate.selected != selected ||
      oldDelegate.mirrored != mirrored ||
      oldDelegate.isDark != isDark;
}

class ReaderTabIconPainter extends CustomPainter {
  const ReaderTabIconPainter({required this.index, required this.color});
  final int index;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (index == 0) {
      final book = Path()
        ..moveTo(w * 0.5, h * 0.28)
        ..cubicTo(w * 0.36, h * 0.20, w * 0.20, h * 0.20, w * 0.10, h * 0.26)
        ..lineTo(w * 0.10, h * 0.78)
        ..cubicTo(w * 0.22, h * 0.72, w * 0.38, h * 0.73, w * 0.5, h * 0.82)
        ..cubicTo(w * 0.62, h * 0.73, w * 0.78, h * 0.72, w * 0.90, h * 0.78)
        ..lineTo(w * 0.90, h * 0.26)
        ..cubicTo(w * 0.80, h * 0.20, w * 0.64, h * 0.20, w * 0.5, h * 0.28)
        ..moveTo(w * 0.5, h * 0.28)
        ..lineTo(w * 0.5, h * 0.82);
      canvas.drawPath(book, p);
    } else if (index == 1) {
      final frame = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.10, h * 0.16, w * 0.80, h * 0.68),
        const Radius.circular(3.5),
      );
      canvas.drawRRect(frame, p);
      canvas.drawCircle(Offset(w * 0.5, h * 0.5), w * 0.18, p);
      canvas.drawArc(
        Rect.fromCircle(center: Offset(w * 0.5, h * 0.5), radius: w * 0.18),
        -1.5708,
        3.1416,
        true,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill,
      );
    } else {
      final frame = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.12, h * 0.16, w * 0.76, h * 0.68),
        const Radius.circular(3.5),
      );
      canvas.drawRRect(frame, p);
      canvas.drawLine(Offset(w * 0.38, h * 0.18), Offset(w * 0.38, h * 0.82), p);
      canvas.drawLine(Offset(w * 0.62, h * 0.18), Offset(w * 0.62, h * 0.82), p);
    }
  }

  @override
  bool shouldRepaint(covariant ReaderTabIconPainter oldDelegate) =>
      oldDelegate.index != index || oldDelegate.color != color;
}
