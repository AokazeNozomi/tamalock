import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/app_preferences.dart';
import '../../platform/preferences_store.dart';
import '../../theme/app_theme.dart';

/// Single source of truth for non-sensitive app preferences (`ThemeMode`,
/// auto-lock flags, default import behavior, and app-wide manga grid density).
class PreferencesRepository extends ChangeNotifier {
  PreferencesRepository({required this.store});

  final PreferencesStore store;
  AppPreferences _preferences = const AppPreferences();

  AppPreferences get preferences => _preferences;

  Future<void> load() async {
    _preferences = await store.load();
    notifyListeners();
  }

  Future<void> _update(AppPreferences next) async {
    if (_preferences == next) return;
    _preferences = next;
    notifyListeners();
    await store.save(next);
  }

  Future<void> setThemeMode(ThemeMode mode) =>
      _update(_preferences.copyWith(themeMode: mode.toAppThemeMode()));

  Future<void> setGlassOpticalProfile(GlassOpticalProfile profile) => _update(
    _preferences.copyWith(glassOpticalProfile: profile.toAppGlassProfile()),
  );

  Future<void> setAutoLockOnBackground(bool enabled) =>
      _update(_preferences.copyWith(autoLockOnBackground: enabled));

  Future<void> setLockOnFold(bool enabled) =>
      _update(_preferences.copyWith(lockOnFold: enabled));

  Future<void> setBlockScreenCapture(bool enabled) =>
      _update(_preferences.copyWith(blockScreenCapture: enabled));

  Future<void> setSyncedFolderPath(String? path) {
    final normalized = (path != null && path.trim().isNotEmpty)
        ? path.trim()
        : null;
    return _update(_preferences.copyWith(syncedFolderPath: normalized));
  }

  Future<void> setDeleteOriginalsByDefault(bool enabled) =>
      _update(_preferences.copyWith(deleteOriginalsByDefault: enabled));

  Future<void> setMangaPagesGridColumns(int columns) => _update(
    _preferences.copyWith(mangaPagesGridColumns: columns.clamp(4, 8)),
  );

  Future<void> setShowMediaInfoOnLockScreen(bool enabled) =>
      _update(_preferences.copyWith(showMediaInfoOnLockScreen: enabled));

  Future<void> setReaderDefaultsJson(String? json) =>
      _update(_preferences.copyWith(readerDefaultsJson: json));
}
