// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'vault_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(platformBridge)
final platformBridgeProvider = PlatformBridgeProvider._();

final class PlatformBridgeProvider
    extends
        $FunctionalProvider<
          TamalockPlatformBridge,
          TamalockPlatformBridge,
          TamalockPlatformBridge
        >
    with $Provider<TamalockPlatformBridge> {
  PlatformBridgeProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'platformBridgeProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$platformBridgeHash();

  @$internal
  @override
  $ProviderElement<TamalockPlatformBridge> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  TamalockPlatformBridge create(Ref ref) {
    return platformBridge(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TamalockPlatformBridge value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TamalockPlatformBridge>(value),
    );
  }
}

String _$platformBridgeHash() => r'59e2c04b42d5bd595ef53be62f21dd92e055ce2a';

@ProviderFor(vaultEnvironmentClient)
final vaultEnvironmentClientProvider = VaultEnvironmentClientProvider._();

final class VaultEnvironmentClientProvider
    extends
        $FunctionalProvider<
          VaultEnvironmentClient,
          VaultEnvironmentClient,
          VaultEnvironmentClient
        >
    with $Provider<VaultEnvironmentClient> {
  VaultEnvironmentClientProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'vaultEnvironmentClientProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$vaultEnvironmentClientHash();

  @$internal
  @override
  $ProviderElement<VaultEnvironmentClient> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  VaultEnvironmentClient create(Ref ref) {
    return vaultEnvironmentClient(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(VaultEnvironmentClient value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<VaultEnvironmentClient>(value),
    );
  }
}

String _$vaultEnvironmentClientHash() =>
    r'38ad5bcbe1522becdcc05476a94c53a7c5b35779';

@ProviderFor(biometricKeystoreClient)
final biometricKeystoreClientProvider = BiometricKeystoreClientProvider._();

final class BiometricKeystoreClientProvider
    extends
        $FunctionalProvider<
          BiometricKeystoreClient,
          BiometricKeystoreClient,
          BiometricKeystoreClient
        >
    with $Provider<BiometricKeystoreClient> {
  BiometricKeystoreClientProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'biometricKeystoreClientProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$biometricKeystoreClientHash();

  @$internal
  @override
  $ProviderElement<BiometricKeystoreClient> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  BiometricKeystoreClient create(Ref ref) {
    return biometricKeystoreClient(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(BiometricKeystoreClient value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<BiometricKeystoreClient>(value),
    );
  }
}

String _$biometricKeystoreClientHash() =>
    r'cf6683f95649634547bd1ab8956629e8dae0f1a3';

@ProviderFor(mediaImportClient)
final mediaImportClientProvider = MediaImportClientProvider._();

final class MediaImportClientProvider
    extends
        $FunctionalProvider<
          MediaImportClient,
          MediaImportClient,
          MediaImportClient
        >
    with $Provider<MediaImportClient> {
  MediaImportClientProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'mediaImportClientProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$mediaImportClientHash();

  @$internal
  @override
  $ProviderElement<MediaImportClient> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  MediaImportClient create(Ref ref) {
    return mediaImportClient(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(MediaImportClient value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<MediaImportClient>(value),
    );
  }
}

String _$mediaImportClientHash() => r'8e89b6a221375425d8958c66524d74c9d8dda41e';

@ProviderFor(systemIntegrationClient)
final systemIntegrationClientProvider = SystemIntegrationClientProvider._();

final class SystemIntegrationClientProvider
    extends
        $FunctionalProvider<
          SystemIntegrationClient,
          SystemIntegrationClient,
          SystemIntegrationClient
        >
    with $Provider<SystemIntegrationClient> {
  SystemIntegrationClientProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'systemIntegrationClientProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$systemIntegrationClientHash();

  @$internal
  @override
  $ProviderElement<SystemIntegrationClient> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  SystemIntegrationClient create(Ref ref) {
    return systemIntegrationClient(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SystemIntegrationClient value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SystemIntegrationClient>(value),
    );
  }
}

String _$systemIntegrationClientHash() =>
    r'20106dce49e778c83286e9676bb4184320646c0d';

@ProviderFor(appleMediaClient)
final appleMediaClientProvider = AppleMediaClientProvider._();

final class AppleMediaClientProvider
    extends
        $FunctionalProvider<
          AppleMediaClient,
          AppleMediaClient,
          AppleMediaClient
        >
    with $Provider<AppleMediaClient> {
  AppleMediaClientProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'appleMediaClientProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$appleMediaClientHash();

  @$internal
  @override
  $ProviderElement<AppleMediaClient> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  AppleMediaClient create(Ref ref) {
    return appleMediaClient(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AppleMediaClient value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AppleMediaClient>(value),
    );
  }
}

String _$appleMediaClientHash() => r'b5d229948e94ed0e55075036956c6bacf334ff5e';

@ProviderFor(nativeHostEventsClient)
final nativeHostEventsClientProvider = NativeHostEventsClientProvider._();

final class NativeHostEventsClientProvider
    extends
        $FunctionalProvider<
          NativeHostEventsClient,
          NativeHostEventsClient,
          NativeHostEventsClient
        >
    with $Provider<NativeHostEventsClient> {
  NativeHostEventsClientProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'nativeHostEventsClientProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$nativeHostEventsClientHash();

  @$internal
  @override
  $ProviderElement<NativeHostEventsClient> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  NativeHostEventsClient create(Ref ref) {
    return nativeHostEventsClient(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(NativeHostEventsClient value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<NativeHostEventsClient>(value),
    );
  }
}

String _$nativeHostEventsClientHash() =>
    r'883ce119c89afba764d52802acec283ee3a6f4f4';

@ProviderFor(preferencesStore)
final preferencesStoreProvider = PreferencesStoreProvider._();

final class PreferencesStoreProvider
    extends
        $FunctionalProvider<
          PreferencesStore,
          PreferencesStore,
          PreferencesStore
        >
    with $Provider<PreferencesStore> {
  PreferencesStoreProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'preferencesStoreProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$preferencesStoreHash();

  @$internal
  @override
  $ProviderElement<PreferencesStore> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  PreferencesStore create(Ref ref) {
    return preferencesStore(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PreferencesStore value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PreferencesStore>(value),
    );
  }
}

String _$preferencesStoreHash() => r'd7144f072e9c24b00002843ed792383e2c23fbdb';

@ProviderFor(boxLabelStore)
final boxLabelStoreProvider = BoxLabelStoreProvider._();

final class BoxLabelStoreProvider
    extends $FunctionalProvider<BoxLabelStore, BoxLabelStore, BoxLabelStore>
    with $Provider<BoxLabelStore> {
  BoxLabelStoreProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'boxLabelStoreProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$boxLabelStoreHash();

  @$internal
  @override
  $ProviderElement<BoxLabelStore> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  BoxLabelStore create(Ref ref) {
    return boxLabelStore(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(BoxLabelStore value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<BoxLabelStore>(value),
    );
  }
}

String _$boxLabelStoreHash() => r'48c31500248cb470dcad2d6d4c520a3c6f0c201b';

@ProviderFor(vaultStoreOverride)
final vaultStoreOverrideProvider = VaultStoreOverrideProvider._();

final class VaultStoreOverrideProvider
    extends
        $FunctionalProvider<
          TamalockBundleStore?,
          TamalockBundleStore?,
          TamalockBundleStore?
        >
    with $Provider<TamalockBundleStore?> {
  VaultStoreOverrideProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'vaultStoreOverrideProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$vaultStoreOverrideHash();

  @$internal
  @override
  $ProviderElement<TamalockBundleStore?> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  TamalockBundleStore? create(Ref ref) {
    return vaultStoreOverride(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TamalockBundleStore? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TamalockBundleStore?>(value),
    );
  }
}

String _$vaultStoreOverrideHash() =>
    r'574b372f56fd7afc744e3024b6d94ab8b23670cc';

@ProviderFor(initialCapabilitiesOverride)
final initialCapabilitiesOverrideProvider =
    InitialCapabilitiesOverrideProvider._();

final class InitialCapabilitiesOverrideProvider
    extends
        $FunctionalProvider<
          VaultCapabilities?,
          VaultCapabilities?,
          VaultCapabilities?
        >
    with $Provider<VaultCapabilities?> {
  InitialCapabilitiesOverrideProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'initialCapabilitiesOverrideProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$initialCapabilitiesOverrideHash();

  @$internal
  @override
  $ProviderElement<VaultCapabilities?> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  VaultCapabilities? create(Ref ref) {
    return initialCapabilitiesOverride(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(VaultCapabilities? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<VaultCapabilities?>(value),
    );
  }
}

String _$initialCapabilitiesOverrideHash() =>
    r'71c3d635d51f3b7e73586ed1363af9c385a9266c';

@ProviderFor(renderCacheEvictor)
final renderCacheEvictorProvider = RenderCacheEvictorProvider._();

final class RenderCacheEvictorProvider
    extends $FunctionalProvider<VoidCallback, VoidCallback, VoidCallback>
    with $Provider<VoidCallback> {
  RenderCacheEvictorProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'renderCacheEvictorProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$renderCacheEvictorHash();

  @$internal
  @override
  $ProviderElement<VoidCallback> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  VoidCallback create(Ref ref) {
    return renderCacheEvictor(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(VoidCallback value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<VoidCallback>(value),
    );
  }
}

String _$renderCacheEvictorHash() =>
    r'fcac5b90ce5fe1fb513ce7c8ad3d0ed9d5fdc4fd';

@ProviderFor(bindNativeDropChannel)
final bindNativeDropChannelProvider = BindNativeDropChannelProvider._();

final class BindNativeDropChannelProvider
    extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  BindNativeDropChannelProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'bindNativeDropChannelProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$bindNativeDropChannelHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return bindNativeDropChannel(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$bindNativeDropChannelHash() =>
    r'76775b349a073e0900fe15563eb2799176090e91';

@ProviderFor(bindNativeShareTargetChannel)
final bindNativeShareTargetChannelProvider =
    BindNativeShareTargetChannelProvider._();

final class BindNativeShareTargetChannelProvider
    extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  BindNativeShareTargetChannelProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'bindNativeShareTargetChannelProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$bindNativeShareTargetChannelHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return bindNativeShareTargetChannel(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$bindNativeShareTargetChannelHash() =>
    r'ef2b131f9bd6cbc5e5ee7f7ff2f2c95aa282db3f';

@ProviderFor(externalDragExporter)
final externalDragExporterProvider = ExternalDragExporterProvider._();

final class ExternalDragExporterProvider
    extends
        $FunctionalProvider<
          VaultExternalDragExporter,
          VaultExternalDragExporter,
          VaultExternalDragExporter
        >
    with $Provider<VaultExternalDragExporter> {
  ExternalDragExporterProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'externalDragExporterProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$externalDragExporterHash();

  @$internal
  @override
  $ProviderElement<VaultExternalDragExporter> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  VaultExternalDragExporter create(Ref ref) {
    return externalDragExporter(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(VaultExternalDragExporter value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<VaultExternalDragExporter>(value),
    );
  }
}

String _$externalDragExporterHash() =>
    r'9e43e9ff1cb2dfd12880a51aeec8dd6216664aa0';

@ProviderFor(desktopDropService)
final desktopDropServiceProvider = DesktopDropServiceProvider._();

final class DesktopDropServiceProvider
    extends
        $FunctionalProvider<
          DesktopDropService,
          DesktopDropService,
          DesktopDropService
        >
    with $Provider<DesktopDropService> {
  DesktopDropServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'desktopDropServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$desktopDropServiceHash();

  @$internal
  @override
  $ProviderElement<DesktopDropService> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  DesktopDropService create(Ref ref) {
    return desktopDropService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DesktopDropService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DesktopDropService>(value),
    );
  }
}

String _$desktopDropServiceHash() =>
    r'083fc8b42b81227f7611ba72b5276debd1c52243';

@ProviderFor(shareTargetService)
final shareTargetServiceProvider = ShareTargetServiceProvider._();

final class ShareTargetServiceProvider
    extends
        $FunctionalProvider<
          ShareTargetService,
          ShareTargetService,
          ShareTargetService
        >
    with $Provider<ShareTargetService> {
  ShareTargetServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'shareTargetServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$shareTargetServiceHash();

  @$internal
  @override
  $ProviderElement<ShareTargetService> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ShareTargetService create(Ref ref) {
    return shareTargetService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ShareTargetService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ShareTargetService>(value),
    );
  }
}

String _$shareTargetServiceHash() =>
    r'25bab6eca0b8287950de110015d05f691a5144ba';
