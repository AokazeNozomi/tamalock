// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'create_box_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Riverpod controller for creating a new Post-Quantum v2 `.tamalock` vault.

@ProviderFor(CreateBoxController)
final createBoxControllerProvider = CreateBoxControllerProvider._();

/// Riverpod controller for creating a new Post-Quantum v2 `.tamalock` vault.
final class CreateBoxControllerProvider
    extends $NotifierProvider<CreateBoxController, CreateBoxState> {
  /// Riverpod controller for creating a new Post-Quantum v2 `.tamalock` vault.
  CreateBoxControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'createBoxControllerProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$createBoxControllerHash();

  @$internal
  @override
  CreateBoxController create() => CreateBoxController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(CreateBoxState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<CreateBoxState>(value),
    );
  }
}

String _$createBoxControllerHash() =>
    r'24cd1005d17f1e50b8f91c4914895b0fb6554429';

/// Riverpod controller for creating a new Post-Quantum v2 `.tamalock` vault.

abstract class _$CreateBoxController extends $Notifier<CreateBoxState> {
  CreateBoxState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<CreateBoxState, CreateBoxState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<CreateBoxState, CreateBoxState>,
              CreateBoxState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
