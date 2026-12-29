// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'audio_playback_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// App-scoped Riverpod audio playback controller using [EncryptedMediaSession]
/// and [MediaClipStore] with isolated high-frequency position updates and
/// isolated sleep-timer countdown ticks.

@ProviderFor(AudioPlaybackController)
final audioPlaybackControllerProvider = AudioPlaybackControllerProvider._();

/// App-scoped Riverpod audio playback controller using [EncryptedMediaSession]
/// and [MediaClipStore] with isolated high-frequency position updates and
/// isolated sleep-timer countdown ticks.
final class AudioPlaybackControllerProvider
    extends $NotifierProvider<AudioPlaybackController, AudioPlaybackState> {
  /// App-scoped Riverpod audio playback controller using [EncryptedMediaSession]
  /// and [MediaClipStore] with isolated high-frequency position updates and
  /// isolated sleep-timer countdown ticks.
  AudioPlaybackControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'audioPlaybackControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$audioPlaybackControllerHash();

  @$internal
  @override
  AudioPlaybackController create() => AudioPlaybackController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AudioPlaybackState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AudioPlaybackState>(value),
    );
  }
}

String _$audioPlaybackControllerHash() =>
    r'cbd97f0758c54355851d7bd08c483adfd6efa1d7';

/// App-scoped Riverpod audio playback controller using [EncryptedMediaSession]
/// and [MediaClipStore] with isolated high-frequency position updates and
/// isolated sleep-timer countdown ticks.

abstract class _$AudioPlaybackController extends $Notifier<AudioPlaybackState> {
  AudioPlaybackState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AudioPlaybackState, AudioPlaybackState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AudioPlaybackState, AudioPlaybackState>,
              AudioPlaybackState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
