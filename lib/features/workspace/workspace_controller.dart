import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/models/vault_models.dart';
import '../vault/box_catalog_controller.dart';
import 'workspace_model.dart';

part 'workspace_controller.g.dart';

/// App-scoped Riverpod controller for the adaptive root Workspace shell
/// (managing active box selection, sidebar collapse, embedded Settings
/// destination, and lock/import box lifecycle commands).
@Riverpod(keepAlive: true)
class WorkspaceController extends _$WorkspaceController {
  @override
  WorkspaceState build() {
    ref.listen<List<BoxSummary>>(
      boxCatalogControllerProvider.select((s) => s.boxes),
      (_, boxes) => _reconcileSelectedBox(boxes),
    );
    final initialBoxes = ref.read(boxCatalogControllerProvider).boxes;
    return WorkspaceState(
      selectedBoxId: _pickSelectedBoxId(initialBoxes, null),
    );
  }

  static String? _pickSelectedBoxId(List<BoxSummary> boxes, String? current) {
    if (current != null && boxes.any((b) => b.id == current)) {
      return current;
    }
    for (final b in boxes) {
      if (b.isUnlocked) return b.id;
    }
    return boxes.firstOrNull?.id;
  }

  void _reconcileSelectedBox(List<BoxSummary> boxes) {
    final nextSelected = _pickSelectedBoxId(boxes, state.selectedBoxId);
    if (nextSelected != state.selectedBoxId) {
      state = state.copyWith(selectedBoxId: nextSelected);
    }
  }

  void selectBox(String boxId) {
    state = state.copyWith(
      selectedBoxId: boxId,
      destination: WorkspaceDestination.box,
    );
  }

  void openEmbeddedSettings() {
    state = state.copyWith(destination: WorkspaceDestination.settings);
  }

  void closeEmbeddedSettings() {
    state = state.copyWith(destination: WorkspaceDestination.box);
  }

  void toggleSidebar() {
    state = state.copyWith(sidebarCollapsed: !state.sidebarCollapsed);
  }

  Future<void> lockBox(String boxId) =>
      ref.read(boxCatalogControllerProvider.notifier).lockBox(boxId);

  Future<void> lockAllBoxes() =>
      ref.read(boxCatalogControllerProvider.notifier).lockAllBoxes();

  Future<BoxSummary?> importExistingBox() async {
    final imported = await ref
        .read(boxCatalogControllerProvider.notifier)
        .importBoxArchive();
    if (imported != null && ref.mounted) {
      selectBox(imported.id);
    }
    return imported;
  }
}
