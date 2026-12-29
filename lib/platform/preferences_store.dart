import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/models/app_preferences.dart';
import '../core/storage/native_file_handles.dart';
import 'vault_platform_client.dart';

/// Persistence boundary for non-sensitive [AppPreferences].
abstract interface class PreferencesStore {
  Future<AppPreferences> load();
  Future<void> save(AppPreferences preferences);
}

/// In-memory [PreferencesStore] implementation for unit and widget tests.
class InMemoryPreferencesStore implements PreferencesStore {
  InMemoryPreferencesStore([AppPreferences initial = const AppPreferences()])
    : _preferences = initial;

  AppPreferences _preferences;

  AppPreferences get current => _preferences;

  @override
  Future<AppPreferences> load() async => _preferences;

  @override
  Future<void> save(AppPreferences preferences) async {
    _preferences = preferences;
  }
}

/// Persists [AppPreferences] as `dart_mappable` JSON in `SharedPreferencesAsync`
/// with one-time migration from legacy `prefs.json` and optional host sync for
/// Apple `PrivacyOverlay` / Android `FLAG_SECURE` + `DocumentsProvider`.
class SharedPreferencesStore implements PreferencesStore {
  SharedPreferencesStore({
    SharedPreferencesAsync? prefs,
    this.systemClient,
    this.legacyPrefsFile,
    this.readLegacyMap,
  }) : _prefs = prefs ?? SharedPreferencesAsync();

  static const String storageKey = 'tamalock.app_preferences.v1';
  static const int _maxLegacyPrefsBytes = 64 * 1024;

  final SharedPreferencesAsync _prefs;
  final SystemIntegrationClient? systemClient;
  final File? legacyPrefsFile;
  final Future<Map<String, dynamic>> Function()? readLegacyMap;

  @override
  Future<AppPreferences> load() async {
    AppPreferences loaded = const AppPreferences();
    final rawJson = await _prefs.getString(storageKey);
    if (rawJson != null && rawJson.isNotEmpty) {
      try {
        loaded = AppPreferencesMapper.fromJson(rawJson);
      } catch (_) {
        loaded = const AppPreferences();
      }
    } else {
      final migrated = await _migrateLegacyPreferences();
      if (migrated != null) {
        loaded = migrated;
        await _prefs.setString(storageKey, loaded.toJson());
      }
    }
    await _syncToHost(loaded);
    return loaded;
  }

  @override
  Future<void> save(AppPreferences preferences) async {
    await _prefs.setString(storageKey, preferences.toJson());
    await _syncToHost(preferences);
  }

  Future<void> _syncToHost(AppPreferences preferences) async {
    await systemClient?.syncHostPreferences(
      themeMode: preferences.themeMode.wireValue,
      blockScreenCapture: preferences.blockScreenCapture,
      syncedFolderPath: preferences.syncedFolderPath ?? '',
    );
  }

  Future<AppPreferences?> _migrateLegacyPreferences() async {
    final legacyFile = legacyPrefsFile ?? _defaultLegacyPrefsFile();
    if (legacyFile != null) {
      try {
        final bytes = await NativeFileHandles.readBoundedRegularFile(
          legacyFile,
          maxBytes: _maxLegacyPrefsBytes,
        );
        final decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is Map) {
          return AppPreferences.fromMap(decoded);
        }
      } catch (_) {
        // Ignore missing, symlinked, oversized, or corrupt legacy prefs.json.
      }
    }

    if (readLegacyMap != null) {
      try {
        final legacyMap = await readLegacyMap!();
        if (legacyMap.isNotEmpty) {
          return AppPreferences.fromMap(legacyMap);
        }
      } catch (_) {
        // Fail soft to default preferences.
      }
    }
    return null;
  }

  static File? _defaultLegacyPrefsFile() {
    if (kIsWeb) return null;
    if (Platform.isWindows) {
      final localAppData = Platform.environment['LOCALAPPDATA'];
      if (localAppData == null || localAppData.isEmpty) return null;
      return File(p.join(localAppData, 'Tamalock', 'prefs.json'));
    }
    if (Platform.isLinux) {
      final xdg = Platform.environment['XDG_CONFIG_HOME'];
      final configRoot = (xdg != null && xdg.isNotEmpty)
          ? xdg
          : (() {
              final home = Platform.environment['HOME'];
              return (home != null && home.isNotEmpty)
                  ? p.join(home, '.config')
                  : null;
            })();
      if (configRoot == null) return null;
      return File(p.join(configRoot, 'tamalock', 'prefs.json'));
    }
    return null;
  }
}
