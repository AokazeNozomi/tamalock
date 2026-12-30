import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../shared/error_formatter.dart';
import '../../core/models/vault_models.dart';
import '../vault/box_catalog_controller.dart';
import 'unlock_box_model.dart';

part 'unlock_box_controller.g.dart';

/// Riverpod controller for unlocking an encrypted `.tamalock` v2 vault via
/// Password or Hybrid ML-KEM-1024 + X25519 Biometrics.
@riverpod
class UnlockBoxController extends _$UnlockBoxController {
  @override
  UnlockBoxState build(String boxId) => const UnlockBoxState();

  bool get _hasBiometricHardware =>
      ref.read(vaultCapabilitiesProvider).biometryKind.isAvailable;

  BoxSummary? get _box => ref.read(boxSummaryProvider(boxId));

  bool get canUnlockWithBiometric =>
      (_box?.unlockPolicy.usesBiometric ?? false) && _hasBiometricHardware;

  bool get canEnrollBiometricOnUnlock =>
      _box != null &&
      !_box!.unlockPolicy.usesBiometric &&
      _hasBiometricHardware;

  void toggleEnrollBiometric() {
    if (!canEnrollBiometricOnUnlock || state.isUnlocking) return;
    state = state.copyWith(
      enableBiometricOnUnlock: !state.enableBiometricOnUnlock,
    );
  }

  Future<BoxSummary?> unlockWithPassword(String password) async {
    if (password.isEmpty || state.isUnlocking) return null;
    final catalog = ref.read(boxCatalogControllerProvider.notifier);
    final shouldEnrollBiometric =
        state.enableBiometricOnUnlock && canEnrollBiometricOnUnlock;

    state = state.copyWith(isUnlocking: true, errorMessage: null);
    try {
      var unlocked = await catalog.unlockBox(
        boxId: boxId,
        password: password,
        useBiometric: false,
      );
      if (!ref.mounted) return unlocked;
      if (shouldEnrollBiometric) {
        try {
          unlocked = await catalog.setBiometricEnabled(
            boxId: boxId,
            enabled: true,
          );
        } catch (_) {
          // Box is already unlocked; do not trap the unlock sheet if biometric
          // enrollment fails or is cancelled.
        }
      }
      if (ref.mounted) {
        state = state.copyWith(isUnlocking: false);
      }
      return unlocked;
    } catch (e) {
      if (!ref.mounted) return null;
      state = state.copyWith(
        isUnlocking: false,
        errorMessage: VaultErrorFormatter.format(e),
      );
      return null;
    }
  }

  Future<BoxSummary?> unlockWithBiometric() async {
    if (!canUnlockWithBiometric || state.isUnlocking) return null;
    state = state.copyWith(isUnlocking: true, errorMessage: null);
    try {
      final unlocked = await ref
          .read(boxCatalogControllerProvider.notifier)
          .unlockBox(boxId: boxId, useBiometric: true);
      if (ref.mounted) {
        state = state.copyWith(isUnlocking: false);
      }
      return unlocked;
    } catch (e) {
      if (!ref.mounted) return null;
      state = state.copyWith(
        isUnlocking: false,
        errorMessage: VaultErrorFormatter.format(e),
      );
      return null;
    }
  }
}
