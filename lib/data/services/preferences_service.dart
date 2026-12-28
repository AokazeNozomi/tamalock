import 'tamalock_platform_bridge.dart';

/// Stateless key-value storage service for non-sensitive app preferences.
abstract class PreferencesService {
  Future<Map<String, dynamic>> loadAll();
  Future<void> write(String key, Object? value);
}

/// Persists preferences through the unified platform bridge so native
/// extensions (e.g. Apple App Group `UserDefaults` read by
/// `PrivacyOverlay.swift`, `TamalockShareExtension`, and
/// `TamalockFileProviderUI`) stay in sync.
class PlatformPreferencesService implements PreferencesService {
  const PlatformPreferencesService(this._bridge);

  final TamalockPlatformBridge _bridge;

  @override
  Future<Map<String, dynamic>> loadAll() => _bridge.getPrefs();

  @override
  Future<void> write(String key, Object? value) => _bridge.setPref(key, value);
}
