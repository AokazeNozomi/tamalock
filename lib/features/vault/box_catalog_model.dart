import 'package:dart_mappable/dart_mappable.dart';

import '../../core/models/vault_models.dart';

part 'box_catalog_model.mapper.dart';

/// Reactive catalog state for all discovered `.tamalock` v2 boxes, host
/// capabilities, initialization status, and per-box CRDT metadata revisions.
@MappableClass(
  generateMethods:
      GenerateMethods.copy | GenerateMethods.equals | GenerateMethods.stringify,
)
class BoxCatalogState with BoxCatalogStateMappable {
  const BoxCatalogState({
    this.boxes = const [],
    this.capabilities = const VaultCapabilities(
      biometryKind: BiometryKind.none,
      isICloudAvailable: false,
    ),
    this.isInitialized = false,
    this.errorMessage,
    this.metadataRevisions = const {},
  });

  final List<BoxSummary> boxes;
  final VaultCapabilities capabilities;
  final bool isInitialized;
  final String? errorMessage;
  final Map<String, int> metadataRevisions;

  bool get hasAnyUnlockedBox => boxes.any((b) => b.isUnlocked);

  int get unlockedBoxCount => boxes.where((b) => b.isUnlocked).length;

  BoxSummary? findBox(String boxId) {
    for (final b in boxes) {
      if (b.id == boxId) return b;
    }
    return null;
  }

  bool isUnlocked(String boxId) => findBox(boxId)?.isUnlocked == true;

  int metadataRevision(String boxId) =>
      metadataRevisions[boxId.toLowerCase()] ?? 0;
}
