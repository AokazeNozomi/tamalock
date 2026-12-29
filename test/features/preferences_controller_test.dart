import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:tamalock/core/models/app_preferences.dart';
import 'package:tamalock/features/settings/preferences_controller.dart';
import 'package:tamalock/features/vault/vault_providers.dart';
import 'package:tamalock/platform/box_label_store.dart';
import 'package:tamalock/platform/generated/platform_apis.g.dart';
import 'package:tamalock/platform/preferences_store.dart';
import 'package:tamalock/platform/tamalock_platform_bridge.dart';

import '../fakes/in_memory_preferences_service.dart';

class _RecordingSystemApi extends SystemIntegrationApi {
  _RecordingSystemApi({this.labels = const {}, this.legacyLabelsJson});

  Map<String, String> labels;
  String? legacyLabelsJson;
  int legacyJsonCalls = 0;
  final List<HostSyncedPreferences> syncedPrefs = [];
  final List<({String boxId, String name})> setLabelCalls = [];
  final List<String> deleteLabelCalls = [];
  bool throwOnGetLabels = false;

  @override
  Future<void> syncDomains(List<HostBoxDomain> boxes) async {}
  @override
  Future<List<String>?> listUnlockedSessionBoxIds() async => const [];
  @override
  Future<void> syncSessionUnlock(
    String boxId,
    String boxName,
    Uint8List masterKeyBytes,
  ) async {}
  @override
  Future<void> syncSessionLock(String boxId, String boxName) async {}
  @override
  Future<void> syncSessionLockAll(List<HostBoxDomain> boxes) async {}
  @override
  Future<Map<String, String>> getBoxLabels() async {
    if (throwOnGetLabels) {
      throw PlatformException(code: 'corrupt_store', message: 'DPAPI failed');
    }
    return Map<String, String>.from(labels);
  }

  @override
  Future<String?> readLegacyBoxLabelsJson() async {
    legacyJsonCalls++;
    return legacyLabelsJson;
  }

  @override
  Future<void> setBoxLabel(String boxId, String name) async {
    setLabelCalls.add((boxId: boxId, name: name));
    labels = {...labels, boxId.toLowerCase(): name};
  }

  @override
  Future<void> deleteBoxLabel(String boxId) async {
    deleteLabelCalls.add(boxId);
    labels = Map<String, String>.from(labels)..remove(boxId.toLowerCase());
  }

  @override
  Future<void> syncHostPreferences(HostSyncedPreferences prefs) async {
    syncedPrefs.add(prefs);
  }

