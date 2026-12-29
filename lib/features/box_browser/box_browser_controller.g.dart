// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'box_browser_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Derived visible item list replacing all manual `_cache*` fields. Recomputes
/// automatically whenever [boxBrowserControllerProvider] state or the box's
/// CRDT metadata revision changes.

@ProviderFor(boxBrowserVisibleItems)
final boxBrowserVisibleItemsProvider = BoxBrowserVisibleItemsFamily._();

/// Derived visible item list replacing all manual `_cache*` fields. Recomputes
/// automatically whenever [boxBrowserControllerProvider] state or the box's
/// CRDT metadata revision changes.

final class BoxBrowserVisibleItemsProvider
    extends
        $FunctionalProvider<List<VaultItem>, List<VaultItem>, List<VaultItem>>
    with $Provider<List<VaultItem>> {
  /// Derived visible item list replacing all manual `_cache*` fields. Recomputes
  /// automatically whenever [boxBrowserControllerProvider] state or the box's
  /// CRDT metadata revision changes.
  BoxBrowserVisibleItemsProvider._({
    required BoxBrowserVisibleItemsFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'boxBrowserVisibleItemsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$boxBrowserVisibleItemsHash();

  @override
  String toString() {
    return r'boxBrowserVisibleItemsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<List<VaultItem>> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  List<VaultItem> create(Ref ref) {
    final argument = this.argument as String;
    return boxBrowserVisibleItems(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<VaultItem> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<VaultItem>>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is BoxBrowserVisibleItemsProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$boxBrowserVisibleItemsHash() =>
    r'dbe5f494de5e06205e182aea3c4b94e124d0d1b3';

/// Derived visible item list replacing all manual `_cache*` fields. Recomputes
/// automatically whenever [boxBrowserControllerProvider] state or the box's
/// CRDT metadata revision changes.

final class BoxBrowserVisibleItemsFamily extends $Family
    with $FunctionalFamilyOverride<List<VaultItem>, String> {
  BoxBrowserVisibleItemsFamily._()
    : super(
        retry: null,
        name: r'boxBrowserVisibleItemsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Derived visible item list replacing all manual `_cache*` fields. Recomputes
  /// automatically whenever [boxBrowserControllerProvider] state or the box's
  /// CRDT metadata revision changes.

  BoxBrowserVisibleItemsProvider call(String boxId) =>
      BoxBrowserVisibleItemsProvider._(argument: boxId, from: this);

  @override
  String toString() => r'boxBrowserVisibleItemsProvider';
}

/// Riverpod controller for browsing, filtering, organizing, and batch-importing
/// items inside an unlocked `.tamalock` v2 box.

@ProviderFor(BoxBrowserController)
final boxBrowserControllerProvider = BoxBrowserControllerFamily._();

/// Riverpod controller for browsing, filtering, organizing, and batch-importing
/// items inside an unlocked `.tamalock` v2 box.
final class BoxBrowserControllerProvider
    extends $NotifierProvider<BoxBrowserController, BoxBrowserState> {
  /// Riverpod controller for browsing, filtering, organizing, and batch-importing
  /// items inside an unlocked `.tamalock` v2 box.
  BoxBrowserControllerProvider._({
    required BoxBrowserControllerFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'boxBrowserControllerProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$boxBrowserControllerHash();

  @override
  String toString() {
    return r'boxBrowserControllerProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  BoxBrowserController create() => BoxBrowserController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(BoxBrowserState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<BoxBrowserState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is BoxBrowserControllerProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$boxBrowserControllerHash() =>
    r'254eef22d6f81342a5bde842e44773985f57e153';

/// Riverpod controller for browsing, filtering, organizing, and batch-importing
/// items inside an unlocked `.tamalock` v2 box.

final class BoxBrowserControllerFamily extends $Family
    with
        $ClassFamilyOverride<
          BoxBrowserController,
          BoxBrowserState,
          BoxBrowserState,
          BoxBrowserState,
          String
        > {
  BoxBrowserControllerFamily._()
    : super(
        retry: null,
        name: r'boxBrowserControllerProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Riverpod controller for browsing, filtering, organizing, and batch-importing
  /// items inside an unlocked `.tamalock` v2 box.

  BoxBrowserControllerProvider call(String boxId) =>
      BoxBrowserControllerProvider._(argument: boxId, from: this);

  @override
  String toString() => r'boxBrowserControllerProvider';
}

/// Riverpod controller for browsing, filtering, organizing, and batch-importing
/// items inside an unlocked `.tamalock` v2 box.

abstract class _$BoxBrowserController extends $Notifier<BoxBrowserState> {
  late final _$args = ref.$arg as String;
  String get boxId => _$args;

  BoxBrowserState build(String boxId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<BoxBrowserState, BoxBrowserState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<BoxBrowserState, BoxBrowserState>,
              BoxBrowserState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
