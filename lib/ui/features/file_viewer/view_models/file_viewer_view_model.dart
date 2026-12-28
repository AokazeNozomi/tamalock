import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:markdown/markdown.dart' as md;

import '../../../../core/crypto/pq_crypto.dart';
import '../../../../data/repositories/vault_repository.dart';
import '../../../../domain/models/vault_models.dart';
import '../offline_document_sanitizer.dart';

typedef _PreparedDocument = ({String? renderedHtml, Uint8List? sanitizedSvgBytes});

_PreparedDocument _prepareRenderedDocument(
  ({FileViewerMode mode, String text}) args,
) {
  switch (args.mode) {
    case FileViewerMode.markdown:
      final html = sanitizeOfflineHtml(
        md.markdownToHtml(
          args.text,
          extensionSet: md.ExtensionSet.gitHubWeb,
        ),
      );
      return (renderedHtml: html, sanitizedSvgBytes: null);
    case FileViewerMode.html:
      return (
        renderedHtml: sanitizeOfflineHtml(args.text),
        sanitizedSvgBytes: null,
      );
    case FileViewerMode.svg:
      final sanitized = sanitizeOfflineSvg(args.text);
      return (
        renderedHtml: null,
        sanitizedSvgBytes: Uint8List.fromList(utf8.encode(sanitized)),
      );
    case FileViewerMode.json:
    case FileViewerMode.csv:
    case FileViewerMode.plainText:
    case FileViewerMode.binaryFallback:
      return (renderedHtml: null, sanitizedSvgBytes: null);
  }
}

enum FileViewerMode {
  markdown,
  html,
  svg,
  json,
  csv,
  plainText,
  binaryFallback,
}

enum SvgBackdropStyle {
  dark('Dark'),
  light('Light'),
  checkerboard('Grid');

  const SvgBackdropStyle(this.label);
  final String label;
}

@immutable
class FileViewerState {
  const FileViewerState({
    required this.item,
    required this.mode,
    this.isLoading = true,
    this.showRaw = false,
    this.wordWrap = true,
    this.svgBackdrop = SvgBackdropStyle.checkerboard,
    this.textContent,
    this.rawBytes,
    this.renderedHtml,
    this.sanitizedSvgBytes,
    this.csvRows = const [],
    this.findVisible = false,
    this.findQuery = '',
    this.matchOffsets = const [],
    this.activeMatchIndex = 0,
    this.exceedsPreviewLimit = false,
    this.errorMessage,
  });

  final VaultItem item;
  final FileViewerMode mode;
  final bool isLoading;
  final bool showRaw;
  final bool wordWrap;
  final SvgBackdropStyle svgBackdrop;
  final String? textContent;
  final Uint8List? rawBytes;
  final String? renderedHtml;
  final Uint8List? sanitizedSvgBytes;
  final List<List<String>> csvRows;
  final bool findVisible;
  final String findQuery;
  final List<int> matchOffsets;
  final int activeMatchIndex;
  final bool exceedsPreviewLimit;
  final String? errorMessage;

  bool get supportsRawToggle =>
      mode == FileViewerMode.markdown ||
      mode == FileViewerMode.html ||
      mode == FileViewerMode.svg;

