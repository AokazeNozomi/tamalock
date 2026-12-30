import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tamalock/features/settings/preferences_controller.dart';
import 'package:tamalock/features/vault/box_catalog_controller.dart';
import 'package:tamalock/features/vault/vault_providers.dart';
import 'package:tamalock/platform/desktop_drop_service.dart';
import 'package:tamalock/platform/generated/platform_apis.g.dart';
import 'package:tamalock/platform/import_staging_cleaner.dart';
import 'package:tamalock/platform/share_target_service.dart';
import 'package:tamalock/platform/tamalock_platform_bridge.dart';

import '../fakes/in_memory_preferences_service.dart';

class _FakeVaultEnvironmentApi extends VaultEnvironmentApi {
  _FakeVaultEnvironmentApi(this.env);
  final PlatformVaultEnvironment env;

  @override
  Future<HostVaultEnvironment> getEnvironment() async => HostVaultEnvironment(
    biometryKind: env.biometryKind.wireValue,
    isICloudAvailable: env.isICloudAvailable,
    localBoxesPath: env.localBoxesDir.path,
    icloudBoxesPath: env.iCloudBoxesDir?.path,
    syncedBoxesPath: env.syncedBoxesDir?.path,
    deviceId: env.deviceId,
    cloudSyncKind: env.cloudSyncKind?.wireValue,
    supportsSyncedFolderConfig: env.supportsSyncedFolderConfig,
    supportsPhotoLibrary: env.supportsPhotoLibrary,
    supportsCamera: env.supportsCamera,
    supportsDeletePhotoOriginals: env.supportsDeletePhotoOriginals,
    supportsFoldPostures: env.supportsFoldPostures,
    supportsScreenCaptureBlock: env.supportsScreenCaptureBlock,
    supportsVisionOverlay: env.supportsVisionOverlay,
    supportsNativePageLift: env.supportsNativePageLift,
  );
}

class _FakeBiometricApi extends BiometricKeystoreApi {
  Uint8List nextSeed = Uint8List.fromList(List<int>.generate(96, (i) => i));
  PlatformException? errorToThrow;

  @override
  Future<Uint8List> createSeed96(String account) async {
    if (errorToThrow != null) throw errorToThrow!;
    return Uint8List.sublistView(nextSeed);
  }

  @override
  Future<Uint8List> fetchSeed96(String account, String reason) async {
    if (errorToThrow != null) throw errorToThrow!;
    return Uint8List.sublistView(nextSeed);
  }

  @override
  Future<void> deleteSeed96(String account) async {}
}

class _FakeMediaImportApi extends MediaImportApi {
  List<HostStagedImportFile> clipboardFiles = const [];

  @override
  Future<List<HostStagedImportFile>> pickPhotos(bool deleteOriginals) async =>
      const [];
  @override
  Future<List<HostStagedImportFile>> captureFromCamera() async => const [];
  @override
  Future<bool> deletePhotoAssets(List<String> assetIds) async => false;
  @override
  Future<List<HostStagedImportFile>> pickFiles(bool allowMultiple) async =>
      const [];
  @override
  Future<List<HostStagedImportFile>> readClipboardForImport() async =>
      clipboardFiles;
  @override
  Future<String?> pickBundle() async => null;
  @override
  Future<String?> pickSyncedFolder() async => null;
  @override
  Future<bool> exportBundle(
    String sourcePath,
    String suggestedName,
    String? authorizedSyncedRoot,
  ) async => false;
  @override
  Future<bool> shareDecryptedFiles(List<HostDecryptedFile> files) async =>
      false;
  @override
  Future<bool> shareStagedFiles(
    List<String> paths,
    String cleanupDirPath,
  ) async => false;
}

