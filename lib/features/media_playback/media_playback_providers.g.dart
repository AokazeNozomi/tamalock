// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'media_playback_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Global override switch enabling headless tests to run audio/video playback
/// controllers without initializing native `libmpv` binaries.

@ProviderFor(nativeMediaPlaybackEnabled)
final nativeMediaPlaybackEnabledProvider =
    NativeMediaPlaybackEnabledProvider._();

/// Global override switch enabling headless tests to run audio/video playback
/// controllers without initializing native `libmpv` binaries.

final class NativeMediaPlaybackEnabledProvider
    extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  /// Global override switch enabling headless tests to run audio/video playback
  /// controllers without initializing native `libmpv` binaries.
  NativeMediaPlaybackEnabledProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'nativeMediaPlaybackEnabledProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$nativeMediaPlaybackEnabledHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return nativeMediaPlaybackEnabled(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$nativeMediaPlaybackEnabledHash() =>
    r'e7212a1f26aab25828b334bc0951dcdcbe065101';