  FileViewerState copyWith({
    VaultItem? item,
    FileViewerMode? mode,
    bool? isLoading,
    bool? showRaw,
    bool? wordWrap,
    SvgBackdropStyle? svgBackdrop,
    String? textContent,
    bool clearText = false,
    Uint8List? rawBytes,
    bool clearBytes = false,
    String? renderedHtml,
    bool clearRenderedHtml = false,
    Uint8List? sanitizedSvgBytes,
    bool clearSanitizedSvgBytes = false,
    List<List<String>>? csvRows,
    bool? findVisible,
    String? findQuery,
    List<int>? matchOffsets,
    int? activeMatchIndex,
    bool? exceedsPreviewLimit,
    String? errorMessage,
    bool clearError = false,
  }) {
    return FileViewerState(
      item: item ?? this.item,
      mode: mode ?? this.mode,
      isLoading: isLoading ?? this.isLoading,
      showRaw: showRaw ?? this.showRaw,
      wordWrap: wordWrap ?? this.wordWrap,
      svgBackdrop: svgBackdrop ?? this.svgBackdrop,
      textContent: clearText ? null : (textContent ?? this.textContent),
      rawBytes: clearBytes ? null : (rawBytes ?? this.rawBytes),
      renderedHtml: clearRenderedHtml
          ? null
          : (renderedHtml ?? this.renderedHtml),
      sanitizedSvgBytes: clearSanitizedSvgBytes
          ? null
          : (sanitizedSvgBytes ?? this.sanitizedSvgBytes),
      csvRows: csvRows ?? this.csvRows,
      findVisible: findVisible ?? this.findVisible,
      findQuery: findQuery ?? this.findQuery,
      matchOffsets: matchOffsets ?? this.matchOffsets,
      activeMatchIndex: activeMatchIndex ?? this.activeMatchIndex,
      exceedsPreviewLimit: exceedsPreviewLimit ?? this.exceedsPreviewLimit,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// RAM-only ViewModel for viewing Markdown, HTML, SVG, JSON, CSV/TSV, and
/// plain-text/code files strictly offline (capped at 16 MiB). Zero plaintext
/// files are ever written to disk, and buffers are zeroized on close or lock.
class FileViewerViewModel extends ChangeNotifier {
  FileViewerViewModel({
    required this.vaultRepository,
    required this.boxId,
    required VaultItem item,
  }) : _state = FileViewerState(
         item: item,
         mode: detectMode(item),
       ) {
    vaultRepository.addListener(_onVaultChanged);
    _load();
  }

  static const int maxPreviewBytes = 16 * 1024 * 1024; // 16 MiB RAM cap

  static const Set<String> _plainTextExtensions = {
    'txt', 'text', 'log', 'ini', 'cfg', 'conf', 'env', 'yaml', 'yml', 'toml',
    'xml', 'dart', 'swift', 'kt', 'kts', 'java', 'c', 'h', 'cpp', 'hpp', 'cc',
    'rs', 'go', 'py', 'rb', 'js', 'mjs', 'cjs', 'ts', 'tsx', 'jsx', 'css',
    'scss', 'sql', 'sh', 'bash', 'zsh', 'fish', 'ps1', 'gradle', 'plist',
    'gitignore', 'dockerfile', 'makefile',
  };

  final VaultRepository vaultRepository;
  final String boxId;

  FileViewerState _state;
  FileViewerState get state => _state;

  bool _disposed = false;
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

  Future<void> _load() async {
    final item = _state.item;
    if (_state.mode == FileViewerMode.binaryFallback) {
      _state = _state.copyWith(isLoading: false);
      _safeNotify();
      return;
    }

    try {
      final size = await vaultRepository.readItemPlaintextSize(
        boxId: boxId,
        itemId: item.id,
      );
      if (_disposed || _boxLockedOut) return;

      if (size > maxPreviewBytes || item.sizeBytes > maxPreviewBytes) {
        _state = _state.copyWith(
          isLoading: false,
          exceedsPreviewLimit: true,
          mode: FileViewerMode.binaryFallback,
        );
        _safeNotify();
        return;
      }

      final bytes = await vaultRepository.readItemBytes(
        boxId: boxId,
        itemId: item.id,
        maxPlaintextBytes: maxPreviewBytes,
      );
      Uint8List? owned;
      try {
        if (_disposed || _boxLockedOut) return;
        if (bytes.isEmpty && size == 0) {
          _state = _state.copyWith(
            isLoading: false,
            textContent: '',
            rawBytes: Uint8List(0),
            clearRenderedHtml: true,
            clearSanitizedSvgBytes: true,
          );
          _safeNotify();
          return;
        }
        // Copy into an owned mutable Uint8List and immediately zeroize bytes.
        owned = Uint8List.fromList(bytes);
      } finally {
        PqCrypto.zeroize(bytes);
      }

      try {
        final decoded = _decodeUtf8Safely(owned);
        if (decoded == null && _state.mode != FileViewerMode.svg) {
          PqCrypto.zeroize(owned);
          owned = null;
          _state = _state.copyWith(
            isLoading: false,
            mode: FileViewerMode.binaryFallback,
          );
          _safeNotify();
          return;
        }

        var text = decoded ?? '';
        var csvRows = const <List<String>>[];

        if (_state.mode == FileViewerMode.json && text.trim().isNotEmpty) {
          try {
            final parsed = jsonDecode(text);
            text = const JsonEncoder.withIndent('  ').convert(parsed);
          } catch (_) {
            // Display raw text if JSON is malformed.
          }
        } else if (_state.mode == FileViewerMode.csv) {
          final delimiter = item.extension.toLowerCase() == 'tsv' ? '\t' : ',';
          csvRows = parseDelimitedTable(text, delimiter: delimiter);
        }

        final prepared = await _computePreparedDocument(_state.mode, text);
        if (_disposed || _boxLockedOut) {
          if (prepared.sanitizedSvgBytes != null) {
            PqCrypto.zeroize(prepared.sanitizedSvgBytes!);
          }
          PqCrypto.zeroize(owned);
          owned = null;
          return;
        }

        _state = _state.copyWith(
          isLoading: false,
          textContent: text,
          rawBytes: owned,
          renderedHtml: prepared.renderedHtml,
          clearRenderedHtml: prepared.renderedHtml == null,
          sanitizedSvgBytes: prepared.sanitizedSvgBytes,
          clearSanitizedSvgBytes: prepared.sanitizedSvgBytes == null,
          csvRows: csvRows,
          clearError: true,
        );
        owned = null;
        _safeNotify();
      } catch (_) {
        if (owned != null) {
          PqCrypto.zeroize(owned);
        }
        rethrow;
      }
    } on VaultCryptoException catch (e) {
      if (_disposed || _boxLockedOut) return;
      if (e.code == 'size_limit_exceeded') {
        _state = _state.copyWith(
          isLoading: false,
          exceedsPreviewLimit: true,
          mode: FileViewerMode.binaryFallback,
        );
        _safeNotify();
        return;
      }
      _state = _state.copyWith(
        isLoading: false,
        errorMessage: VaultErrorFormatter.format(e),
      );
      _safeNotify();
    } catch (e) {
      if (_disposed || _boxLockedOut) return;
      _state = _state.copyWith(
        isLoading: false,
        errorMessage: VaultErrorFormatter.format(e),
      );
      _safeNotify();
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
    if (!_state.supportsRawToggle) return;
    _state = _state.copyWith(showRaw: !_state.showRaw);
    _safeNotify();
  }

  void toggleWordWrap() {
    _state = _state.copyWith(wordWrap: !_state.wordWrap);
    _safeNotify();
  }

  void setSvgBackdrop(SvgBackdropStyle style) {
    _state = _state.copyWith(svgBackdrop: style);
    _safeNotify();
  }

  void setFindVisible(bool visible) {
    if (!visible) {
      _state = _state.copyWith(
        findVisible: false,
        findQuery: '',
        matchOffsets: const [],
        activeMatchIndex: 0,
      );
    } else {
      _state = _state.copyWith(findVisible: true);
    }
    _safeNotify();
  }

  void updateFindQuery(String query) {
    final content = _state.textContent ?? '';
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty || content.isEmpty) {
      _state = _state.copyWith(
        findQuery: query,
        matchOffsets: const [],
        activeMatchIndex: 0,
      );
      _safeNotify();
      return;
    }

    final haystack = content.toLowerCase();
    final offsets = <int>[];
    var start = 0;
    while (offsets.length < 500) {
      final hit = haystack.indexOf(needle, start);
      if (hit < 0) break;
      offsets.add(hit);
      start = hit + math.max(1, needle.length);
    }

    _state = _state.copyWith(
      findQuery: query,
      matchOffsets: offsets,
      activeMatchIndex: 0,
    );
    _safeNotify();
  }

  void nextMatch() {
    if (_state.matchOffsets.isEmpty) return;
    final next = (_state.activeMatchIndex + 1) % _state.matchOffsets.length;
    _state = _state.copyWith(activeMatchIndex: next);
    _safeNotify();
  }

  void previousMatch() {
    if (_state.matchOffsets.isEmpty) return;
    final prev =
        (_state.activeMatchIndex - 1 + _state.matchOffsets.length) %
        _state.matchOffsets.length;
    _state = _state.copyWith(activeMatchIndex: prev);
    _safeNotify();
  }

  Future<void> exportCurrent() async {
    if (_boxLockedOut) return;
    await vaultRepository.shareItems(boxId: boxId, itemIds: [_state.item.id]);
  }

  static Future<_PreparedDocument> _computePreparedDocument(
    FileViewerMode mode,
    String text,
  ) {
    final args = (mode: mode, text: text);
    if (text.length > 64 * 1024 &&
        (mode == FileViewerMode.markdown ||
            mode == FileViewerMode.html ||
            mode == FileViewerMode.svg)) {
      return compute(_prepareRenderedDocument, args);
    }
    return SynchronousFuture(_prepareRenderedDocument(args));
  }

  Future<void> renameCurrent(String newName) async {
    final trimmed = newName.trim();
    if (_boxLockedOut || trimmed.isEmpty) return;
    await vaultRepository.renameItem(
      boxId: boxId,
      itemId: _state.item.id,
      name: trimmed,
    );
    if (_disposed || _boxLockedOut) return;
    final updated = _state.item.copyWith(name: trimmed);
    final nextMode = detectMode(updated);
    if (nextMode != _state.mode) {
      final needsReload =
          _state.textContent == null ||
          _state.mode == FileViewerMode.csv ||
          nextMode == FileViewerMode.csv ||
          _state.mode == FileViewerMode.json ||
          nextMode == FileViewerMode.json ||
          nextMode == FileViewerMode.binaryFallback;
      if (needsReload) {
        _wipeBuffers();
        _state = _state.copyWith(
          item: updated,
          mode: nextMode,
          isLoading: true,
          showRaw: false,
          clearError: true,
        );
        _safeNotify();
        await _load();
        return;
      }
      final prepared = await _computePreparedDocument(
        nextMode,
        _state.textContent!,
      );
      if (_disposed || _boxLockedOut) {
        if (prepared.sanitizedSvgBytes != null) {
          PqCrypto.zeroize(prepared.sanitizedSvgBytes!);
        }
        return;
      }
      final prevSvg = _state.sanitizedSvgBytes;
      if (prevSvg != null) PqCrypto.zeroize(prevSvg);
      _state = _state.copyWith(
        item: updated,
        mode: nextMode,
        showRaw: false,
        renderedHtml: prepared.renderedHtml,
        clearRenderedHtml: prepared.renderedHtml == null,
        sanitizedSvgBytes: prepared.sanitizedSvgBytes,
        clearSanitizedSvgBytes: prepared.sanitizedSvgBytes == null,
      );
    } else {
      _state = _state.copyWith(item: updated, mode: nextMode);
    }
    _safeNotify();
  }

  Future<void> deleteCurrent() async {
    if (_boxLockedOut) return;
    await vaultRepository.deleteItems(boxId: boxId, itemIds: [_state.item.id]);
  }

  void _wipeBuffers() {
    final bytes = _state.rawBytes;
    if (bytes != null) {
      PqCrypto.zeroize(bytes);
    }
    final svgBytes = _state.sanitizedSvgBytes;
    if (svgBytes != null) {
      PqCrypto.zeroize(svgBytes);
    }
    _state = _state.copyWith(
      clearBytes: true,
      clearText: true,
      clearRenderedHtml: true,
      clearSanitizedSvgBytes: true,
      csvRows: const [],
      matchOffsets: const [],
    );
  }

  void _onVaultChanged() {
    if (_disposed) return;
    if (vaultRepository.findBox(boxId)?.isUnlocked != true) {
      _boxLockedOut = true;
      _wipeBuffers();
      _safeNotify();
    }
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    vaultRepository.removeListener(_onVaultChanged);
    _wipeBuffers();
    super.dispose();
  }
}
