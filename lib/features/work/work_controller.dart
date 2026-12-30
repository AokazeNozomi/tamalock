import 'dart:async';
import 'dart:collection';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/crypto/pq_crypto.dart';
import '../../core/models/vault_models.dart';
import '../../platform/import_staging_cleaner.dart';
import '../vault/box_catalog_controller.dart';
import '../vault/vault_comic_service.dart';
import '../vault/vault_items_service.dart';
import '../vault/vault_media_data_service.dart';
import 'work_model.dart';
import 'work_runner.dart';

part 'work_controller.g.dart';

/// Maximum number of disjoint-box background work runs executed simultaneously.
@Riverpod(keepAlive: true)
int workConcurrencyLimit(Ref ref) => 2;

final class _QueuedWorkEntry<T> {
  _QueuedWorkEntry({
    required this.runId,
    required this.work,
    required this.updatesController,
    required this.completer,
    required this.token,
  }) : status = WorkStatus.queued,
       completed = 0,
       total = work.initialTotal;

  final String runId;
  final VaultWork<T> work;
  final StreamController<WorkUpdate<T>> updatesController;
  final Completer<T> completer;
  final WorkExecutionToken token;
  WorkStatus status;
  int completed;
  int total;
  bool removedByAbort = false;

  bool get isRunning =>
      status == WorkStatus.running || status == WorkStatus.cancelling;

  WorkRunSummary toSummary() => WorkRunSummary(
    runId: runId,
    kind: work.kind,
    primaryBoxId: work.primaryBoxId,
    boxIds: Set<String>.unmodifiable(work.boxIds),
    status: status,
    completed: completed,
    total: total,
  );

  void emitProgress() {
    if (!updatesController.isClosed) {
      updatesController.add(
        WorkProgressUpdate<T>(
          runId,
          completed: completed,
          total: total,
          isCancelling: status == WorkStatus.cancelling,
        ),
      );
    }
  }

  void completeSuccess(T value) {
    if (!updatesController.isClosed) {
      updatesController.add(WorkSucceeded<T>(runId, value));
      unawaited(updatesController.close());
    }
    if (!completer.isCompleted) {
      completer.complete(value);
    }
  }

  void completeCancelled(T? partialResult) {
    if (!updatesController.isClosed) {
      updatesController.add(WorkCancelled<T>(runId, partialResult));
      unawaited(updatesController.close());
    }
    if (!completer.isCompleted) {
      if (partialResult != null) {
        completer.complete(partialResult);
      } else {
        completer.completeError(
          StateError('Work cancelled without partial result.'),
        );
      }
    }
  }

  void completeError(Object error, StackTrace stackTrace) {
    if (!updatesController.isClosed) {
      updatesController.add(WorkFailed<T>(runId, error, stackTrace));
      unawaited(updatesController.close());
    }
    if (!completer.isCompleted) {
      completer.completeError(error, stackTrace);
    }
  }

  void cleanupQueuedStaging() {
    switch (work as VaultWork<Object?>) {
      case ImportStagedFiles(:final files):
      case SaveSharedItems(:final files):
        unawaited(ImportStagingCleaner.cleanupRemainingStagedFiles(files));
      case TransferItemsBetweenBoxes():
        break;
    }
  }

  void completeDequeuedAbort({required bool lockAborted}) {
    cleanupQueuedStaging();
    switch (work as VaultWork<Object?>) {
      case SaveSharedItems(:final boxId) when lockAborted:
        completeError(
          VaultCryptoException('box_locked', 'Box $boxId is locked.'),
          StackTrace.current,
        );
      case ImportStagedFiles():
      case SaveSharedItems():
        const empty = ImportResult(
          importedItems: [],
          originalsDeleted: false,
          skippedCount: 0,
        );
        completeCancelled(empty as T);
      case TransferItemsBetweenBoxes():
        completeCancelled(0 as T);
    }
  }
}

/// Declarative, strictly RAM-only work reconciler & queue.
///
/// Guarantees:
/// - Zero work metadata or filenames are persisted to disk.
/// - Runs whose [VaultWork.boxIds] intersect are serialized strictly FIFO.
/// - Runs touching disjoint boxes execute concurrently up to
///   [workConcurrencyLimitProvider].
/// - Box locks synchronously remove matching queued and running entries via
///   [BoxCatalogController.onBoxLocking], trigger cooperative cancellation, and
///   clean up remaining staged files via [ImportStagingCleaner].
@Riverpod(keepAlive: true)
class WorkController extends _$WorkController {
  final LinkedHashMap<String, _QueuedWorkEntry<dynamic>> _entries =
      LinkedHashMap<String, _QueuedWorkEntry<dynamic>>();
  final Map<String, Set<String>> _unwindingBoxIds = {};
  late VaultWorkExecutor _executor;
  late int _concurrencyLimit;

