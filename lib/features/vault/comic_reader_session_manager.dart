import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:tamalock_native_ffi/tamalock_native_ffi.dart';

import '../../i18n/strings.g.dart';
import '../../core/crypto/pq_crypto.dart';
import '../../core/media/encrypted_cbz_reader.dart';
import '../../core/models/vault_models.dart';
import '../../core/storage/tamalock_bundle_store.dart';
import '../../platform/cross_platform_image_decoder.dart';
import '../../platform/cross_platform_pdf_reader.dart';
import '../../platform/tamalock_platform_bridge.dart';

sealed class _ComicSession {
  const _ComicSession(this.boxId);

  final String boxId;
}

final class _CbzComicSession extends _ComicSession {
  const _CbzComicSession(super.boxId, this.rangeReader, this.reader);

  final TamalockItemRangeReader rangeReader;
  final EncryptedCbzReader reader;
}

final class _PdfiumComicSession extends _ComicSession {
  const _PdfiumComicSession(super.boxId, this.reader);

  final CrossPlatformPdfReader reader;
}

final class _FfiArchiveComicSession extends _ComicSession {
  const _FfiArchiveComicSession(super.boxId, this.pages);

  final List<InMemoryArchivePage> pages;
}

final class _NativePdfComicSession extends _ComicSession {
  const _NativePdfComicSession(super.boxId);
}

final class _NativeComicSession extends _ComicSession {
  const _NativeComicSession(super.boxId);
}

/// Manages active comic/PDF reader sessions across CBZ, PDFium, libarchive
/// FFI, native Apple PDFKit, and native comic bridges inside a single map.
final class ComicReaderSessionManager {
  ComicReaderSessionManager({required this._bridge});

  final TamalockPlatformBridge _bridge;
  final Map<String, _ComicSession> _sessions = {};
  int _nextSessionSeq = 0;

  static void zeroizeArchivePages(List<InMemoryArchivePage> pages) {
    for (final page in pages) {
      PqCrypto.zeroize(page.bytes);
    }
  }

