import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/features/vault/box_catalog_controller.dart';
import 'package:tamalock/features/vault/vault_items_service.dart';
import 'package:tamalock/features/vault/vault_providers.dart';
import 'package:tamalock/features/work/work_controller.dart';
import 'package:tamalock/features/work/work_model.dart';
import 'package:tamalock/platform/desktop_drop_service.dart';
import 'package:tamalock/platform/share_target_service.dart';

import '../fakes/in_memory_preferences_service.dart';
import '../fakes/test_vault_harness.dart';

class _ControlledImportItemsService extends VaultItemsService {
  _ControlledImportItemsService({
    required super.catalog,
    required super.bridge,
    required this.onImport,
    this.onAfterImport,
    this.onCreateFolder,
  });

  final Future<void> Function(String boxId, StagedImportFile file) onImport;
  final void Function(String boxId, StagedImportFile file)? onAfterImport;
  final Future<void> Function(String boxId, String name)? onCreateFolder;

  @override
  Future<VaultItem> createFolder({
    required String boxId,
    required String name,
    String? parentFolderId,
    bool deferRefresh = false,
  }) async {
    if (onCreateFolder != null) {
      await onCreateFolder!(boxId, name);
    }
    return super.createFolder(
      boxId: boxId,
      name: name,
      parentFolderId: parentFolderId,
      deferRefresh: deferRefresh,
    );
  }

  @override
  Future<({VaultItem item, bool isDuplicate})> importStagedFileDetailed({
    required String boxId,
    required StagedImportFile file,
    String? parentFolderId,
    bool deferRefresh = false,
  }) async {
    await onImport(boxId, file);
    final outcome = await super.importStagedFileDetailed(
      boxId: boxId,
      file: file,
      parentFolderId: parentFolderId,
      deferRefresh: deferRefresh,
    );
    onAfterImport?.call(boxId, file);
    return outcome;
  }
}

class _CountingSyncDomainsBridge extends TestVaultPlatformBridge {
  _CountingSyncDomainsBridge(super.rootDir);

  int syncDomainsCalls = 0;

