import '../../../../app/error_formatter.dart';

import 'package:flutter/foundation.dart';

import '../../../../domain/repositories/vault_repository.dart';
import '../../../../core/models/vault_models.dart';

@immutable
class UnlockBoxState {
  const UnlockBoxState({
    this.isUnlocking = false,
    this.enableBiometricOnUnlock = false,
    this.errorMessage,
  });

  final bool isUnlocking;
  final bool enableBiometricOnUnlock;
  final String? errorMessage;

  UnlockBoxState copyWith({
    bool? isUnlocking,
    bool? enableBiometricOnUnlock,
    String? errorMessage,
    bool clearError = false,
  }) {
    return UnlockBoxState(
      isUnlocking: isUnlocking ?? this.isUnlocking,
      enableBiometricOnUnlock:
          enableBiometricOnUnlock ?? this.enableBiometricOnUnlock,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// ViewModel for unlocking an encrypted `.tamalock` v2 vault via Password or
/// Hybrid ML-KEM-1024 + X25519 Biometrics.
class UnlockBoxViewModel extends ChangeNotifier {
  UnlockBoxViewModel({required this.vaultRepository, required this.box});

  final VaultRepository vaultRepository;
  final BoxSummary box;
  UnlockBoxState _state = const UnlockBoxState();
  bool _disposed = false;

  UnlockBoxState get state => _state;
  BiometryKind get biometry => vaultRepository.capabilities.biometryKind;
  bool get hasBiometricHardware => biometry.isAvailable;
  bool get canUnlockWithBiometric =>
      box.unlockPolicy.usesBiometric && hasBiometricHardware;
  bool get canEnrollBiometricOnUnlock =>
      !box.unlockPolicy.usesBiometric && hasBiometricHardware;

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  void toggleEnrollBiometric() {
    if (!canEnrollBiometricOnUnlock || _state.isUnlocking) return;
    _state = _state.copyWith(
      enableBiometricOnUnlock: !_state.enableBiometricOnUnlock,
    );
    _safeNotify();
  }

  Future<BoxSummary?> unlockWithPassword(String password) async {
    if (password.isEmpty || _state.isUnlocking) return null;
    _state = _state.copyWith(isUnlocking: true, clearError: true);
    _safeNotify();
    try {
      var unlocked = await vaultRepository.unlockBox(
        boxId: box.id,
        password: password,
        useBiometric: false,
      );
      if (_disposed) return unlocked;
      if (_state.enableBiometricOnUnlock && canEnrollBiometricOnUnlock) {
        try {
          unlocked = await vaultRepository.setBiometricEnabled(
            boxId: box.id,
            enabled: true,
          );
        } catch (_) {
          // Box is already unlocked; do not trap the unlock sheet if biometric
          // enrollment fails or is cancelled.
        }
      }
      return unlocked;
    } catch (e) {
      if (_disposed) return null;
      _state = _state.copyWith(
        isUnlocking: false,
        errorMessage: VaultErrorFormatter.format(e),
      );
      _safeNotify();
      return null;
    }
  }

  Future<BoxSummary?> unlockWithBiometric() async {
    if (!canUnlockWithBiometric || _state.isUnlocking) return null;
    _state = _state.copyWith(isUnlocking: true, clearError: true);
    _safeNotify();
    try {
      return await vaultRepository.unlockBox(boxId: box.id, useBiometric: true);
    } catch (e) {
      if (_disposed) return null;
      _state = _state.copyWith(
        isUnlocking: false,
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