  Future<ComicSessionManifest> openSession({
    required TamalockBundleStore store,
    required String boxId,
    required String itemId,
  }) async {
    final session = store.requireUnlocked(boxId);
    final rec = session.index.itemById(itemId);
    final ext = rec == null
        ? ''
        : (rec.name.contains('.')
              ? rec.name.split('.').last.toLowerCase()
              : '');

    // 1. Pure-Dart random-access encrypted CBZ / ZIP (all platforms, zero temp files)
    if (ext == 'cbz' || ext == 'zip') {
      final rangeReader = await store.openItemRangeReader(
        boxId: boxId,
        itemId: itemId,
      );
      try {
        final reader = await EncryptedCbzReader.open(
          totalSize: rangeReader.plaintextSize,
          readRange: (offset, length) =>
              rangeReader.readRange(offset: offset, length: length),
        );
        if (!store.isUnlocked(boxId)) {
          await rangeReader.close();
          throw VaultCryptoException('box_locked', 'Box $boxId is locked.');
        }
        final sid = 'cbz-${++_nextSessionSeq}';
        _sessions[sid] = _CbzComicSession(boxId, rangeReader, reader);
        return ComicSessionManifest(
          sessionId: sid,
          title:
              reader.comicTitle ??
              rec!.name.replaceAll(RegExp(r'\.[^.]+$'), ''),
          format: 'CBZ',
          pageCount: reader.pages.length,
          pages: [
            for (final p in reader.pages)
              ComicPageEntry(index: p.index, name: p.displayName),
          ],
          chapters: [
            for (final c in reader.chapters)
              ComicChapterEntry(
                title: c.title,
                startPageIndex: c.startPageIndex,
              ),
          ],
        );
      } catch (_) {
        await rangeReader.close();
        rethrow;
      }
    }

    // 2. Native Apple PDFKit on iOS/macOS, or cross-platform RAM PDFium (`pdfrx_engine`)
    if (ext == 'pdf') {
      const maxPdfBytes = 256 * 1024 * 1024;
      final pdfSize = await store.readItemPlaintextSize(
        boxId: boxId,
        itemId: itemId,
      );
      if (pdfSize > maxPdfBytes) {
        throw VaultCryptoException(
          'corrupted_container',
          t.vault.errors.pdfTooLarge,
        );
      }
      final bytes = await store.readItemBytes(
        boxId: boxId,
        itemId: itemId,
        maxPlaintextBytes: maxPdfBytes,
      );
      var ownershipTransferred = false;
      try {
        if (!store.isUnlocked(boxId)) {
          throw VaultCryptoException('box_locked', 'Box $boxId is locked.');
        }
        final isAppleHost = Platform.isIOS || Platform.isMacOS;
        if (isAppleHost) {
          final pdfDoc = await _bridge.pdfOpenFromBytes(bytes);
          if (pdfDoc != null) {
            final sid = pdfDoc.sessionId;
            try {
              if (!store.isUnlocked(boxId)) {
                throw VaultCryptoException(
                  'box_locked',
                  'Box $boxId is locked.',
                );
              }
              final manifest = ComicSessionManifest(
                sessionId: sid,
                title:
                    rec?.name.replaceAll(RegExp(r'\.[^.]+$'), '') ??
                    t.vault.pdfFallbackTitle,
                format: 'PDF',
                pageCount: pdfDoc.pageCount > 0
                    ? pdfDoc.pageCount
                    : pdfDoc.pages.length,
                pages: pdfDoc.pages,
              );
              _sessions[sid] = _NativePdfComicSession(boxId);
              return manifest;
            } catch (_) {
              await _bridge.pdfClose(sid);
              rethrow;
            }
          }
        }
        final pdfium = await CrossPlatformPdfReader.openFromBytes(bytes);
        if (pdfium != null) {
          if (!store.isUnlocked(boxId)) {
            await pdfium.close();
            throw VaultCryptoException('box_locked', 'Box $boxId is locked.');
          }
          final sid = 'pdfium-${++_nextSessionSeq}';
          _sessions[sid] = _PdfiumComicSession(boxId, pdfium);
          ownershipTransferred = true;
          return ComicSessionManifest(
            sessionId: sid,
            title:
                rec?.name.replaceAll(RegExp(r'\.[^.]+$'), '') ??
                t.vault.pdfFallbackTitle,
            format: 'PDF',
            pageCount: pdfium.pageCount,
            pages: pdfium.pages,
          );
        }
      } finally {
        if (!ownershipTransferred) {
          PqCrypto.zeroize(bytes);
        }
      }
      throw StateError(t.vault.errors.pdfOpenFailed);
    }

    // 3. Cross-platform RAM-only CBR (RAR/RAR5) & CB7 (7z) via libarchive FFI
    if (!(Platform.isIOS || Platform.isMacOS) &&
        TamalockArchiveFfi.isAvailable) {
      final totalSize = await store.readItemPlaintextSize(
        boxId: boxId,
        itemId: itemId,
      );
      if (totalSize > TamalockArchiveFfi.maxArchiveBytes) {
        throw VaultCryptoException(
          'corrupted_container',
          t.vault.errors.comicTooLarge,
        );
      }
      final archiveBytes = await store.readItemBytes(
        boxId: boxId,
        itemId: itemId,
        maxPlaintextBytes: TamalockArchiveFfi.maxArchiveBytes,
      );
      final List<InMemoryArchivePage>? pages;
      try {
        if (!store.isUnlocked(boxId)) {
          throw VaultCryptoException('box_locked', 'Box $boxId is locked.');
        }
        pages = await Isolate.run(() {
          try {
            return TamalockArchiveFfi.tryLoad()?.extractImagePages(
              archiveBytes,
            );
          } finally {
            PqCrypto.zeroize(archiveBytes);
          }
        });
      } finally {
        PqCrypto.zeroize(archiveBytes);
      }
      if (pages != null) {
        if (!store.isUnlocked(boxId)) {
          zeroizeArchivePages(pages);
          throw VaultCryptoException('box_locked', 'Box $boxId is locked.');
        }
        final sid = 'ffi-arc-${++_nextSessionSeq}';
        _sessions[sid] = _FfiArchiveComicSession(boxId, pages);
        return ComicSessionManifest(
          sessionId: sid,
          title:
              rec?.name.replaceAll(RegExp(r'\.[^.]+$'), '') ??
              t.vault.comicFallbackTitle,
          format: ext.toUpperCase(),
          pageCount: pages.length,
          pages: [
            for (var i = 0; i < pages.length; i++)
              ComicPageEntry(index: i, name: pages[i].name),
          ],
        );
      }
    }

    // 4. Fallback to native platform bridge for Apple Swift CBR / CB7
    const maxComicArchiveBytes = 256 * 1024 * 1024;
    final totalSize = await store.readItemPlaintextSize(
      boxId: boxId,
      itemId: itemId,
    );
    if (totalSize > maxComicArchiveBytes) {
      throw VaultCryptoException(
        'corrupted_container',
        t.vault.errors.comicTooLarge,
      );
    }
    final archiveBytes = await store.readItemBytes(
      boxId: boxId,
      itemId: itemId,
      maxPlaintextBytes: maxComicArchiveBytes,
    );
    final ComicSessionManifest manifest;
    try {
      if (!store.isUnlocked(boxId)) {
        throw VaultCryptoException('box_locked', 'Box $boxId is locked.');
      }
      manifest = await _bridge.openComicArchive(
        bytes: archiveBytes,
        fileExtension: ext,
        title:
            rec?.name.replaceAll(RegExp(r'\.[^.]+$'), '') ??
            t.vault.comicFallbackTitle,
      );
    } finally {
      PqCrypto.zeroize(archiveBytes);
    }
    if (!store.isUnlocked(boxId)) {
      await _bridge.closeComicSession(manifest.sessionId);
      throw VaultCryptoException('box_locked', 'Box $boxId is locked.');
    }
    _sessions[manifest.sessionId] = _NativeComicSession(boxId);
    return manifest;
  }

