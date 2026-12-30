// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'work_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Maximum number of disjoint-box background work runs executed simultaneously.

@ProviderFor(workConcurrencyLimit)
final workConcurrencyLimitProvider = WorkConcurrencyLimitProvider._();

/// Maximum number of disjoint-box background work runs executed simultaneously.

final class WorkConcurrencyLimitProvider
    extends $FunctionalProvider<int, int, int>
    with $Provider<int> {
  /// Maximum number of disjoint-box background work runs executed simultaneously.
  WorkConcurrencyLimitProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'workConcurrencyLimitProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$workConcurrencyLimitHash();

  @$internal
  @override
  $ProviderElement<int> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  int create(Ref ref) {
    return workConcurrencyLimit(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(int value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<int>(value),
    );
  }
}

String _$workConcurrencyLimitHash() =>
    r'2e5f956c66f4edf9a48321be03df98c2de25de9e';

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

@ProviderFor(WorkController)
final workControllerProvider = WorkControllerProvider._();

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
final class WorkControllerProvider
    extends $NotifierProvider<WorkController, WorkQueueState> {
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
  WorkControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'workControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$workControllerHash();

  @$internal
  @override
  WorkController create() => WorkController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(WorkQueueState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<WorkQueueState>(value),
    );
  }
}

String _$workControllerHash() => r'3f03f396c63558aa0f3880f461f91bbd40f44f50';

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

abstract class _$WorkController extends $Notifier<WorkQueueState> {
  WorkQueueState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<WorkQueueState, WorkQueueState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<WorkQueueState, WorkQueueState>,
              WorkQueueState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(workProgressForBox)
final workProgressForBoxProvider = WorkProgressForBoxFamily._();

final class WorkProgressForBoxProvider
    extends
        $FunctionalProvider<
          ImportBatchProgress?,
          ImportBatchProgress?,
          ImportBatchProgress?
        >
    with $Provider<ImportBatchProgress?> {
  WorkProgressForBoxProvider._({
    required WorkProgressForBoxFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'workProgressForBoxProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$workProgressForBoxHash();

  @override
  String toString() {
    return r'workProgressForBoxProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<ImportBatchProgress?> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ImportBatchProgress? create(Ref ref) {
    final argument = this.argument as String;
    return workProgressForBox(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ImportBatchProgress? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ImportBatchProgress?>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is WorkProgressForBoxProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$workProgressForBoxHash() =>
    r'b001d69cc7f2a832a7fdbfd98a26cfc457e1d39e';

final class WorkProgressForBoxFamily extends $Family
    with $FunctionalFamilyOverride<ImportBatchProgress?, String> {
  WorkProgressForBoxFamily._()
    : super(
        retry: null,
        name: r'workProgressForBoxProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  WorkProgressForBoxProvider call(String boxId) =>
      WorkProgressForBoxProvider._(argument: boxId, from: this);

  @override
  String toString() => r'workProgressForBoxProvider';
}

@ProviderFor(hasActiveWork)
final hasActiveWorkProvider = HasActiveWorkProvider._();

final class HasActiveWorkProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  HasActiveWorkProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'hasActiveWorkProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$hasActiveWorkHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return hasActiveWork(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$hasActiveWorkHash() => r'517920f28f5dd9e765276ff9e52ff9ac7b4bebab';
