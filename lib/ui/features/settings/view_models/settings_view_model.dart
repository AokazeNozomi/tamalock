import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/preferences_repository.dart';
import '../../../../domain/repositories/vault_repository.dart';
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
  }) : _lastCapabilities = vaultRepository.capabilities {
    preferencesRepository.addListener(notifyListeners);
    vaultRepository.addListener(_onVaultChanged);
  }

  final PreferencesRepository preferencesRepository;
  final VaultRepository vaultRepository;

  VaultCapabilities _lastCapabilities;
  SettingsCategory _selectedCategory = SettingsCategory.general;
  bool _disposed = false;

  SettingsCategory get selectedCategory => _selectedCategory;
  AppPreferences get preferences => preferencesRepository.preferences;
  VaultCapabilities get capabilities => vaultRepository.capabilities;

  static bool _capabilitiesEqual(VaultCapabilities a, VaultCapabilities b) =>
      a.biometryKind == b.biometryKind &&
      a.isICloudAvailable == b.isICloudAvailable &&
      a.cloudSyncKind == b.cloudSyncKind &&
      a.syncedFolderPath == b.syncedFolderPath &&
      a.supportsSyncedFolderConfig == b.supportsSyncedFolderConfig &&
      a.supportsPhotoLibrary == b.supportsPhotoLibrary &&
      a.supportsCamera == b.supportsCamera &&
      a.supportsDeletePhotoOriginals == b.supportsDeletePhotoOriginals &&
      a.supportsFoldPostures == b.supportsFoldPostures &&
      a.supportsScreenCaptureBlock == b.supportsScreenCaptureBlock &&
      a.supportsVisionOverlay == b.supportsVisionOverlay &&
      a.supportsNativePageLift == b.supportsNativePageLift;

  void _onVaultChanged() {
    if (_disposed) return;
    final current = vaultRepository.capabilities;
    if (!_capabilitiesEqual(_lastCapabilities, current)) {
      _lastCapabilities = current;
      notifyListeners();
    }
  }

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
    try {
      final picked = await vaultRepository.pickAndConfigureSyncedFolder();
      if (picked != null && picked.isNotEmpty) {
        await preferencesRepository.setSyncedFolderPath(picked);
      }
    } catch (_) {
      // Ignore cancelled or failed folder picker operations gracefully.
    }
  }

  Future<void> clearSyncedFolder() async {
    try {
      await vaultRepository.setSyncedFolderPath(null);
      await preferencesRepository.setSyncedFolderPath(null);
    } catch (_) {
      // Ignore transient errors while clearing synced folder preference.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    preferencesRepository.removeListener(notifyListeners);
    vaultRepository.removeListener(_onVaultChanged);
    super.dispose();
  }
}
