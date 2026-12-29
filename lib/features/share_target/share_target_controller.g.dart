// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'share_target_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Riverpod controller managing the **Save to Tamalock** Share Target flow:
/// box selection, inline unlock (password / biometric), nested destination
/// folder browsing & creation, and sequential streaming encrypted import with
/// partial-failure refresh flushing.

@ProviderFor(ShareTargetController)
final shareTargetControllerProvider = ShareTargetControllerFamily._();

/// Riverpod controller managing the **Save to Tamalock** Share Target flow:
/// box selection, inline unlock (password / biometric), nested destination
/// folder browsing & creation, and sequential streaming encrypted import with
/// partial-failure refresh flushing.
final class ShareTargetControllerProvider
    extends $NotifierProvider<ShareTargetController, ShareTargetState> {
  /// Riverpod controller managing the **Save to Tamalock** Share Target flow:
  /// box selection, inline unlock (password / biometric), nested destination
  /// folder browsing & creation, and sequential streaming encrypted import with
  /// partial-failure refresh flushing.
  ShareTargetControllerProvider._({
    required ShareTargetControllerFamily super.from,
    required ShareTargetArgs super.argument,
  }) : super(
         retry: null,
         name: r'shareTargetControllerProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$shareTargetControllerHash();

  @override
  String toString() {
    return r'shareTargetControllerProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  ShareTargetController create() => ShareTargetController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ShareTargetState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ShareTargetState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is ShareTargetControllerProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$shareTargetControllerHash() =>
    r'5d4ca4e6996fe5909976e081147b35bc10d5043c';

/// Riverpod controller managing the **Save to Tamalock** Share Target flow:
/// box selection, inline unlock (password / biometric), nested destination
/// folder browsing & creation, and sequential streaming encrypted import with
/// partial-failure refresh flushing.

final class ShareTargetControllerFamily extends $Family
    with
        $ClassFamilyOverride<
          ShareTargetController,
          ShareTargetState,
          ShareTargetState,
          ShareTargetState,
          ShareTargetArgs
        > {
  ShareTargetControllerFamily._()
    : super(
        retry: null,
        name: r'shareTargetControllerProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Riverpod controller managing the **Save to Tamalock** Share Target flow:
  /// box selection, inline unlock (password / biometric), nested destination
  /// folder browsing & creation, and sequential streaming encrypted import with
  /// partial-failure refresh flushing.

  ShareTargetControllerProvider call(ShareTargetArgs args) =>
      ShareTargetControllerProvider._(argument: args, from: this);

  @override
  String toString() => r'shareTargetControllerProvider';
}

/// Riverpod controller managing the **Save to Tamalock** Share Target flow:
/// box selection, inline unlock (password / biometric), nested destination
/// folder browsing & creation, and sequential streaming encrypted import with
/// partial-failure refresh flushing.

abstract class _$ShareTargetController extends $Notifier<ShareTargetState> {
  late final _$args = ref.$arg as ShareTargetArgs;
  ShareTargetArgs get args => _$args;

  ShareTargetState build(ShareTargetArgs args);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<ShareTargetState, ShareTargetState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ShareTargetState, ShareTargetState>,
              ShareTargetState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
