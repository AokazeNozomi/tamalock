import 'package:material_ui/material_ui.dart';

/// Pluggable overlay builder layered cleanly over any single manga page for
/// OCR Live Text selection, Furigana ruby learning mode, speech-bubble
/// translation overlays, or Subject Lift stickers.
typedef MangaPageOverlayBuilder =
    Widget? Function(BuildContext context, int pageIndex);

/// Renders an optional overlay widget cleanly over a manga page without
/// blocking underlying pan/zoom gestures when empty.
class PageOverlaySlot extends StatelessWidget {
  const PageOverlaySlot({
    super.key,
    required this.pageIndex,
    required this.page,
    this.overlayBuilder,
  });

  final int pageIndex;
  final Widget page;
  final MangaPageOverlayBuilder? overlayBuilder;

  @override
  Widget build(BuildContext context) {
    final overlay = overlayBuilder?.call(context, pageIndex);
    if (overlay == null) return page;
    return Stack(
      fit: StackFit.expand,
      children: [
        page,
        Positioned.fill(child: overlay),
      ],
    );
  }
}
