// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'vault_comic_service.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(vaultComicService)
final vaultComicServiceProvider = VaultComicServiceProvider._();

final class VaultComicServiceProvider
    extends
        $FunctionalProvider<
          VaultComicService,
          VaultComicService,
          VaultComicService
        >
    with $Provider<VaultComicService> {
  VaultComicServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'vaultComicServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$vaultComicServiceHash();

  @$internal
  @override
  $ProviderElement<VaultComicService> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  VaultComicService create(Ref ref) {
    return vaultComicService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(VaultComicService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<VaultComicService>(value),
    );
  }
}

String _$vaultComicServiceHash() => r'6b77c86688ee7bb836b0af9f10538229c3a892cc';
