// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'audio_sleep_timer_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Wall-clock sleep timer storing the target deadline (`DateTime?`, `null` = off)
/// backed by a single one-shot [Timer] so there are zero per-second Riverpod
/// rebuilds and zero drift across OS sleep.

@ProviderFor(AudioSleepTimerController)
final audioSleepTimerControllerProvider = AudioSleepTimerControllerProvider._();

/// Wall-clock sleep timer storing the target deadline (`DateTime?`, `null` = off)
/// backed by a single one-shot [Timer] so there are zero per-second Riverpod
/// rebuilds and zero drift across OS sleep.
final class AudioSleepTimerControllerProvider
    extends $NotifierProvider<AudioSleepTimerController, DateTime?> {
  /// Wall-clock sleep timer storing the target deadline (`DateTime?`, `null` = off)
  /// backed by a single one-shot [Timer] so there are zero per-second Riverpod
  /// rebuilds and zero drift across OS sleep.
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
  Override overrideWithValue(DateTime? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DateTime?>(value),
    );
  }
}

String _$audioSleepTimerControllerHash() =>
    r'c0545abf6d136161ec05bb763e35178ae9103c44';

/// Wall-clock sleep timer storing the target deadline (`DateTime?`, `null` = off)
/// backed by a single one-shot [Timer] so there are zero per-second Riverpod
/// rebuilds and zero drift across OS sleep.

abstract class _$AudioSleepTimerController extends $Notifier<DateTime?> {
  DateTime? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<DateTime?, DateTime?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<DateTime?, DateTime?>,
              DateTime?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
