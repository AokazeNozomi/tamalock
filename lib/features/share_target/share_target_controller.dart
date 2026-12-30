import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../shared/error_formatter.dart';
import '../../core/models/vault_models.dart';
import '../vault/box_catalog_controller.dart';
import '../vault/vault_items_service.dart';
import '../work/work_controller.dart';
import '../work/work_model.dart';
import 'share_target_model.dart';

part 'share_target_controller.g.dart';

/// Riverpod controller managing the **Save to Tamalock** Share Target flow:
/// box selection, inline unlock (password / biometric), nested destination
/// folder browsing & creation, and sequential streaming encrypted import with
/// partial-failure refresh flushing.
@riverpod
class ShareTargetController extends _$ShareTargetController {
  @override
  ShareTargetState build(ShareTargetArgs args) {
    final boxes = ref.read(vaultBoxesProvider);
    final initialBoxId =
        args.initialBoxId ??
        const ShareTargetState().resolveSelectedBox(boxes)?.id;
    ref.listen<List<BoxSummary>>(vaultBoxesProvider, (prev, next) {
      final box = state.resolveSelectedBox(next);
      if (box == null || !box.isUnlocked) {
        _resetFolderSelection();
      }
    });
    Future.microtask(loadFolderTree);
    return ShareTargetState(selectedBoxId: initialBoxId);
  }

  BoxSummary? get _selectedBox =>
      state.resolveSelectedBox(ref.read(vaultBoxesProvider));

  void _resetFolderSelection() {
    if (state.folderTree.isEmpty &&
        state.selectedFolderId == null &&
        state.selectedFolderName == null &&
        !state.folderPickerOpen) {
      return;
    }
    state = state.copyWith(
      folderTree: const [],
      selectedFolderId: null,
      selectedFolderName: null,
      folderPickerOpen: false,
    );
  }

  void selectBox(String boxId) {
    state = state.copyWith(
      selectedBoxId: boxId,
      selectedFolderId: null,
      selectedFolderName: null,
      folderTree: const [],
      folderPickerOpen: false,
      error: null,
    );
    unawaited(loadFolderTree());
  }

  void toggleFolderPicker() {
    state = state.copyWith(folderPickerOpen: !state.folderPickerOpen);
  }

  void selectFolder(String? folderId) {
    state = state.copyWith(
      selectedFolderId: folderId,
      selectedFolderName: _findFolderName(state.folderTree, folderId),
      folderPickerOpen: false,
    );
  }

  Future<void> loadFolderTree() async {
    if (!ref.mounted) return;
    final box = _selectedBox;
    if (box == null || !box.isUnlocked) {
      _resetFolderSelection();
      return;
    }
    final boxId = box.id;
    try {
      final tree = await ref
          .read(vaultItemsServiceProvider)
          .listFolderTree(boxId);
      if (!ref.mounted) return;
      final current = _selectedBox;
      if (current == null || current.id != boxId || !current.isUnlocked) {
        return;
      }
      state = state.copyWith(folderTree: tree);
    } catch (_) {
      if (!ref.mounted) return;
      _resetFolderSelection();
    }
  }

  Future<bool> unlockWithPassword(String password) async {
    final box = _selectedBox;
    if (box == null || state.isUnlocking || password.isEmpty) return false;
    state = state.copyWith(isUnlocking: true, error: null);
    try {
      await ref
          .read(boxCatalogControllerProvider.notifier)
          .unlockBox(boxId: box.id, password: password);
      if (!ref.mounted) return true;
      state = state.copyWith(isUnlocking: false);
      await loadFolderTree();
      return true;
    } catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(
        isUnlocking: false,
        error: VaultErrorFormatter.format(e),
      );
      return false;
    }
  }

  Future<bool> unlockWithBiometric() async {
    final box = _selectedBox;
    if (box == null || state.isUnlocking) return false;
    state = state.copyWith(isUnlocking: true, error: null);
    try {
      await ref
          .read(boxCatalogControllerProvider.notifier)
          .unlockBox(boxId: box.id, useBiometric: true);
      if (!ref.mounted) return true;
      state = state.copyWith(isUnlocking: false);
      await loadFolderTree();
      return true;
    } catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(
        isUnlocking: false,
        error: VaultErrorFormatter.format(e),
      );
      return false;
    }
  }

  Future<void> createFolder(String name) async {
    final box = _selectedBox;
    final trimmed = name.trim();
    if (box == null ||
        trimmed.isEmpty ||
        !ref.read(isBoxUnlockedProvider(box.id))) {
      return;
    }
    final boxId = box.id;
    try {
      final created = await ref
          .read(vaultItemsServiceProvider)
          .createFolder(
            boxId: boxId,
            name: trimmed,
            parentFolderId: state.selectedFolderId,
          );
      if (!ref.mounted) return;
      await loadFolderTree();
      if (!ref.mounted) return;
      final current = _selectedBox;
      if (current == null || current.id != boxId || !current.isUnlocked) {
        return;
      }
      state = state.copyWith(
        selectedFolderId: created.id,
        selectedFolderName: created.name,
      );
    } catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(error: VaultErrorFormatter.format(e));
    }
  }

  Future<bool> saveItems(
    List<StagedImportFile> files, {
    void Function(String runId)? onEnqueued,
  }) async {
    final box = _selectedBox;
    if (box == null || !box.isUnlocked || state.isSaving) return false;
    final boxId = box.id;
    final parentFolderId = state.selectedFolderId;

    state = state.copyWith(isSaving: true, savedCount: 0, error: null);
    final handle = ref
        .read(workControllerProvider.notifier)
        .saveSharedItems(
          boxId: boxId,
          files: files,
          parentFolderId: parentFolderId,
        );
    onEnqueued?.call(handle.runId);
    var cancelled = false;
    final sub = handle.updates.listen((event) {
      switch (event) {
        case WorkProgressUpdate<ImportResult>(:final completed):
          if (ref.mounted) {
            state = state.copyWith(savedCount: completed);
          }
        case WorkCancelled<ImportResult>():
          cancelled = true;
        case WorkQueued<ImportResult>():
        case WorkSucceeded<ImportResult>():
        case WorkFailed<ImportResult>():
          break;
      }
    });
    try {
      await handle.result;
      return !cancelled;
    } catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(error: VaultErrorFormatter.format(e));
      return false;
    } finally {
      await sub.cancel();
      if (ref.mounted) {
        state = state.copyWith(isSaving: false);
      }
    }
  }

  String? _findFolderName(List<VaultFolderNode> nodes, String? id) {
    if (id == null) return null;
    for (final n in nodes) {
      if (n.id == id) return n.name;
      final nested = _findFolderName(n.children, id);
      if (nested != null) return nested;
    }
    return null;
  }
}
