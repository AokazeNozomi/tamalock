import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../shared/error_formatter.dart';
import '../../core/crypto/pq_crypto.dart';
import '../../core/media/offline_document_sanitizer.dart';
import '../../core/models/vault_models.dart';
import '../vault/box_catalog_controller.dart';
import '../vault/vault_items_service.dart';
import '../vault/vault_media_data_service.dart';
import 'file_viewer_model.dart';

part 'file_viewer_controller.g.dart';

typedef _PreparedDocument = ({
  String formattedText,
  String? renderedHtml,
  Uint8List? sanitizedSvgBytes,
  List<List<String>> csvRows,
});

_PreparedDocument _prepareRenderedDocument(
  ({FileViewerMode mode, String text, String delimiter}) args,
) {
  switch (args.mode) {
    case FileViewerMode.markdown:
      final html = sanitizeOfflineHtml(
        md.markdownToHtml(args.text, extensionSet: md.ExtensionSet.gitHubWeb),
        preserveImgSrcForWidgetInterception: true,
      );
      return (
        formattedText: args.text,
        renderedHtml: html,
        sanitizedSvgBytes: null,
        csvRows: const [],
      );
    case FileViewerMode.html:
      return (
        formattedText: args.text,
        renderedHtml: sanitizeOfflineHtml(
          args.text,
          preserveImgSrcForWidgetInterception: true,
        ),
        sanitizedSvgBytes: null,
        csvRows: const [],
      );
    case FileViewerMode.svg:
      final sanitized = sanitizeOfflineSvg(args.text);
      final svgBytes = sanitized.trim().isEmpty
          ? null
          : Uint8List.fromList(utf8.encode(sanitized));
      return (
        formattedText: args.text,
        renderedHtml: null,
        sanitizedSvgBytes: svgBytes,
        csvRows: const [],
      );
    case FileViewerMode.json:
      var formatted = args.text;
      if (formatted.trim().isNotEmpty) {
        try {
          final parsed = jsonDecode(formatted);
          formatted = const JsonEncoder.withIndent('  ').convert(parsed);
        } catch (_) {
          // Display raw text if JSON is malformed.
        }
      }
      return (
        formattedText: formatted,
        renderedHtml: null,
        sanitizedSvgBytes: null,
        csvRows: const [],
      );
    case FileViewerMode.csv:
      return (
        formattedText: args.text,
        renderedHtml: null,
        sanitizedSvgBytes: null,
        csvRows: FileViewerController.parseDelimitedTable(
          args.text,
          delimiter: args.delimiter,
        ),
      );
    case FileViewerMode.plainText:
    case FileViewerMode.binaryFallback:
      return (
        formattedText: args.text,
        renderedHtml: null,
        sanitizedSvgBytes: null,
        csvRows: const [],
      );
  }
}

/// RAM-only Riverpod controller for viewing Markdown, HTML, SVG, JSON,
/// CSV/TSV, and plain-text/code files strictly offline (capped at 16 MiB).
/// Zero plaintext files are ever written to disk, and sensitive buffers are
/// zeroized on box lock or controller disposal.
@riverpod
class FileViewerController extends _$FileViewerController {
  static const int maxPreviewBytes = 16 * 1024 * 1024; // 16 MiB RAM cap

  static const Set<String> _plainTextExtensions = {
    'txt',
    'text',
    'log',
    'ini',
    'cfg',
    'conf',
    'env',
    'yaml',
    'yml',
    'toml',
    'xml',
    'dart',
    'swift',
    'kt',
    'kts',
    'java',
    'c',
    'h',
    'cpp',
    'hpp',
    'cc',
    'rs',
    'go',
    'py',
    'rb',
    'js',
    'mjs',
    'cjs',
    'ts',
    'tsx',
    'jsx',
    'css',
    'scss',
    'sql',
    'sh',
    'bash',
    'zsh',
    'fish',
    'ps1',
    'gradle',
    'plist',
    'gitignore',
    'dockerfile',
    'makefile',
  };

