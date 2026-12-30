// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'vault_media_data_service.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(vaultMediaDataService)
final vaultMediaDataServiceProvider = VaultMediaDataServiceProvider._();

final class VaultMediaDataServiceProvider
    extends
        $FunctionalProvider<
          VaultMediaDataService,
          VaultMediaDataService,
          VaultMediaDataService
        >
    with $Provider<VaultMediaDataService> {
  VaultMediaDataServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'vaultMediaDataServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$vaultMediaDataServiceHash();

  @$internal
  @override
  $ProviderElement<VaultMediaDataService> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  VaultMediaDataService create(Ref ref) {
    return vaultMediaDataService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(VaultMediaDataService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<VaultMediaDataService>(value),
    );
  }
}

String _$vaultMediaDataServiceHash() =>
    r'e34fd1b535f1cc62d7862cae8bbe3ed8680d50c6';
