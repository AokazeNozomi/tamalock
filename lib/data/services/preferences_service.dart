import 'apple_platform_bridge.dart';

/// Stateless key-value storage service for non-sensitive app preferences.
abstract class PreferencesService {
  Future<Map<String, dynamic>> loadAll();
  Future<void> write(String key, Object? value);
}

/// Persists preferences in Apple's shared App Group `UserDefaults`
/// (`group.com.aokazenozomi.tamalock`) so `PrivacyOverlay.swift`,
/// `TamalockShareExtension`, and `TamalockFileProviderUI` read them synchronously.
class AppleGroupPreferencesService implements PreferencesService {
  const AppleGroupPreferencesService(this._bridge);

  final ApplePlatformBridge _bridge;

  @override
  Future<Map<String, dynamic>> loadAll() => _bridge.getPrefs();

  @override
  Future<void> write(String key, Object? value) => _bridge.setPref(key, value);
}

/// In-memory preferences service for unit/widget tests and headless previews.
class InMemoryPreferencesService implements PreferencesService {
  InMemoryPreferencesService([Map<String, dynamic>? initial])
    : _store = Map<String, dynamic>.from(initial ?? const {});

  final Map<String, dynamic> _store;

  @override
  Future<Map<String, dynamic>> loadAll() async => Map.unmodifiable(_store);

  @override
  Future<void> write(String key, Object? value) async {
    if (value == null) {
      _store.remove(key);
    } else {
      _store[key] = value;
    }
  }
}
