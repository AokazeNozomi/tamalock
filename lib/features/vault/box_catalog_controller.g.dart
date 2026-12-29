// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'box_catalog_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Root Riverpod controller owning the `.tamalock` v2 bundle store, unlocked
/// RAM box sessions, encrypted metadata log sync, comic reader sessions, and
/// synchronous lock-time teardown notifications via [onBoxLocking].

@ProviderFor(BoxCatalogController)
final boxCatalogControllerProvider = BoxCatalogControllerProvider._();

/// Root Riverpod controller owning the `.tamalock` v2 bundle store, unlocked
/// RAM box sessions, encrypted metadata log sync, comic reader sessions, and
/// synchronous lock-time teardown notifications via [onBoxLocking].
final class BoxCatalogControllerProvider
    extends $NotifierProvider<BoxCatalogController, BoxCatalogState> {
  /// Root Riverpod controller owning the `.tamalock` v2 bundle store, unlocked
  /// RAM box sessions, encrypted metadata log sync, comic reader sessions, and
  /// synchronous lock-time teardown notifications via [onBoxLocking].
  BoxCatalogControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'boxCatalogControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$boxCatalogControllerHash();

  @$internal
  @override
  BoxCatalogController create() => BoxCatalogController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(BoxCatalogState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<BoxCatalogState>(value),
    );
  }
}

String _$boxCatalogControllerHash() =>
    r'684b1957c4ea60d3b4f12a86d07ef75f36b1e9c9';

/// Root Riverpod controller owning the `.tamalock` v2 bundle store, unlocked
/// RAM box sessions, encrypted metadata log sync, comic reader sessions, and
/// synchronous lock-time teardown notifications via [onBoxLocking].

abstract class _$BoxCatalogController extends $Notifier<BoxCatalogState> {
  BoxCatalogState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<BoxCatalogState, BoxCatalogState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<BoxCatalogState, BoxCatalogState>,
              BoxCatalogState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(vaultCapabilities)
final vaultCapabilitiesProvider = VaultCapabilitiesProvider._();

final class VaultCapabilitiesProvider
    extends
        $FunctionalProvider<
          VaultCapabilities,
          VaultCapabilities,
          VaultCapabilities
        >
    with $Provider<VaultCapabilities> {
  VaultCapabilitiesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'vaultCapabilitiesProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$vaultCapabilitiesHash();

  @$internal
  @override
  $ProviderElement<VaultCapabilities> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  VaultCapabilities create(Ref ref) {
    return vaultCapabilities(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(VaultCapabilities value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<VaultCapabilities>(value),
    );
  }
}

String _$vaultCapabilitiesHash() => r'fb9ca664a98c36bc4a735ebeee62725e2701c630';

@ProviderFor(vaultBoxes)
final vaultBoxesProvider = VaultBoxesProvider._();

final class VaultBoxesProvider
    extends
        $FunctionalProvider<
          List<BoxSummary>,
          List<BoxSummary>,
          List<BoxSummary>
        >
    with $Provider<List<BoxSummary>> {
  VaultBoxesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'vaultBoxesProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$vaultBoxesHash();

  @$internal
  @override
  $ProviderElement<List<BoxSummary>> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  List<BoxSummary> create(Ref ref) {
    return vaultBoxes(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<BoxSummary> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<BoxSummary>>(value),
    );
  }
}

String _$vaultBoxesHash() => r'8a35349223b7ba431016cb9d6109d5e88d6e81a8';

@ProviderFor(boxSummary)
final boxSummaryProvider = BoxSummaryFamily._();

final class BoxSummaryProvider
    extends $FunctionalProvider<BoxSummary?, BoxSummary?, BoxSummary?>
    with $Provider<BoxSummary?> {
  BoxSummaryProvider._({
    required BoxSummaryFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'boxSummaryProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$boxSummaryHash();

  @override
  String toString() {
    return r'boxSummaryProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<BoxSummary?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  BoxSummary? create(Ref ref) {
    final argument = this.argument as String;
    return boxSummary(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(BoxSummary? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<BoxSummary?>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is BoxSummaryProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$boxSummaryHash() => r'ff303750d2ca6424d554ed37d09b8b7f820749b6';

final class BoxSummaryFamily extends $Family
    with $FunctionalFamilyOverride<BoxSummary?, String> {
  BoxSummaryFamily._()
    : super(
        retry: null,
        name: r'boxSummaryProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  BoxSummaryProvider call(String boxId) =>
      BoxSummaryProvider._(argument: boxId, from: this);

  @override
  String toString() => r'boxSummaryProvider';
}

@ProviderFor(isBoxUnlocked)
final isBoxUnlockedProvider = IsBoxUnlockedFamily._();

final class IsBoxUnlockedProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  IsBoxUnlockedProvider._({
    required IsBoxUnlockedFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'isBoxUnlockedProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$isBoxUnlockedHash();

  @override
  String toString() {
    return r'isBoxUnlockedProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    final argument = this.argument as String;
    return isBoxUnlocked(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is IsBoxUnlockedProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$isBoxUnlockedHash() => r'1e416fc43f33d51c606f99ebd3b12c1149eddd30';

final class IsBoxUnlockedFamily extends $Family
    with $FunctionalFamilyOverride<bool, String> {
  IsBoxUnlockedFamily._()
    : super(
        retry: null,
        name: r'isBoxUnlockedProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  IsBoxUnlockedProvider call(String boxId) =>
      IsBoxUnlockedProvider._(argument: boxId, from: this);

  @override
  String toString() => r'isBoxUnlockedProvider';
}

@ProviderFor(hasAnyUnlockedBox)
final hasAnyUnlockedBoxProvider = HasAnyUnlockedBoxProvider._();

final class HasAnyUnlockedBoxProvider
    extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  HasAnyUnlockedBoxProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'hasAnyUnlockedBoxProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$hasAnyUnlockedBoxHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return hasAnyUnlockedBox(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$hasAnyUnlockedBoxHash() => r'5c96574777ef846ac57e0ecd47a168f1868cd3cd';

@ProviderFor(boxMetadataRevision)
final boxMetadataRevisionProvider = BoxMetadataRevisionFamily._();

final class BoxMetadataRevisionProvider
    extends $FunctionalProvider<int, int, int>
    with $Provider<int> {
  BoxMetadataRevisionProvider._({
    required BoxMetadataRevisionFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'boxMetadataRevisionProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$boxMetadataRevisionHash();

  @override
  String toString() {
    return r'boxMetadataRevisionProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<int> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  int create(Ref ref) {
    final argument = this.argument as String;
    return boxMetadataRevision(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(int value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<int>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is BoxMetadataRevisionProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$boxMetadataRevisionHash() =>
    r'6150304d98c0122edc3e86c42b1ef32624c14fd9';

final class BoxMetadataRevisionFamily extends $Family
    with $FunctionalFamilyOverride<int, String> {
  BoxMetadataRevisionFamily._()
    : super(
        retry: null,
        name: r'boxMetadataRevisionProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  BoxMetadataRevisionProvider call(String boxId) =>
      BoxMetadataRevisionProvider._(argument: boxId, from: this);

  @override
  String toString() => r'boxMetadataRevisionProvider';
}