class _FakeSystemIntegrationApi extends SystemIntegrationApi {
  final List<bool> screenCaptureStates = [];
  bool throwOnGetLabels = false;
  String? legacyLabelsJson;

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
      throw PlatformException(
        code: 'corrupt_store',
        message: 'DPAPI decryption failed',
      );
    }
    return const {};
  }

  @override
  Future<String?> readLegacyBoxLabelsJson() async => legacyLabelsJson;

  @override
  Future<void> setBoxLabel(String boxId, String name) async {}
  @override
  Future<void> deleteBoxLabel(String boxId) async {}
  @override
  Future<void> syncHostPreferences(HostSyncedPreferences prefs) async {
    final block = prefs.blockScreenCapture;
    if (block != null) {
      screenCaptureStates.add(block);
    }
  }

  @override
  Future<void> updateNowPlaying(HostNowPlayingMetadata metadata) async {}
  @override
  Future<void> clearNowPlaying() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PlatformVaultEnvironment.toCapabilities()', () {
    test(
      'resolves configured synced folder even when cloudSyncKind is none',
      () {
        final env = PlatformVaultEnvironment(
          biometryKind: BiometryKind.none,
          isICloudAvailable: false,
          localBoxesDir: Directory('/tmp/local'),
          deviceId: 'dev-1',
          cloudSyncKind: CloudSyncKind.none,
          supportsSyncedFolderConfig: true,
        );

        final caps = env.toCapabilities(
          configuredSyncedFolderPath: '/tmp/sync',
        );
        expect(caps.cloudSyncKind, CloudSyncKind.syncedFolder);
        expect(caps.syncedFolderPath, '/tmp/sync');
        expect(caps.hasSyncedStorage, isTrue);
      },
    );

    test(
      'explicit empty configuredSyncedFolderPath overrides auto-detected dir',
      () {
        final env = PlatformVaultEnvironment(
          biometryKind: BiometryKind.none,
          isICloudAvailable: false,
          localBoxesDir: Directory('/tmp/local'),
          syncedBoxesDir: Directory('/tmp/auto-detected-sync'),
          deviceId: 'dev-1',
          supportsSyncedFolderConfig: true,
        );

        final caps = env.toCapabilities(configuredSyncedFolderPath: '');
        expect(caps.syncedFolderPath, isNull);
        expect(caps.cloudSyncKind, CloudSyncKind.none);
        expect(caps.hasSyncedStorage, isFalse);
      },
    );

    test('explicit empty configuredSyncedFolderPath overrides cloudSyncKind syncedFolder', () {
      final env = PlatformVaultEnvironment(
        biometryKind: BiometryKind.none,
        isICloudAvailable: false,
        localBoxesDir: Directory('/tmp/local'),
        syncedBoxesDir: Directory('/tmp/auto-detected-sync'),
        deviceId: 'dev-1',
        cloudSyncKind: CloudSyncKind.syncedFolder,
        supportsSyncedFolderConfig: true,
      );

      final caps = env.toCapabilities(configuredSyncedFolderPath: '');
      expect(caps.syncedFolderPath, isNull);
      expect(caps.cloudSyncKind, CloudSyncKind.none);
      expect(caps.hasSyncedStorage, isFalse);
    });

    test(
      'clearing synced folder clears BoxCatalogState capabilities and persists',
      () async {
        final tempRoot = await Directory.systemTemp.createTemp(
          'tamalock_sync_',
        );
        addTearDown(() async {
          if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
        });
        final localDir = Directory('${tempRoot.path}/local')..createSync();
        final syncDir = Directory('${tempRoot.path}/OneDrive/Tamalock')
          ..createSync(recursive: true);
        final env = PlatformVaultEnvironment(
          biometryKind: BiometryKind.none,
          isICloudAvailable: false,
          localBoxesDir: localDir,
          syncedBoxesDir: syncDir,
          deviceId: 'dev-win',
          cloudSyncKind: CloudSyncKind.syncedFolder,
          supportsSyncedFolderConfig: true,
        );
        final prefsStore = InMemoryPreferencesService();
        final bridge = TamalockPlatformBridge(
          environment: VaultEnvironmentClient(
            api: _FakeVaultEnvironmentApi(env),
          ),
          system: SystemIntegrationClient(api: _FakeSystemIntegrationApi()),
        );
        final container = ProviderContainer.test(
          overrides: [
            platformBridgeProvider.overrideWithValue(bridge),
            preferencesStoreProvider.overrideWithValue(prefsStore),
          ],
        );

        await container.read(preferencesControllerProvider.notifier).load();
        await container
            .read(boxCatalogControllerProvider.notifier)
            .initialize();
        expect(
          container
              .read(boxCatalogControllerProvider)
              .capabilities
              .syncedFolderPath,
          syncDir.path,
        );

        await container
            .read(boxCatalogControllerProvider.notifier)
            .setSyncedFolderPath(null);
        await container
            .read(preferencesControllerProvider.notifier)
            .setSyncedFolderPath(null);
        final clearedCaps = container
            .read(boxCatalogControllerProvider)
            .capabilities;
        expect(clearedCaps.syncedFolderPath, isNull);
        expect(clearedCaps.cloudSyncKind, CloudSyncKind.none);

        // Simulate app restart with persisted preferences.
        final restarted = ProviderContainer.test(
          overrides: [
            platformBridgeProvider.overrideWithValue(bridge),
            preferencesStoreProvider.overrideWithValue(prefsStore),
          ],
        );
        await restarted.read(preferencesControllerProvider.notifier).load();
        final prefs = restarted.read(preferencesControllerProvider);
        expect(prefs.syncedFolderPath, isNull);
        expect(prefs.syncedFolderDisabled, isTrue);
        await restarted
            .read(boxCatalogControllerProvider.notifier)
            .initialize(
              initialSyncedFolderPath: prefs.syncedFolderPath,
              syncedFolderDisabled: prefs.syncedFolderDisabled,
            );
        final restartedCaps = restarted
            .read(boxCatalogControllerProvider)
            .capabilities;
        expect(restartedCaps.syncedFolderPath, isNull);
        expect(restartedCaps.cloudSyncKind, CloudSyncKind.none);
      },
    );

    test('forces cloudSyncKind.none and hasSyncedStorage.false when iCloud is unavailable', () {
      final env = PlatformVaultEnvironment(
        biometryKind: BiometryKind.faceID,
        isICloudAvailable: false,
        localBoxesDir: Directory('/tmp/local'),
        deviceId: 'ios-sim',
        cloudSyncKind: CloudSyncKind.icloud,
        supportsSyncedFolderConfig: false,
      );

      final caps = env.toCapabilities();
      expect(caps.cloudSyncKind, CloudSyncKind.none);
      expect(caps.hasSyncedStorage, isFalse);

      const directCaps = VaultCapabilities(
        biometryKind: BiometryKind.faceID,
        isICloudAvailable: false,
        cloudSyncKind: CloudSyncKind.icloud,
      );
      expect(directCaps.hasSyncedStorage, isFalse);
    });
  });

  group('Typed Pigeon Clients', () {
    test('NativeHostEventsClient isolates handlers per instance and tears down cleanly', () {
      final eventsA = NativeHostEventsClient(bindMessenger: false);
      final eventsB = NativeHostEventsClient(bindMessenger: false);
      var aCount = 0;
      var bCount = 0;
      String? receivedBoxId;
      eventsA.setVaultStateChangedHandler(() => aCount++);
      eventsB.setVaultStateChangedHandler(() => bCount++);
      eventsA.setUnlockBoxRequestedHandler((id) => receivedBoxId = id);

      eventsA.onVaultStateChanged();
      eventsA.onUnlockBoxRequested('  box-android-42  ');
      expect(aCount, 1);
      expect(bCount, 0);
      expect(receivedBoxId, 'box-android-42');

      eventsA.dispose();
      eventsA.onVaultStateChanged();
      expect(aCount, 1);
      eventsB.dispose();
    });

    test(
      'SystemIntegrationClient.getBoxLabels survives PlatformException',
      () async {
        final api = _FakeSystemIntegrationApi()..throwOnGetLabels = true;
        final client = SystemIntegrationClient(api: api);
        expect(await client.getBoxLabels(), isEmpty);
      },
    );

    test(
      'BiometricKeystoreClient returns defensive mutable copy and maps errors',
      () async {
        final api = _FakeBiometricApi();
        final client = BiometricKeystoreClient(api: api);

        final created = await client.createSeed96('acct-1');
        expect(created, hasLength(96));
        created.fillRange(0, created.length, 0);
        // Original api seed buffer must remain intact (mutable copy returned).
        expect(api.nextSeed[1], 1);

        api.errorToThrow = PlatformException(
          code: 'biometric_key_missing',
          message: 'missing',
        );
        await expectLater(
          client.fetchSeed96('acct-1', reason: 'Unlock'),
          throwsA(
            isA<VaultCryptoException>().having(
              (e) => e.code,
              'code',
              'biometric_key_missing',
            ),
          ),
        );

        api.errorToThrow = PlatformException(
          code: 'user_cancelled',
          message: 'cancelled',
        );
        await expectLater(
          client.createSeed96('acct-1'),
          throwsA(
            isA<VaultCryptoException>().having(
              (e) => e.code,
              'code',
              'biometric_auth_failed',
            ),
          ),
        );
      },
    );

    test(
      'PreferencesController propagates blockScreenCapture without duplicates',
      () async {
        final systemApi = _FakeSystemIntegrationApi();
        final bridge = TamalockPlatformBridge(
          system: SystemIntegrationClient(api: systemApi),
        );
        final container = ProviderContainer.test(
          overrides: [
            platformBridgeProvider.overrideWithValue(bridge),
            preferencesStoreProvider.overrideWithValue(
              InMemoryPreferencesService(),
            ),
          ],
        );

        await container.read(preferencesControllerProvider.notifier).load();
        expect(systemApi.screenCaptureStates, [true]);

        await container
            .read(preferencesControllerProvider.notifier)
            .setBlockScreenCapture(false);
        expect(systemApi.screenCaptureStates, [true, false]);
      },
    );

    test(
      'MediaImportClient.readClipboardForImport round-trips staged files',
      () async {
        final mediaApi = _FakeMediaImportApi()
          ..clipboardFiles = [
            HostStagedImportFile(
              path: '/tmp/import_staging/clip.png',
              name: 'clip.png',
              kind: 'photo',
              mimeType: 'image/png',
              deleteAfterImport: true,
            ),
          ];
        final bridge = TamalockPlatformBridge(
          mediaImport: MediaImportClient(api: mediaApi),
        );
        final files = await bridge.readClipboardForImport();
        expect(files, hasLength(1));
        expect(files.single.path, '/tmp/import_staging/clip.png');
        expect(files.single.name, 'clip.png');
        expect(files.single.kind, VaultItemKind.photo);
        expect(files.single.mimeType, 'image/png');
        expect(files.single.deleteStagingFileAfterImport, isTrue);

        final missingBridge = TamalockPlatformBridge();
        expect(await missingBridge.readClipboardForImport(), isEmpty);
      },
    );
  });

  group('ShareTargetService', () {
    test('buffers incoming batches until a listener subscribes', () async {
      final service = ShareTargetService(bindChannel: false);
      addTearDown(service.dispose);

      const batch1 = [
        StagedImportFile(
          path: '/tmp/import_staging/a.jpg',
          name: 'a.jpg',
          kind: VaultItemKind.photo,
          mimeType: 'image/jpeg',
          deleteStagingFileAfterImport: true,
        ),
      ];
      const batch2 = [
        StagedImportFile(
          path: '/tmp/import_staging/b.pdf',
          name: 'b.pdf',
          kind: VaultItemKind.comic,
          mimeType: 'application/pdf',
          deleteStagingFileAfterImport: true,
        ),
      ];

      service.emitSharedFiles(batch1);
      service.emitSharedFiles(batch2);

      final done = Completer<void>();
      final received = <List<StagedImportFile>>[];
      final sub = service.incomingFiles.listen((batch) {
        received.add(batch);
        if (received.length == 2 && !done.isCompleted) done.complete();
      });
      addTearDown(sub.cancel);

      await done.future.timeout(const Duration(seconds: 2));
      expect(received, hasLength(2));
      expect(received[0].single.name, 'a.jpg');
      expect(received[1].single.name, 'b.pdf');
    });
  });

  group('DesktopDropService', () {
    test('propagates dragEntered, dragUpdated, dragExited, and filesDropped coordinates', () async {
      const channel = MethodChannel(
        'com.aokazenozomi.tamalock/desktop_drop_test',
      );
      final service = DesktopDropService(channel: channel, bindChannel: true);
      addTearDown(service.dispose);

      final dropped = Completer<DesktopFileDropEvent>();
      final events = <DesktopFileDropEvent>[];
      final sub = service.droppedEvents.listen((event) {
        events.add(event);
        if (!dropped.isCompleted) dropped.complete(event);
      });
      addTearDown(sub.cancel);

      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const codec = StandardMethodCodec();

      Future<void> send(String method, Map<String, dynamic>? args) async {
        await messenger.handlePlatformMessage(
          channel.name,
          codec.encodeMethodCall(MethodCall(method, args)),
          (_) {},
        );
      }

      await send('dragEntered', {'x': 120.5, 'y': 44.0});
      expect(service.isDragging.value, isTrue);
      expect(service.dragPosition.value, const Offset(120.5, 44.0));

      await send('dragUpdated', {'x': 240.0, 'y': 180.0});
      expect(service.isDragging.value, isTrue);
      expect(service.dragPosition.value, const Offset(240.0, 180.0));

      await send('filesDropped', {
        'x': 250.0,
        'y': 190.0,
        'files': [
          {
            'path': '/tmp/sample.jpg',
            'name': 'sample.jpg',
            'kind': 'photo',
            'mimeType': 'image/jpeg',
            'deleteAfterImport': true,
          },
        ],
      });
      await dropped.future.timeout(const Duration(seconds: 2));

      expect(service.isDragging.value, isFalse);
      expect(service.dragPosition.value, isNull);
      expect(events, hasLength(1));
      expect(events.single.position, const Offset(250.0, 190.0));
      expect(events.single.files.single.name, 'sample.jpg');

      await send('dragEntered', {'x': 10.0, 'y': 10.0});
      expect(service.isDragging.value, isTrue);
      await send('dragExited', null);
      expect(service.isDragging.value, isFalse);
      expect(service.dragPosition.value, isNull);
    });

    test('ref-counts active browser drop targets safely', () {
      final service = DesktopDropService(bindChannel: false);
      addTearDown(service.dispose);

      expect(service.hasActiveBrowserDropTarget, isFalse);
      service.unregisterBrowserDropTarget();
      expect(service.hasActiveBrowserDropTarget, isFalse);

      service.registerBrowserDropTarget();
      expect(service.hasActiveBrowserDropTarget, isTrue);

      service.registerBrowserDropTarget();
      expect(service.hasActiveBrowserDropTarget, isTrue);

      service.unregisterBrowserDropTarget();
      expect(service.hasActiveBrowserDropTarget, isTrue);

      service.unregisterBrowserDropTarget();
      expect(service.hasActiveBrowserDropTarget, isFalse);

      service.unregisterBrowserDropTarget();
      expect(service.hasActiveBrowserDropTarget, isFalse);
    });
  });

  group('ImportStagingCleaner', () {
    test(
      'cleans tamalock_stage_ files and prunes empty staging dir safely',
      () async {
        final stageDir = await Directory.systemTemp.createTemp(
          'tamalock_stage_',
        );
        final stagedFile = File('${stageDir.path}/pasted.png');
        await stagedFile.writeAsString('secret-image');

        final unrelatedDir = await Directory.systemTemp.createTemp('user_dir_');
        final unrelatedFile = File('${unrelatedDir.path}/keep.png');
        await unrelatedFile.writeAsString('keep-me');
        final linkPath = '${stageDir.path}/escape_link.png';
        final symlink = Link(linkPath);
        await symlink.create(unrelatedFile.path);

        addTearDown(() async {
          if (await unrelatedDir.exists()) {
            await unrelatedDir.delete(recursive: true);
          }
          if (await stageDir.exists()) {
            await stageDir.delete(recursive: true);
          }
        });

        await ImportStagingCleaner.cleanupRemainingStagedFiles([
          StagedImportFile(
            path: stagedFile.path,
            name: 'pasted.png',
            kind: VaultItemKind.photo,
            mimeType: 'image/png',
            deleteStagingFileAfterImport: true,
          ),
          StagedImportFile(
            path: linkPath,
            name: 'escape_link.png',
            kind: VaultItemKind.photo,
            mimeType: 'image/png',
            deleteStagingFileAfterImport: true,
          ),
          StagedImportFile(
            path: unrelatedFile.path,
            name: 'keep.png',
            kind: VaultItemKind.photo,
            mimeType: 'image/png',
            deleteStagingFileAfterImport: true,
          ),
        ]);

        expect(await stagedFile.exists(), isFalse);
        expect(await unrelatedFile.exists(), isTrue);
        expect(await Link(linkPath).exists(), isTrue);
        await symlink.delete();

        final emptyStageDir = await Directory.systemTemp.createTemp(
          'tamalock_stage_',
        );
        final onlyFile = File('${emptyStageDir.path}/only.png');
        await onlyFile.writeAsString('temp');
        addTearDown(() async {
          if (await emptyStageDir.exists()) {
            await emptyStageDir.delete(recursive: true);
          }
        });

        await ImportStagingCleaner.cleanupRemainingStagedFiles([
          StagedImportFile(
            path: onlyFile.path,
            name: 'only.png',
            kind: VaultItemKind.photo,
            mimeType: 'image/png',
            deleteStagingFileAfterImport: true,
          ),
        ]);
        expect(await onlyFile.exists(), isFalse);
        expect(await emptyStageDir.exists(), isFalse);
      },
    );
  });
}
