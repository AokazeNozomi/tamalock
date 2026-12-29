// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'settings_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Riverpod controller for App Settings bridging [PreferencesController] and
/// [BoxCatalogController] synced-folder actions into lean Views.

@ProviderFor(SettingsController)
final settingsControllerProvider = SettingsControllerProvider._();

/// Riverpod controller for App Settings bridging [PreferencesController] and
/// [BoxCatalogController] synced-folder actions into lean Views.
final class SettingsControllerProvider
    extends $NotifierProvider<SettingsController, SettingsState> {
  /// Riverpod controller for App Settings bridging [PreferencesController] and
  /// [BoxCatalogController] synced-folder actions into lean Views.
  SettingsControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'settingsControllerProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$settingsControllerHash();

  @$internal
  @override
  SettingsController create() => SettingsController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SettingsState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SettingsState>(value),
    );
  }
}

String _$settingsControllerHash() =>
    r'f8a62f82b08e25981d55e358b35d8c9ecd6e4beb';

/// Riverpod controller for App Settings bridging [PreferencesController] and
/// [BoxCatalogController] synced-folder actions into lean Views.

abstract class _$SettingsController extends $Notifier<SettingsState> {
  SettingsState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<SettingsState, SettingsState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<SettingsState, SettingsState>,
              SettingsState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
