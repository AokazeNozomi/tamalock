import 'package:tamalock/data/services/preferences_service.dart';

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