  late VaultMediaDataService _mediaService;
  late VaultItemsService _itemsService;
  late String _boxId;
  Uint8List? _activeSvgBytes;
  bool _boxLockedOut = false;

  bool get isBoxLockedOut => _boxLockedOut;

  static FileViewerMode detectMode(VaultItem item) {
    final ext = item.extension.toLowerCase();
    final mime = item.mimeType.toLowerCase();
    if (ext == 'md' ||
        ext == 'markdown' ||
        ext == 'mdx' ||
        mime == 'text/markdown') {
      return FileViewerMode.markdown;
    }
    if (ext == 'html' || ext == 'htm' || mime == 'text/html') {
      return FileViewerMode.html;
    }
    if (ext == 'svg' || ext == 'svgz' || mime == 'image/svg+xml') {
      return FileViewerMode.svg;
    }
    if (ext == 'json' || mime == 'application/json') {
      return FileViewerMode.json;
    }
    if (ext == 'csv' ||
        ext == 'tsv' ||
        mime == 'text/csv' ||
        mime == 'text/tab-separated-values') {
      return FileViewerMode.csv;
    }
    if (_plainTextExtensions.contains(ext) || mime.startsWith('text/')) {
      return FileViewerMode.plainText;
    }
    return FileViewerMode.binaryFallback;
  }

  @override
  FileViewerState build(FileViewerArgs args) {
    final catalog = ref.read(boxCatalogControllerProvider.notifier);
    _mediaService = ref.read(vaultMediaDataServiceProvider);
    _itemsService = ref.read(vaultItemsServiceProvider);
    _boxId = args.boxId;
    _boxLockedOut = false;
    _activeSvgBytes = null;

    final lockSub = catalog.onBoxLocking.listen((lockedBoxId) {
      if (lockedBoxId == null || lockedBoxId == _boxId) {
        _lockOut();
      }
    });

    ref.listen<bool>(
      boxCatalogControllerProvider.select((s) => s.isUnlocked(args.boxId)),
      (_, unlocked) {
        if (!unlocked) _lockOut();
      },
    );

    ref.onDispose(() {
      unawaited(lockSub.cancel());
      _wipeBuffers(updateState: false);
    });

    final mode = detectMode(args.item);
    if (mode != FileViewerMode.binaryFallback) {
      Future.microtask(() {
        if (ref.mounted && !_boxLockedOut) {
          unawaited(_load());
        }
      });
    }
    return FileViewerState(
      item: args.item,
      mode: mode,
      isLoading: mode != FileViewerMode.binaryFallback,
    );
  }

