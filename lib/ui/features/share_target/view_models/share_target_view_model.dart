import '../../../../app/error_formatter.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../core/models/vault_models.dart';
import '../../../../domain/repositories/vault_repository.dart';

/// ViewModel managing the **Save to Tamalock** Share Target flow:
/// box selection, inline unlock (password / biometric), nested destination
/// folder browsing & creation, and sequential streaming encrypted import with
/// partial-failure refresh flushing.
class ShareTargetViewModel extends ChangeNotifier {
  ShareTargetViewModel({
    required this.vaultRepository,
    required this.files,
    String? initialBoxId,
  }) {
    _selectedBoxId = initialBoxId ?? selectedBox?.id;
    vaultRepository.addListener(_onVaultChanged);
    unawaited(loadFolderTree());
  }

  final VaultRepository vaultRepository;
  final List<StagedImportFile> files;

  String? _selectedBoxId;
  String? _selectedFolderId;
  String _selectedFolderLabel = 'Root';
  List<VaultFolderNode> _folderTree = const [];
  bool _folderPickerOpen = false;
  bool _isUnlocking = false;
  bool _isSaving = false;
  int _savedCount = 0;
  String? _error;
  bool _disposed = false;

  String? get selectedFolderId => _selectedFolderId;
  String get selectedFolderLabel => _selectedFolderLabel;
  List<VaultFolderNode> get folderTree => _folderTree;
  bool get folderPickerOpen => _folderPickerOpen;
  bool get isUnlocking => _isUnlocking;
  bool get isSaving => _isSaving;
  int get savedCount => _savedCount;
  String? get error => _error;

  BoxSummary? get selectedBox {
    final boxes = vaultRepository.boxes;
    if (boxes.isEmpty) return null;
    if (_selectedBoxId != null) {
      for (final b in boxes) {
        if (b.id == _selectedBoxId) return b;
      }
    }
    for (final b in boxes) {
      if (b.isUnlocked) return b;
    }
    return boxes.first;
  }

  void _onVaultChanged() {
    if (_disposed) return;
    final box = selectedBox;
    if (box == null || !box.isUnlocked) {
      _resetFolderSelection();
    }
    _safeNotify();
  }

  void _resetFolderSelection() {
    _folderTree = const [];
    _selectedFolderId = null;
    _selectedFolderLabel = 'Root';
    _folderPickerOpen = false;
  }

  void selectBox(String boxId) {
    _selectedBoxId = boxId;
    _selectedFolderId = null;
    _selectedFolderLabel = 'Root';
    _error = null;
    _safeNotify();
    unawaited(loadFolderTree());
  }

  void toggleFolderPicker() {
    _folderPickerOpen = !_folderPickerOpen;
    _safeNotify();
  }

  void selectFolder(String? folderId) {
    _selectedFolderId = folderId;
    _selectedFolderLabel = _findFolderName(_folderTree, folderId);
    _folderPickerOpen = false;
    _safeNotify();
  }

  Future<void> loadFolderTree() async {
    final box = selectedBox;
    if (box == null || !box.isUnlocked) {
      _resetFolderSelection();
      _safeNotify();
      return;
    }
    final boxId = box.id;
    try {
      final tree = await vaultRepository.listFolderTree(boxId);
      if (_disposed) return;
      final current = selectedBox;
      if (current == null || current.id != boxId || !current.isUnlocked) {
        return;
      }
      _folderTree = tree;
      _safeNotify();
    } catch (_) {
      if (_disposed) return;
      _resetFolderSelection();
      _safeNotify();
    }
  }

  Future<bool> unlockWithPassword(String password) async {
    final box = selectedBox;
    if (box == null || _isUnlocking || password.isEmpty) return false;
    _isUnlocking = true;
    _error = null;
    _safeNotify();
    try {
      await vaultRepository.unlockBox(boxId: box.id, password: password);
      if (_disposed) return true;
      _isUnlocking = false;
      _safeNotify();
      await loadFolderTree();
      return true;
    } catch (e) {
      if (_disposed) return false;
      _isUnlocking = false;
      _error = VaultErrorFormatter.format(e);
      _safeNotify();
      return false;
    }
  }

  Future<bool> unlockWithBiometric() async {
    final box = selectedBox;
    if (box == null || _isUnlocking) return false;
    _isUnlocking = true;
    _error = null;
    _safeNotify();
    try {
      await vaultRepository.unlockBox(boxId: box.id, useBiometric: true);
      if (_disposed) return true;
      _isUnlocking = false;
      _safeNotify();
      await loadFolderTree();
      return true;
    } catch (e) {
      if (_disposed) return false;
      _isUnlocking = false;
      _error = VaultErrorFormatter.format(e);
      _safeNotify();
      return false;
    }
  }

  Future<void> createFolder(String name) async {
    final box = selectedBox;
    final trimmed = name.trim();
    if (box == null ||
        trimmed.isEmpty ||
        vaultRepository.findBox(box.id)?.isUnlocked != true) {
      return;
    }
    try {
      final created = await vaultRepository.createFolder(
        boxId: box.id,
        name: trimmed,
        parentFolderId: _selectedFolderId,
      );
      if (_disposed) return;
      await loadFolderTree();
      if (_disposed || vaultRepository.findBox(box.id)?.isUnlocked != true) {
        return;
      }
      _selectedFolderId = created.id;
      _selectedFolderLabel = created.name;
      _safeNotify();
    } catch (e) {
      if (_disposed) return;
      _error = VaultErrorFormatter.format(e);
      _safeNotify();
    }
  }

  Future<bool> saveItems() async {
    final box = selectedBox;
    if (box == null || !box.isUnlocked || _isSaving) return false;
    _isSaving = true;
    _savedCount = 0;
    _error = null;
    _safeNotify();
    var importedAny = false;
    var refreshed = false;
    try {
      for (var i = 0; i < files.length; i++) {
        final outcome = await vaultRepository.importStagedFileDetailed(
          boxId: box.id,
          file: files[i],
          parentFolderId: _selectedFolderId,
          deferRefresh: true,
        );
        if (!outcome.isDuplicate) importedAny = true;
        if (_disposed) return false;
        _savedCount = i + 1;
        _safeNotify();
      }
      if (importedAny) {
        await vaultRepository.refreshBoxes();
        refreshed = true;
      }
      return true;
    } catch (e) {
      if (_disposed) return false;
      _error = VaultErrorFormatter.format(e);
      return false;
    } finally {
      _isSaving = false;
      if (!_disposed) _safeNotify();
      if (importedAny && !refreshed) {
        unawaited(vaultRepository.refreshBoxes().catchError((_) {}));
      }
    }
  }

  String _findFolderName(List<VaultFolderNode> nodes, String? id) {
    if (id == null) return 'Root';
    for (final n in nodes) {
      if (n.id == id) return n.name;
      final nested = _findFolderName(n.children, id);
      if (nested != 'Root') return nested;
    }
    return 'Root';
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    vaultRepository.removeListener(_onVaultChanged);
    super.dispose();
  }
}
