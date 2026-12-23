import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/adaptive_glass_colors.dart';

typedef _GlyphDraw = void Function(Canvas canvas, Size size, Color color);

/// SF-Symbol-proportioned custom vector icons drawn via a single shared
/// [_GlyphPainter] for crisp rendering across iOS, iPadOS, macOS, Android,
/// Windows, and Linux.
class GlassIcon extends StatelessWidget {
  const GlassIcon._(
    this._draw, {
    super.key,
    this.size = 18,
    this.color,
    this.semanticLabel,
    this.mutedDefault = false,
  });

  final _GlyphDraw _draw;
  final double size;
  final Color? color;
  final String? semanticLabel;
  final bool mutedDefault;

  /// Apple `sidebar.left`
  factory GlassIcon.sidebarLeft({
    Key? key,
    double size = 18,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawSidebarLeft, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// Horizontal key (`key.horizontal`)
  factory GlassIcon.newKey({
    Key? key,
    double size = 19,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawNewKey, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// `photo.on.rectangle.angled` (Import Media / Files)
  factory GlassIcon.photoLibrary({
    Key? key,
    double size = 19,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawPhotoLibrary, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// Camera (`camera`)
  factory GlassIcon.camera({
    Key? key,
    double size = 18,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawCamera, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// Notched `gearshape` (Settings)
  factory GlassIcon.gear({
    Key? key,
    double size = 18,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawGear, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// Solid filled padlock (`lock.fill`)
  factory GlassIcon.solidLock({
    Key? key,
    double size = 18,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawSolidLock, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// Closed outline padlock (`lock`)
  factory GlassIcon.lockClosed({
    Key? key,
    double size = 15,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawLockClosed, key: key, size: size, color: color, semanticLabel: semanticLabel, mutedDefault: true);

  /// Open outline padlock (`lock.open`)
  factory GlassIcon.lockOpen({
    Key? key,
    double size = 15,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawLockOpen, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// 3-line filter/sort icon (`line.3.horizontal.decrease`)
  factory GlassIcon.filterSort({
    Key? key,
    double size = 17,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawFilterLines, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// Magnifying glass (`magnifyingglass`)
  factory GlassIcon.search({
    Key? key,
    double size = 17,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawSearch, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// 3-dot horizontal ellipsis (`ellipsis`)
  factory GlassIcon.ellipsis({
    Key? key,
    double size = 17,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawEllipsis, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// Face ID frame (`faceid`)
  factory GlassIcon.faceId({
    Key? key,
    double size = 22,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawFaceId, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// Minimal close cross (`xmark`)
  factory GlassIcon.close({
    Key? key,
    double size = 15,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawClose, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// Confirmation checkmark (`checkmark`)
  factory GlassIcon.checkmark({
    Key? key,
    double size = 16,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawCheckmark, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// Outline folder (`folder`)
  factory GlassIcon.folder({
    Key? key,
    double size = 16,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawFolder, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// Outline iCloud glyph (`icloud`)
  factory GlassIcon.cloud({
    Key? key,
    double size = 18,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawCloud, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// Outline device glyph (`ipad.landscape`)
  factory GlassIcon.device({
    Key? key,
    double size = 18,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawDevice, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// `chevron.left`
  factory GlassIcon.chevronLeft({
    Key? key,
    double size = 18,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawChevronLeft, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// `book.pages` (Double-page spread)
  factory GlassIcon.doublePage({
    Key? key,
    double size = 18,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawDoublePage, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// `slider.horizontal.3`
  factory GlassIcon.sliders({
    Key? key,
    double size = 18,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawSliders, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// `square.and.arrow.up`
  factory GlassIcon.share({
    Key? key,
    double size = 18,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawShare, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// `trash`
  factory GlassIcon.trash({
    Key? key,
    double size = 18,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawTrash, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// `captions.bubble` / `captions.bubble.fill`
  factory GlassIcon.captions({
    Key? key,
    double size = 19,
    Color? color,
    String? semanticLabel,
    bool filled = false,
  }) => GlassIcon._(
    filled ? _drawCaptionsFilled : _drawCaptionsOutline,
    key: key,
    size: size,
    color: color,
    semanticLabel: semanticLabel,
  );

  /// `waveform`
  factory GlassIcon.waveform({
    Key? key,
    double size = 18,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawWaveform, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// `translate`
  factory GlassIcon.translate({
    Key? key,
    double size = 18,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawTranslate, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// `text.viewfinder` (Live Text OCR)
  factory GlassIcon.liveText({
    Key? key,
    double size = 18,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawLiveText, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// `bookmark` / `bookmark.fill`
  factory GlassIcon.bookmark({
    Key? key,
    double size = 18,
    bool filled = false,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(
    filled ? _drawBookmarkFilled : _drawBookmarkOutline,
    key: key,
    size: size,
    color: color,
    semanticLabel: semanticLabel,
  );

  /// `lasso` (Subject Lift / Sticker Cutout)
  factory GlassIcon.lasso({
    Key? key,
    double size = 18,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawLasso, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// Chapter list (`list.bullet`)
  factory GlassIcon.chapters({
    Key? key,
    double size = 18,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawChapters, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// Bookshelf library (`books.vertical`)
  factory GlassIcon.library({
    Key? key,
    double size = 18,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawLibrary, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// Generic document / archive (`doc.text`)
  factory GlassIcon.document({
    Key? key,
    double size = 18,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawDocument, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// Biometric fingerprint ridges (Touch ID / Android Biometrics / Linux fprintd)
  factory GlassIcon.fingerprint({
    Key? key,
    double size = 22,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawFingerprint, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// Windows Hello scanner emblem
  factory GlassIcon.windowsHello({
    Key? key,
    double size = 22,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawWindowsHello, key: key, size: size, color: color, semanticLabel: semanticLabel);

  /// Synced folder glyph (Syncthing / OneDrive / Nextcloud / iCloud Drive for Windows)
  factory GlassIcon.folderSync({
    Key? key,
    double size = 18,
    Color? color,
    String? semanticLabel,
  }) => GlassIcon._(_drawFolderSync, key: key, size: size, color: color, semanticLabel: semanticLabel);

  @override
  Widget build(BuildContext context) {
    final colors = AdaptiveGlassColors.of(context);
    final resolvedColor =
        color ??
        (mutedDefault
            ? colors.labelSecondary
            : (IconTheme.of(context).color ?? colors.labelPrimary));

    final glyph = SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _GlyphPainter(resolvedColor, _draw)),
    );
    if (semanticLabel != null) {
      return Semantics(label: semanticLabel, image: true, child: glyph);
    }
    return ExcludeSemantics(child: glyph);
  }
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.color, this.draw);

  final Color color;
  final _GlyphDraw draw;

  @override
  void paint(Canvas canvas, Size size) => draw(canvas, size, color);

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.color != color || old.draw != draw;
}

Paint _strokePaint(Color color, double width) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

void _drawSidebarLeft(Canvas canvas, Size size, Color color) {
  final s = size.width / 20.0;
  final p = _strokePaint(color, 1.55 * s);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(2.2 * s, 3.4 * s, 15.6 * s, 13.2 * s),
      Radius.circular(2.6 * s),
    ),
    p,
  );
  canvas.drawLine(Offset(7.4 * s, 3.4 * s), Offset(7.4 * s, 16.6 * s), p);
}

void _drawNewKey(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 1.95 * s);
  canvas.drawCircle(Offset(8.0 * s, 12.0 * s), 4.0 * s, p);
  canvas.drawLine(Offset(12.0 * s, 12.0 * s), Offset(20.5 * s, 12.0 * s), p);
  canvas.drawLine(Offset(17.0 * s, 12.0 * s), Offset(17.0 * s, 15.2 * s), p);
  canvas.drawLine(Offset(20.0 * s, 12.0 * s), Offset(20.0 * s, 14.6 * s), p);
}

void _drawPhotoLibrary(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 1.85 * s);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(6.2 * s, 7.2 * s, 14.0 * s, 12.0 * s),
      Radius.circular(2.2 * s),
    ),
    p,
  );
  final back = Path()
    ..moveTo(4.7 * s, 15.5 * s)
    ..lineTo(3.6 * s, 9.1 * s)
    ..quadraticBezierTo(3.4 * s, 7.2 * s, 5.2 * s, 6.8 * s)
    ..lineTo(14.5 * s, 5.1 * s)
    ..quadraticBezierTo(16.2 * s, 4.8 * s, 16.8 * s, 6.1 * s);
  canvas.drawPath(back, p);
  final ridge = Path()
    ..moveTo(9.0 * s, 16.2 * s)
    ..lineTo(12.0 * s, 13.0 * s)
    ..lineTo(14.5 * s, 15.2 * s)
    ..lineTo(16.6 * s, 13.4 * s)
    ..lineTo(18.2 * s, 15.2 * s);
  canvas.drawPath(ridge, p);
}

void _drawCamera(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 1.75 * s);
  final body = Path()
    ..moveTo(5.2 * s, 7.2 * s)
    ..lineTo(7.8 * s, 7.2 * s)
    ..lineTo(8.9 * s, 5.2 * s)
    ..quadraticBezierTo(9.2 * s, 4.6 * s, 9.9 * s, 4.6 * s)
    ..lineTo(14.1 * s, 4.6 * s)
    ..quadraticBezierTo(14.8 * s, 4.6 * s, 15.1 * s, 5.2 * s)
    ..lineTo(16.2 * s, 7.2 * s)
    ..lineTo(18.8 * s, 7.2 * s)
    ..quadraticBezierTo(21.2 * s, 7.2 * s, 21.2 * s, 9.6 * s)
    ..lineTo(21.2 * s, 16.8 * s)
    ..quadraticBezierTo(21.2 * s, 19.2 * s, 18.8 * s, 19.2 * s)
    ..lineTo(5.2 * s, 19.2 * s)
    ..quadraticBezierTo(2.8 * s, 19.2 * s, 2.8 * s, 16.8 * s)
    ..lineTo(2.8 * s, 9.6 * s)
    ..quadraticBezierTo(2.8 * s, 7.2 * s, 5.2 * s, 7.2 * s)
    ..close();
  canvas.drawPath(body, p);
  canvas.drawCircle(Offset(12.0 * s, 13.0 * s), 3.4 * s, p);
  canvas.drawCircle(
    Offset(17.7 * s, 10.2 * s),
    0.9 * s,
    Paint()
      ..color = color
      ..style = PaintingStyle.fill,
  );
}

void _drawGear(Canvas canvas, Size size, Color color) {
  final s = size.width / 20.0;
  final p = _strokePaint(color, 1.55 * s);
  final cx = 10.0 * s;
  final cy = 10.0 * s;
  canvas.drawCircle(Offset(cx, cy), 2.75 * s, p);
  const teeth = 8;
  final outerR = 7.7 * s;
  final innerR = 5.7 * s;
  final path = Path();
  for (int i = 0; i < teeth; i++) {
    final base = (i * 2 * math.pi) / teeth - math.pi / 2;
    const step = (2 * math.pi) / teeth;
    final a0 = base - step * 0.24;
    final a1 = base - step * 0.14;
    final a2 = base + step * 0.14;
    final a3 = base + step * 0.24;
    final p0 = Offset(cx + innerR * math.cos(a0), cy + innerR * math.sin(a0));
    final p1 = Offset(cx + outerR * math.cos(a1), cy + outerR * math.sin(a1));
    final p2 = Offset(cx + outerR * math.cos(a2), cy + outerR * math.sin(a2));
    final p3 = Offset(cx + innerR * math.cos(a3), cy + innerR * math.sin(a3));
    if (i == 0) {
      path.moveTo(p0.dx, p0.dy);
    } else {
      path.lineTo(p0.dx, p0.dy);
    }
    path.lineTo(p1.dx, p1.dy);
    path.lineTo(p2.dx, p2.dy);
    path.lineTo(p3.dx, p3.dy);
  }
  path.close();
  canvas.drawPath(path, p);
}

void _drawSolidLock(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final fill = Paint()
    ..color = color
    ..style = PaintingStyle.fill;
  final stroke = _strokePaint(color, 2.1 * s);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(5.4 * s, 10.6 * s, 13.2 * s, 9.2 * s),
      Radius.circular(2.5 * s),
    ),
    fill,
  );
  final shackle = Path()
    ..moveTo(8.5 * s, 10.6 * s)
    ..lineTo(8.5 * s, 8.0 * s)
    ..arcToPoint(Offset(15.5 * s, 8.0 * s), radius: Radius.circular(3.5 * s))
    ..lineTo(15.5 * s, 10.6 * s);
  canvas.drawPath(shackle, stroke);
}

void _drawLockOutline(Canvas canvas, Size size, Color color, bool isOpen) {
  final s = size.width / 16.0;
  final p = _strokePaint(color, 1.5 * s);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(3.0 * s, 7.0 * s, 10.0 * s, 6.8 * s),
      Radius.circular(1.8 * s),
    ),
    p,
  );
  if (isOpen) {
    final arch = Path()
      ..moveTo(5.5 * s, 7.0 * s)
      ..lineTo(5.5 * s, 4.9 * s)
      ..arcToPoint(Offset(10.1 * s, 3.6 * s), radius: Radius.circular(2.5 * s));
    canvas.drawPath(arch, p);
  } else {
    final arch = Path()
      ..moveTo(5.5 * s, 7.0 * s)
      ..lineTo(5.5 * s, 5.0 * s)
      ..arcToPoint(Offset(10.5 * s, 5.0 * s), radius: Radius.circular(2.5 * s))
      ..lineTo(10.5 * s, 7.0 * s);
    canvas.drawPath(arch, p);
  }
}

void _drawLockClosed(Canvas canvas, Size size, Color color) =>
    _drawLockOutline(canvas, size, color, false);

void _drawLockOpen(Canvas canvas, Size size, Color color) =>
    _drawLockOutline(canvas, size, color, true);

void _drawFilterLines(Canvas canvas, Size size, Color color) {
  final s = size.width / 20.0;
  final p = _strokePaint(color, 1.6 * s);
  canvas.drawLine(Offset(3.0 * s, 5.5 * s), Offset(17.0 * s, 5.5 * s), p);
  canvas.drawLine(Offset(5.5 * s, 10.0 * s), Offset(14.5 * s, 10.0 * s), p);
  canvas.drawLine(Offset(8.0 * s, 14.5 * s), Offset(12.0 * s, 14.5 * s), p);
}

void _drawSearch(Canvas canvas, Size size, Color color) {
  final s = size.width / 20.0;
  final p = _strokePaint(color, 1.65 * s);
  canvas.drawCircle(Offset(8.8 * s, 8.8 * s), 5.0 * s, p);
  canvas.drawLine(Offset(12.6 * s, 12.6 * s), Offset(16.6 * s, 16.6 * s), p);
}

void _drawEllipsis(Canvas canvas, Size size, Color color) {
  final s = size.width / 20.0;
  final fill = Paint()
    ..color = color
    ..style = PaintingStyle.fill;
  canvas.drawCircle(Offset(5.2 * s, 10.0 * s), 1.35 * s, fill);
  canvas.drawCircle(Offset(10.0 * s, 10.0 * s), 1.35 * s, fill);
  canvas.drawCircle(Offset(14.8 * s, 10.0 * s), 1.35 * s, fill);
}

void _drawFaceId(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 1.65 * s);
  final tl = Path()
    ..moveTo(3.2 * s, 7.6 * s)
    ..lineTo(3.2 * s, 6.2 * s)
    ..quadraticBezierTo(3.2 * s, 3.2 * s, 6.2 * s, 3.2 * s)
    ..lineTo(7.6 * s, 3.2 * s);
  final tr = Path()
    ..moveTo(16.4 * s, 3.2 * s)
    ..lineTo(17.8 * s, 3.2 * s)
    ..quadraticBezierTo(20.8 * s, 3.2 * s, 20.8 * s, 6.2 * s)
    ..lineTo(20.8 * s, 7.6 * s);
  final bl = Path()
    ..moveTo(3.2 * s, 16.4 * s)
    ..lineTo(3.2 * s, 17.8 * s)
    ..quadraticBezierTo(3.2 * s, 20.8 * s, 6.2 * s, 20.8 * s)
    ..lineTo(7.6 * s, 20.8 * s);
  final br = Path()
    ..moveTo(16.4 * s, 20.8 * s)
    ..lineTo(17.8 * s, 20.8 * s)
    ..quadraticBezierTo(20.8 * s, 20.8 * s, 20.8 * s, 17.8 * s)
    ..lineTo(20.8 * s, 16.4 * s);
  canvas.drawPath(tl, p);
  canvas.drawPath(tr, p);
  canvas.drawPath(bl, p);
  canvas.drawPath(br, p);
  canvas.drawLine(Offset(8.6 * s, 8.8 * s), Offset(8.6 * s, 10.2 * s), p);
  canvas.drawLine(Offset(15.4 * s, 8.8 * s), Offset(15.4 * s, 10.2 * s), p);
  final nose = Path()
    ..moveTo(12.2 * s, 8.6 * s)
    ..lineTo(12.2 * s, 12.6 * s)
    ..quadraticBezierTo(12.2 * s, 13.4 * s, 11.3 * s, 13.4 * s);
  canvas.drawPath(nose, p);
  final smile = Path()
    ..moveTo(8.9 * s, 15.6 * s)
    ..quadraticBezierTo(12.0 * s, 17.5 * s, 15.1 * s, 15.6 * s);
  canvas.drawPath(smile, p);
}

void _drawClose(Canvas canvas, Size size, Color color) {
  final s = size.width / 20.0;
  final p = _strokePaint(color, 1.8 * s);
  canvas.drawLine(Offset(5.5 * s, 5.5 * s), Offset(14.5 * s, 14.5 * s), p);
  canvas.drawLine(Offset(14.5 * s, 5.5 * s), Offset(5.5 * s, 14.5 * s), p);
}

void _drawCheckmark(Canvas canvas, Size size, Color color) {
  final s = size.width / 20.0;
  final p = _strokePaint(color, 2.0 * s);
  final path = Path()
    ..moveTo(4.2 * s, 10.6 * s)
    ..lineTo(8.3 * s, 14.6 * s)
    ..lineTo(15.8 * s, 5.8 * s);
  canvas.drawPath(path, p);
}

void _drawFolder(Canvas canvas, Size size, Color color) {
  final s = size.width / 20.0;
  final p = _strokePaint(color, 1.6 * s);
  final path = Path()
    ..moveTo(2.5 * s, 6.2 * s)
    ..quadraticBezierTo(2.5 * s, 4.4 * s, 4.3 * s, 4.4 * s)
    ..lineTo(7.8 * s, 4.4 * s)
    ..lineTo(9.4 * s, 6.2 * s)
    ..lineTo(15.7 * s, 6.2 * s)
    ..quadraticBezierTo(17.5 * s, 6.2 * s, 17.5 * s, 8.0 * s)
    ..lineTo(17.5 * s, 14.2 * s)
    ..quadraticBezierTo(17.5 * s, 16.0 * s, 15.7 * s, 16.0 * s)
    ..lineTo(4.3 * s, 16.0 * s)
    ..quadraticBezierTo(2.5 * s, 16.0 * s, 2.5 * s, 14.2 * s)
    ..close();
  canvas.drawPath(path, p);
}

void _drawCloud(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 1.75 * s);
  final path = Path()
    ..moveTo(7.0 * s, 17.6 * s)
    ..lineTo(17.4 * s, 17.6 * s)
    ..cubicTo(20.1 * s, 17.6 * s, 21.6 * s, 15.8 * s, 21.6 * s, 13.7 * s)
    ..cubicTo(21.6 * s, 11.7 * s, 20.1 * s, 10.1 * s, 18.0 * s, 9.9 * s)
    ..cubicTo(17.5 * s, 6.9 * s, 14.9 * s, 4.8 * s, 11.8 * s, 4.8 * s)
    ..cubicTo(8.8 * s, 4.8 * s, 6.4 * s, 6.9 * s, 5.9 * s, 9.7 * s)
    ..cubicTo(3.9 * s, 10.0 * s, 2.4 * s, 11.6 * s, 2.4 * s, 13.7 * s)
    ..cubicTo(2.4 * s, 15.9 * s, 4.3 * s, 17.6 * s, 7.0 * s, 17.6 * s)
    ..close();
  canvas.drawPath(path, p);
}

void _drawDevice(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 1.7 * s);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(2.6 * s, 5.2 * s, 18.8 * s, 13.6 * s),
      Radius.circular(2.4 * s),
    ),
    p,
  );
  canvas.drawLine(Offset(10.0 * s, 16.4 * s), Offset(14.0 * s, 16.4 * s), p);
}

void _drawChevronLeft(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 2.2 * s);
  final path = Path()
    ..moveTo(15.2 * s, 5.2 * s)
    ..lineTo(8.4 * s, 12.0 * s)
    ..lineTo(15.2 * s, 18.8 * s);
  canvas.drawPath(path, p);
}

void _drawDoublePage(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 1.75 * s);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(2.6 * s, 4.6 * s, 18.8 * s, 14.8 * s),
      Radius.circular(2.6 * s),
    ),
    p,
  );
  canvas.drawLine(Offset(12.0 * s, 4.6 * s), Offset(12.0 * s, 19.4 * s), p);
}

void _drawSliders(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 1.75 * s);
  final fill = Paint()..color = color;
  void row(double y, double knobX) {
    canvas.drawLine(Offset(3.5 * s, y * s), Offset((knobX - 2.3) * s, y * s), p);
    canvas.drawLine(Offset((knobX + 2.3) * s, y * s), Offset(20.5 * s, y * s), p);
    canvas.drawCircle(Offset(knobX * s, y * s), 2.1 * s, fill);
  }

  row(6.6, 15.2);
  row(12.0, 9.0);
  row(17.4, 15.8);
}

void _drawShare(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 1.75 * s);
  canvas.drawLine(Offset(12.0 * s, 14.2 * s), Offset(12.0 * s, 3.8 * s), p);
  final head = Path()
    ..moveTo(8.4 * s, 7.2 * s)
    ..lineTo(12.0 * s, 3.6 * s)
    ..lineTo(15.6 * s, 7.2 * s);
  canvas.drawPath(head, p);
  final box = Path()
    ..moveTo(8.2 * s, 9.6 * s)
    ..lineTo(6.2 * s, 9.6 * s)
    ..quadraticBezierTo(4.6 * s, 9.6 * s, 4.6 * s, 11.2 * s)
    ..lineTo(4.6 * s, 18.6 * s)
    ..quadraticBezierTo(4.6 * s, 20.2 * s, 6.2 * s, 20.2 * s)
    ..lineTo(17.8 * s, 20.2 * s)
    ..quadraticBezierTo(19.4 * s, 20.2 * s, 19.4 * s, 18.6 * s)
    ..lineTo(19.4 * s, 11.2 * s)
    ..quadraticBezierTo(19.4 * s, 9.6 * s, 17.8 * s, 9.6 * s)
    ..lineTo(15.8 * s, 9.6 * s);
  canvas.drawPath(box, p);
}

void _drawTrash(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 1.75 * s);
  canvas.drawLine(Offset(4.2 * s, 6.4 * s), Offset(19.8 * s, 6.4 * s), p);
  final handle = Path()
    ..moveTo(9.2 * s, 6.4 * s)
    ..lineTo(9.2 * s, 4.6 * s)
    ..quadraticBezierTo(9.2 * s, 3.6 * s, 10.2 * s, 3.6 * s)
    ..lineTo(13.8 * s, 3.6 * s)
    ..quadraticBezierTo(14.8 * s, 3.6 * s, 14.8 * s, 4.6 * s)
    ..lineTo(14.8 * s, 6.4 * s);
  canvas.drawPath(handle, p);
  final body = Path()
    ..moveTo(6.2 * s, 6.4 * s)
    ..lineTo(7.2 * s, 18.6 * s)
    ..quadraticBezierTo(7.4 * s, 20.2 * s, 9.0 * s, 20.2 * s)
    ..lineTo(15.0 * s, 20.2 * s)
    ..quadraticBezierTo(16.6 * s, 20.2 * s, 16.8 * s, 18.6 * s)
    ..lineTo(17.8 * s, 6.4 * s);
  canvas.drawPath(body, p);
  canvas.drawLine(Offset(10.2 * s, 10.2 * s), Offset(10.5 * s, 16.4 * s), p);
  canvas.drawLine(Offset(13.8 * s, 10.2 * s), Offset(13.5 * s, 16.4 * s), p);
}

void _drawCaptions(Canvas canvas, Size size, Color color, bool filled) {
  final s = size.width / 24.0;
  final stroke = _strokePaint(color, 1.75 * s);
  final bubble = Path()
    ..moveTo(5.8 * s, 4.4 * s)
    ..lineTo(18.2 * s, 4.4 * s)
    ..quadraticBezierTo(20.8 * s, 4.4 * s, 20.8 * s, 7.0 * s)
    ..lineTo(20.8 * s, 14.4 * s)
    ..quadraticBezierTo(20.8 * s, 17.0 * s, 18.2 * s, 17.0 * s)
    ..lineTo(10.8 * s, 17.0 * s)
    ..lineTo(6.4 * s, 20.0 * s)
    ..quadraticBezierTo(5.8 * s, 20.4 * s, 5.8 * s, 19.6 * s)
    ..lineTo(5.8 * s, 17.0 * s)
    ..quadraticBezierTo(3.2 * s, 17.0 * s, 3.2 * s, 14.4 * s)
    ..lineTo(3.2 * s, 7.0 * s)
    ..quadraticBezierTo(3.2 * s, 4.4 * s, 5.8 * s, 4.4 * s)
    ..close();
  if (filled) {
    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawPath(
      bubble,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
    final cutout = Paint()
      ..blendMode = BlendMode.clear
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.75 * s
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(7.0 * s, 9.2 * s), Offset(11.0 * s, 9.2 * s), cutout);
    canvas.drawLine(Offset(13.6 * s, 9.2 * s), Offset(17.0 * s, 9.2 * s), cutout);
    canvas.drawLine(Offset(7.0 * s, 12.6 * s), Offset(9.2 * s, 12.6 * s), cutout);
    canvas.drawLine(Offset(11.8 * s, 12.6 * s), Offset(17.0 * s, 12.6 * s), cutout);
    canvas.restore();
  } else {
    canvas.drawPath(bubble, stroke);
    final linePaint = _strokePaint(color, 1.65 * s);
    canvas.drawLine(Offset(7.0 * s, 9.2 * s), Offset(10.8 * s, 9.2 * s), linePaint);
    canvas.drawLine(Offset(13.4 * s, 9.2 * s), Offset(17.0 * s, 9.2 * s), linePaint);
    canvas.drawLine(Offset(7.0 * s, 12.6 * s), Offset(9.0 * s, 12.6 * s), linePaint);
    canvas.drawLine(Offset(11.6 * s, 12.6 * s), Offset(17.0 * s, 12.6 * s), linePaint);
  }
}

void _drawCaptionsOutline(Canvas canvas, Size size, Color color) =>
    _drawCaptions(canvas, size, color, false);

void _drawCaptionsFilled(Canvas canvas, Size size, Color color) =>
    _drawCaptions(canvas, size, color, true);

void _drawWaveform(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 1.85 * s);
  const bars = [
    (4.5, 9.6, 14.4),
    (8.25, 6.2, 17.8),
    (12.0, 3.6, 20.4),
    (15.75, 7.2, 16.8),
    (19.5, 10.0, 14.0),
  ];
  for (final (x, y1, y2) in bars) {
    canvas.drawLine(Offset(x * s, y1 * s), Offset(x * s, y2 * s), p);
  }
}

void _drawTranslate(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 1.7 * s);
  canvas.drawLine(Offset(7.6 * s, 3.6 * s), Offset(7.6 * s, 5.6 * s), p);
  canvas.drawLine(Offset(3.2 * s, 5.8 * s), Offset(12.2 * s, 5.8 * s), p);
  final leftArc = Path()
    ..moveTo(10.6 * s, 5.8 * s)
    ..quadraticBezierTo(9.4 * s, 11.2 * s, 4.0 * s, 13.8 * s);
  canvas.drawPath(leftArc, p);
  final rightLeg = Path()
    ..moveTo(5.6 * s, 7.8 * s)
    ..quadraticBezierTo(7.8 * s, 11.2 * s, 11.4 * s, 13.2 * s);
  canvas.drawPath(rightLeg, p);
  final letterA = Path()
    ..moveTo(12.6 * s, 20.2 * s)
    ..lineTo(16.4 * s, 10.6 * s)
    ..lineTo(20.2 * s, 20.2 * s);
  canvas.drawPath(letterA, p);
  canvas.drawLine(Offset(14.0 * s, 17.2 * s), Offset(18.8 * s, 17.2 * s), p);
}

void _drawLiveText(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 1.7 * s);
  final tl = Path()
    ..moveTo(3.4 * s, 8.2 * s)
    ..lineTo(3.4 * s, 6.2 * s)
    ..quadraticBezierTo(3.4 * s, 3.4 * s, 6.2 * s, 3.4 * s)
    ..lineTo(8.2 * s, 3.4 * s);
  final tr = Path()
    ..moveTo(15.8 * s, 3.4 * s)
    ..lineTo(17.8 * s, 3.4 * s)
    ..quadraticBezierTo(20.6 * s, 3.4 * s, 20.6 * s, 6.2 * s)
    ..lineTo(20.6 * s, 8.2 * s);
  final bl = Path()
    ..moveTo(3.4 * s, 15.8 * s)
    ..lineTo(3.4 * s, 17.8 * s)
    ..quadraticBezierTo(3.4 * s, 20.6 * s, 6.2 * s, 20.6 * s)
    ..lineTo(8.2 * s, 20.6 * s);
  final br = Path()
    ..moveTo(15.8 * s, 20.6 * s)
    ..lineTo(17.8 * s, 20.6 * s)
    ..quadraticBezierTo(20.6 * s, 20.6 * s, 20.6 * s, 17.8 * s)
    ..lineTo(20.6 * s, 15.8 * s);
  canvas.drawPath(tl, p);
  canvas.drawPath(tr, p);
  canvas.drawPath(bl, p);
  canvas.drawPath(br, p);
  final lp = _strokePaint(color, 1.65 * s);
  canvas.drawLine(Offset(7.2 * s, 8.8 * s), Offset(16.8 * s, 8.8 * s), lp);
  canvas.drawLine(Offset(7.2 * s, 12.0 * s), Offset(16.8 * s, 12.0 * s), lp);
  canvas.drawLine(Offset(7.2 * s, 15.2 * s), Offset(13.2 * s, 15.2 * s), lp);
}

void _drawBookmark(Canvas canvas, Size size, Color color, bool filled) {
  final s = size.width / 24.0;
  final path = Path()
    ..moveTo(6.2 * s, 5.2 * s)
    ..quadraticBezierTo(6.2 * s, 3.2 * s, 8.2 * s, 3.2 * s)
    ..lineTo(15.8 * s, 3.2 * s)
    ..quadraticBezierTo(17.8 * s, 3.2 * s, 17.8 * s, 5.2 * s)
    ..lineTo(17.8 * s, 20.0 * s)
    ..quadraticBezierTo(17.8 * s, 21.0 * s, 16.9 * s, 20.4 * s)
    ..lineTo(12.0 * s, 16.6 * s)
    ..lineTo(7.1 * s, 20.4 * s)
    ..quadraticBezierTo(6.2 * s, 21.0 * s, 6.2 * s, 20.0 * s)
    ..close();
  if (filled) {
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  } else {
    canvas.drawPath(path, _strokePaint(color, 1.8 * s));
  }
}

void _drawBookmarkOutline(Canvas canvas, Size size, Color color) =>
    _drawBookmark(canvas, size, color, false);

void _drawBookmarkFilled(Canvas canvas, Size size, Color color) =>
    _drawBookmark(canvas, size, color, true);

void _drawLasso(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 1.75 * s);
  canvas.save();
  canvas.translate(12.2 * s, 9.6 * s);
  canvas.rotate(-0.24);
  canvas.drawOval(
    Rect.fromCenter(center: Offset.zero, width: 16.4 * s, height: 10.6 * s),
    p,
  );
  canvas.restore();
  canvas.drawCircle(Offset(7.6 * s, 14.6 * s), 2.1 * s, p);
  final tail = Path()
    ..moveTo(7.4 * s, 16.7 * s)
    ..cubicTo(7.2 * s, 20.0 * s, 10.6 * s, 21.2 * s, 13.8 * s, 19.8 * s);
  canvas.drawPath(tail, p);
}

void _drawChapters(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 1.75 * s);
  final fill = Paint()..color = color;
  for (final y in [6.5, 12.0, 17.5]) {
    canvas.drawCircle(Offset(5.0 * s, y * s), 1.15 * s, fill);
    canvas.drawLine(Offset(9.0 * s, y * s), Offset(19.6 * s, y * s), p);
  }
}

void _drawLibrary(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 1.7 * s);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(3.8 * s, 4.4 * s, 4.2 * s, 15.2 * s),
      Radius.circular(1.2 * s),
    ),
    p,
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(9.6 * s, 4.4 * s, 4.2 * s, 15.2 * s),
      Radius.circular(1.2 * s),
    ),
    p,
  );
  canvas.save();
  canvas.translate(18.2 * s, 12.0 * s);
  canvas.rotate(-0.18);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: 4.0 * s, height: 15.0 * s),
      Radius.circular(1.2 * s),
    ),
    p,
  );
  canvas.restore();
}

void _drawDocument(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 1.7 * s);
  final doc = Path()
    ..moveTo(6.0 * s, 5.0 * s)
    ..quadraticBezierTo(6.0 * s, 3.2 * s, 7.8 * s, 3.2 * s)
    ..lineTo(14.2 * s, 3.2 * s)
    ..lineTo(18.4 * s, 7.4 * s)
    ..lineTo(18.4 * s, 19.0 * s)
    ..quadraticBezierTo(18.4 * s, 20.8 * s, 16.6 * s, 20.8 * s)
    ..lineTo(7.8 * s, 20.8 * s)
    ..quadraticBezierTo(6.0 * s, 20.8 * s, 6.0 * s, 19.0 * s)
    ..close();
  canvas.drawPath(doc, p);
  canvas.drawLine(Offset(9.0 * s, 11.4 * s), Offset(15.2 * s, 11.4 * s), p);
  canvas.drawLine(Offset(9.0 * s, 15.2 * s), Offset(13.6 * s, 15.2 * s), p);
}

void _drawFingerprint(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 1.55 * s);
  // Outer arch
  canvas.drawArc(
    Rect.fromCenter(center: Offset(12.0 * s, 12.6 * s), width: 14.8 * s, height: 16.4 * s),
    -math.pi * 0.88,
    math.pi * 0.76,
    false,
    p,
  );
  // Mid arch
  canvas.drawArc(
    Rect.fromCenter(center: Offset(12.0 * s, 12.8 * s), width: 10.6 * s, height: 12.2 * s),
    -math.pi * 0.92,
    math.pi * 1.12,
    false,
    p,
  );
  // Inner ridge
  canvas.drawArc(
    Rect.fromCenter(center: Offset(12.0 * s, 13.0 * s), width: 6.4 * s, height: 7.8 * s),
    -math.pi * 0.95,
    math.pi * 1.35,
    false,
    p,
  );
  // Center whorl & lower stroke
  final center = Path()
    ..moveTo(12.0 * s, 11.4 * s)
    ..quadraticBezierTo(12.0 * s, 15.6 * s, 10.0 * s, 18.8 * s);
  canvas.drawPath(center, p);
  final lower = Path()
    ..moveTo(7.4 * s, 14.8 * s)
    ..quadraticBezierTo(7.8 * s, 17.6 * s, 6.4 * s, 19.4 * s);
  canvas.drawPath(lower, p);
  final lowerR = Path()
    ..moveTo(16.2 * s, 14.4 * s)
    ..quadraticBezierTo(15.8 * s, 17.4 * s, 13.8 * s, 19.6 * s);
  canvas.drawPath(lowerR, p);
}

void _drawWindowsHello(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 1.65 * s);
  canvas.drawCircle(Offset(12.0 * s, 12.0 * s), 8.6 * s, p);
  final fill = Paint()..color = color;
  canvas.drawCircle(Offset(9.1 * s, 10.0 * s), 1.15 * s, fill);
  canvas.drawCircle(Offset(14.9 * s, 10.0 * s), 1.15 * s, fill);
  final smile = Path()
    ..moveTo(8.4 * s, 14.2 * s)
    ..quadraticBezierTo(12.0 * s, 17.4 * s, 15.6 * s, 14.2 * s);
  canvas.drawPath(smile, p);
}

void _drawFolderSync(Canvas canvas, Size size, Color color) {
  final s = size.width / 24.0;
  final p = _strokePaint(color, 1.65 * s);
  final folder = Path()
    ..moveTo(3.0 * s, 7.2 * s)
    ..quadraticBezierTo(3.0 * s, 5.2 * s, 5.0 * s, 5.2 * s)
    ..lineTo(9.2 * s, 5.2 * s)
    ..lineTo(11.0 * s, 7.2 * s)
    ..lineTo(19.0 * s, 7.2 * s)
    ..quadraticBezierTo(21.0 * s, 7.2 * s, 21.0 * s, 9.2 * s)
    ..lineTo(21.0 * s, 17.0 * s)
    ..quadraticBezierTo(21.0 * s, 19.0 * s, 19.0 * s, 19.0 * s)
    ..lineTo(5.0 * s, 19.0 * s)
    ..quadraticBezierTo(3.0 * s, 19.0 * s, 3.0 * s, 17.0 * s)
    ..close();
  canvas.drawPath(folder, p);
  // Subtle circular sync arrows inside folder
  final sp = _strokePaint(color, 1.45 * s);
  canvas.drawArc(
    Rect.fromCenter(center: Offset(12.0 * s, 13.2 * s), width: 6.2 * s, height: 6.2 * s),
    -math.pi * 0.75,
    math.pi * 0.85,
    false,
    sp,
  );
  canvas.drawArc(
    Rect.fromCenter(center: Offset(12.0 * s, 13.2 * s), width: 6.2 * s, height: 6.2 * s),
    math.pi * 0.25,
    math.pi * 0.85,
    false,
    sp,
  );
}
