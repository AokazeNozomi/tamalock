// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'unlock_box_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Riverpod controller for unlocking an encrypted `.tamalock` v2 vault via
/// Password or Hybrid ML-KEM-1024 + X25519 Biometrics.

@ProviderFor(UnlockBoxController)
final unlockBoxControllerProvider = UnlockBoxControllerFamily._();

/// Riverpod controller for unlocking an encrypted `.tamalock` v2 vault via
/// Password or Hybrid ML-KEM-1024 + X25519 Biometrics.
final class UnlockBoxControllerProvider
    extends $NotifierProvider<UnlockBoxController, UnlockBoxState> {
  /// Riverpod controller for unlocking an encrypted `.tamalock` v2 vault via
  /// Password or Hybrid ML-KEM-1024 + X25519 Biometrics.
  UnlockBoxControllerProvider._({
    required UnlockBoxControllerFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'unlockBoxControllerProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$unlockBoxControllerHash();

  @override
  String toString() {
    return r'unlockBoxControllerProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  UnlockBoxController create() => UnlockBoxController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(UnlockBoxState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<UnlockBoxState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is UnlockBoxControllerProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$unlockBoxControllerHash() =>
    r'23caf05fd6da7d0f14802c22f9a4da005fc4721f';

/// Riverpod controller for unlocking an encrypted `.tamalock` v2 vault via
/// Password or Hybrid ML-KEM-1024 + X25519 Biometrics.

final class UnlockBoxControllerFamily extends $Family
    with
        $ClassFamilyOverride<
          UnlockBoxController,
          UnlockBoxState,
          UnlockBoxState,
          UnlockBoxState,
          String
        > {
  UnlockBoxControllerFamily._()
    : super(
        retry: null,
        name: r'unlockBoxControllerProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Riverpod controller for unlocking an encrypted `.tamalock` v2 vault via
  /// Password or Hybrid ML-KEM-1024 + X25519 Biometrics.

  UnlockBoxControllerProvider call(String boxId) =>
      UnlockBoxControllerProvider._(argument: boxId, from: this);

  @override
  String toString() => r'unlockBoxControllerProvider';
}

/// Riverpod controller for unlocking an encrypted `.tamalock` v2 vault via
/// Password or Hybrid ML-KEM-1024 + X25519 Biometrics.

abstract class _$UnlockBoxController extends $Notifier<UnlockBoxState> {
  late final _$args = ref.$arg as String;
  String get boxId => _$args;

  UnlockBoxState build(String boxId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<UnlockBoxState, UnlockBoxState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<UnlockBoxState, UnlockBoxState>,
              UnlockBoxState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
