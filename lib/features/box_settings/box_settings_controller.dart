import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../app/error_formatter.dart';
import '../../app/i18n/strings.g.dart';
import '../../core/models/vault_models.dart';
import '../vault/box_catalog_controller.dart';
import 'box_settings_model.dart';

part 'box_settings_controller.g.dart';

/// Riverpod controller for per-box General & Security settings (rename, storage
/// location, bundle size, instant password rotation, PQ biometric toggle,
/// export, delete).
@riverpod
class BoxSettingsController extends _$BoxSettingsController {
  bool _deletingSelf = false;

  @override
  BoxSettingsState build(String boxId) {
    _deletingSelf = false;
    final initialBox = ref.read(
      boxCatalogControllerProvider.select((s) => s.findBox(boxId)),
    );
    ref.listen<BoxSummary?>(boxSummaryProvider(boxId), (prev, next) {
      if (next == null) {
        if (!_deletingSelf && !state.boxDeleted) {
          state = state.copyWith(boxDeleted: true);
        }
        return;
      }
      if (next != state.box) {
        state = state.copyWith(box: next);
      }
    });
    Future.microtask(_loadBundleSize);
    return BoxSettingsState(box: initialBox);
  }

  Future<void> _loadBundleSize() async {
    if (!ref.mounted) return;
    try {
      final bytes = await ref
          .read(boxCatalogControllerProvider.notifier)
          .boxSizeBytes(boxId);
      if (!ref.mounted) return;
      state = state.copyWith(sizeBytes: bytes);
    } catch (_) {}
  }

  Future<bool> renameBox(String newName) async {
    final current = state.box ?? ref.read(boxSummaryProvider(boxId));
    final trimmed = newName.trim();
    if (current == null || trimmed.isEmpty || trimmed == current.name) {
      return false;
    }
    return _runBusy(() async {
      final updated = await ref
          .read(boxCatalogControllerProvider.notifier)
          .renameBox(boxId: boxId, name: trimmed);
      if (!ref.mounted) return;
      state = state.copyWith(box: updated);
    });
  }

  Future<bool> setStorageMode(StorageMode mode) async {
    final current = state.box ?? ref.read(boxSummaryProvider(boxId));
    if (current == null || mode == current.storageMode) return false;
    return _runBusy(() async {
      final updated = await ref
          .read(boxCatalogControllerProvider.notifier)
          .setBoxStorageMode(boxId: boxId, storageMode: mode);
      if (!ref.mounted) return;
      state = state.copyWith(box: updated);
    });
  }

  Future<bool> setBiometricEnabled(bool enabled) async {
    return _runBusy(() async {
      final updated = await ref
          .read(boxCatalogControllerProvider.notifier)
          .setBiometricEnabled(boxId: boxId, enabled: enabled);
      if (!ref.mounted) return;
      state = state.copyWith(box: updated);
    });
  }

  Future<String?> changePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    if (currentPassword.isEmpty) return t.boxSettings.enterCurrentPassword;
    if (newPassword.length < 6) {
      return t.boxSettings.newPasswordTooShort;
    }
    if (newPassword != confirmPassword) {
      return t.boxSettings.passwordsDoNotMatch;
    }

    try {
      await ref
          .read(boxCatalogControllerProvider.notifier)
          .changePassword(
            boxId: boxId,
            currentPassword: currentPassword,
            newPassword: newPassword,
          );
      return null;
    } catch (e) {
      return VaultErrorFormatter.format(e);
    }
  }

  Future<bool> exportBox() async {
    final name = state.box?.name ?? ref.read(boxSummaryProvider(boxId))?.name;
    if (name == null) return false;
    return _runBusy(() async {
      await ref
          .read(boxCatalogControllerProvider.notifier)
          .exportBoxArchive(boxId: boxId, boxName: name);
    });
  }

  Future<bool> deleteBox() async {
    _deletingSelf = true;
    try {
      return await _runBusy(() async {
        await ref.read(boxCatalogControllerProvider.notifier).deleteBox(boxId);
      });
    } finally {
      _deletingSelf = false;
    }
  }

  Future<bool> _runBusy(Future<void> Function() action) async {
    if (state.isBusy || !ref.mounted) return false;
    state = state.copyWith(isBusy: true, errorMessage: null);
    try {
      await action();
      if (!ref.mounted) return true;
      state = state.copyWith(isBusy: false);
      return true;
    } catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(
        isBusy: false,
        errorMessage: VaultErrorFormatter.format(e),
      );
      return false;
    }
  }
}
