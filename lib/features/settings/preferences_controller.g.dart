// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'preferences_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// App-scoped Riverpod controller for non-sensitive [AppPreferences], keeping
/// OS screen-capture protection in sync without duplicate native calls.

@ProviderFor(PreferencesController)
final preferencesControllerProvider = PreferencesControllerProvider._();

/// App-scoped Riverpod controller for non-sensitive [AppPreferences], keeping
/// OS screen-capture protection in sync without duplicate native calls.
final class PreferencesControllerProvider
    extends $NotifierProvider<PreferencesController, AppPreferences> {
  /// App-scoped Riverpod controller for non-sensitive [AppPreferences], keeping
  /// OS screen-capture protection in sync without duplicate native calls.
  PreferencesControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'preferencesControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$preferencesControllerHash();

  @$internal
  @override
  PreferencesController create() => PreferencesController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AppPreferences value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AppPreferences>(value),
    );
  }
}

String _$preferencesControllerHash() =>
    r'044b2f7077a9963fe8b40936801b3300a3a4f0ba';

/// App-scoped Riverpod controller for non-sensitive [AppPreferences], keeping
/// OS screen-capture protection in sync without duplicate native calls.

abstract class _$PreferencesController extends $Notifier<AppPreferences> {
  AppPreferences build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AppPreferences, AppPreferences>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AppPreferences, AppPreferences>,
              AppPreferences,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