  Future<Uint8List> readPage({
    required String sessionId,
    required int pageIndex,
  }) async {
    final session = _sessions[sessionId];
    switch (session) {
      case _CbzComicSession(:final reader):
        final raw = await reader.readPageBytes(pageIndex);
        return CrossPlatformImageDecoder.normalizeForFlutter(raw);
      case _PdfiumComicSession(:final reader):
        final data = await reader.renderPagePng(pageIndex);
        if (data == null) {
          throw StateError(
            t.vault.errors.pdfRenderFailed(pageIndex: pageIndex),
          );
        }
        return data;
      case _FfiArchiveComicSession(:final pages):
        if (pageIndex < 0 || pageIndex >= pages.length) {
          throw RangeError.index(pageIndex, pages, 'pageIndex');
        }
        final raw = pages[pageIndex].bytes;
        final normalized = await CrossPlatformImageDecoder.normalizeForFlutter(
          raw,
        );
        return identical(normalized, raw)
            ? Uint8List.fromList(normalized)
            : normalized;
      case _NativePdfComicSession():
        final data = await _bridge.pdfRenderPage(
          sessionId: sessionId,
          pageIndex: pageIndex,
        );
        if (data == null) {
          throw StateError(
            t.vault.errors.pdfRenderFailed(pageIndex: pageIndex),
          );
        }
        return data;
      case _NativeComicSession():
        return _bridge.readComicPage(
          sessionId: sessionId,
          pageIndex: pageIndex,
        );
      case null:
        throw StateError('Comic session $sessionId is not open.');
    }
  }

  static bool _isDartSessionId(String sessionId) =>
      sessionId.startsWith('cbz-') ||
      sessionId.startsWith('pdfium-') ||
      sessionId.startsWith('ffi-arc-');

  Future<void> closeSession(String sessionId) async {
    final session = _sessions.remove(sessionId);
    if (session == null) {
      if (!_isDartSessionId(sessionId)) {
        await _bridge.closeComicSession(sessionId);
      }
      return;
    }
    await _teardownSession(sessionId, session);
  }

  Future<void> closeForBox(String boxId) async {
    final matching = [
      for (final entry in _sessions.entries)
        if (entry.value.boxId == boxId) entry.key,
    ];
    for (final sid in matching) {
      final session = _sessions.remove(sid);
      if (session != null) {
        await _teardownSession(sid, session);
      }
    }
  }

  Future<void> closeAll() async {
    final entries = _sessions.entries.toList(growable: false);
    _sessions.clear();
    for (final entry in entries) {
      await _teardownSession(entry.key, entry.value);
    }
  }

  void dispose() {
    final entries = _sessions.entries.toList(growable: false);
    _sessions.clear();
    for (final entry in entries) {
      switch (entry.value) {
        case _CbzComicSession(:final rangeReader):
          unawaited(rangeReader.close());
        case _FfiArchiveComicSession(:final pages):
          zeroizeArchivePages(pages);
        case _PdfiumComicSession(:final reader):
          unawaited(reader.close());
        case _NativePdfComicSession():
          unawaited(_bridge.pdfClose(entry.key));
        case _NativeComicSession():
          unawaited(_bridge.closeComicSession(entry.key));
      }
    }
  }

  Future<void> _teardownSession(String sessionId, _ComicSession session) async {
    switch (session) {
      case _CbzComicSession(:final rangeReader):
        await rangeReader.close();
      case _FfiArchiveComicSession(:final pages):
        zeroizeArchivePages(pages);
      case _PdfiumComicSession(:final reader):
        await reader.close();
      case _NativePdfComicSession():
        await _bridge.pdfClose(sessionId);
      case _NativeComicSession():
        await _bridge.closeComicSession(sessionId);
    }
  }
}
