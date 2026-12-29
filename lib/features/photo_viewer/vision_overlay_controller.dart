import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../app/i18n/strings.g.dart';
import '../../core/crypto/pq_crypto.dart';
import '../../platform/tamalock_platform_bridge.dart';
import '../vault/box_catalog_controller.dart';
import '../vault/vault_providers.dart';
import 'vision_overlay_model.dart';

part 'vision_overlay_controller.g.dart';

/// Riverpod controller bridging Flutter image/page canvases
/// (`PhotoViewerView` & `MangaReaderView`) to Apple's native VisionKit
/// `ImageAnalysisInteraction` / `ImageAnalysisOverlayView` over RAM-only
/// decrypted bytes.
///
/// Proactively probes each image/page so Lasso & Live Text buttons only appear
/// when Apple VisionKit / Vision actually detects a liftable subject or
/// selectable text on that image.
@riverpod
class VisionOverlayController extends _$VisionOverlayController {
  static const int _maxCacheEntries = 64;

  late TamalockPlatformBridge _bridge;
  final Map<String, VisionCapabilities> _cache = <String, VisionCapabilities>{};

  String? _lastProbedKey;
  int _probeGeneration = 0;
  int _overlayGeneration = 0;

  bool _isTargetBoxUnlocked() {
    final targetBoxId = args.boxId;
    if (targetBoxId == null) return true;
    return ref.read(boxCatalogControllerProvider).isUnlocked(targetBoxId);
  }

  @override
  VisionOverlayState build(VisionOverlayArgs args) {
    final bridge = ref.read(platformBridgeProvider);
    _bridge = bridge;
    _cache.clear();
    _lastProbedKey = null;
    _probeGeneration = 0;
    _overlayGeneration = 0;

    final lockSub = ref
        .read(boxCatalogControllerProvider.notifier)
        .onBoxLocking
        .listen((lockedBoxId) {
          final targetBoxId = args.boxId;
          if (lockedBoxId == null ||
              (targetBoxId != null &&
                  lockedBoxId.toLowerCase() == targetBoxId.toLowerCase())) {
            clearCache();
          }
        });

    ref.onDispose(() {
      unawaited(lockSub.cancel());
      _probeGeneration++;
      _overlayGeneration++;
      _cache.clear();
      unawaited(bridge.dismissVisionKitOverlay().catchError((Object _) {}));
    });

    return VisionOverlayState(
      capabilities: args.previewCapabilities ?? VisionCapabilities.none,
    );
  }

  /// Probes the active decrypted photo/page in RAM to determine whether
  /// Subject Lift and/or Live Text will work on it. Stale probes from rapid
  /// swiping are discarded automatically.
  Future<void> probe({
    required String cacheKey,
    required Future<Uint8List?> Function() loadImageBytes,
  }) async {
    if (!ref.mounted) return;

    final preview = args.previewCapabilities;
    if (preview != null) {
      if (state.capabilities != preview) {
        state = state.copyWith(capabilities: preview);
      }
      return;
    }

    if (_lastProbedKey == cacheKey) return;
    _lastProbedKey = cacheKey;

    final cached = _cache[cacheKey];
    if (cached != null) {
      if (state.capabilities != cached) {
        state = state.copyWith(capabilities: cached);
      }
      return;
    }

    final generation = ++_probeGeneration;
    if (state.capabilities != VisionCapabilities.none) {
      state = state.copyWith(capabilities: VisionCapabilities.none);
    }

    Uint8List? bytes;
    try {
      bytes = await loadImageBytes();
    } catch (_) {
      return;
    }
    if (!ref.mounted || generation != _probeGeneration) return;
    if (bytes == null || bytes.isEmpty) return;

    final probeCopy = Uint8List.fromList(bytes);
    final ({bool hasSubject, bool hasText}) detected;
    try {
      detected = await _bridge.detectVisionKitCapabilities(probeCopy);
    } finally {
      PqCrypto.zeroize(probeCopy);
    }
    if (!ref.mounted || generation != _probeGeneration) return;

    final next = VisionCapabilities(
      hasSubject: detected.hasSubject,
      hasText: detected.hasText,
    );
    if (_cache.length >= _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[cacheKey] = next;

    if (state.capabilities != next) {
      state = state.copyWith(capabilities: next);
    }
  }

  Future<String?> toggle({
    required VisionOverlayMode mode,
    required GlobalKey stageKey,
    required Future<Uint8List?> Function() loadImageBytes,
  }) async {
    if (!ref.mounted || !_isTargetBoxUnlocked()) return null;
    if (state.activeMode == mode) {
      await dismiss();
      return null;
    }

    final renderBox = stageKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) {
      return t.photoViewer.vision.boundsNotFound;
    }
    final origin = renderBox.localToGlobal(Offset.zero);
    final bounds = origin & renderBox.size;

    final overlayGen = ++_overlayGeneration;
    final bytes = await loadImageBytes();
    if (!ref.mounted ||
        overlayGen != _overlayGeneration ||
        !_isTargetBoxUnlocked()) {
      return null;
    }
    if (bytes == null || bytes.isEmpty) {
      return t.photoViewer.vision.noImageBytes;
    }

    final modeWire = mode == VisionOverlayMode.subjectLift
        ? 'subjectLift'
        : 'liveText';
    final overlayCopy = Uint8List.fromList(bytes);
    final String status;
    try {
      status = await _bridge.presentVisionKitOverlay(
        imageBytes: overlayCopy,
        bounds: bounds,
        mode: modeWire,
      );
    } finally {
      PqCrypto.zeroize(overlayCopy);
    }
    if (!ref.mounted ||
        overlayGen != _overlayGeneration ||
        !_isTargetBoxUnlocked()) {
      unawaited(_bridge.dismissVisionKitOverlay().catchError((Object _) {}));
      return null;
    }

    switch (status) {
      case 'active':
        state = state.copyWith(activeMode: mode);
        return null;
      case 'no_content':
        state = state.copyWith(activeMode: null);
        return mode == VisionOverlayMode.subjectLift
            ? t.photoViewer.vision.noSubjects
            : t.photoViewer.vision.noText;
      case 'unsupported':
        state = state.copyWith(activeMode: null);
        return t.photoViewer.vision.unsupported;
      default:
        state = state.copyWith(activeMode: null);
        return t.photoViewer.vision.analyzeFailed;
    }
  }

  Future<void> dismiss() async {
    _overlayGeneration++;
    if (!ref.mounted) return;
    if (state.activeMode != null) {
      state = state.copyWith(activeMode: null);
    }
    await _bridge.dismissVisionKitOverlay();
  }

  void clearCache() {
    _probeGeneration++;
    _overlayGeneration++;
    _lastProbedKey = null;
    _cache.clear();
    if (ref.mounted &&
        (state.capabilities != VisionCapabilities.none ||
            state.activeMode != null)) {
      state = const VisionOverlayState();
    }
    unawaited(_bridge.dismissVisionKitOverlay().catchError((Object _) {}));
  }
}
