// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_router.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// App-scoped Riverpod [AppRouter] wired with entry [BoxUnlockedGuard] and
/// live [RouterLockoutEffect] (subscribing after [boxModalLockoutObserverProvider]
/// so box-scoped modals evict before stacked pages).

@ProviderFor(appRouter)
final appRouterProvider = AppRouterProvider._();

/// App-scoped Riverpod [AppRouter] wired with entry [BoxUnlockedGuard] and
/// live [RouterLockoutEffect] (subscribing after [boxModalLockoutObserverProvider]
/// so box-scoped modals evict before stacked pages).

final class AppRouterProvider
    extends $FunctionalProvider<AppRouter, AppRouter, AppRouter>
    with $Provider<AppRouter> {
  /// App-scoped Riverpod [AppRouter] wired with entry [BoxUnlockedGuard] and
  /// live [RouterLockoutEffect] (subscribing after [boxModalLockoutObserverProvider]
  /// so box-scoped modals evict before stacked pages).
  AppRouterProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'appRouterProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$appRouterHash();

  @$internal
  @override
  $ProviderElement<AppRouter> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  AppRouter create(Ref ref) {
    return appRouter(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AppRouter value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AppRouter>(value),
    );
  }
}

String _$appRouterHash() => r'cedd065d9c006af0da39e9b115a671009d89e9ee';

/// Stable `RouterConfig` surviving theme/glass-profile changes.

@ProviderFor(appRouterConfig)
final appRouterConfigProvider = AppRouterConfigProvider._();

/// Stable `RouterConfig` surviving theme/glass-profile changes.

final class AppRouterConfigProvider
    extends
        $FunctionalProvider<
          RouterConfig<UrlState>,
          RouterConfig<UrlState>,
          RouterConfig<UrlState>
        >
    with $Provider<RouterConfig<UrlState>> {
  /// Stable `RouterConfig` surviving theme/glass-profile changes.
  AppRouterConfigProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'appRouterConfigProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$appRouterConfigHash();

  @$internal
  @override
  $ProviderElement<RouterConfig<UrlState>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  RouterConfig<UrlState> create(Ref ref) {
    return appRouterConfig(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(RouterConfig<UrlState> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<RouterConfig<UrlState>>(value),
    );
  }
}

String _$appRouterConfigHash() => r'b2fe361a72be4a1b46321ec680e5cfe0a0f3e1f0';
