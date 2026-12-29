import 'package:dart_mappable/dart_mappable.dart';

import '../../core/models/vault_models.dart';

part 'workspace_model.mapper.dart';

enum WorkspaceDestination { box, settings }

/// Resolves the active box from [boxes] for [selectedBoxId], falling back to
/// the first unlocked box, then the first box overall.
BoxSummary? resolveSelectedWorkspaceBox(
  List<BoxSummary> boxes,
  String? selectedBoxId,
) {
  if (boxes.isEmpty) return null;
  if (selectedBoxId != null) {
    for (final b in boxes) {
      if (b.id == selectedBoxId) return b;
    }
  }
  for (final b in boxes) {
    if (b.isUnlocked) return b;
  }
  return boxes.first;
}

/// Pure navigation/shell state for the adaptive root Workspace. Box catalog
/// items, initialization status, and load errors remain owned solely by
/// `boxCatalogControllerProvider`.
@MappableClass(
  generateMethods:
      GenerateMethods.copy | GenerateMethods.equals | GenerateMethods.stringify,
)
class WorkspaceState with WorkspaceStateMappable {
  const WorkspaceState({
    this.selectedBoxId,
    this.destination = WorkspaceDestination.box,
    this.sidebarCollapsed = false,
  });

  final String? selectedBoxId;
  final WorkspaceDestination destination;
  final bool sidebarCollapsed;

  BoxSummary? selectedBoxFrom(List<BoxSummary> boxes) =>
      resolveSelectedWorkspaceBox(boxes, selectedBoxId);
}
