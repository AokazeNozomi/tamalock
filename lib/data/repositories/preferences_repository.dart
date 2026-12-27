import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/models/app_preferences.dart';
import '../services/preferences_service.dart';

/// Single source of truth for non-sensitive app preferences (`ThemeMode`,
/// auto-lock flags, default import behavior, and app-wide manga grid density).
class PreferencesRepository extends ChangeNotifier {
  PreferencesRepository({required this.service});

  final PreferencesService service;
  AppPreferences _preferences = const AppPreferences();

  AppPreferences get preferences => _preferences;

  Future<void> load() async {
    final raw = await service.loadAll();
    if (raw.isEmpty) return;
    _preferences = AppPreferences.fromMap(raw);
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_preferences.themeMode == mode) return;
    _preferences = _preferences.copyWith(themeMode: mode);
    notifyListeners();
    await service.write(
      AppPreferences.keyThemeMode,
      AppPreferences.themeModeToWire(mode),
    );
  }

  Future<void> setGlassOpticalProfile(GlassOpticalProfile profile) async {
    if (_preferences.glassOpticalProfile == profile) return;
    _preferences = _preferences.copyWith(glassOpticalProfile: profile);
    notifyListeners();
    await service.write(
      AppPreferences.keyGlassOpticalProfile,
      AppPreferences.glassOpticalProfileToWire(profile),
    );
  }

  Future<void> setAutoLockOnBackground(bool enabled) async {
    if (_preferences.autoLockOnBackground == enabled) return;
    _preferences = _preferences.copyWith(autoLockOnBackground: enabled);
    notifyListeners();
    await service.write(AppPreferences.keyAutoLockOnBackground, enabled);
  }

  Future<void> setLockOnFold(bool enabled) async {
    if (_preferences.lockOnFold == enabled) return;
    _preferences = _preferences.copyWith(lockOnFold: enabled);
    notifyListeners();
    await service.write(AppPreferences.keyLockOnFold, enabled);
  }

  Future<void> setBlockScreenCapture(bool enabled) async {
    if (_preferences.blockScreenCapture == enabled) return;
    _preferences = _preferences.copyWith(blockScreenCapture: enabled);
    notifyListeners();
    await service.write(AppPreferences.keyBlockScreenCapture, enabled);
  }

  Future<void> setSyncedFolderPath(String? path) async {
    final normalized = (path != null && path.trim().isNotEmpty)
        ? path.trim()
        : null;
    if (_preferences.syncedFolderPath == normalized) return;
    _preferences = _preferences.copyWith(
      syncedFolderPath: normalized,
      clearSyncedFolderPath: normalized == null,
    );
    notifyListeners();
    await service.write(AppPreferences.keySyncedFolderPath, normalized);
  }

  Future<void> setDeleteOriginalsByDefault(bool enabled) async {
    if (_preferences.deleteOriginalsByDefault == enabled) return;
    _preferences = _preferences.copyWith(deleteOriginalsByDefault: enabled);
    notifyListeners();
    await service.write(AppPreferences.keyDeleteOriginals, enabled);
  }

  Future<void> setMangaPagesGridColumns(int columns) async {
    final clamped = columns.clamp(4, 8);
    if (_preferences.mangaPagesGridColumns == clamped) return;
    _preferences = _preferences.copyWith(mangaPagesGridColumns: clamped);
    notifyListeners();
    await service.write(AppPreferences.keyMangaGridColumns, clamped);
  }

  Future<void> setShowMediaInfoOnLockScreen(bool enabled) async {
    if (_preferences.showMediaInfoOnLockScreen == enabled) return;
    _preferences = _preferences.copyWith(showMediaInfoOnLockScreen: enabled);
    notifyListeners();
    await service.write(AppPreferences.keyShowMediaInfoOnLockScreen, enabled);
  }

  Future<void> setReaderDefaultsJson(String? json) async {
    if (_preferences.readerDefaultsJson == json) return;
    _preferences = _preferences.copyWith(
      readerDefaultsJson: json,
      clearReaderDefaultsJson: json == null,
    );
    notifyListeners();
    await service.write(AppPreferences.keyReaderDefaultsJson, json);
  }
}
