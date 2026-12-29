// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'audio_sleep_timer_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Isolated 1-second sleep timer countdown (`null` = off) so ticks never
/// mutate [AudioPlaybackState] or rebuild the workspace mini-player.

@ProviderFor(AudioSleepTimerController)
final audioSleepTimerControllerProvider = AudioSleepTimerControllerProvider._();

/// Isolated 1-second sleep timer countdown (`null` = off) so ticks never
/// mutate [AudioPlaybackState] or rebuild the workspace mini-player.
final class AudioSleepTimerControllerProvider
    extends $NotifierProvider<AudioSleepTimerController, int?> {
  /// Isolated 1-second sleep timer countdown (`null` = off) so ticks never
  /// mutate [AudioPlaybackState] or rebuild the workspace mini-player.
  AudioSleepTimerControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'audioSleepTimerControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$audioSleepTimerControllerHash();

  @$internal
  @override
  AudioSleepTimerController create() => AudioSleepTimerController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(int? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<int?>(value),
    );
  }
}

String _$audioSleepTimerControllerHash() =>
    r'553e742259cee1b5ac97cad6612ca836a18e7a23';

/// Isolated 1-second sleep timer countdown (`null` = off) so ticks never
/// mutate [AudioPlaybackState] or rebuild the workspace mini-player.

abstract class _$AudioSleepTimerController extends $Notifier<int?> {
  int? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<int?, int?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<int?, int?>,
              int?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