  @override
  Future<void> syncDomains(List<({String id, String name})> boxes) async {
    syncDomainsCalls++;
    await super.syncDomains(boxes);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WorkController queue invariants', () {
    test(
      'serializes same-box runs strictly FIFO without cancelling the first run',
      () async {
        final events = <String>[];
        final firstEntered = Completer<void>();
        final firstGate = Completer<void>();

        final env = createTestVaultEnv(
          prefix: 'tamalock_work_fifo_',
          extraOverrides: [
            vaultItemsServiceProvider.overrideWith(
              (ref) => _ControlledImportItemsService(
                catalog: ref.watch(boxCatalogControllerProvider.notifier),
                bridge: ref.watch(platformBridgeProvider),
                onImport: (boxId, file) async {
                  events.add('start:${file.name}');
                  if (file.name == 'first.jpg') {
                    firstEntered.complete();
                    await firstGate.future;
                  }
                  events.add('end:${file.name}');
                },
              ),
            ),
          ],
        );
        final seeded = await seedTestVault(env);
        events.clear();
        final boxId = seeded.primaryBox.id;
        final work = env.container.read(workControllerProvider.notifier);

        final f1 = env.writeTempFile('first.jpg', [1, 2, 3]);
        final f2 = env.writeTempFile('second.jpg', [4, 5, 6]);

        final h1 = work.enqueue(
          ImportStagedFiles(
            boxId: boxId,
            files: [
              StagedImportFile(
                path: f1.path,
                name: 'first.jpg',
                kind: VaultItemKind.photo,
                mimeType: 'image/jpeg',
              ),
            ],
          ),
        );
        await firstEntered.future;

        final h2 = work.enqueue(
          ImportStagedFiles(
            boxId: boxId,
            files: [
              StagedImportFile(
                path: f2.path,
                name: 'second.jpg',
                kind: VaultItemKind.photo,
                mimeType: 'image/jpeg',
              ),
            ],
          ),
        );

        // Give event loop a chance; second must remain queued while first holds boxId.
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final snapshot = env.container.read(workControllerProvider);
        expect(snapshot.runs, hasLength(2));
        expect(
          snapshot.runs.firstWhere((r) => r.runId == h1.runId).status,
          WorkStatus.running,
        );
        expect(
          snapshot.runs.firstWhere((r) => r.runId == h2.runId).status,
          WorkStatus.queued,
        );
        expect(events, ['start:first.jpg']);

        firstGate.complete();
        final r1 = await h1.result;
        final r2 = await h2.result;
        expect(r1.importedItems, hasLength(1));
        expect(r2.importedItems, hasLength(1));
        expect(events, [
          'start:first.jpg',
          'end:first.jpg',
          'start:second.jpg',
          'end:second.jpg',
        ]);
        expect(env.container.read(hasActiveWorkProvider), isFalse);
      },
    );

    test('runs disjoint-box jobs concurrently up to concurrency limit and queues extras', () async {
      final activeByName = <String>{};
      var maxConcurrent = 0;
      final gates = <String, Completer<void>>{
        'a.jpg': Completer<void>(),
        'b.jpg': Completer<void>(),
        'c.jpg': Completer<void>(),
      };
      final started = <String, Completer<void>>{
        'a.jpg': Completer<void>(),
        'b.jpg': Completer<void>(),
        'c.jpg': Completer<void>(),
      };

      final env = createTestVaultEnv(
        prefix: 'tamalock_work_conc_',
        extraOverrides: [
          workConcurrencyLimitProvider.overrideWithValue(2),
          vaultItemsServiceProvider.overrideWith(
            (ref) => _ControlledImportItemsService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              onImport: (boxId, file) async {
                activeByName.add(file.name);
                if (activeByName.length > maxConcurrent) {
                  maxConcurrent = activeByName.length;
                }
                started[file.name]!.complete();
                await gates[file.name]!.future;
                activeByName.remove(file.name);
              },
            ),
          ),
        ],
      );
      await env.initialize();
      final boxA = await env.catalog.createBox(
        name: 'A',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final boxB = await env.catalog.createBox(
        name: 'B',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final boxC = await env.catalog.createBox(
        name: 'C',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final work = env.container.read(workControllerProvider.notifier);

      final fa = env.writeTempFile('a.jpg', [11, 12]);
      final fb = env.writeTempFile('b.jpg', [21, 22]);
      final fc = env.writeTempFile('c.jpg', [31, 32]);

      final ha = work.enqueue(
        ImportStagedFiles(
          boxId: boxA.id,
          files: [
            StagedImportFile(
              path: fa.path,
              name: 'a.jpg',
              kind: VaultItemKind.photo,
              mimeType: 'image/jpeg',
            ),
          ],
        ),
      );
      final hb = work.enqueue(
        ImportStagedFiles(
          boxId: boxB.id,
          files: [
            StagedImportFile(
              path: fb.path,
              name: 'b.jpg',
              kind: VaultItemKind.photo,
              mimeType: 'image/jpeg',
            ),
          ],
        ),
      );
      final hc = work.enqueue(
        ImportStagedFiles(
          boxId: boxC.id,
          files: [
            StagedImportFile(
              path: fc.path,
              name: 'c.jpg',
              kind: VaultItemKind.photo,
              mimeType: 'image/jpeg',
            ),
          ],
        ),
      );

      await Future.wait([started['a.jpg']!.future, started['b.jpg']!.future]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(started['c.jpg']!.isCompleted, isFalse);
      expect(maxConcurrent, 2);

      gates['a.jpg']!.complete();
      await started['c.jpg']!.future;
      expect(maxConcurrent, 2);

      gates['b.jpg']!.complete();
      gates['c.jpg']!.complete();
      await Future.wait([ha.result, hb.result, hc.result]);
      expect(env.container.read(hasActiveWorkProvider), isFalse);
    });

    test('lockBox aborts running and queued work for locked box and cleans staging while disjoint box finishes', () async {
      final gateA = Completer<void>();
      final gateB = Completer<void>();
      final startedA = Completer<void>();
      final startedB = Completer<void>();

      final env = createTestVaultEnv(
        prefix: 'tamalock_work_lock_iso_',
        extraOverrides: [
          vaultItemsServiceProvider.overrideWith(
            (ref) => _ControlledImportItemsService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              onImport: (boxId, file) async {
                if (file.name == 'a_run.jpg') {
                  startedA.complete();
                  await gateA.future;
                } else if (file.name == 'b_run.jpg') {
                  startedB.complete();
                  await gateB.future;
                }
              },
            ),
          ),
        ],
      );
      await env.initialize();
      final boxA = await env.catalog.createBox(
        name: 'A',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final boxB = await env.catalog.createBox(
        name: 'B',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final work = env.container.read(workControllerProvider.notifier);

      final queuedStageDir = await Directory.systemTemp.createTemp(
        'tamalock_stage_q_',
      );
      addTearDown(() {
        if (queuedStageDir.existsSync()) {
          queuedStageDir.deleteSync(recursive: true);
        }
      });
      final faRun = env.writeTempFile('a_run.jpg', [1, 2]);
      final faQueued = File('${queuedStageDir.path}/a_queued.jpg')
        ..writeAsBytesSync([3, 4]);
      final fbRun = env.writeTempFile('b_run.jpg', [5, 6]);

      final hARun = work.enqueue(
        ImportStagedFiles(
          boxId: boxA.id,
          files: [
            StagedImportFile(
              path: faRun.path,
              name: 'a_run.jpg',
              kind: VaultItemKind.photo,
              mimeType: 'image/jpeg',
            ),
          ],
        ),
      );
      final hAQueued = work.enqueue(
        ImportStagedFiles(
          boxId: boxA.id,
          files: [
            StagedImportFile(
              path: faQueued.path,
              name: 'a_queued.jpg',
              kind: VaultItemKind.photo,
              mimeType: 'image/jpeg',
              deleteStagingFileAfterImport: true,
            ),
          ],
        ),
      );
      final hBRun = work.enqueue(
        ImportStagedFiles(
          boxId: boxB.id,
          files: [
            StagedImportFile(
              path: fbRun.path,
              name: 'b_run.jpg',
              kind: VaultItemKind.photo,
              mimeType: 'image/jpeg',
            ),
          ],
        ),
      );

      await Future.wait([startedA.future, startedB.future]);
      await env.catalog.lockBox(boxA.id);

      // Queued A run is removed synchronously and completes immediately.
      expect(env.container.read(workProgressForBoxProvider(boxA.id)), isNull);
      expect(
        env.container.read(workProgressForBoxProvider(boxB.id)),
        isNotNull,
      );
      final queuedRes = await hAQueued.result;
      expect(queuedRes.importedItems, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(queuedStageDir.existsSync(), isFalse);

      // Release gates; B succeeds cleanly.
      gateA.complete();
      gateB.complete();
      await hARun.result;
      final bRes = await hBRun.result;
      expect(bRes.importedItems, hasLength(1));
      expect(env.container.read(hasActiveWorkProvider), isFalse);
    });

    test('cancelWork dequeues and cleans staged files for queued job without affecting running job', () async {
      final gate1 = Completer<void>();
      final started1 = Completer<void>();

      final env = createTestVaultEnv(
        prefix: 'tamalock_work_cancel_q_',
        extraOverrides: [
          vaultItemsServiceProvider.overrideWith(
            (ref) => _ControlledImportItemsService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              onImport: (boxId, file) async {
                if (file.name == 'run1.jpg') {
                  started1.complete();
                  await gate1.future;
                }
              },
            ),
          ),
        ],
      );
      final seeded = await seedTestVault(env);
      final boxId = seeded.primaryBox.id;
      final work = env.container.read(workControllerProvider.notifier);

      final queuedDir = await Directory.systemTemp.createTemp(
        'tamalock_stage_cq_',
      );
      addTearDown(() {
        if (queuedDir.existsSync()) queuedDir.deleteSync(recursive: true);
      });
      final f1 = env.writeTempFile('run1.jpg', [10, 11]);
      final fq = File('${queuedDir.path}/queued.jpg')
        ..writeAsBytesSync([12, 13]);

      final h1 = work.enqueue(
        ImportStagedFiles(
          boxId: boxId,
          files: [
            StagedImportFile(
              path: f1.path,
              name: 'run1.jpg',
              kind: VaultItemKind.photo,
              mimeType: 'image/jpeg',
            ),
          ],
        ),
      );
      await started1.future;

      final hq = work.enqueue(
        ImportStagedFiles(
          boxId: boxId,
          files: [
            StagedImportFile(
              path: fq.path,
              name: 'queued.jpg',
              kind: VaultItemKind.photo,
              mimeType: 'image/jpeg',
              deleteStagingFileAfterImport: true,
            ),
          ],
        ),
      );

      work.cancelWork(hq.runId);
      final qRes = await hq.result;
      expect(qRes.importedItems, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(queuedDir.existsSync(), isFalse);

      gate1.complete();
      final r1 = await h1.result;
      expect(r1.importedItems, hasLength(1));
      expect(env.container.read(hasActiveWorkProvider), isFalse);
    });

    test('multi-batch >300 KiB cross-box transfer streams with zero temp files and byte-exact plaintext', () async {
      final env = createTestVaultEnv(prefix: 'tamalock_work_big_stream_');
      await env.initialize();
      final src = await env.catalog.createBox(
        name: 'Source',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw1',
      );
      final dst = await env.catalog.createBox(
        name: 'Dest',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw2',
      );

      final payload = Uint8List.fromList(
        List.generate(350 * 1024 + 137, (i) => (i * 31 + 7) & 0xFF),
      );
      final srcItem = (await env.catalog.requireStore.importBytesChecked(
        boxId: src.id,
        bytes: payload,
        name: 'large.bin',
        kind: VaultItemKind.file,
        mimeType: 'application/octet-stream',
      )).record;

      final beforeTemp = Directory.systemTemp
          .listSync(followLinks: false)
          .map((e) => e.path)
          .where(
            (p) =>
                p.contains('tamalock_transfer_') ||
                p.contains('tamalock_share_') ||
                p.contains('tamalock_stage_') ||
                p.contains('large.bin'),
          )
          .toSet();

      final work = env.container.read(workControllerProvider.notifier);
      final count = await work.copyItems(
        sourceBoxId: src.id,
        destinationBoxId: dst.id,
        itemIds: [srcItem.id],
      );
      expect(count, 1);

      final afterTemp = Directory.systemTemp
          .listSync(followLinks: false)
          .map((e) => e.path)
          .where(
            (p) =>
                p.contains('tamalock_transfer_') ||
                p.contains('tamalock_share_') ||
                p.contains('tamalock_stage_') ||
                p.contains('large.bin'),
          )
          .toSet();
      expect(afterTemp.difference(beforeTemp), isEmpty);

      final dstItems = await env.items.listItems(boxId: dst.id);
      expect(dstItems, hasLength(1));
      final decrypted = await env.media.readItemBytes(
        boxId: dst.id,
        itemId: dstItems.single.id,
      );
      expect(decrypted, equals(payload));
    });

    test('preserves per-box FIFO when multi-box transfer waits on busy box and delivers WorkQueued', () async {
      final order = <String>[];
      final aStarted = Completer<void>();
      final aGate = Completer<void>();
      final transferStarted = Completer<void>();

      final env = createTestVaultEnv(
        prefix: 'tamalock_work_multibox_fifo_',
        extraOverrides: [
          vaultItemsServiceProvider.overrideWith(
            (ref) => _ControlledImportItemsService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              onImport: (boxId, file) async {
                order.add('start:${file.name}');
                if (file.name == 'a_first.jpg') {
                  aStarted.complete();
                  await aGate.future;
                }
                order.add('end:${file.name}');
              },
            ),
          ),
        ],
      );
      await env.initialize();
      final boxA = await env.catalog.createBox(
        name: 'Box A',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final boxB = await env.catalog.createBox(
        name: 'Box B',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final itemA = await env.importBytes(
        boxId: boxA.id,
        name: 'transfer_me.bin',
        kind: VaultItemKind.file,
        bytes: Uint8List.fromList([9, 8, 7]),
      );

      final work = env.container.read(workControllerProvider.notifier);
      final fa = env.writeTempFile('a_first.jpg', [1, 2]);
      final fb = env.writeTempFile('b_later.jpg', [3, 4]);

      final hA = work.enqueue(
        ImportStagedFiles(
          boxId: boxA.id,
          files: [
            StagedImportFile(
              path: fa.path,
              name: 'a_first.jpg',
              kind: VaultItemKind.photo,
              mimeType: 'image/jpeg',
            ),
          ],
        ),
      );
      final seenA = <WorkUpdate<ImportResult>>[];
      final subA = hA.updates.listen(seenA.add);
      addTearDown(subA.cancel);
      await aStarted.future;
      expect(seenA.first, isA<WorkQueued<ImportResult>>());

      final hTransfer = work.enqueue(
        TransferItemsBetweenBoxes(
          sourceBoxId: boxA.id,
          destinationBoxId: boxB.id,
          itemIds: [itemA.id],
        ),
      );
      final subT = hTransfer.updates.listen((event) {
        if (event is WorkProgressUpdate<int> && !transferStarted.isCompleted) {
          order.add('end:transfer');
          transferStarted.complete();
        }
      });
      addTearDown(subT.cancel);

      final hB = work.enqueue(
        ImportStagedFiles(
          boxId: boxB.id,
          files: [
            StagedImportFile(
              path: fb.path,
              name: 'b_later.jpg',
              kind: VaultItemKind.photo,
              mimeType: 'image/jpeg',
            ),
          ],
        ),
      );

      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(
        order.contains('start:b_later.jpg'),
        isFalse,
        reason: 'Run3(B) must wait behind earlier queued Run2(A->B) to preserve FIFO on B.',
      );

      aGate.complete();
      await Future.wait([hA.result, hTransfer.result, hB.result]);
      expect(
        order.indexOf('end:transfer'),
        lessThan(order.indexOf('start:b_later.jpg')),
      );
    });

    test('direct store lock during runImportStagedFiles skips trailing progress, refreshBoxes, and deletePhotoAssets', () async {
      final ctx = createSyncTestStore(prefix: 'tamalock_work_direct_lock_');
      final countingBridge = _CountingSyncDomainsBridge(ctx.root);
      final dropService = DesktopDropService(bindChannel: false);
      final shareService = ShareTargetService(bindChannel: false);
      final evictedCount = ValueNotifier<int>(0);
      addTearDown(dropService.dispose);
      addTearDown(shareService.dispose);
      addTearDown(evictedCount.dispose);
      late TestVaultEnv env;
      env = TestVaultEnv(
        root: ctx.root,
        store: ctx.store,
        bridge: countingBridge,
        prefsStore: InMemoryPreferencesService(),
        dropService: dropService,
        shareService: shareService,
        capabilities: const VaultCapabilities(
          biometryKind: BiometryKind.faceID,
          isICloudAvailable: false,
          supportsPhotoLibrary: true,
          supportsCamera: true,
        ),
        evictedCount: evictedCount,
        extraOverrides: [
          vaultItemsServiceProvider.overrideWith(
            (ref) => _ControlledImportItemsService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              onImport: (boxId, file) async {},
              onAfterImport: (boxId, file) {
                if (file.name == 'lock_after_first.jpg') {
                  // Lock the store directly without emitting onBoxLocking so
                  // token.lockAborted remains false.
                  env.store.lockBox(boxId);
                }
              },
            ),
          ),
        ],
      );
      final seeded = await seedTestVault(env);
      final boxId = seeded.primaryBox.id;
      final work = env.container.read(workControllerProvider.notifier);

      final secondStageDir = await Directory.systemTemp.createTemp(
        'tamalock_stage_direct_lock_',
      );
      addTearDown(() {
        if (secondStageDir.existsSync()) {
          secondStageDir.deleteSync(recursive: true);
        }
      });
      final f1 = env.writeTempFile('lock_after_first.jpg', [1, 2, 3]);
      final f2 = File('${secondStageDir.path}/skipped.jpg')
        ..writeAsBytesSync([4, 5, 6]);

      final syncCallsBefore = countingBridge.syncDomainsCalls;
      final updates = <WorkUpdate<ImportResult>>[];
      final handle = work.enqueue(
        ImportStagedFiles(
          boxId: boxId,
          deletePhotoOriginals: true,
          files: [
            StagedImportFile(
              path: f1.path,
              name: 'lock_after_first.jpg',
              kind: VaultItemKind.photo,
              mimeType: 'image/jpeg',
              assetId: 'asset-1',
            ),
            StagedImportFile(
              path: f2.path,
              name: 'skipped.jpg',
              kind: VaultItemKind.photo,
              mimeType: 'image/jpeg',
              assetId: 'asset-2',
              deleteStagingFileAfterImport: true,
            ),
          ],
        ),
      );
      final sub = handle.updates.listen(updates.add);
      addTearDown(sub.cancel);

      final result = await handle.result;
      expect(result.importedItems, isEmpty);
      expect(result.originalsDeleted, isFalse);
      expect(countingBridge.deletedPhotoAssetIds, isEmpty);
      expect(countingBridge.syncDomainsCalls, syncCallsBefore);
      expect(
        updates.whereType<WorkProgressUpdate<ImportResult>>().where(
          (u) => u.completed > 0,
        ),
        isEmpty,
      );
      expect(secondStageDir.existsSync(), isFalse);
    });

    test('abortForBox holds queued work on shared destination box until unwinding transfer finishes', () async {
      final transferEntered = Completer<void>();
      final transferGate = Completer<void>();
      final bImportStarted = Completer<void>();
      late String boxBId;

      final env = createTestVaultEnv(
        prefix: 'tamalock_work_unwind_',
        extraOverrides: [
          vaultItemsServiceProvider.overrideWith(
            (ref) => _ControlledImportItemsService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              onImport: (boxId, file) async {
                if (file.name == 'b_queued.jpg' &&
                    !bImportStarted.isCompleted) {
                  bImportStarted.complete();
                }
              },
              onCreateFolder: (boxId, name) async {
                if (boxId == boxBId && name == 'MovingFolder') {
                  if (!transferEntered.isCompleted) {
                    transferEntered.complete();
                  }
                  await transferGate.future;
                }
              },
            ),
          ),
        ],
      );
      await env.initialize();
      final boxA = await env.catalog.createBox(
        name: 'Box A',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final boxB = await env.catalog.createBox(
        name: 'Box B',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      boxBId = boxB.id;
      final srcFolder = await env.items.createFolder(
        boxId: boxA.id,
        name: 'MovingFolder',
      );
      final fb = env.writeTempFile('b_queued.jpg', [7, 8, 9]);

      final work = env.container.read(workControllerProvider.notifier);
      final hTransfer = work.enqueue(
        TransferItemsBetweenBoxes(
          sourceBoxId: boxA.id,
          destinationBoxId: boxB.id,
          itemIds: [srcFolder.id],
        ),
      );
      await transferEntered.future;

      final hB = work.enqueue(
        ImportStagedFiles(
          boxId: boxB.id,
          files: [
            StagedImportFile(
              path: fb.path,
              name: 'b_queued.jpg',
              kind: VaultItemKind.photo,
              mimeType: 'image/jpeg',
            ),
          ],
        ),
      );

      work.abortForBox(boxA.id);
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(bImportStarted.isCompleted, isFalse);
      expect(
        env.container
            .read(workControllerProvider)
            .runs
            .singleWhere((r) => r.runId == hB.runId)
            .status,
        WorkStatus.queued,
      );

      transferGate.complete();
      await bImportStarted.future;
      await Future.wait([hTransfer.result, hB.result]);
      expect(env.container.read(hasActiveWorkProvider), isFalse);
    });
  });
}
