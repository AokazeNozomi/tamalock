import 'dart:io';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/chunked_cipher_v2.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/crypto/vault_manifest.dart';
import 'package:tamalock/core/storage/atomic_file_io.dart';
import 'package:tamalock/core/storage/bundle_paths.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'fakes/mock_vault_repository.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/data/services/tamalock_platform_bridge.dart';
import 'package:tamalock/domain/models/app_preferences.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/domain/use_cases/batch_import_use_case.dart';
import 'package:tamalock/domain/use_cases/lock_vault_use_case.dart';
import 'package:tamalock/ui/core/app_dependencies.dart';
import 'package:tamalock/ui/core/fold_continuity_observer.dart';
import 'package:tamalock/ui/core/tamalock_shell.dart';
import 'package:tamalock/ui/features/settings/views/settings_view.dart';
import 'package:tamalock/ui/features/share_target/views/share_target_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'fakes/in_memory_preferences_service.dart';
import 'fakes/test_app_dependencies.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Milestone 6.0 — Cross-Platform Core & Bridge Hardening', () {
    test('AtomicFileIo replaces existing files and normalizes roots', () async {
      final tmpDir = await Directory.systemTemp.createTemp('tamalock_m60_');
      try {
        final target = File('${tmpDir.path}/manifest.tml');
        final staged = File('${tmpDir.path}/manifest.tml.tmp');
        await target.writeAsString('v1');
        await staged.writeAsString('v2');
        await AtomicFileIo.replaceAtomically(staged, target);
        expect(await target.readAsString(), 'v2');
        expect(await staged.exists(), isFalse);

        expect(
          AtomicFileIo.isPathInsideRoot(
            '/tmp/sync/box-1.tamalock',
            '/tmp/sync/',
          ),
          isTrue,
        );
        expect(
          AtomicFileIo.isPathInsideRoot(
            '/tmp/sync-other/box-1.tamalock',
            '/tmp/sync',
          ),
          isFalse,
        );
      } finally {
        await tmpDir.delete(recursive: true);
      }
    });

    test('TamalockBundleStore supports generic Synced Folder storage root', () async {
      final root = await Directory.systemTemp.createTemp('tamalock_sync_');
      try {
        final localDir = Directory('${root.path}/local');
        final syncedDir = Directory('${root.path}/syncthing');
        final store = TamalockBundleStore(
          localRootDir: localDir,
          syncedRootDir: syncedDir,
          deviceId: PqCrypto.generateUuidV4(),
          defaultArgon2Params: Argon2idParams.testing,
        );
        final session = await store.createBox(
          name: 'Cross OS Vault',
          password: 'password123',
          storageLocation: StorageMode.syncedFolder.wireValue,
        );
        expect(
          AtomicFileIo.isPathInsideRoot(session.bundleDir.path, syncedDir.path),
          isTrue,
        );

        final manifests = await store.listManifests();
        expect(manifests.map((m) => m.boxId), contains(session.boxId));

        // Disconnecting synced root removes it from discovery without deleting files.
        store.updateSyncedRootDir(null);
        expect(await store.listManifests(), isEmpty);
        expect(await session.bundleDir.exists(), isTrue);
      } finally {
        await root.delete(recursive: true);
      }
    });

    test('AppPreferences persists blockScreenCapture and syncedFolderPath', () async {
      final prefsRepo = PreferencesRepository(
        service: InMemoryPreferencesService(),
      );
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

    test('AppDependencies propagates blockScreenCapture to platform bridge', () async {
      const channel = MethodChannel('com.aokazenozomi.tamalock/test_m60_capture');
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

    testWidgets(
      'FoldContinuityObserver locks tall Android foldable covers (344x832) on fold',
      (tester) async {
        final vaultRepo = MockVaultRepository(seeded: true);
        final prefsRepo = PreferencesRepository(
          service: InMemoryPreferencesService(),
        );
        final batchImport = BatchImportUseCase(vaultRepository: vaultRepo);
        addTearDown(batchImport.dispose);
        final lockUseCase = LockVaultUseCase(
          vaultRepository: vaultRepo,
          batchImport: batchImport,
        );
        expect(vaultRepo.hasAnyUnlockedBox, isTrue);

        // Start unfolded (Galaxy Z Fold inner: 680x832).
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(680, 832)),
            child: FoldContinuityObserver(
              vaultRepository: vaultRepo,
              preferencesRepository: prefsRepo,
              lockVaultUseCase: lockUseCase,
              child: const SizedBox.shrink(),
            ),
          ),
        );
        expect(vaultRepo.hasAnyUnlockedBox, isTrue);

        // Fold shut to tall cover display (344x832, height > 720dp).
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(344, 832)),
            child: FoldContinuityObserver(
              vaultRepository: vaultRepo,
              preferencesRepository: prefsRepo,
              lockVaultUseCase: lockUseCase,
              child: const SizedBox.shrink(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(vaultRepo.hasAnyUnlockedBox, isFalse);
      },
    );

    testWidgets('Settings gates platform capabilities cleanly for Windows/Desktop', (
      tester,
    ) async {
      final vaultRepo = MockVaultRepository(
        seeded: true,
        capabilities: const VaultCapabilities(
          biometryKind: BiometryKind.windowsHello,
          isICloudAvailable: false,
          cloudSyncKind: CloudSyncKind.none,
          supportsSyncedFolderConfig: true,
          supportsPhotoLibrary: false,
          supportsDeletePhotoOriginals: false,
          supportsFoldPostures: false,
          supportsScreenCaptureBlock: true,
        ),
      );
      final deps = createMockAppDependencies(vaultRepository: vaultRepo);
      addTearDown(deps.dispose);

      await tester.pumpWidget(
        TamalockMaterialShell(
          dependencies: deps,
          home: SettingsView(
            preferencesRepository: deps.preferencesRepository,
            vaultRepository: vaultRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Synced Folder'), findsOneWidget);
      expect(find.text('Block Screenshots & Capture'), findsOneWidget);
      expect(find.text('Windows Hello · Hybrid PQ'), findsOneWidget);
      expect(find.text('iCloud'), findsNothing);
      expect(find.text('Delete Originals After Import'), findsNothing);
      expect(find.text('Lock on Fold'), findsNothing);
    });

    testWidgets('New cross-platform GlassIcons paint cleanly', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            children: [
              GlassIcon.fingerprint(size: 20),
              GlassIcon.windowsHello(size: 20),
              GlassIcon.folderSync(size: 20),
            ],
          ),
        ),
      );
      expect(find.byType(GlassIcon), findsNWidgets(3));
    });

    testWidgets(
      'SaveToTamalockSheet renders unified 2-step unlock & folder save flow',
      (tester) async {
        final vaultRepo = MockVaultRepository(seeded: true);
        final deps = createMockAppDependencies(vaultRepository: vaultRepo);
        addTearDown(deps.dispose);

        await tester.pumpWidget(
          TamalockMaterialShell(
            dependencies: deps,
            home: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () {
                    showSaveToTamalockSheet(
                      context: ctx,
                      vaultRepository: vaultRepo,
                      files: const [
                        StagedImportFile(
                          path: '/tmp/sample.jpg',
                          name: 'sample.jpg',
                          kind: VaultItemKind.photo,
                          mimeType: 'image/jpeg',
                        ),
                      ],
                    );
                  },
                  child: const Text('Open Share'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open Share'));
        await tester.pumpAndSettle();

        expect(find.text('Save to Tamalock'), findsOneWidget);
        expect(find.text('Save 1 Item'), findsOneWidget);
      },
    );
  });

  group('Round 2 Security Hardening', () {
    test(
      'H-2: concurrent CRDT mutations and manifest updates are serialized without lost ops',
      () async {
        final root = await Directory.systemTemp.createTemp('tamalock_r2_h2_');
        try {
          final store = TamalockBundleStore(
            localRootDir: Directory('${root.path}/local'),
            deviceId: PqCrypto.generateUuidV4(),
            defaultArgon2Params: Argon2idParams.testing,
          );
          final session = await store.createBox(
            name: 'Concurrent Box',
            password: 'secret-password',
          );

          // Fire 20 concurrent CRDT folder mutations + concurrent manifest updates.
          final folderFutures = List.generate(
            20,
            (i) => store.createFolder(boxId: session.boxId, name: 'Folder $i'),
          );
          final manifestFutures = <Future<Object?>>[
            store.renameBox(boxId: session.boxId, newName: 'Renamed Box'),
            store.setBiometricEnabled(boxId: session.boxId, enabled: true),
          ];
          await Future.wait([...folderFutures, ...manifestFutures]);

          // Lock and re-unlock from disk to verify all 20 CRDT ops + both manifest changes persisted.
          store.lockBox(session.boxId);
          final reopened = await store.unlockWithPassword(
            boxId: session.boxId,
            password: 'secret-password',
          );
          final names = reopened.index.allFolders.map((f) => f.name).toSet();
          expect(names.length, 20);
          for (var i = 0; i < 20; i++) {
            expect(names, contains('Folder $i'));
          }
          expect(reopened.header.name, 'Renamed Box');
          expect(reopened.manifest.hasBiometricPqSlot, isTrue);
        } finally {
          await root.delete(recursive: true);
        }
      },
    );

    test(
      'H-1: ChunkedCipherV2.encryptFile aborts on assertActive and deletes temp files',
      () async {
        final root = await Directory.systemTemp.createTemp('tamalock_r2_h1_');
        try {
          final src = File('${root.path}/source.bin');
          await src.writeAsBytes(Uint8List(200 * 1024)); // >3 chunks at 64 KiB
          final dst = File('${root.path}/out.tmi');
          final mk = PqCrypto.generateMasterKey();
          final itemId = PqCrypto.generateUuidV4();
          var calls = 0;

          await expectLater(
            () => ChunkedCipherV2.encryptFile(
              sourceFile: src,
              destFile: dst,
              masterKey: mk,
              itemUuid: itemId,
              assertActive: () {
                calls++;
                if (calls >= 4) {
                  throw const VaultCryptoException(
                    'box_locked',
                    'Box locked mid-encryption.',
                  );
                }
              },
            ),
            throwsA(
              isA<VaultCryptoException>().having(
                (e) => e.code,
                'code',
                'box_locked',
              ),
            ),
          );
          expect(await dst.exists(), isFalse);
          final leftovers = await root
              .list()
              .where((e) => e.path.contains('.tmp.'))
              .toList();
          expect(leftovers, isEmpty);
        } finally {
          await root.delete(recursive: true);
        }
      },
    );

    test(
      'M-3: readManifestBytesBounded rejects >256 KiB / symlinked manifests and decodeBytes wraps FormatException',
      () async {
        final root = await Directory.systemTemp.createTemp('tamalock_r2_m3_');
        try {
          final oversized = File('${root.path}/oversized.tml');
          await oversized.writeAsBytes(
            Uint8List(VaultManifestV2.maxManifestBytes + 1),
          );
          await expectLater(
            () => BundlePaths.readManifestBytesBounded(oversized),
            throwsA(
              isA<VaultCryptoException>().having(
                (e) => e.code,
                'code',
                'corrupted_container',
              ),
            ),
          );

          final realFile = File('${root.path}/real.tml');
          await realFile.writeAsString('{}');
          final link = Link('${root.path}/link.tml');
          await link.create(realFile.path);
          await expectLater(
            () => BundlePaths.readManifestBytesBounded(File(link.path)),
            throwsA(
              isA<VaultCryptoException>().having(
                (e) => e.code,
                'code',
                'corrupted_container',
              ),
            ),
          );

          // Invalid UTF-8 bytes must throw VaultCryptoException, not FormatException.
          expect(
            () => VaultManifestV2.decodeBytes(
              Uint8List.fromList(const [0xFF, 0xFE, 0xFD]),
            ),
            throwsA(
              isA<VaultCryptoException>().having(
                (e) => e.code,
                'code',
                'corrupted_container',
              ),
            ),
          );

          // Invalid JSON must throw VaultCryptoException, not FormatException.
          expect(
            () => VaultManifestV2.decodeBytes(
              Uint8List.fromList('{not-valid-json'.codeUnits),
            ),
            throwsA(
              isA<VaultCryptoException>().having(
                (e) => e.code,
                'code',
                'corrupted_container',
              ),
            ),
          );
        } finally {
          await root.delete(recursive: true);
        }
      },
    );

    test(
      'M-7: VaultBlobRepository and ChunkedCipherV2 reject symlinked item blobs',
      () async {
        final root = await Directory.systemTemp.createTemp('tamalock_r2_m7_');
        try {
          final store = TamalockBundleStore(
            localRootDir: Directory('${root.path}/local'),
            deviceId: PqCrypto.generateUuidV4(),
            defaultArgon2Params: Argon2idParams.testing,
          );
          final session = await store.createBox(
            name: 'Symlink Box',
            password: 'secret-password',
          );
          final item = await store.importBytes(
            boxId: session.boxId,
            bytes: Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]),
            name: 'test.bin',
            kind: 'file',
            mimeType: 'application/octet-stream',
          );

          // Move real .tmi outside and replace with a symlink.
          final itemFile = store.paths.itemFile(session.bundleDir, item.id);
          final externalCopy = File('${root.path}/external.tmi');
          await itemFile.rename(externalCopy.path);
          await Link(itemFile.path).create(externalCopy.path);

          await expectLater(
            () => store.readItemBytes(boxId: session.boxId, itemId: item.id),
            throwsA(
              isA<VaultCryptoException>().having(
                (e) => e.code,
                'code',
                'corrupted_container',
              ),
            ),
          );
          await expectLater(
            () => store.readItemRange(
              boxId: session.boxId,
              itemId: item.id,
              offset: 0,
              length: 4,
            ),
            throwsA(
              isA<VaultCryptoException>().having(
                (e) => e.code,
                'code',
                'corrupted_container',
              ),
            ),
          );
          await expectLater(
            () => ChunkedCipherV2.decryptFile(
              encryptedFile: itemFile,
              masterKey: session.masterKey,
              expectedItemUuid: item.id,
            ),
            throwsA(
              isA<VaultCryptoException>().having(
                (e) => e.code,
                'code',
                'corrupted_container',
              ),
            ),
          );
          await expectLater(
            () => ChunkedCipherV2.readRangeFromFile(
              encryptedFile: itemFile,
              masterKey: session.masterKey,
              offset: 0,
              length: 4,
              expectedItemUuid: item.id,
            ),
            throwsA(
              isA<VaultCryptoException>().having(
                (e) => e.code,
                'code',
                'corrupted_container',
              ),
            ),
          );
        } finally {
          await root.delete(recursive: true);
        }
      },
    );

    testWidgets(
      'M-5: SaveToTamalockSheet clears decrypted folder state when selected box locks',
      (tester) async {
        final vaultRepo = MockVaultRepository(seeded: true);
        final deps = createMockAppDependencies(vaultRepository: vaultRepo);
        addTearDown(deps.dispose);

        await tester.pumpWidget(
          TamalockMaterialShell(
            dependencies: deps,
            home: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () {
                    showSaveToTamalockSheet(
                      context: ctx,
                      vaultRepository: vaultRepo,
                      files: const [
                        StagedImportFile(
                          path: '/tmp/sample.jpg',
                          name: 'sample.jpg',
                          kind: VaultItemKind.photo,
                          mimeType: 'image/jpeg',
                        ),
                      ],
                    );
                  },
                  child: const Text('Open Share'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Share'));
        await tester.pumpAndSettle();
        expect(find.text('Save 1 Item'), findsOneWidget);

        // Open the nested folder picker while unlocked.
        await tester.tap(find.text('Root'));
        await tester.pumpAndSettle();
        expect(find.text('Destination Folder'), findsOneWidget);

        // Lock all boxes while sheet is open: folder tree & picker must clear immediately.
        await vaultRepo.lockAllBoxes();
        await tester.pumpAndSettle();
        expect(find.text('Destination Folder'), findsNothing);
        expect(find.text('Unlock'), findsOneWidget);
      },
    );
  });
}
