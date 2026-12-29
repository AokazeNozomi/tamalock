// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'vision_overlay_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Riverpod controller bridging Flutter image/page canvases
/// (`PhotoViewerView` & `MangaReaderView`) to Apple's native VisionKit
/// `ImageAnalysisInteraction` / `ImageAnalysisOverlayView` over RAM-only
/// decrypted bytes.
///
/// Proactively probes each image/page so Lasso & Live Text buttons only appear
/// when Apple VisionKit / Vision actually detects a liftable subject or
/// selectable text on that image.

@ProviderFor(VisionOverlayController)
final visionOverlayControllerProvider = VisionOverlayControllerFamily._();

/// Riverpod controller bridging Flutter image/page canvases
/// (`PhotoViewerView` & `MangaReaderView`) to Apple's native VisionKit
/// `ImageAnalysisInteraction` / `ImageAnalysisOverlayView` over RAM-only
/// decrypted bytes.
///
/// Proactively probes each image/page so Lasso & Live Text buttons only appear
/// when Apple VisionKit / Vision actually detects a liftable subject or
/// selectable text on that image.
final class VisionOverlayControllerProvider
    extends $NotifierProvider<VisionOverlayController, VisionOverlayState> {
  /// Riverpod controller bridging Flutter image/page canvases
  /// (`PhotoViewerView` & `MangaReaderView`) to Apple's native VisionKit
  /// `ImageAnalysisInteraction` / `ImageAnalysisOverlayView` over RAM-only
  /// decrypted bytes.
  ///
  /// Proactively probes each image/page so Lasso & Live Text buttons only appear
  /// when Apple VisionKit / Vision actually detects a liftable subject or
  /// selectable text on that image.
  VisionOverlayControllerProvider._({
    required VisionOverlayControllerFamily super.from,
    required VisionOverlayArgs super.argument,
  }) : super(
         retry: null,
         name: r'visionOverlayControllerProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$visionOverlayControllerHash();

  @override
  String toString() {
    return r'visionOverlayControllerProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  VisionOverlayController create() => VisionOverlayController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(VisionOverlayState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<VisionOverlayState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is VisionOverlayControllerProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$visionOverlayControllerHash() =>
    r'0b8b0778cb50760808e246f9d7f5c96f97a57a0e';

/// Riverpod controller bridging Flutter image/page canvases
/// (`PhotoViewerView` & `MangaReaderView`) to Apple's native VisionKit
/// `ImageAnalysisInteraction` / `ImageAnalysisOverlayView` over RAM-only
/// decrypted bytes.
///
/// Proactively probes each image/page so Lasso & Live Text buttons only appear
/// when Apple VisionKit / Vision actually detects a liftable subject or
/// selectable text on that image.

final class VisionOverlayControllerFamily extends $Family
    with
        $ClassFamilyOverride<
          VisionOverlayController,
          VisionOverlayState,
          VisionOverlayState,
          VisionOverlayState,
          VisionOverlayArgs
        > {
  VisionOverlayControllerFamily._()
    : super(
        retry: null,
        name: r'visionOverlayControllerProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Riverpod controller bridging Flutter image/page canvases
  /// (`PhotoViewerView` & `MangaReaderView`) to Apple's native VisionKit
  /// `ImageAnalysisInteraction` / `ImageAnalysisOverlayView` over RAM-only
  /// decrypted bytes.
  ///
  /// Proactively probes each image/page so Lasso & Live Text buttons only appear
  /// when Apple VisionKit / Vision actually detects a liftable subject or
  /// selectable text on that image.

  VisionOverlayControllerProvider call(VisionOverlayArgs args) =>
      VisionOverlayControllerProvider._(argument: args, from: this);

  @override
  String toString() => r'visionOverlayControllerProvider';
}

/// Riverpod controller bridging Flutter image/page canvases
/// (`PhotoViewerView` & `MangaReaderView`) to Apple's native VisionKit
/// `ImageAnalysisInteraction` / `ImageAnalysisOverlayView` over RAM-only
/// decrypted bytes.
///
/// Proactively probes each image/page so Lasso & Live Text buttons only appear
/// when Apple VisionKit / Vision actually detects a liftable subject or
/// selectable text on that image.

abstract class _$VisionOverlayController extends $Notifier<VisionOverlayState> {
  late final _$args = ref.$arg as VisionOverlayArgs;
  VisionOverlayArgs get args => _$args;

  VisionOverlayState build(VisionOverlayArgs args);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<VisionOverlayState, VisionOverlayState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<VisionOverlayState, VisionOverlayState>,
              VisionOverlayState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
