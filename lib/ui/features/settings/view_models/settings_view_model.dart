import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/preferences_repository.dart';
import '../../../../data/repositories/vault_repository.dart';
import '../../../../domain/models/app_preferences.dart';
import '../../../../domain/models/vault_models.dart';

/// Approved Option A Settings categories (cleanly ready for Phase 4's
/// `Translation & Subtitles` category in 2-pane Tabletop / Book-Pose split).
enum SettingsCategory {
  general('General'),
  security('Security'),
  about('About');

  const SettingsCategory(this.label);
  final String label;
}

/// ViewModel for App Settings bridging [PreferencesRepository] and
/// [VaultRepository.capabilities] cleanly into lean Views.
class SettingsViewModel extends ChangeNotifier {
  SettingsViewModel({
    required this.preferencesRepository,
    required this.vaultRepository,
  }) {
    preferencesRepository.addListener(notifyListeners);
    vaultRepository.addListener(notifyListeners);
  }

  final PreferencesRepository preferencesRepository;
  final VaultRepository vaultRepository;

  SettingsCategory _selectedCategory = SettingsCategory.general;

  SettingsCategory get selectedCategory => _selectedCategory;
  AppPreferences get preferences => preferencesRepository.preferences;
  VaultCapabilities get capabilities => vaultRepository.capabilities;

  void selectCategory(SettingsCategory category) {
    if (_selectedCategory == category) return;
    _selectedCategory = category;
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) =>
      preferencesRepository.setThemeMode(mode);

  Future<void> setGlassOpticalProfile(GlassOpticalProfile profile) =>
      preferencesRepository.setGlassOpticalProfile(profile);

  Future<void> setAutoLockOnBackground(bool enabled) =>
      preferencesRepository.setAutoLockOnBackground(enabled);

  Future<void> setLockOnFold(bool enabled) =>
      preferencesRepository.setLockOnFold(enabled);

  Future<void> setBlockScreenCapture(bool enabled) =>
      preferencesRepository.setBlockScreenCapture(enabled);

  Future<void> setDeleteOriginalsByDefault(bool enabled) =>
      preferencesRepository.setDeleteOriginalsByDefault(enabled);

  Future<void> setShowMediaInfoOnLockScreen(bool enabled) =>
      preferencesRepository.setShowMediaInfoOnLockScreen(enabled);

  Future<void> pickSyncedFolder() async {
    final picked = await vaultRepository.pickAndConfigureSyncedFolder();
    if (picked != null && picked.isNotEmpty) {
      await preferencesRepository.setSyncedFolderPath(picked);
    }
  }

  Future<void> clearSyncedFolder() async {
    await vaultRepository.setSyncedFolderPath(null);
    await preferencesRepository.setSyncedFolderPath(null);
  }

  @override
  void dispose() {
    preferencesRepository.removeListener(notifyListeners);
    vaultRepository.removeListener(notifyListeners);
    super.dispose();
  }
}