  @override
  Future<void> setBlockScreenCapture(bool enabled) async {}
  @override
  Future<void> updateNowPlaying(HostNowPlayingMetadata metadata) async {}
  @override
  Future<void> clearNowPlaying() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer createPrefsContainer(InMemoryPreferencesService store) {
    final container = ProviderContainer(
      overrides: [
        preferencesStoreProvider.overrideWithValue(store),
        platformBridgeProvider.overrideWithValue(
          TamalockPlatformBridge(
            system: SystemIntegrationClient(api: _RecordingSystemApi()),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  group('PreferencesController & AppPreferences', () {
    test('persists and clamps all core preferences', () async {
      final store = InMemoryPreferencesService();
      final container = createPrefsContainer(store);
      final prefs = container.read(preferencesControllerProvider.notifier);
      await prefs.load();
      expect(
        container.read(preferencesControllerProvider).themeMode,
        AppThemeMode.dark,
      );
      expect(container.read(preferencesControllerProvider).lockOnFold, isTrue);

      await prefs.setThemeMode(ThemeMode.light);
      await prefs.setLockOnFold(false);
      await prefs.setAutoLockOnBackground(false);
      await prefs.setDeleteOriginalsByDefault(false);
      await prefs.setMangaPagesGridColumns(12);

      final reloadedContainer = createPrefsContainer(store);
      final reloadedPrefs = reloadedContainer.read(
        preferencesControllerProvider.notifier,
      );
      await reloadedPrefs.load();
      final reloadedState = reloadedContainer.read(
        preferencesControllerProvider,
      );
      expect(reloadedState.themeMode, AppThemeMode.light);
      expect(reloadedState.lockOnFold, isFalse);
      expect(reloadedState.autoLockOnBackground, isFalse);
      expect(reloadedState.deleteOriginalsByDefault, isFalse);
      expect(reloadedState.mangaPagesGridColumns, 8);
    });

    test('persists blockScreenCapture and syncedFolderPath', () async {
      final store = InMemoryPreferencesService();
      final container = createPrefsContainer(store);
      final prefs = container.read(preferencesControllerProvider.notifier);
      expect(
        container.read(preferencesControllerProvider).blockScreenCapture,
        isTrue,
      );
      expect(
        container.read(preferencesControllerProvider).syncedFolderPath,
        isNull,
      );

      await prefs.setBlockScreenCapture(false);
      await prefs.setSyncedFolderPath('/Users/test/Syncthing/Tamalock');
      final current = container.read(preferencesControllerProvider);
      expect(current.blockScreenCapture, isFalse);
      expect(current.syncedFolderPath, '/Users/test/Syncthing/Tamalock');

      final reloaded = await store.load();
      expect(reloaded, current);
    });

    test(
      'glassOpticalProfile round-trips through PreferencesController',
      () async {
        const defaults = AppPreferences();
        expect(defaults.glassOpticalProfile, AppGlassProfile.regular);
        expect(AppGlassProfile.fromWire('regular'), AppGlassProfile.regular);
        expect(AppGlassProfile.fromWire('clear'), AppGlassProfile.clear);
        expect(AppGlassProfile.fromWire(null), AppGlassProfile.regular);
        expect(AppGlassProfile.clear.wireValue, 'clear');
        expect(
          defaults.copyWith(glassOpticalProfile: AppGlassProfile.clear),
          isNot(equals(defaults)),
        );

        final store = InMemoryPreferencesService();
        final container = createPrefsContainer(store);
        final prefs = container.read(preferencesControllerProvider.notifier);
        await prefs.setGlassOpticalProfile(GlassOpticalProfile.clear);
        expect(
          container.read(preferencesControllerProvider).glassOpticalProfile,
          AppGlassProfile.clear,
        );

        final reloadedContainer = createPrefsContainer(store);
        await reloadedContainer
            .read(preferencesControllerProvider.notifier)
            .load();
        expect(
          reloadedContainer
              .read(preferencesControllerProvider)
              .glassOpticalProfile,
          AppGlassProfile.clear,
        );
      },
    );
  });

  group('SharedPreferencesStore', () {
    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
    });

    test('round-trips JSON and forwards syncHostPreferences', () async {
      final api = _RecordingSystemApi();
      final store = SharedPreferencesStore(
        systemClient: SystemIntegrationClient(api: api),
        legacyPrefsFile: File('/nonexistent/tamalock/prefs.json'),
      );
      const updated = AppPreferences(
        themeMode: AppThemeMode.light,
        blockScreenCapture: false,
        syncedFolderPath: '/tmp/synced',
        mangaPagesGridColumns: 7,
      );
      await store.save(updated);
      expect(api.syncedPrefs.last.themeMode, 'light');
      expect(api.syncedPrefs.last.blockScreenCapture, isFalse);
      expect(api.syncedPrefs.last.syncedFolderPath, '/tmp/synced');

      final reloaded = await store.load();
      expect(reloaded, updated);
    });

    test('recovers cleanly from corrupt stored JSON', () async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.withData({
            SharedPreferencesStore.storageKey: '{not valid json',
          });
      final store = SharedPreferencesStore(
        legacyPrefsFile: File('/nonexistent/tamalock/prefs.json'),
      );
      expect(await store.load(), const AppPreferences());
    });

    test('migrates legacy prefs.json once and refuses symlinks', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_prefs_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final legacyFile = File('${tempDir.path}/prefs.json');
      await legacyFile.writeAsString(
        jsonEncode({
          AppPreferences.keyThemeMode: 'light',
          AppPreferences.keyMangaGridColumns: 99,
          AppPreferences.keySyncedFolderPath: '/Users/demo/Sync',
        }),
      );
      final store = SharedPreferencesStore(legacyPrefsFile: legacyFile);
      final migrated = await store.load();
      expect(migrated.themeMode, AppThemeMode.light);
      expect(migrated.mangaPagesGridColumns, 8);
      expect(migrated.syncedFolderPath, '/Users/demo/Sync');

      // Subsequent load uses SharedPreferencesAsync even after legacy removal.
      await legacyFile.delete();
      final reloaded = await store.load();
      expect(reloaded, migrated);

      // Symlinked legacy prefs.json is rejected on fresh store.
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final target = File('${tempDir.path}/real.json')
        ..writeAsStringSync(jsonEncode({AppPreferences.keyThemeMode: 'light'}));
      final symlink = Link('${tempDir.path}/link.json');
      await symlink.create(target.path);
      final symStore = SharedPreferencesStore(
        legacyPrefsFile: File(symlink.path),
      );
      expect(await symStore.load(), const AppPreferences());
    });
  });

  group('SecureBoxLabelStore', () {
    test('persists on Windows/Linux secure storage, migrates legacy once, and handles corruption', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final api = _RecordingSystemApi(labels: {'BOX-1': 'Legacy Comics'});
      final store = SecureBoxLabelStore(
        systemClient: SystemIntegrationClient(api: api),
        useLocalSecureStorage: true,
      );
      final migrated = await store.load();
      expect(migrated.labelFor('box-1'), 'Legacy Comics');

      await store.setLabel('box-2', 'Photos');
      await store.deleteLabel('box-1');
      // No host calls for mutations when local secure storage is active.
      expect(api.setLabelCalls, isEmpty);
      expect(api.deleteLabelCalls, isEmpty);

      final reloaded = await store.load();
      expect(reloaded.labelFor('box-1'), isNull);
      expect(reloaded.labelFor('box-2'), 'Photos');

      FlutterSecureStorage.setMockInitialValues({
        SecureBoxLabelStore.storageKey: '{corrupt',
      });
      expect((await store.load()).labels, isEmpty);
    });

    test('migrates raw legacy JSON from readLegacyBoxLabelsJson once and normalizes keys', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final api = _RecordingSystemApi(
        legacyLabelsJson:
            '{"BOX-WIN": "Windows Vault", "EMPTY": "", "BAD": 42}',
      );
      final store = SecureBoxLabelStore(
        systemClient: SystemIntegrationClient(api: api),
        useLocalSecureStorage: true,
      );

      final migrated = await store.load();
      expect(migrated.labelFor('box-win'), 'Windows Vault');
      expect(migrated.labelFor('empty'), isNull);
      expect(migrated.labelFor('bad'), isNull);
      expect(api.legacyJsonCalls, 1);

      final reloaded = await store.load();
      expect(reloaded.labelFor('box-win'), 'Windows Vault');
      expect(api.legacyJsonCalls, 1);
    });

    test(
      'delegates directly to SystemIntegrationClient on Apple/Android',
      () async {
        final api = _RecordingSystemApi(labels: {'BOX-A': 'Vault A'});
        final store = SecureBoxLabelStore(
          systemClient: SystemIntegrationClient(api: api),
          useLocalSecureStorage: false,
        );
        expect((await store.load()).labelFor('box-a'), 'Vault A');
        await store.setLabel('box-b', 'Vault B');
        await store.deleteLabel('box-a');
        expect(api.setLabelCalls.single.boxId, 'box-b');
        expect(api.deleteLabelCalls, ['box-a']);

        api.throwOnGetLabels = true;
        expect((await store.load()).labels, isEmpty);
      },
    );
  });
}