  Future<void> _load() async {
    final item = state.item;
    final mode = state.mode;
    if (mode == FileViewerMode.binaryFallback) {
      if (ref.mounted && !_boxLockedOut) {
        state = state.copyWith(isLoading: false);
      }
      return;
    }

    try {
      final size = await _mediaService.readItemPlaintextSize(
        boxId: _boxId,
        itemId: item.id,
      );
      if (!ref.mounted || _boxLockedOut) return;

      if (size > maxPreviewBytes || item.sizeBytes > maxPreviewBytes) {
        state = state.copyWith(
          isLoading: false,
          exceedsPreviewLimit: true,
          mode: FileViewerMode.binaryFallback,
        );
        return;
      }

      final bytes = await _mediaService.readItemBytes(
        boxId: _boxId,
        itemId: item.id,
        maxPlaintextBytes: maxPreviewBytes,
      );
      String? decoded;
      var corruptedSvgz = false;
      try {
        if (!ref.mounted || _boxLockedOut) return;
        if (bytes.isEmpty && size == 0) {
          _replaceActiveSvgBytes(null);
          state = state.copyWith(
            isLoading: false,
            textContent: '',
            renderedHtml: null,
            sanitizedSvgBytes: null,
            csvRows: const [],
          );
          return;
        }
        final isGzipSvg =
            mode == FileViewerMode.svg &&
            (item.extension.toLowerCase() == 'svgz' ||
                (bytes.length >= 2 && bytes[0] == 0x1F && bytes[1] == 0x8B));
        if (isGzipSvg) {
          final decompressed = await _gunzipBounded(bytes, maxPreviewBytes);
          if (decompressed == null) {
            corruptedSvgz = true;
          } else {
            try {
              decoded = _decodeUtf8Safely(decompressed);
            } finally {
              PqCrypto.zeroize(decompressed);
            }
          }
        } else {
          decoded = _decodeUtf8Safely(bytes);
        }
      } finally {
        PqCrypto.zeroize(bytes);
      }

      if (!ref.mounted || _boxLockedOut) return;
      if (corruptedSvgz || (decoded == null && mode != FileViewerMode.svg)) {
        _replaceActiveSvgBytes(null);
        state = state.copyWith(
          isLoading: false,
          mode: FileViewerMode.binaryFallback,
          textContent: null,
          renderedHtml: null,
          sanitizedSvgBytes: null,
          csvRows: const [],
          findVisible: false,
          findQuery: '',
          matchOffsets: const [],
          activeMatchIndex: 0,
        );
        return;
      }

      final rawText = decoded ?? '';
      final delimiter = item.extension.toLowerCase() == 'tsv' ? '\t' : ',';
      final prepared = await _computePreparedDocument(
        mode,
        rawText,
        delimiter: delimiter,
      );
      if (!ref.mounted || _boxLockedOut) {
        if (prepared.sanitizedSvgBytes != null) {
          PqCrypto.zeroize(prepared.sanitizedSvgBytes!);
        }
        return;
      }

      _replaceActiveSvgBytes(prepared.sanitizedSvgBytes);
      state = state.copyWith(
        isLoading: false,
        textContent: prepared.formattedText,
        renderedHtml: prepared.renderedHtml,
        sanitizedSvgBytes: prepared.sanitizedSvgBytes,
        csvRows: prepared.csvRows,
        errorMessage: null,
      );
      if (state.findQuery.isNotEmpty) {
        if (state.supportsFind) {
          updateFindQuery(state.findQuery);
        } else {
          setFindVisible(false);
        }
      }
    } on VaultCryptoException catch (e) {
      if (!ref.mounted || _boxLockedOut) return;
      if (e.code == 'size_limit_exceeded') {
        state = state.copyWith(
          isLoading: false,
          exceedsPreviewLimit: true,
          mode: FileViewerMode.binaryFallback,
        );
        return;
      }
      state = state.copyWith(
        isLoading: false,
        errorMessage: VaultErrorFormatter.format(e),
      );
    } catch (e) {
      if (!ref.mounted || _boxLockedOut) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: VaultErrorFormatter.format(e),
      );
    }
  }

  static Future<Uint8List?> _gunzipBounded(
    Uint8List compressed,
    int maxBytes,
  ) async {
    final builder = BytesBuilder(copy: false);
    final chunks = <Uint8List>[];
    Uint8List? result;
    var total = 0;
    try {
      final stream = Stream<List<int>>.value(compressed)
          .transform(gzip.decoder);
      await for (final chunk in stream) {
        final owned = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
        chunks.add(owned);
        total += owned.length;
        if (total > maxBytes) {
          throw const VaultCryptoException(
            'size_limit_exceeded',
            'Decompressed SVG exceeds preview limit.',
          );
        }
        builder.add(owned);
      }
      result = builder.takeBytes();
      return result;
    } on VaultCryptoException {
      rethrow;
    } on FormatException {
      return null;
    } on IOException {
      return null;
    } finally {
      for (final c in chunks) {
        if (!identical(c, result)) {
          PqCrypto.zeroize(c);
        }
      }
      if (result == null) {
        final leftover = builder.takeBytes();
        if (leftover.isNotEmpty) {
          PqCrypto.zeroize(leftover);
        }
      }
    }
  }

  static String? _decodeUtf8Safely(Uint8List bytes) {
    // Detect obvious binary payloads via NUL byte check in the first 4 KiB.
    final probeLen = math.min(bytes.length, 4096);
    for (var i = 0; i < probeLen; i++) {
      if (bytes[i] == 0) return null;
    }
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return utf8.decode(bytes, allowMalformed: true);
    }
  }

  static List<List<String>> parseDelimitedTable(
    String input, {
    required String delimiter,
    int maxRows = 500,
    int maxCols = 40,
  }) {
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < input.length && input[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == delimiter && !inQuotes) {
        if (row.length < maxCols) row.add(cell.toString());
        cell.clear();
      } else if ((ch == '\n' || ch == '\r') && !inQuotes) {
        if (ch == '\r' && i + 1 < input.length && input[i + 1] == '\n') i++;
        if (row.length < maxCols) row.add(cell.toString());
        cell.clear();
        if (row.any((c) => c.isNotEmpty)) {
          rows.add(row);
          if (rows.length >= maxRows) return rows;
        }
        row = <String>[];
      } else {
        cell.write(ch);
      }
    }
    if (cell.isNotEmpty || row.isNotEmpty) {
      if (row.length < maxCols) row.add(cell.toString());
      if (row.any((c) => c.isNotEmpty)) rows.add(row);
    }
    return rows;
  }

  void toggleRaw() {
    if (!state.supportsRawToggle || _boxLockedOut) return;
    final nextShowRaw = !state.showRaw;
    final nextState = state.copyWith(showRaw: nextShowRaw);
    if (!nextState.supportsFind &&
        (state.findVisible || state.findQuery.isNotEmpty)) {
      state = nextState.copyWith(
        findVisible: false,
        findQuery: '',
        matchOffsets: const [],
        activeMatchIndex: 0,
      );
    } else {
      state = nextState;
    }
  }

  void toggleWordWrap() {
    if (_boxLockedOut) return;
    state = state.copyWith(wordWrap: !state.wordWrap);
  }

  void setSvgBackdrop(SvgBackdropStyle style) {
    if (_boxLockedOut) return;
    state = state.copyWith(svgBackdrop: style);
  }

  void setFindVisible(bool visible) {
    if (_boxLockedOut) return;
    if (!visible || !state.supportsFind) {
      state = state.copyWith(
        findVisible: false,
        findQuery: '',
        matchOffsets: const [],
        activeMatchIndex: 0,
      );
    } else {
      state = state.copyWith(findVisible: true);
    }
  }

  void updateFindQuery(String query) {
    if (_boxLockedOut) return;
    final content = state.textContent ?? '';
    final needle = query.trim();
    if (needle.isEmpty || content.isEmpty) {
      state = state.copyWith(
        findQuery: query,
        matchOffsets: const [],
        activeMatchIndex: 0,
      );
      return;
    }

    final pattern = RegExp(RegExp.escape(needle), caseSensitive: false);
    final offsets = [
      for (final match in pattern.allMatches(content).take(500)) match.start,
    ];

    state = state.copyWith(
      findQuery: query,
      matchOffsets: offsets,
      activeMatchIndex: 0,
    );
  }

  void nextMatch() {
    if (_boxLockedOut || state.matchOffsets.isEmpty) return;
    final next = (state.activeMatchIndex + 1) % state.matchOffsets.length;
    state = state.copyWith(activeMatchIndex: next);
  }

  void previousMatch() {
    if (_boxLockedOut || state.matchOffsets.isEmpty) return;
    final prev =
        (state.activeMatchIndex - 1 + state.matchOffsets.length) %
        state.matchOffsets.length;
    state = state.copyWith(activeMatchIndex: prev);
  }

  Future<void> exportCurrent() async {
    if (_boxLockedOut) return;
    await _itemsService.shareItems(boxId: _boxId, itemIds: [state.item.id]);
  }

  static Future<_PreparedDocument> _computePreparedDocument(
    FileViewerMode mode,
    String text, {
    String delimiter = ',',
  }) {
    final args = (mode: mode, text: text, delimiter: delimiter);
    if (text.length > 64 * 1024 &&
        (mode == FileViewerMode.markdown ||
            mode == FileViewerMode.html ||
            mode == FileViewerMode.svg ||
            mode == FileViewerMode.json ||
            mode == FileViewerMode.csv)) {
      return compute(_prepareRenderedDocument, args);
    }
    return SynchronousFuture(_prepareRenderedDocument(args));
  }

  Future<void> renameCurrent(String newName) async {
    final trimmed = newName.trim();
    if (_boxLockedOut || trimmed.isEmpty) return;
    final updated = await _itemsService.renameItem(
      boxId: _boxId,
      itemId: state.item.id,
      name: trimmed,
    );
    if (!ref.mounted || _boxLockedOut) return;
    final nextMode = detectMode(updated);
    if (nextMode != state.mode) {
      final needsReload =
          state.textContent == null ||
          state.mode == FileViewerMode.csv ||
          nextMode == FileViewerMode.csv ||
          state.mode == FileViewerMode.json ||
          nextMode == FileViewerMode.json ||
          nextMode == FileViewerMode.binaryFallback;
      if (needsReload) {
        _wipeBuffers(updateState: true);
        state = state.copyWith(
          item: updated,
          mode: nextMode,
          isLoading: true,
          showRaw: false,
          errorMessage: null,
        );
        await _load();
        return;
      }
      final prepared = await _computePreparedDocument(
        nextMode,
        state.textContent!,
        delimiter: updated.extension.toLowerCase() == 'tsv' ? '\t' : ',',
      );
      if (!ref.mounted || _boxLockedOut) {
        if (prepared.sanitizedSvgBytes != null) {
          PqCrypto.zeroize(prepared.sanitizedSvgBytes!);
        }
        return;
      }
      _replaceActiveSvgBytes(prepared.sanitizedSvgBytes);
      state = state.copyWith(
        item: updated,
        mode: nextMode,
        showRaw: false,
        renderedHtml: prepared.renderedHtml,
        sanitizedSvgBytes: prepared.sanitizedSvgBytes,
      );
      if (state.findQuery.isNotEmpty) {
        if (state.supportsFind) {
          updateFindQuery(state.findQuery);
        } else {
          setFindVisible(false);
        }
      } else if (!state.supportsFind && state.findVisible) {
        setFindVisible(false);
      }
    } else {
      state = state.copyWith(item: updated, mode: nextMode);
    }
  }

  Future<void> deleteCurrent() async {
    if (_boxLockedOut) return;
    await _itemsService.deleteItems(boxId: _boxId, itemIds: [state.item.id]);
  }

  void _replaceActiveSvgBytes(Uint8List? next) {
    final prev = _activeSvgBytes;
    if (prev != null && !identical(prev, next)) {
      PqCrypto.zeroize(prev);
    }
    _activeSvgBytes = next;
  }

  void _wipeBuffers({required bool updateState}) {
    final svgBytes = _activeSvgBytes;
    _activeSvgBytes = null;
    if (svgBytes != null) {
      PqCrypto.zeroize(svgBytes);
    }
    if (updateState && ref.mounted) {
      state = state.copyWith(
        textContent: null,
        renderedHtml: null,
        sanitizedSvgBytes: null,
        csvRows: const [],
        matchOffsets: const [],
      );
    }
  }

  void _lockOut() {
    if (_boxLockedOut) return;
    _boxLockedOut = true;
    _wipeBuffers(updateState: true);
  }
}
