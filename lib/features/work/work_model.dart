import 'dart:async';

import 'package:dart_mappable/dart_mappable.dart';

import '../../core/models/vault_models.dart';

part 'work_model.mapper.dart';

/// Kind of declarative background vault work item.
@MappableEnum()
enum WorkKind { importStagedFiles, transferItems, saveSharedItems }

/// Lifecycle status of a RAM-only [VaultWork] run.
@MappableEnum()
enum WorkStatus { queued, running, cancelling, succeeded, failed, cancelled }

/// Strictly RAM-only sealed hierarchy describing background vault work.
///
/// Work specs are never serialized to disk so plaintext filenames, staging
/// paths, and folder structures never escape RAM.
sealed class VaultWork<T> {
  const VaultWork();

  WorkKind get kind;

  /// Every box touched by this work item. Runs whose [boxIds] intersect are
  /// serialized in FIFO order; runs with disjoint [boxIds] may execute
  /// concurrently up to the configured concurrency limit.
  Set<String> get boxIds;

  /// Box whose progress pill displays this work item.
  String get primaryBoxId;

  int get initialTotal;
}

/// Imports pre-staged local files into an unlocked vault box.
final class ImportStagedFiles extends VaultWork<ImportResult> {
  const ImportStagedFiles({
    required this.boxId,
    required this.files,
    this.parentFolderId,
    this.deletePhotoOriginals = false,
  });

  final String boxId;
  final List<StagedImportFile> files;
  final String? parentFolderId;
  final bool deletePhotoOriginals;

  @override
  WorkKind get kind => WorkKind.importStagedFiles;

  @override
  Set<String> get boxIds => {boxId};

  @override
  String get primaryBoxId => boxId;

  @override
  int get initialTotal => files.length;
}

/// Streams and re-encrypts items (and folder trees) directly from one unlocked
/// box into another without creating plaintext temporary files on disk.
final class TransferItemsBetweenBoxes extends VaultWork<int> {
  const TransferItemsBetweenBoxes({
    required this.sourceBoxId,
    required this.destinationBoxId,
    required this.itemIds,
    this.destinationFolderId,
    this.deleteSourceAfterCopy = false,
  });

  final String sourceBoxId;
  final String destinationBoxId;
  final List<String> itemIds;
  final String? destinationFolderId;
  final bool deleteSourceAfterCopy;

  @override
  WorkKind get kind => WorkKind.transferItems;

  @override
  Set<String> get boxIds => {sourceBoxId, destinationBoxId};

  @override
  String get primaryBoxId => destinationBoxId;

  @override
  int get initialTotal => itemIds.length;
}

/// Saves items delivered through the OS share target or external drop sheet.
final class SaveSharedItems extends VaultWork<ImportResult> {
  const SaveSharedItems({
    required this.boxId,
    required this.files,
    this.parentFolderId,
  });

  final String boxId;
  final List<StagedImportFile> files;
  final String? parentFolderId;

  @override
  WorkKind get kind => WorkKind.saveSharedItems;

  @override
  Set<String> get boxIds => {boxId};

  @override
  String get primaryBoxId => boxId;

  @override
  int get initialTotal => files.length;
}

/// Live synchronous event stream emitted for a single [VaultWork] run.
sealed class WorkUpdate<T> {
  const WorkUpdate(this.runId);

  final String runId;
}

final class WorkQueued<T> extends WorkUpdate<T> {
  const WorkQueued(super.runId);
}

final class WorkProgressUpdate<T> extends WorkUpdate<T> {
  const WorkProgressUpdate(
    super.runId, {
    required this.completed,
    required this.total,
    this.isCancelling = false,
  });

  final int completed;
  final int total;
  final bool isCancelling;
}

final class WorkSucceeded<T> extends WorkUpdate<T> {
  const WorkSucceeded(super.runId, this.result);

  final T result;
}

final class WorkFailed<T> extends WorkUpdate<T> {
  const WorkFailed(super.runId, this.error, this.stackTrace);

  final Object error;
  final StackTrace stackTrace;
}

final class WorkCancelled<T> extends WorkUpdate<T> {
  const WorkCancelled(super.runId, this.partialResult);

  final T? partialResult;
}

/// Handle returned when a [VaultWork] item is enqueued.
final class WorkHandle<T> {
  const WorkHandle({
    required this.runId,
    required this.updates,
    required this.result,
  });

  final String runId;
  final Stream<WorkUpdate<T>> updates;
  final Future<T> result;
}

/// RAM-only summary snapshot of an active work run containing zero plaintext
/// filenames, staging paths, or folder labels.
@MappableClass()
class WorkRunSummary with WorkRunSummaryMappable {
  const WorkRunSummary({
    required this.runId,
    required this.kind,
    required this.primaryBoxId,
    required this.boxIds,
    required this.status,
    required this.completed,
    required this.total,
    this.errorMessage,
  });

  final String runId;
  final WorkKind kind;
  final String primaryBoxId;
  final Set<String> boxIds;
  final WorkStatus status;
  final int completed;
  final int total;
  final String? errorMessage;

  bool get isActive =>
      status == WorkStatus.queued ||
      status == WorkStatus.running ||
      status == WorkStatus.cancelling;

  bool get isRunning =>
      status == WorkStatus.running || status == WorkStatus.cancelling;

  bool get isCancelling => status == WorkStatus.cancelling;

  ImportBatchProgress toBatchProgress() => ImportBatchProgress(
    boxId: primaryBoxId,
    completed: completed,
    total: total,
    isCancelling: isCancelling,
  );
}

/// Current RAM-only queue snapshot published by `workControllerProvider`.
@MappableClass()
class WorkQueueState with WorkQueueStateMappable {
  const WorkQueueState({this.runs = const []});

  final List<WorkRunSummary> runs;

  bool get hasActiveWork => runs.any((r) => r.isActive);

  /// Prefers an actively running run whose [WorkRunSummary.primaryBoxId]
  /// matches [boxId], falling back to the oldest queued run for [boxId].
  WorkRunSummary? activeRunForBox(String boxId) {
    WorkRunSummary? queued;
    for (final run in runs) {
      if (run.primaryBoxId != boxId || !run.isActive) continue;
      if (run.isRunning) return run;
      queued ??= run;
    }
    return queued;
  }
}
