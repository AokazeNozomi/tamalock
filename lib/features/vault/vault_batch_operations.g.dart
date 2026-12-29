// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'vault_batch_operations.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Temporary Pass 2C–2D Riverpod controller for non-blocking batch imports
/// (replaced by the declarative RAM-only `lib/features/work/` layer in Pass 2E).

@ProviderFor(BatchImportController)
final batchImportControllerProvider = BatchImportControllerProvider._();

/// Temporary Pass 2C–2D Riverpod controller for non-blocking batch imports
/// (replaced by the declarative RAM-only `lib/features/work/` layer in Pass 2E).
final class BatchImportControllerProvider
    extends $NotifierProvider<BatchImportController, ImportBatchProgress?> {
  /// Temporary Pass 2C–2D Riverpod controller for non-blocking batch imports
  /// (replaced by the declarative RAM-only `lib/features/work/` layer in Pass 2E).
  BatchImportControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'batchImportControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$batchImportControllerHash();

  @$internal
  @override
  BatchImportController create() => BatchImportController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ImportBatchProgress? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ImportBatchProgress?>(value),
    );
  }
}

String _$batchImportControllerHash() =>
    r'e360316f6b0ed80777b9721ceb403d3a05e90bd1';

/// Temporary Pass 2C–2D Riverpod controller for non-blocking batch imports
/// (replaced by the declarative RAM-only `lib/features/work/` layer in Pass 2E).

abstract class _$BatchImportController extends $Notifier<ImportBatchProgress?> {
  ImportBatchProgress? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<ImportBatchProgress?, ImportBatchProgress?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ImportBatchProgress?, ImportBatchProgress?>,
              ImportBatchProgress?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Temporary Pass 2C–2D Riverpod controller for cross-box re-encryption
/// transfers (replaced by RAM-only `lib/features/work/` in Pass 2E).

@ProviderFor(CrossBoxTransferController)
final crossBoxTransferControllerProvider =
    CrossBoxTransferControllerProvider._();

/// Temporary Pass 2C–2D Riverpod controller for cross-box re-encryption
/// transfers (replaced by RAM-only `lib/features/work/` in Pass 2E).
final class CrossBoxTransferControllerProvider
    extends
        $NotifierProvider<CrossBoxTransferController, ImportBatchProgress?> {
  /// Temporary Pass 2C–2D Riverpod controller for cross-box re-encryption
  /// transfers (replaced by RAM-only `lib/features/work/` in Pass 2E).
  CrossBoxTransferControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'crossBoxTransferControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$crossBoxTransferControllerHash();

  @$internal
  @override
  CrossBoxTransferController create() => CrossBoxTransferController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ImportBatchProgress? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ImportBatchProgress?>(value),
    );
  }
}

String _$crossBoxTransferControllerHash() =>
    r'461569cc226d9a736fda504fa47f6f875446dfe1';

/// Temporary Pass 2C–2D Riverpod controller for cross-box re-encryption
/// transfers (replaced by RAM-only `lib/features/work/` in Pass 2E).

abstract class _$CrossBoxTransferController
    extends $Notifier<ImportBatchProgress?> {
  ImportBatchProgress? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<ImportBatchProgress?, ImportBatchProgress?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ImportBatchProgress?, ImportBatchProgress?>,
              ImportBatchProgress?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
