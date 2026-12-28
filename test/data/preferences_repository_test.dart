import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/domain/models/app_preferences.dart';

import '../fakes/in_memory_preferences_service.dart';

void main() {
  group('PreferencesRepository & AppPreferences', () {
    test('persists and clamps all core preferences', () async {
      final service = InMemoryPreferencesService();
      final repo = PreferencesRepository(service: service);
      addTearDown(repo.dispose);
      await repo.load();
      expect(repo.preferences.themeMode, ThemeMode.dark);
      expect(repo.preferences.lockOnFold, isTrue);

      await repo.setThemeMode(ThemeMode.light);
      await repo.setLockOnFold(false);
      await repo.setAutoLockOnBackground(false);
      await repo.setDeleteOriginalsByDefault(false);
      await repo.setMangaPagesGridColumns(12);

      final reloaded = PreferencesRepository(service: service);
      addTearDown(reloaded.dispose);
      await reloaded.load();
      expect(reloaded.preferences.themeMode, ThemeMode.light);
      expect(reloaded.preferences.lockOnFold, isFalse);
      expect(reloaded.preferences.autoLockOnBackground, isFalse);
      expect(reloaded.preferences.deleteOriginalsByDefault, isFalse);
      expect(reloaded.preferences.mangaPagesGridColumns, 8);
    });

    test('persists blockScreenCapture and syncedFolderPath', () async {
      final prefsRepo = PreferencesRepository(
        service: InMemoryPreferencesService(),
      );
      addTearDown(prefsRepo.dispose);
      expect(prefsRepo.preferences.blockScreenCapture, isTrue);
      expect(prefsRepo.preferences.syncedFolderPath, isNull);

      await prefsRepo.setBlockScreenCapture(false);
      await prefsRepo.setSyncedFolderPath('/Users/test/Syncthing/Tamalock');
      expect(prefsRepo.preferences.blockScreenCapture, isFalse);
      expect(
        prefsRepo.preferences.syncedFolderPath,
        '/Users/test/Syncthing/Tamalock',
      );

      final reloaded = AppPreferences.fromMap(await prefsRepo.service.loadAll());
      expect(reloaded, prefsRepo.preferences);
    });

    test('glassOpticalProfile round-trips through PreferencesRepository', () async {
      const defaults = AppPreferences();
      expect(defaults.glassOpticalProfile, GlassOpticalProfile.regular);
      expect(
        AppPreferences.glassOpticalProfileFromWire('regular'),
        GlassOpticalProfile.regular,
      );
      expect(
        AppPreferences.glassOpticalProfileFromWire('clear'),
        GlassOpticalProfile.clear,
      );
      expect(
        AppPreferences.glassOpticalProfileFromWire(null),
        GlassOpticalProfile.regular,
      );
      expect(
        AppPreferences.glassOpticalProfileToWire(GlassOpticalProfile.clear),
        'clear',
      );
      expect(
        defaults.copyWith(glassOpticalProfile: GlassOpticalProfile.clear),
        isNot(equals(defaults)),
      );

      final service = InMemoryPreferencesService();
      final repo = PreferencesRepository(service: service);
      addTearDown(repo.dispose);
      await repo.setGlassOpticalProfile(GlassOpticalProfile.clear);
      expect(repo.preferences.glassOpticalProfile, GlassOpticalProfile.clear);

      final reloaded = PreferencesRepository(service: service);
      addTearDown(reloaded.dispose);
      await reloaded.load();
      expect(
        reloaded.preferences.glassOpticalProfile,
        GlassOpticalProfile.clear,
      );
    });
  });
}
