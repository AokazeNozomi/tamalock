import 'package:tamalock/core/models/app_preferences.dart';
import 'package:tamalock/platform/preferences_store.dart';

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

/// In-memory [PreferencesStore] for unit/widget tests and headless previews.
class InMemoryPreferencesService extends InMemoryPreferencesStore {
  InMemoryPreferencesService([Map<String, dynamic>? initial])
    : super(
        initial == null || initial.isEmpty
            ? const AppPreferences()
            : AppPreferences.fromMap(initial),
      );
}
