// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'box_modal_lockout.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// App-scoped observer dismissing box-owned dialogs, context menus, and modal
/// sheets synchronously when their owning box locks.

@ProviderFor(boxModalLockoutObserver)
final boxModalLockoutObserverProvider = BoxModalLockoutObserverProvider._();

/// App-scoped observer dismissing box-owned dialogs, context menus, and modal
/// sheets synchronously when their owning box locks.

final class BoxModalLockoutObserverProvider
    extends
        $FunctionalProvider<
          BoxModalLockoutObserver,
          BoxModalLockoutObserver,
          BoxModalLockoutObserver
        >
    with $Provider<BoxModalLockoutObserver> {
  /// App-scoped observer dismissing box-owned dialogs, context menus, and modal
  /// sheets synchronously when their owning box locks.
  BoxModalLockoutObserverProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'boxModalLockoutObserverProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$boxModalLockoutObserverHash();

  @$internal
  @override
  $ProviderElement<BoxModalLockoutObserver> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  BoxModalLockoutObserver create(Ref ref) {
    return boxModalLockoutObserver(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(BoxModalLockoutObserver value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<BoxModalLockoutObserver>(value),
    );
  }
}

String _$boxModalLockoutObserverHash() =>
    r'b6c5a4adfec041fd45db85a3e211583dc6af7160';