  @override
  WorkQueueState build() {
    final catalog = ref.watch(boxCatalogControllerProvider.notifier);
    final itemsService = ref.watch(vaultItemsServiceProvider);
    final mediaService = ref.watch(vaultMediaDataServiceProvider);
    final comicService = ref.watch(vaultComicServiceProvider);
    _concurrencyLimit = ref.watch(workConcurrencyLimitProvider);
    _executor = VaultWorkExecutor(
      catalog: catalog,
      itemsService: itemsService,
      mediaService: mediaService,
      comicService: comicService,
    );

    final sub = catalog.onBoxLocking.listen((lockedBoxId) {
      if (lockedBoxId == null) {
        abortAll();
      } else {
        abortForBox(lockedBoxId);
      }
    });
    ref.onDispose(() {
      _abortEntries(boxId: null, updateState: false);
      unawaited(sub.cancel());
    });
    return const WorkQueueState();
  }

  WorkHandle<T> enqueue<T>(VaultWork<T> work) {
    final runId = PqCrypto.generateUuidV4();
    // Closed when the entry completes, cancels, or aborts.
    // ignore: close_sinks
    final updatesController = StreamController<WorkUpdate<T>>.broadcast(
      sync: true,
    );
    final completer = Completer<T>();
    final entry = _QueuedWorkEntry<T>(
      runId: runId,
      work: work,
      updatesController: updatesController,
      completer: completer,
      token: WorkExecutionToken(),
    );
    _entries[runId] = entry;
    _publishState();
    scheduleMicrotask(() {
      if (!ref.mounted) return;
      if (!updatesController.isClosed && _entries.containsKey(runId)) {
        updatesController.add(WorkQueued<T>(runId));
      }
      _reconcile();
    });
    return WorkHandle<T>(
      runId: runId,
      updates: updatesController.stream,
      result: completer.future,
    );
  }

  Future<ImportResult> importFiles({
    required String boxId,
    required List<StagedImportFile> files,
    String? parentFolderId,
    bool deletePhotoOriginals = false,
  }) => enqueue(
    ImportStagedFiles(
      boxId: boxId,
      files: files,
      parentFolderId: parentFolderId,
      deletePhotoOriginals: deletePhotoOriginals,
    ),
  ).result;

  Future<int> copyItems({
    required String sourceBoxId,
    required String destinationBoxId,
    required List<String> itemIds,
    String? destinationFolderId,
  }) => enqueue(
    TransferItemsBetweenBoxes(
      sourceBoxId: sourceBoxId,
      destinationBoxId: destinationBoxId,
      itemIds: itemIds,
      destinationFolderId: destinationFolderId,
      deleteSourceAfterCopy: false,
    ),
  ).result;

  Future<int> moveItems({
    required String sourceBoxId,
    required String destinationBoxId,
    required List<String> itemIds,
    String? destinationFolderId,
  }) => enqueue(
    TransferItemsBetweenBoxes(
      sourceBoxId: sourceBoxId,
      destinationBoxId: destinationBoxId,
      itemIds: itemIds,
      destinationFolderId: destinationFolderId,
      deleteSourceAfterCopy: true,
    ),
  ).result;

  WorkHandle<ImportResult> saveSharedItems({
    required String boxId,
    required List<StagedImportFile> files,
    String? parentFolderId,
  }) => enqueue(
    SaveSharedItems(boxId: boxId, files: files, parentFolderId: parentFolderId),
  );

  void cancelWork(String runId) {
    final entry = _entries[runId];
    if (entry == null) return;
    if (!entry.isRunning) {
      entry.token.cancelRequested = true;
      entry.removedByAbort = true;
      _entries.remove(runId);
      _publishState();
      entry.completeDequeuedAbort(lockAborted: false);
      _reconcile();
      return;
    }
    if (entry.status == WorkStatus.cancelling) return;
    entry.token.cancelRequested = true;
    entry.status = WorkStatus.cancelling;
    _publishState();
    entry.emitProgress();
  }

  void cancelForBox(String boxId) {
    final active = _entries.values
        .where(
          (e) => e.work.primaryBoxId == boxId || e.work.boxIds.contains(boxId),
        )
        .toList(growable: false);
    if (active.isEmpty) return;
    // Prefer cancelling the running entry matching primaryBoxId (or any
    // matching running entry); if only queued entries exist, cancel all of them.
    final runningPrimary = active
        .where((e) => e.isRunning && e.work.primaryBoxId == boxId)
        .firstOrNull;
    final runningAny = active.where((e) => e.isRunning).firstOrNull;
    final target = runningPrimary ?? runningAny;
    if (target != null) {
      cancelWork(target.runId);
      return;
    }
    for (final entry in active) {
      cancelWork(entry.runId);
    }
  }

  void abortForBox(String boxId) {
    _abortEntries(boxId: boxId, updateState: true);
    _reconcile();
  }

