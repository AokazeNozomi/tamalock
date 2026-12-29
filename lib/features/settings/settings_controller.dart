import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../vault/box_catalog_controller.dart';
import 'preferences_controller.dart';
import 'settings_model.dart';

part 'settings_controller.g.dart';

/// Riverpod controller for App Settings bridging [PreferencesController] and
/// [BoxCatalogController] synced-folder actions into lean Views.
@riverpod
class SettingsController extends _$SettingsController {
  @override
  SettingsState build() => const SettingsState();

  void selectCategory(SettingsCategory category) {
    if (state.selectedCategory == category) return;
    state = state.copyWith(selectedCategory: category);
  }

  Future<void> setThemeMode(ThemeMode mode) =>
      ref.read(preferencesControllerProvider.notifier).setThemeMode(mode);

  Future<void> setGlassOpticalProfile(GlassOpticalProfile profile) => ref
      .read(preferencesControllerProvider.notifier)
      .setGlassOpticalProfile(profile);

  Future<void> setAutoLockOnBackground(bool enabled) => ref
      .read(preferencesControllerProvider.notifier)
      .setAutoLockOnBackground(enabled);

  Future<void> setLockOnFold(bool enabled) =>
      ref.read(preferencesControllerProvider.notifier).setLockOnFold(enabled);

  Future<void> setBlockScreenCapture(bool enabled) => ref
      .read(preferencesControllerProvider.notifier)
      .setBlockScreenCapture(enabled);

  Future<void> setDeleteOriginalsByDefault(bool enabled) => ref
      .read(preferencesControllerProvider.notifier)
      .setDeleteOriginalsByDefault(enabled);

  Future<void> setShowMediaInfoOnLockScreen(bool enabled) => ref
      .read(preferencesControllerProvider.notifier)
      .setShowMediaInfoOnLockScreen(enabled);

  Future<void> pickSyncedFolder() async {
    try {
      final picked = await ref
          .read(boxCatalogControllerProvider.notifier)
          .pickAndConfigureSyncedFolder();
      if (!ref.mounted) return;
      if (picked != null && picked.isNotEmpty) {
        await ref
            .read(preferencesControllerProvider.notifier)
            .setSyncedFolderPath(picked);
      }
    } catch (_) {
      // Ignore cancelled or failed folder picker operations gracefully.
    }
  }

  Future<void> clearSyncedFolder() async {
    try {
      await ref
          .read(boxCatalogControllerProvider.notifier)
          .setSyncedFolderPath(null);
      if (!ref.mounted) return;
      await ref
          .read(preferencesControllerProvider.notifier)
          .setSyncedFolderPath(null);
    } catch (_) {
      // Ignore transient errors while clearing synced folder preference.
    }
  }
}
