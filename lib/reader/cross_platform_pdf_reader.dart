import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:tamalock_native_ffi/tamalock_native_ffi.dart';
import 'package:pdfrx_engine/pdfrx_engine.dart';

import '../domain/models/vault_models.dart';

/// Cross-platform RAM-only PDFium reader (`pdfrx_engine`) used on Android,
/// Windows, and Linux (and as a fallback whenever Apple PDFKit is unavailable).
///
/// Opens PDF documents strictly from decrypted [Uint8List] bytes in memory
/// (`PdfDocument.openData`) with **zero plaintext files written to disk**.
final class CrossPlatformPdfReader {
  CrossPlatformPdfReader._(this._document, this._sourceBytes);

  static bool _initialized = false;

  final PdfDocument _document;
  Uint8List? _sourceBytes;
  bool _closed = false;

  static Future<void> _ensureInitialized() async {
    if (_initialized) return;
    await pdfrxInitialize();
    _initialized = true;
  }

  /// Opens a decrypted PDF buffer strictly in RAM.
  /// Returns `null` if PDFium native assets are unavailable in this runtime.
  static Future<CrossPlatformPdfReader?> openFromBytes(
    Uint8List pdfBytes,
  ) async {
    if (pdfBytes.isEmpty) return null;
    try {
      await _ensureInitialized();
      final doc = await PdfDocument.openData(
        pdfBytes,
        sourceName: 'memory://tamalock.pdf',
        maxSizeToCacheOnMemory: 0,
      );
      return CrossPlatformPdfReader._(doc, pdfBytes);
    } catch (_) {
      return null;
    }
  }

  int get pageCount => _closed ? 0 : _document.pages.length;

  List<ComicPageEntry> get pages {
    if (_closed) return const [];
    return [
      for (var i = 0; i < _document.pages.length; i++)
        ComicPageEntry(
          index: i,
          name: 'Page ${i + 1}',
          width: _document.pages[i].width,
          height: _document.pages[i].height,
        ),
    ];
  }

  /// Renders [pageIndex] into an in-memory PNG bounded to [maxPixelDimension].
  Future<Uint8List?> renderPagePng(
    int pageIndex, {
    int maxPixelDimension = 2048,
    PdfPageRenderPriority priority = PdfPageRenderPriority.high,
  }) async {
    if (_closed || pageIndex < 0 || pageIndex >= _document.pages.length) {
      return null;
    }
    final page = _document.pages[pageIndex];
    final longest = math.max(page.width, page.height);
    final scale = longest > 0
        ? math.min(maxPixelDimension / longest, 3.0)
        : 1.0;
    final targetW = math.max(1, (page.width * scale).round());
    final targetH = math.max(1, (page.height * scale).round());

    final img = await page.render(
      width: targetW,
      height: targetH,
      fullWidth: targetW.toDouble(),
      fullHeight: targetH.toDouble(),
      backgroundColor: 0xFFFFFFFF,
      priority: priority,
    );
    if (img == null) return null;
    Uint8List? bgraCopy;
    try {
      if (_closed) return null;
      final w = img.width;
      final h = img.height;
      bgraCopy = Uint8List.fromList(img.pixels);
      final owned = bgraCopy;
      return await Isolate.run(() => _bgraToPng(w, h, owned));
    } finally {
      bgraCopy?.fillRange(0, bgraCopy.length, 0);
      img.dispose();
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final buf = _sourceBytes;
    _sourceBytes = null;
    try {
      await _document.dispose();
    } finally {
      if (buf != null) {
        buf.fillRange(0, buf.length, 0);
      }
    }
  }

  static Uint8List _bgraToPng(int width, int height, Uint8List bgra) {
    try {
      for (var i = 0; i + 3 < bgra.length; i += 4) {
        final b = bgra[i];
        bgra[i] = bgra[i + 2]; // R
        bgra[i + 2] = b; // B
      }
      return encodeRgbaToPng(
        width: width,
        height: height,
        rgba: bgra,
        compressionLevel: 1,
      );
    } finally {
      bgra.fillRange(0, bgra.length, 0);
    }
  }
}