  void abortAll() {
    _abortEntries(boxId: null, updateState: true);
  }

  void _abortEntries({required String? boxId, required bool updateState}) {
    final dequeued = <_QueuedWorkEntry<dynamic>>[];
    final toRemove = <String>[];
    for (final entry in _entries.values) {
      final matches = boxId == null || entry.work.boxIds.contains(boxId);
      if (!matches) continue;
      entry.token.lockAborted = true;
      entry.removedByAbort = true;
      toRemove.add(entry.runId);
      if (entry.isRunning) {
        _unwindingBoxIds[entry.runId] = entry.work.boxIds;
      } else {
        dequeued.add(entry);
      }
    }
    if (toRemove.isEmpty) return;
    for (final runId in toRemove) {
      _entries.remove(runId);
    }
    if (updateState && ref.mounted) {
      _publishState();
    }
    for (final entry in dequeued) {
      entry.completeDequeuedAbort(lockAborted: true);
    }
  }

  void _reconcile() {
    if (!ref.mounted) return;
    final limit = _concurrencyLimit < 1 ? 1 : _concurrencyLimit;
    var runningCount = _unwindingBoxIds.length;
    final busyBoxIds = <String>{};
    for (final ids in _unwindingBoxIds.values) {
      busyBoxIds.addAll(ids);
    }
    for (final entry in _entries.values) {
      if (entry.isRunning) {
        runningCount++;
        busyBoxIds.addAll(entry.work.boxIds);
      }
    }
    if (runningCount >= limit) return;

    final toStart = <_QueuedWorkEntry<dynamic>>[];
    for (final entry in _entries.values) {
      if (runningCount >= limit) break;
      if (entry.status != WorkStatus.queued) continue;
      final conflicts = entry.work.boxIds.any(busyBoxIds.contains);
      if (conflicts) {
        // Reserve all boxes touched by this waiting run so later runs touching
        // any of them cannot overtake it and break per-box FIFO ordering.
        busyBoxIds.addAll(entry.work.boxIds);
        continue;
      }
      entry.status = WorkStatus.running;
      runningCount++;
      busyBoxIds.addAll(entry.work.boxIds);
      toStart.add(entry);
    }
    if (toStart.isEmpty) return;
    _publishState();
    for (final entry in toStart) {
      entry.emitProgress();
      unawaited(_executeEntry(entry));
    }
  }

  Future<void> _executeEntry<T>(_QueuedWorkEntry<T> entry) async {
    try {
      final result = await _runWork(entry);
      final removed = _entries.remove(entry.runId);
      if (removed != null && ref.mounted) {
        _publishState();
      }
      if (entry.token.isStopped) {
        entry.completeCancelled(result);
      } else {
        entry.completeSuccess(result);
      }
    } catch (error, stackTrace) {
      final removed = _entries.remove(entry.runId);
      if (removed != null && ref.mounted) {
        _publishState();
      }
      entry.completeError(error, stackTrace);
    } finally {
      _unwindingBoxIds.remove(entry.runId);
      if (ref.mounted) {
        _reconcile();
      }
    }
  }

  Future<T> _runWork<T>(_QueuedWorkEntry<T> entry) async {
    void onProgress(int completed, int total) {
      if (!ref.mounted || entry.removedByAbort || entry.token.lockAborted) {
        return;
      }
      entry.completed = completed;
      entry.total = total;
      if (_entries.containsKey(entry.runId)) {
        _publishState();
      }
      entry.emitProgress();
    }

    bool isMounted() => ref.mounted;
    final work = entry.work as VaultWork<Object?>;
    final Object result = switch (work) {
      ImportStagedFiles() => await _executor.runImportStagedFiles(
        work,
        token: entry.token,
        onProgress: onProgress,
        isMounted: isMounted,
      ),
      SaveSharedItems() => await _executor.runSaveSharedItems(
        work,
        token: entry.token,
        onProgress: onProgress,
        isMounted: isMounted,
      ),
      TransferItemsBetweenBoxes() => await _executor.runTransferItems(
        work,
        token: entry.token,
        onProgress: onProgress,
        isMounted: isMounted,
      ),
    };
    return result as T;
  }

  void _publishState() {
    if (!ref.mounted) return;
    state = WorkQueueState(
      runs: List<WorkRunSummary>.unmodifiable([
        for (final entry in _entries.values) entry.toSummary(),
      ]),
    );
  }
}

@riverpod
ImportBatchProgress? workProgressForBox(Ref ref, String boxId) {
  final run = ref.watch(
    workControllerProvider.select((s) => s.activeRunForBox(boxId)),
  );
  return run?.toBatchProgress();
}

@riverpod
bool hasActiveWork(Ref ref) =>
    ref.watch(workControllerProvider.select((s) => s.hasActiveWork));
