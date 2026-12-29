// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'box_settings_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Riverpod controller for per-box General & Security settings (rename, storage
/// location, bundle size, instant password rotation, PQ biometric toggle,
/// export, delete).

@ProviderFor(BoxSettingsController)
final boxSettingsControllerProvider = BoxSettingsControllerFamily._();

/// Riverpod controller for per-box General & Security settings (rename, storage
/// location, bundle size, instant password rotation, PQ biometric toggle,
/// export, delete).
final class BoxSettingsControllerProvider
    extends $NotifierProvider<BoxSettingsController, BoxSettingsState> {
  /// Riverpod controller for per-box General & Security settings (rename, storage
  /// location, bundle size, instant password rotation, PQ biometric toggle,
  /// export, delete).
  BoxSettingsControllerProvider._({
    required BoxSettingsControllerFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'boxSettingsControllerProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$boxSettingsControllerHash();

  @override
  String toString() {
    return r'boxSettingsControllerProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  BoxSettingsController create() => BoxSettingsController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(BoxSettingsState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<BoxSettingsState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is BoxSettingsControllerProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$boxSettingsControllerHash() =>
    r'b1bcc1d62df0a33b1b2c5da27581079e50a07c10';

/// Riverpod controller for per-box General & Security settings (rename, storage
/// location, bundle size, instant password rotation, PQ biometric toggle,
/// export, delete).

final class BoxSettingsControllerFamily extends $Family
    with
        $ClassFamilyOverride<
          BoxSettingsController,
          BoxSettingsState,
          BoxSettingsState,
          BoxSettingsState,
          String
        > {
  BoxSettingsControllerFamily._()
    : super(
        retry: null,
        name: r'boxSettingsControllerProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Riverpod controller for per-box General & Security settings (rename, storage
  /// location, bundle size, instant password rotation, PQ biometric toggle,
  /// export, delete).

  BoxSettingsControllerProvider call(String boxId) =>
      BoxSettingsControllerProvider._(argument: boxId, from: this);

  @override
  String toString() => r'boxSettingsControllerProvider';
}

/// Riverpod controller for per-box General & Security settings (rename, storage
/// location, bundle size, instant password rotation, PQ biometric toggle,
/// export, delete).

abstract class _$BoxSettingsController extends $Notifier<BoxSettingsState> {
  late final _$args = ref.$arg as String;
  String get boxId => _$args;

  BoxSettingsState build(String boxId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<BoxSettingsState, BoxSettingsState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<BoxSettingsState, BoxSettingsState>,
              BoxSettingsState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
