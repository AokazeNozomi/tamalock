import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../app/error_formatter.dart';
import '../../app/i18n/strings.g.dart';
import '../../core/models/vault_models.dart';
import '../vault/box_catalog_controller.dart';
import 'create_box_model.dart';

part 'create_box_controller.g.dart';

/// Riverpod controller for creating a new Post-Quantum v2 `.tamalock` vault.
@riverpod
class CreateBoxController extends _$CreateBoxController {
  @override
  CreateBoxState build() {
    final caps = ref.read(vaultCapabilitiesProvider);
    return CreateBoxState(
      storageMode: caps.hasSyncedStorage
          ? caps.syncStorageMode
          : StorageMode.local,
      enableBiometric: caps.biometryKind.isAvailable,
    );
  }

  void setStorageMode(StorageMode mode) {
    if (state.storageMode == mode) return;
    state = state.copyWith(storageMode: mode, errorMessage: null);
  }

  void toggleBiometric() {
    if (!ref.read(vaultCapabilitiesProvider).biometryKind.isAvailable) return;
    state = state.copyWith(enableBiometric: !state.enableBiometric);
  }

  Future<BoxSummary?> submit({
    required String name,
    required String password,
  }) async {
    if (state.isSubmitting) return null;
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      state = state.copyWith(errorMessage: t.boxAuth.enterBoxName);
      return null;
    }
    if (password.length < 6) {
      state = state.copyWith(errorMessage: t.boxAuth.passwordTooShort);
      return null;
    }

    final biometryAvailable = ref
        .read(vaultCapabilitiesProvider)
        .biometryKind
        .isAvailable;
    final storageMode = state.storageMode;
    final policy = (state.enableBiometric && biometryAvailable)
        ? UnlockPolicy.biometricOrPassword
        : UnlockPolicy.passwordOnly;

    state = state.copyWith(isSubmitting: true, errorMessage: null);
    try {
      final created = await ref
          .read(boxCatalogControllerProvider.notifier)
          .createBox(
            name: trimmed,
            unlockPolicy: policy,
            storageMode: storageMode,
            password: password,
          );
      if (ref.mounted) {
        state = state.copyWith(isSubmitting: false);
      }
      return created;
    } catch (e) {
      if (!ref.mounted) return null;
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: VaultErrorFormatter.format(e),
      );
      return null;
    }
  }
}
