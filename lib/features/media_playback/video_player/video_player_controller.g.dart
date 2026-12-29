// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'video_player_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Encrypted Riverpod Video Player controller backed by [EncryptedMediaSession],
/// [MpvTrackBridge], [MediaClipStore], and [VaultMediaDataService].

@ProviderFor(VideoPlayerController)
final videoPlayerControllerProvider = VideoPlayerControllerFamily._();

/// Encrypted Riverpod Video Player controller backed by [EncryptedMediaSession],
/// [MpvTrackBridge], [MediaClipStore], and [VaultMediaDataService].
final class VideoPlayerControllerProvider
    extends $NotifierProvider<VideoPlayerController, VideoPlayerState> {
  /// Encrypted Riverpod Video Player controller backed by [EncryptedMediaSession],
  /// [MpvTrackBridge], [MediaClipStore], and [VaultMediaDataService].
  VideoPlayerControllerProvider._({
    required VideoPlayerControllerFamily super.from,
    required VideoPlayerArgs super.argument,
  }) : super(
         retry: null,
         name: r'videoPlayerControllerProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$videoPlayerControllerHash();

  @override
  String toString() {
    return r'videoPlayerControllerProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  VideoPlayerController create() => VideoPlayerController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(VideoPlayerState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<VideoPlayerState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is VideoPlayerControllerProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$videoPlayerControllerHash() =>
    r'1bc43d04e225a39ef031fb76f67f10b6562464ff';

/// Encrypted Riverpod Video Player controller backed by [EncryptedMediaSession],
/// [MpvTrackBridge], [MediaClipStore], and [VaultMediaDataService].

final class VideoPlayerControllerFamily extends $Family
    with
        $ClassFamilyOverride<
          VideoPlayerController,
          VideoPlayerState,
          VideoPlayerState,
          VideoPlayerState,
          VideoPlayerArgs
        > {
  VideoPlayerControllerFamily._()
    : super(
        retry: null,
        name: r'videoPlayerControllerProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Encrypted Riverpod Video Player controller backed by [EncryptedMediaSession],
  /// [MpvTrackBridge], [MediaClipStore], and [VaultMediaDataService].

  VideoPlayerControllerProvider call(VideoPlayerArgs args) =>
      VideoPlayerControllerProvider._(argument: args, from: this);

  @override
  String toString() => r'videoPlayerControllerProvider';
}

/// Encrypted Riverpod Video Player controller backed by [EncryptedMediaSession],
/// [MpvTrackBridge], [MediaClipStore], and [VaultMediaDataService].

abstract class _$VideoPlayerController extends $Notifier<VideoPlayerState> {
  late final _$args = ref.$arg as VideoPlayerArgs;
  VideoPlayerArgs get args => _$args;

  VideoPlayerState build(VideoPlayerArgs args);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<VideoPlayerState, VideoPlayerState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<VideoPlayerState, VideoPlayerState>,
              VideoPlayerState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
