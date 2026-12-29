// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'photo_viewer_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Riverpod controller for Tamalock's encrypted Photo Viewer with bounded
/// zeroizing RAM LRU caches for decoded photos and thumbnails, EXIF + CRDT
/// collection lookup, share/delete commands, and synchronous box-lock eviction.

@ProviderFor(PhotoViewerController)
final photoViewerControllerProvider = PhotoViewerControllerFamily._();

/// Riverpod controller for Tamalock's encrypted Photo Viewer with bounded
/// zeroizing RAM LRU caches for decoded photos and thumbnails, EXIF + CRDT
/// collection lookup, share/delete commands, and synchronous box-lock eviction.
final class PhotoViewerControllerProvider
    extends $NotifierProvider<PhotoViewerController, PhotoViewerState> {
  /// Riverpod controller for Tamalock's encrypted Photo Viewer with bounded
  /// zeroizing RAM LRU caches for decoded photos and thumbnails, EXIF + CRDT
  /// collection lookup, share/delete commands, and synchronous box-lock eviction.
  PhotoViewerControllerProvider._({
    required PhotoViewerControllerFamily super.from,
    required PhotoViewerArgs super.argument,
  }) : super(
         retry: null,
         name: r'photoViewerControllerProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$photoViewerControllerHash();

  @override
  String toString() {
    return r'photoViewerControllerProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  PhotoViewerController create() => PhotoViewerController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PhotoViewerState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PhotoViewerState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is PhotoViewerControllerProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$photoViewerControllerHash() =>
    r'8f0e606deba8d23c86fa4bbc6b09c483526df321';

/// Riverpod controller for Tamalock's encrypted Photo Viewer with bounded
/// zeroizing RAM LRU caches for decoded photos and thumbnails, EXIF + CRDT
/// collection lookup, share/delete commands, and synchronous box-lock eviction.

final class PhotoViewerControllerFamily extends $Family
    with
        $ClassFamilyOverride<
          PhotoViewerController,
          PhotoViewerState,
          PhotoViewerState,
          PhotoViewerState,
          PhotoViewerArgs
        > {
  PhotoViewerControllerFamily._()
    : super(
        retry: null,
        name: r'photoViewerControllerProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Riverpod controller for Tamalock's encrypted Photo Viewer with bounded
  /// zeroizing RAM LRU caches for decoded photos and thumbnails, EXIF + CRDT
  /// collection lookup, share/delete commands, and synchronous box-lock eviction.

  PhotoViewerControllerProvider call(PhotoViewerArgs args) =>
      PhotoViewerControllerProvider._(argument: args, from: this);

  @override
  String toString() => r'photoViewerControllerProvider';
}

/// Riverpod controller for Tamalock's encrypted Photo Viewer with bounded
/// zeroizing RAM LRU caches for decoded photos and thumbnails, EXIF + CRDT
/// collection lookup, share/delete commands, and synchronous box-lock eviction.

abstract class _$PhotoViewerController extends $Notifier<PhotoViewerState> {
  late final _$args = ref.$arg as PhotoViewerArgs;
  PhotoViewerArgs get args => _$args;

  PhotoViewerState build(PhotoViewerArgs args);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<PhotoViewerState, PhotoViewerState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<PhotoViewerState, PhotoViewerState>,
              PhotoViewerState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
