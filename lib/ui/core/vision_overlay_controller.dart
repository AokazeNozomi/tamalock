import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/crypto/pq_crypto.dart';
import '../../data/services/tamalock_platform_bridge.dart';

enum VisionOverlayMode { subjectLift, liveText }

/// Detected Apple VisionKit capabilities for the active decrypted image/page.
@immutable
class VisionCapabilities {
  const VisionCapabilities({
    required this.hasSubject,
    required this.hasText,
  });

  static const none = VisionCapabilities(hasSubject: false, hasText: false);
  static const both = VisionCapabilities(hasSubject: true, hasText: true);
  static const subjectOnly = VisionCapabilities(
    hasSubject: true,
    hasText: false,
  );
  static const textOnly = VisionCapabilities(hasSubject: false, hasText: true);

  final bool hasSubject;
  final bool hasText;

  bool get hasAny => hasSubject || hasText;

  @override
  bool operator ==(Object other) =>
      other is VisionCapabilities &&
      other.hasSubject == hasSubject &&
      other.hasText == hasText;

  @override
  int get hashCode => Object.hash(hasSubject, hasText);
}

/// Thin controller bridging Flutter image/page canvases (`PhotoViewerView` &
/// `MangaReaderView`) to Apple's native VisionKit `ImageAnalysisInteraction`
/// / `ImageAnalysisOverlayView` over RAM-only decrypted bytes.
///
/// Proactively probes each image/page so Lasso & Live Text buttons only appear
/// when Apple VisionKit / Vision actually detects a liftable subject or
/// selectable text on that image.
class VisionOverlayController extends ChangeNotifier {
  VisionOverlayController({
    TamalockPlatformBridge? platformBridge,
    VisionCapabilities? previewCapabilities,
  }) : _bridge = platformBridge,
       _previewCapabilities = previewCapabilities,
       _capabilities = previewCapabilities ?? VisionCapabilities.none;

  static const int _maxCacheEntries = 64;

  final TamalockPlatformBridge? _bridge;
  final VisionCapabilities? _previewCapabilities;
  final Map<String, VisionCapabilities> _cache = <String, VisionCapabilities>{};

  VisionCapabilities _capabilities;
  VisionCapabilities get capabilities => _capabilities;

  VisionOverlayMode? _activeMode;
  VisionOverlayMode? get activeMode => _activeMode;

  bool get isActive => _activeMode != null;
  bool get isLassoActive => _activeMode == VisionOverlayMode.subjectLift;
  bool get isLiveTextActive => _activeMode == VisionOverlayMode.liveText;

  bool get hasSubject => _capabilities.hasSubject || isLassoActive;
  bool get hasText => _capabilities.hasText || isLiveTextActive;
  bool get hasAnyCapability => hasSubject || hasText;

  String? _lastProbedKey;
  int _probeGeneration = 0;
  bool _disposed = false;

  /// Probes the active decrypted photo/page in RAM to determine whether
  /// Subject Lift and/or Live Text will work on it. Stale probes from rapid
  /// swiping are discarded automatically.
  Future<void> probe({
    required String cacheKey,
    required Future<Uint8List?> Function() loadImageBytes,
  }) async {
    if (_disposed) return;

    if (_previewCapabilities != null) {
      if (_capabilities != _previewCapabilities) {
        _capabilities = _previewCapabilities;
        notifyListeners();
      }
      return;
    }

    if (_lastProbedKey == cacheKey) return;
    _lastProbedKey = cacheKey;

    final cached = _cache[cacheKey];
    if (cached != null) {
      if (_capabilities != cached) {
        _capabilities = cached;
        notifyListeners();
      }
      return;
    }

    final generation = ++_probeGeneration;
    if (_capabilities != VisionCapabilities.none) {
      _capabilities = VisionCapabilities.none;
      notifyListeners();
    }

    Uint8List? bytes;
    try {
      bytes = await loadImageBytes();
    } catch (_) {
      return;
    }
    if (_disposed || generation != _probeGeneration) return;
    if (bytes == null || bytes.isEmpty) return;

    final bridge = _bridge;
    if (bridge == null) return;
    final probeCopy = Uint8List.fromList(bytes);
    final ({bool hasSubject, bool hasText}) detected;
    try {
      detected = await bridge.detectVisionKitCapabilities(probeCopy);
    } finally {
      PqCrypto.zeroize(probeCopy);
    }
    if (_disposed || generation != _probeGeneration) return;

    final next = VisionCapabilities(
      hasSubject: detected.hasSubject,
      hasText: detected.hasText,
    );
    if (_cache.length >= _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[cacheKey] = next;

    if (_capabilities != next) {
      _capabilities = next;
      notifyListeners();
    }
  }

  Future<String?> toggle({
    required VisionOverlayMode mode,
    required GlobalKey stageKey,
    required Future<Uint8List?> Function() loadImageBytes,
  }) async {
    if (_activeMode == mode) {
      await dismiss();
      return null;
    }

    final renderBox =
        stageKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) {
      return 'Unable to locate image bounds.';
    }
    final origin = renderBox.localToGlobal(Offset.zero);
    final bounds = origin & renderBox.size;

    final bytes = await loadImageBytes();
    if (_disposed) return null;
    if (bytes == null || bytes.isEmpty) {
      return 'No image bytes available for VisionKit.';
    }

    final modeWire = mode == VisionOverlayMode.subjectLift
        ? 'subjectLift'
        : 'liveText';
    final bridge = _bridge;
    if (bridge == null) {
      return 'VisionKit requires a supported Apple device.';
    }
    final overlayCopy = Uint8List.fromList(bytes);
    final String status;
    try {
      status = await bridge.presentVisionKitOverlay(
        imageBytes: overlayCopy,
        bounds: bounds,
        mode: modeWire,
      );
    } finally {
      PqCrypto.zeroize(overlayCopy);
    }
    if (_disposed) return null;

    switch (status) {
      case 'active':
        _activeMode = mode;
        notifyListeners();
        return null;
      case 'no_content':
        _activeMode = null;
        notifyListeners();
        return mode == VisionOverlayMode.subjectLift
            ? 'No liftable subjects detected.'
            : 'No selectable text detected.';
      case 'unsupported':
        _activeMode = null;
        notifyListeners();
        return 'VisionKit requires a supported Apple device.';
      default:
        _activeMode = null;
        notifyListeners();
        return 'Could not analyze image with VisionKit.';
    }
  }

  Future<void> dismiss() async {
    final hadActive = _activeMode != null;
    _activeMode = null;
    if (hadActive && !_disposed) {
      notifyListeners();
    }
    await _bridge?.dismissVisionKitOverlay();
  }

  void clearCache() {
    _probeGeneration++;
    _lastProbedKey = null;
    _cache.clear();
    final changed = _capabilities != VisionCapabilities.none || _activeMode != null;
    _capabilities = VisionCapabilities.none;
    _activeMode = null;
    if (changed && !_disposed) {
      notifyListeners();
    }
    _bridge?.dismissVisionKitOverlay();
  }

  @override
  void dispose() {
    _disposed = true;
    _probeGeneration++;
    _cache.clear();
    _activeMode = null;
    _bridge?.dismissVisionKitOverlay();
    super.dispose();
  }
}
