import 'package:dart_mappable/dart_mappable.dart';
import 'package:flutter/foundation.dart';

import '../../app/i18n/strings.g.dart';
import '../../core/models/vault_models.dart';

part 'share_target_model.mapper.dart';

/// Immutable family key for `shareTargetControllerProvider` with value
/// equality over `(initialBoxId, filePaths)`.
@immutable
class ShareTargetArgs {
  const ShareTargetArgs({this.initialBoxId, required this.filePaths});

  final String? initialBoxId;
  final List<String> filePaths;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ShareTargetArgs ||
        other.initialBoxId != initialBoxId ||
        other.filePaths.length != filePaths.length) {
      return false;
    }
    for (var i = 0; i < filePaths.length; i++) {
      if (other.filePaths[i] != filePaths[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(initialBoxId, Object.hashAll(filePaths));
}

/// Reactive state for the **Save to Tamalock** Share Target sheet.
@MappableClass(
  generateMethods:
      GenerateMethods.copy | GenerateMethods.equals | GenerateMethods.stringify,
)
class ShareTargetState with ShareTargetStateMappable {
  const ShareTargetState({
    this.selectedBoxId,
    this.selectedFolderId,
    this.selectedFolderName,
    this.folderTree = const [],
    this.folderPickerOpen = false,
    this.isUnlocking = false,
    this.isSaving = false,
    this.savedCount = 0,
    this.error,
  });

  final String? selectedBoxId;
  final String? selectedFolderId;
  final String? selectedFolderName;
  final List<VaultFolderNode> folderTree;
  final bool folderPickerOpen;
  final bool isUnlocking;
  final bool isSaving;
  final int savedCount;
  final String? error;

  String get selectedFolderLabel =>
      selectedFolderName ?? t.shareTarget.rootFolder;

  BoxSummary? resolveSelectedBox(List<BoxSummary> boxes) {
    if (boxes.isEmpty) return null;
    if (selectedBoxId != null) {
      for (final b in boxes) {
        if (b.id == selectedBoxId) return b;
      }
    }
    for (final b in boxes) {
      if (b.isUnlocked) return b;
    }
    return boxes.first;
  }
}
