import 'package:dart_mappable/dart_mappable.dart';
import 'package:flutter/foundation.dart';

import '../../app/i18n/strings.g.dart';
import '../../core/models/vault_models.dart';

part 'file_viewer_model.mapper.dart';

/// Value-equality family argument for [FileViewerController].
@immutable
final class FileViewerArgs {
  const FileViewerArgs({required this.boxId, required this.item});

  final String boxId;
  final VaultItem item;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FileViewerArgs &&
          other.boxId == boxId &&
          other.item.id == item.id;

  @override
  int get hashCode => Object.hash(boxId, item.id);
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

  String localizedLabel(Translations t) => switch (this) {
    SvgBackdropStyle.dark => t.fileViewer.backdrop.dark,
    SvgBackdropStyle.light => t.fileViewer.backdrop.light,
    SvgBackdropStyle.checkerboard => t.fileViewer.backdrop.grid,
  };
}

@MappableClass(
  generateMethods:
      GenerateMethods.copy | GenerateMethods.equals | GenerateMethods.stringify,
)
class FileViewerState with FileViewerStateMappable {
  const FileViewerState({
    required this.item,
    required this.mode,
    this.isLoading = true,
    this.showRaw = false,
    this.wordWrap = true,
    this.svgBackdrop = SvgBackdropStyle.checkerboard,
    this.textContent,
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

  bool get supportsFind =>
      showRaw ||
      mode == FileViewerMode.plainText ||
      mode == FileViewerMode.json ||
      (mode == FileViewerMode.csv && csvRows.isEmpty);
}
