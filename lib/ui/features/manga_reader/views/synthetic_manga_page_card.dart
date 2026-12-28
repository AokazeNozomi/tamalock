import 'dart:typed_data';

import 'package:manga_reader_kit/manga_reader_kit.dart';
import 'package:material_ui/material_ui.dart';

/// View-layer adapter wrapping a pure ViewModel [ComicPageSource] to render
/// decrypted RAM page bytes or fall back to [SyntheticMangaPageCard].
class VaultComicPageWidgetSource extends ComicPageSource {
  VaultComicPageWidgetSource(
    this._delegate, {
    this.pageDimensionsListenable,
  });

  final ComicPageSource _delegate;

  @override
  String get title => _delegate.title;

  @override
  List<ComicPageMeta> get pages => _delegate.pages;

  @override
  List<ComicChapter> get chapters => _delegate.chapters;

  @override
  int get pageCount => _delegate.pageCount;

  @override
  final ValueNotifier<Map<int, Size>>? pageDimensionsListenable;

  @override
  Future<Uint8List?> loadPageBytes(int pageIndex) =>
      _delegate.loadPageBytes(pageIndex);

  @override
  Widget? buildPageWidget(BuildContext context, int pageIndex) {
    final meta = pages[pageIndex];
    return FutureBuilder<Uint8List?>(
      future: loadPageBytes(pageIndex),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes != null && bytes.isNotEmpty) {
          return Image.memory(
            bytes,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(strokeWidth: 2),
          );
        }
        return SyntheticMangaPageCard(
          title: title,
          pageIndex: pageIndex,
          isWide: meta.isWideSpread,
        );
      },
    );
  }
}

/// Monochrome manga-ink preview card rendered when a synthetic/mock comic page
/// has no backing image bytes.
class SyntheticMangaPageCard extends StatelessWidget {
  const SyntheticMangaPageCard({
    super.key,
    required this.title,
    required this.pageIndex,
    required this.isWide,
  });

  final String title;
  final int pageIndex;
  final bool isWide;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: isWide ? 1.36 : 0.68,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFFF3F1EC),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: const Color(0x33000000), width: 1),
        ),
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Expanded(
              flex: 5,
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF1A1C22),
                  borderRadius: BorderRadius.circular(3),
                ),
                alignment: Alignment.center,
                child: Text(
                  pageIndex == 0 ? title : 'PAGE ${pageIndex + 1}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              flex: 4,
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFE3E0D8),
                        border: Border.all(
                          color: const Color(0xFF1A1C22),
                          width: 1.4,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFD5D1C8),
                        border: Border.all(
                          color: const Color(0xFF1A1C22),
                          width: 1.4,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
