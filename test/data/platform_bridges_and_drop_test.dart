import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/data/services/desktop_drop_service.dart';
import 'package:tamalock/data/services/share_target_service.dart';
import 'package:tamalock/data/services/tamalock_platform_bridge.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/ui/core/app_dependencies.dart';

import '../fakes/in_memory_preferences_service.dart';
import '../fakes/mock_vault_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PlatformVaultEnvironment.toCapabilities()', () {
    test('resolves configured synced folder even when cloudSyncKind is none', () {
      final env = PlatformVaultEnvironment(
        biometryKind: BiometryKind.none,
        isICloudAvailable: false,
        localBoxesDir: Directory('/tmp/local'),
        deviceId: 'dev-1',
        cloudSyncKind: CloudSyncKind.none,
        supportsSyncedFolderConfig: true,
      );

      final caps = env.toCapabilities(configuredSyncedFolderPath: '/tmp/sync');
      expect(caps.cloudSyncKind, CloudSyncKind.syncedFolder);
      expect(caps.syncedFolderPath, '/tmp/sync');
      expect(caps.hasSyncedStorage, isTrue);
    });

    test('explicit empty configuredSyncedFolderPath overrides auto-detected dir', () {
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
    });
  });

  group('TamalockPlatformBridge', () {
    test('isolates event handlers by MethodChannel name', () async {
      final chA = MethodChannel(
        'com.aokazenozomi.tamalock/test_a_${DateTime.now().microsecondsSinceEpoch}',
      );
      final chB = MethodChannel(
        'com.aokazenozomi.tamalock/test_b_${DateTime.now().microsecondsSinceEpoch}',
      );
      final bridgeA = TamalockPlatformBridge(channel: chA);
      final bridgeB = TamalockPlatformBridge(channel: chB);
      var aCount = 0;
      var bCount = 0;
      bridgeA.setVaultStateChangedHandler(() => aCount++);
      bridgeB.setVaultStateChangedHandler(() => bCount++);
      addTearDown(() {
        bridgeA.setVaultStateChangedHandler(null);
        bridgeB.setVaultStateChangedHandler(null);
      });

      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            chA.name,
            const StandardMethodCodec().encodeMethodCall(
              const MethodCall('vaultStateChanged'),
            ),
            (_) {},
          );
      expect(aCount, 1);
      expect(bCount, 0);
    });

    test('getPrefs() and getBoxLabels() survive PlatformException without crashing', () async {
      const channel = MethodChannel('com.aokazenozomi.tamalock/test_corrupt');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            throw PlatformException(
              code: 'corrupt_store',
              message: 'DPAPI decryption failed',
            );
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final bridge = TamalockPlatformBridge(channel: channel);
      expect(await bridge.getPrefs(), isEmpty);
      expect(await bridge.getBoxLabels(), isEmpty);
    });

    test('dispatches incoming unlockBoxRequested event with boxId', () async {
      const channel = MethodChannel('com.aokazenozomi.tamalock/test_unlock_req');
      final bridge = TamalockPlatformBridge(channel: channel);
      String? receivedBoxId;
      bridge.setUnlockBoxRequestedHandler((id) => receivedBoxId = id);
      addTearDown(() => bridge.setUnlockBoxRequestedHandler(null));

      const codec = StandardMethodCodec();
      final encoded = codec.encodeMethodCall(
        const MethodCall('unlockBoxRequested', {'boxId': 'box-android-42'}),
      );
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(channel.name, encoded, (_) {});

      expect(receivedBoxId, 'box-android-42');
    });

    test('AppDependencies propagates blockScreenCapture to platform bridge', () async {
      const channel = MethodChannel('com.aokazenozomi.tamalock/test_capture');
      final recorded = <bool>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'setBlockScreenCapture') {
              recorded.add((call.arguments as Map)['enabled'] as bool);
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final bridge = TamalockPlatformBridge(channel: channel);
      final deps = AppDependencies(
        vaultRepository: MockVaultRepository(seeded: false),
        preferencesRepository: PreferencesRepository(
          service: InMemoryPreferencesService(),
        ),
        platformBridge: bridge,
      );
      addTearDown(deps.dispose);

      await deps.initialize();
      expect(recorded, [true]);

      await deps.preferencesRepository.setBlockScreenCapture(false);
      expect(recorded, [true, false]);
    });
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
      const channel = MethodChannel('com.aokazenozomi.tamalock/desktop_drop_test');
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
  });
}
