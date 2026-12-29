import 'package:tamalock/core/models/app_preferences.dart';
import 'package:tamalock/platform/preferences_store.dart';

/// In-memory [PreferencesStore] for unit/widget tests and headless previews.
class InMemoryPreferencesService extends InMemoryPreferencesStore {
  InMemoryPreferencesService([Map<String, dynamic>? initial])
    : super(
        initial == null || initial.isEmpty
            ? const AppPreferences()
            : AppPreferences.fromMap(initial),
      );
}
