import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:manga_reader_kit/manga_reader_kit.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/i18n/strings.g.dart';
import 'vault_comic_page_source.dart';

/// View-layer adapter wrapping a [ComicPageSource] to render decrypted RAM page
/// bytes or an explicit retryable error tile when loading fails or returns
/// empty bytes.
class VaultComicPageWidgetSource extends ComicPageSource {
  VaultComicPageWidgetSource(this._delegate, {this.pageDimensionsListenable});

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
  final ValueListenable<Map<int, Size>>? pageDimensionsListenable;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VaultComicPageWidgetSource &&
          identical(other._delegate, _delegate);

  @override
  int get hashCode => identityHashCode(_delegate);

  @override
  Future<Uint8List?> loadPageBytes(int pageIndex) =>
      _delegate.loadPageBytes(pageIndex);

  void evictPage(int pageIndex) {
    final delegate = _delegate;
    if (delegate is VaultComicPageSource) {
      delegate.evictPage(pageIndex);
    }
  }

  @override
  Widget? buildPageWidget(BuildContext context, int pageIndex) {
    return _ComicPageContent(
      key: ValueKey<String>('comic-page-$pageIndex'),
      source: this,
      pageIndex: pageIndex,
    );
  }
}

class _ComicPageContent extends StatefulWidget {
  const _ComicPageContent({
    super.key,
    required this.source,
    required this.pageIndex,
  });

  final VaultComicPageWidgetSource source;
  final int pageIndex;

  @override
  State<_ComicPageContent> createState() => _ComicPageContentState();
}

class _ComicPageContentState extends State<_ComicPageContent> {
  late Future<Uint8List?> _pageFuture;

  @override
  void initState() {
    super.initState();
    _pageFuture = widget.source.loadPageBytes(widget.pageIndex);
  }

  @override
  void didUpdateWidget(covariant _ComicPageContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source ||
        oldWidget.pageIndex != widget.pageIndex) {
      _pageFuture = widget.source.loadPageBytes(widget.pageIndex);
    }
  }

  void _retry() {
    widget.source.evictPage(widget.pageIndex);
    setState(() {
      _pageFuture = widget.source.loadPageBytes(widget.pageIndex);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    return FutureBuilder<Uint8List?>(
      future: _pageFuture,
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
          return const Center(child: CircularProgressIndicator(strokeWidth: 2));
        }
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: GlassEmptyState(
              emblem: GlassIcon.document(
                size: 28,
                color: colors.labelSecondary,
              ),
              title: context.t.mangaReader.pageLoadFailed(
                page: widget.pageIndex + 1,
              ),
              subtitle: context.t.mangaReader.pageDecodeFailed,
              action: GlassButton(
                label: context.t.app.common.retry,
                style: GlassButtonStyle.prominent,
                height: 40,
                shape: const LiquidRoundedSuperellipse(borderRadius: 20),
                onTap: _retry,
              ),
            ),
          ),
        );
      },
    );
  }
}
