import '../../../../app/error_formatter.dart';

import 'package:flutter/foundation.dart';

import '../../../../domain/repositories/vault_repository.dart';
import '../../../../core/models/vault_models.dart';

@immutable
class BoxSettingsState {
  const BoxSettingsState({
    required this.box,
    this.sizeBytes,
    this.isBusy = false,
    this.boxDeleted = false,
    this.errorMessage,
  });

  final BoxSummary box;
  final int? sizeBytes;
  final bool isBusy;
  final bool boxDeleted;
  final String? errorMessage;

  BoxSettingsState copyWith({
    BoxSummary? box,
    int? sizeBytes,
    bool? isBusy,
    bool? boxDeleted,
    String? errorMessage,
    bool clearError = false,
  }) {
    return BoxSettingsState(
      box: box ?? this.box,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      isBusy: isBusy ?? this.isBusy,
      boxDeleted: boxDeleted ?? this.boxDeleted,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// ViewModel for per-box General & Security settings (rename, storage location,
/// bundle size, instant password rotation, PQ biometric toggle, export, delete).
class BoxSettingsViewModel extends ChangeNotifier {
  BoxSettingsViewModel({
    required this.vaultRepository,
    required BoxSummary initialBox,
  }) : _state = BoxSettingsState(box: initialBox) {
    vaultRepository.addListener(_syncFromRepo);
    _loadBundleSize();
  }

  final VaultRepository vaultRepository;
  BoxSettingsState _state;
  bool _disposed = false;

  BoxSettingsState get state => _state;
  VaultCapabilities get capabilities => vaultRepository.capabilities;

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  void _syncFromRepo() {
    if (_disposed) return;
    final latest = vaultRepository.findBox(_state.box.id);
    if (latest == null) {
      if (!_state.isBusy && !_state.boxDeleted) {
        _state = _state.copyWith(boxDeleted: true);
        _safeNotify();
      }
      return;
    }
    if (latest != _state.box) {
      _state = _state.copyWith(box: latest);
      _safeNotify();
    }
  }

  Future<void> _loadBundleSize() async {
    try {
      final bytes = await vaultRepository.boxSizeBytes(_state.box.id);
      if (_disposed) return;
      _state = _state.copyWith(sizeBytes: bytes);
      _safeNotify();
    } catch (_) {}
  }

  Future<bool> renameBox(String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty || trimmed == _state.box.name) return false;
    return _runBusy(() async {
      final updated = await vaultRepository.renameBox(
        boxId: _state.box.id,
        name: trimmed,
      );
      if (_disposed) return;
      _state = _state.copyWith(box: updated);
    });
  }

  Future<bool> setStorageMode(StorageMode mode) async {
    if (mode == _state.box.storageMode) return false;
    return _runBusy(() async {
      final updated = await vaultRepository.setBoxStorageMode(
        boxId: _state.box.id,
        storageMode: mode,
      );
      if (_disposed) return;
      _state = _state.copyWith(box: updated);
    });
  }

  Future<bool> setBiometricEnabled(bool enabled) async {
    return _runBusy(() async {
      final updated = await vaultRepository.setBiometricEnabled(
        boxId: _state.box.id,
        enabled: enabled,
      );
      if (_disposed) return;
      _state = _state.copyWith(box: updated);
    });
  }

  Future<String?> changePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    if (currentPassword.isEmpty) return 'Enter your current password.';
    if (newPassword.length < 6) {
      return 'New password must be at least 6 characters.';
    }
    if (newPassword != confirmPassword) return 'Passwords do not match.';

    try {
      await vaultRepository.changePassword(
        boxId: _state.box.id,
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
      return null;
    } catch (e) {
      return VaultErrorFormatter.format(e);
    }
  }

  Future<bool> exportBox() async {
    return _runBusy(() async {
      await vaultRepository.exportBoxArchive(
        boxId: _state.box.id,
        boxName: _state.box.name,
      );
    });
  }

  Future<bool> deleteBox() async {
    return _runBusy(() async {
      await vaultRepository.deleteBox(_state.box.id);
    });
  }

  Future<bool> _runBusy(Future<void> Function() action) async {
    if (_state.isBusy || _disposed) return false;
    _state = _state.copyWith(isBusy: true, clearError: true);
    _safeNotify();
    try {
      await action();
      if (_disposed) return true;
      _state = _state.copyWith(isBusy: false);
      _safeNotify();
      return true;
    } catch (e) {
      if (_disposed) return false;
      _state = _state.copyWith(
        isBusy: false,
        errorMessage: VaultErrorFormatter.format(e),
      );
      _safeNotify();
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    vaultRepository.removeListener(_syncFromRepo);
    super.dispose();
  }
}
