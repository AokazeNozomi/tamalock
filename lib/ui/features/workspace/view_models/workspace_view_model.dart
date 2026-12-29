import 'package:flutter/foundation.dart';

import '../../../../domain/repositories/vault_repository.dart';
import '../../../../core/models/vault_models.dart';
import '../../../../domain/use_cases/lock_vault_use_case.dart';

enum WorkspaceDestination { box, settings }

@immutable
class WorkspaceState {
  const WorkspaceState({
    this.boxes = const [],
    this.selectedBoxId,
    this.destination = WorkspaceDestination.box,
    this.sidebarCollapsed = false,
    this.isLoading = true,
    this.errorMessage,
  });

  final List<BoxSummary> boxes;
  final String? selectedBoxId;
  final WorkspaceDestination destination;
  final bool sidebarCollapsed;
  final bool isLoading;
  final String? errorMessage;

  BoxSummary? get selectedBox {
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

  int get unlockedCount => boxes.where((b) => b.isUnlocked).length;

  WorkspaceState copyWith({
    List<BoxSummary>? boxes,
    String? selectedBoxId,
    bool clearSelectedBox = false,
    WorkspaceDestination? destination,
    bool? sidebarCollapsed,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
  }) {
    return WorkspaceState(
      boxes: boxes ?? this.boxes,
      selectedBoxId: clearSelectedBox
          ? null
          : (selectedBoxId ?? this.selectedBoxId),
      destination: destination ?? this.destination,
      sidebarCollapsed: sidebarCollapsed ?? this.sidebarCollapsed,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// ViewModel for the adaptive root Workspace shell (managing active box
/// selection, sidebar collapse, embedded Settings destination, and lock/import
/// box lifecycle commands).
class WorkspaceViewModel extends ChangeNotifier {
  WorkspaceViewModel({
    required this.vaultRepository,
    required this.lockVaultUseCase,
  }) {
    vaultRepository.addListener(_syncFromRepo);
    _syncFromRepo();
  }

  final VaultRepository vaultRepository;
  final LockVaultUseCase lockVaultUseCase;

  WorkspaceState _state = const WorkspaceState();
  bool _disposed = false;

  WorkspaceState get state => _state;

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  void _syncFromRepo() {
    if (_disposed) return;
    final boxes = vaultRepository.boxes;
    var nextSelected = _state.selectedBoxId;
    if (nextSelected == null || !boxes.any((b) => b.id == nextSelected)) {
      nextSelected =
          boxes.where((b) => b.isUnlocked).firstOrNull?.id ??
          boxes.firstOrNull?.id;
    }
    _state = _state.copyWith(
      boxes: boxes,
      selectedBoxId: nextSelected,
      clearSelectedBox: nextSelected == null,
      isLoading: !vaultRepository.isInitialized,
      errorMessage: vaultRepository.lastError,
      clearError: vaultRepository.lastError == null,
    );
    _safeNotify();
  }

  void selectBox(String boxId) {
    _state = _state.copyWith(
      selectedBoxId: boxId,
      destination: WorkspaceDestination.box,
    );
    _safeNotify();
  }

  void openEmbeddedSettings() {
    _state = _state.copyWith(destination: WorkspaceDestination.settings);
    _safeNotify();
  }

  void toggleSidebar() {
    _state = _state.copyWith(sidebarCollapsed: !_state.sidebarCollapsed);
    _safeNotify();
  }

  Future<void> lockBox(String boxId) => lockVaultUseCase.lockBox(boxId);

  Future<void> lockAllBoxes() => lockVaultUseCase.lockAll();

  Future<BoxSummary?> importExistingBox() async {
    final imported = await vaultRepository.importBoxArchive();
    if (imported != null) selectBox(imported.id);
    return imported;
  }

  @override
  void dispose() {
    _disposed = true;
    vaultRepository.removeListener(_syncFromRepo);
    super.dispose();
  }
}
