// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'manga_reader_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Riverpod controller for Tamalock's encrypted Manga Reader:
/// - Persists **global LG1 reader defaults** (Backdrop, Filter, Pillarbox,
///   Crop Borders, Page Turn, Tap Zones, app-wide `4↔6↔8` Pages grid) in
///   [PreferencesController]
/// - Persists **per-book CRDT overrides** (`pageIndex`, `ReadingDirection`,
///   `PageLayoutMode`, `separateCover`, `PageBookmark`s, `WideSpreadOverride`s)
///   in encrypted `meta/<device>.tmm` logs via [VaultComicService].

@ProviderFor(MangaReaderController)
final mangaReaderControllerProvider = MangaReaderControllerFamily._();

/// Riverpod controller for Tamalock's encrypted Manga Reader:
/// - Persists **global LG1 reader defaults** (Backdrop, Filter, Pillarbox,
///   Crop Borders, Page Turn, Tap Zones, app-wide `4↔6↔8` Pages grid) in
///   [PreferencesController]
/// - Persists **per-book CRDT overrides** (`pageIndex`, `ReadingDirection`,
///   `PageLayoutMode`, `separateCover`, `PageBookmark`s, `WideSpreadOverride`s)
///   in encrypted `meta/<device>.tmm` logs via [VaultComicService].
final class MangaReaderControllerProvider
    extends $NotifierProvider<MangaReaderController, MangaReaderState> {
  /// Riverpod controller for Tamalock's encrypted Manga Reader:
  /// - Persists **global LG1 reader defaults** (Backdrop, Filter, Pillarbox,
  ///   Crop Borders, Page Turn, Tap Zones, app-wide `4↔6↔8` Pages grid) in
  ///   [PreferencesController]
  /// - Persists **per-book CRDT overrides** (`pageIndex`, `ReadingDirection`,
  ///   `PageLayoutMode`, `separateCover`, `PageBookmark`s, `WideSpreadOverride`s)
  ///   in encrypted `meta/<device>.tmm` logs via [VaultComicService].
  MangaReaderControllerProvider._({
    required MangaReaderControllerFamily super.from,
    required MangaReaderArgs super.argument,
  }) : super(
         retry: null,
         name: r'mangaReaderControllerProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$mangaReaderControllerHash();

  @override
  String toString() {
    return r'mangaReaderControllerProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  MangaReaderController create() => MangaReaderController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(MangaReaderState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<MangaReaderState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is MangaReaderControllerProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$mangaReaderControllerHash() =>
    r'a25a604fcde305c349d506003bc200a9549fbfab';

/// Riverpod controller for Tamalock's encrypted Manga Reader:
/// - Persists **global LG1 reader defaults** (Backdrop, Filter, Pillarbox,
///   Crop Borders, Page Turn, Tap Zones, app-wide `4↔6↔8` Pages grid) in
///   [PreferencesController]
/// - Persists **per-book CRDT overrides** (`pageIndex`, `ReadingDirection`,
///   `PageLayoutMode`, `separateCover`, `PageBookmark`s, `WideSpreadOverride`s)
///   in encrypted `meta/<device>.tmm` logs via [VaultComicService].

final class MangaReaderControllerFamily extends $Family
    with
        $ClassFamilyOverride<
          MangaReaderController,
          MangaReaderState,
          MangaReaderState,
          MangaReaderState,
          MangaReaderArgs
        > {
  MangaReaderControllerFamily._()
    : super(
        retry: null,
        name: r'mangaReaderControllerProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Riverpod controller for Tamalock's encrypted Manga Reader:
  /// - Persists **global LG1 reader defaults** (Backdrop, Filter, Pillarbox,
  ///   Crop Borders, Page Turn, Tap Zones, app-wide `4↔6↔8` Pages grid) in
  ///   [PreferencesController]
  /// - Persists **per-book CRDT overrides** (`pageIndex`, `ReadingDirection`,
  ///   `PageLayoutMode`, `separateCover`, `PageBookmark`s, `WideSpreadOverride`s)
  ///   in encrypted `meta/<device>.tmm` logs via [VaultComicService].

  MangaReaderControllerProvider call(MangaReaderArgs args) =>
      MangaReaderControllerProvider._(argument: args, from: this);

  @override
  String toString() => r'mangaReaderControllerProvider';
}

/// Riverpod controller for Tamalock's encrypted Manga Reader:
/// - Persists **global LG1 reader defaults** (Backdrop, Filter, Pillarbox,
///   Crop Borders, Page Turn, Tap Zones, app-wide `4↔6↔8` Pages grid) in
///   [PreferencesController]
/// - Persists **per-book CRDT overrides** (`pageIndex`, `ReadingDirection`,
///   `PageLayoutMode`, `separateCover`, `PageBookmark`s, `WideSpreadOverride`s)
///   in encrypted `meta/<device>.tmm` logs via [VaultComicService].

abstract class _$MangaReaderController extends $Notifier<MangaReaderState> {
  late final _$args = ref.$arg as MangaReaderArgs;
  MangaReaderArgs get args => _$args;

  MangaReaderState build(MangaReaderArgs args);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<MangaReaderState, MangaReaderState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<MangaReaderState, MangaReaderState>,
              MangaReaderState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
