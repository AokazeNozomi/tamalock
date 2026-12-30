// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'vault_items_service.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(vaultItemsService)
final vaultItemsServiceProvider = VaultItemsServiceProvider._();

final class VaultItemsServiceProvider
    extends
        $FunctionalProvider<
          VaultItemsService,
          VaultItemsService,
          VaultItemsService
        >
    with $Provider<VaultItemsService> {
  VaultItemsServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'vaultItemsServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$vaultItemsServiceHash();

  @$internal
  @override
  $ProviderElement<VaultItemsService> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  VaultItemsService create(Ref ref) {
    return vaultItemsService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(VaultItemsService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<VaultItemsService>(value),
    );
  }
}

String _$vaultItemsServiceHash() => r'6f04322f50236b928f9ead6fa71ab533b937d333';
