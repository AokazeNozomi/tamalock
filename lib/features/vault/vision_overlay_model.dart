import 'package:dart_mappable/dart_mappable.dart';
import 'package:flutter/foundation.dart';

part 'vision_overlay_model.mapper.dart';

enum VisionOverlayMode { subjectLift, liveText }

/// Detected Apple VisionKit capabilities for the active decrypted image/page.
@immutable
class VisionCapabilities {
  const VisionCapabilities({required this.hasSubject, required this.hasText});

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
      identical(this, other) ||
      other is VisionCapabilities &&
          other.hasSubject == hasSubject &&
          other.hasText == hasText;

  @override
  int get hashCode => Object.hash(hasSubject, hasText);
}

/// Value-equality family argument for [VisionOverlayController].
@immutable
final class VisionOverlayArgs {
  const VisionOverlayArgs({
    this.boxId,
    this.itemId,
    this.cacheNamespace,
    this.previewCapabilities,
  });

  final String? boxId;
  final String? itemId;
  final String? cacheNamespace;
  final VisionCapabilities? previewCapabilities;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VisionOverlayArgs &&
          other.boxId == boxId &&
          other.itemId == itemId &&
          other.cacheNamespace == cacheNamespace &&
          other.previewCapabilities == previewCapabilities;

  @override
  int get hashCode =>
      Object.hash(boxId, itemId, cacheNamespace, previewCapabilities);
}

@MappableClass(
  generateMethods:
      GenerateMethods.copy | GenerateMethods.equals | GenerateMethods.stringify,
)
class VisionOverlayState with VisionOverlayStateMappable {
  const VisionOverlayState({
    this.capabilities = VisionCapabilities.none,
    this.activeMode,
  });

  final VisionCapabilities capabilities;
  final VisionOverlayMode? activeMode;

  bool get isActive => activeMode != null;
  bool get isLassoActive => activeMode == VisionOverlayMode.subjectLift;
  bool get isLiveTextActive => activeMode == VisionOverlayMode.liveText;

  bool get hasSubject => capabilities.hasSubject || isLassoActive;
  bool get hasText => capabilities.hasText || isLiveTextActive;
  bool get hasAnyCapability => hasSubject || hasText;
}
