import 'package:flutter/foundation.dart';

import '../../../../data/repositories/vault_repository.dart';
import '../../../../domain/models/vault_models.dart';

@immutable
class CreateBoxState {
  const CreateBoxState({
    required this.storageMode,
    required this.enableBiometric,
    this.isSubmitting = false,
    this.errorMessage,
  });

  final StorageMode storageMode;
  final bool enableBiometric;
  final bool isSubmitting;
  final String? errorMessage;

  CreateBoxState copyWith({
    StorageMode? storageMode,
    bool? enableBiometric,
    bool? isSubmitting,
    String? errorMessage,
    bool clearError = false,
  }) {
    return CreateBoxState(
      storageMode: storageMode ?? this.storageMode,
      enableBiometric: enableBiometric ?? this.enableBiometric,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// ViewModel for creating a new Post-Quantum v2 `.tamalock` vault.
class CreateBoxViewModel extends ChangeNotifier {
  CreateBoxViewModel({required this.vaultRepository})
    : _state = CreateBoxState(
        storageMode: vaultRepository.capabilities.hasSyncedStorage
            ? vaultRepository.capabilities.syncStorageMode
            : StorageMode.local,
        enableBiometric: vaultRepository.capabilities.biometryKind.isAvailable,
      );

  final VaultRepository vaultRepository;
  CreateBoxState _state;
  bool _disposed = false;

  CreateBoxState get state => _state;
  VaultCapabilities get capabilities => vaultRepository.capabilities;
  BiometryKind get biometry => vaultRepository.capabilities.biometryKind;
  bool get isICloudAvailable => vaultRepository.capabilities.isICloudAvailable;
  bool get hasSyncedStorage => vaultRepository.capabilities.hasSyncedStorage;
  StorageMode get syncStorageMode => vaultRepository.capabilities.syncStorageMode;
  String get syncStorageLabel => vaultRepository.capabilities.syncStorageLabel;

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  void setStorageMode(StorageMode mode) {
    if (_state.storageMode == mode) return;
    _state = _state.copyWith(storageMode: mode, clearError: true);
    _safeNotify();
  }

  void toggleBiometric() {
    if (!biometry.isAvailable) return;
    _state = _state.copyWith(enableBiometric: !_state.enableBiometric);
    _safeNotify();
  }

  Future<BoxSummary?> submit({
    required String name,
    required String password,
  }) async {
    if (_state.isSubmitting) return null;
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      _state = _state.copyWith(errorMessage: 'Enter a box name');
      _safeNotify();
      return null;
    }
    if (password.length < 6) {
      _state = _state.copyWith(
        errorMessage: 'Password must be at least 6 characters',
      );
      _safeNotify();
      return null;
    }

    _state = _state.copyWith(isSubmitting: true, clearError: true);
    _safeNotify();
    try {
      final policy = (_state.enableBiometric && biometry.isAvailable)
          ? UnlockPolicy.biometricOrPassword
          : UnlockPolicy.passwordOnly;
      return await vaultRepository.createBox(
        name: trimmed,
        unlockPolicy: policy,
        storageMode: _state.storageMode,
        password: password,
      );
    } catch (e) {
      if (_disposed) return null;
      _state = _state.copyWith(
        isSubmitting: false,
        errorMessage: VaultErrorFormatter.format(e),
      );
      _safeNotify();
      return null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
