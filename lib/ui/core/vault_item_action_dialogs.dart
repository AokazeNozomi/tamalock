import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/models/vault_models.dart';
import '../../domain/repositories/vault_repository.dart';
import '../features/box_browser/views/browser_nested_folder_picker.dart';
import 'vault_lockout_guard.dart';

/// Unified icon for Rename actions across browsers, menus, and viewers.
const IconData kVaultRenameIcon = Icons.drive_file_rename_outline_rounded;

/// Box-lockout-guarded rename prompt for items, folders, or collections.
Future<String?> showVaultRenameDialog({
  required BuildContext context,
  required VaultRepository vaultRepository,
  required String boxId,
  required String title,
  required String currentName,
}) {
  return showBoxTextPromptDialog(
    context: context,
    vaultRepository: vaultRepository,
    boxId: boxId,
    title: title,
    placeholder: currentName,
    initialValue: currentName,
    confirmLabel: 'Rename',
  );
}

/// Box-lockout-guarded destructive confirmation dialog for deleting an item,
/// folder, collection, or selection.
Future<bool> showVaultDeleteDialog({
  required BuildContext context,
  required VaultRepository vaultRepository,
  required String boxId,
  required String title,
  required String message,
}) async {
  final ok = await showBoxAlertConfirmation(
    context: context,
    vaultRepository: vaultRepository,
    boxId: boxId,
    title: title,
    message: message,
    confirmLabel: 'Delete',
    destructive: true,
  );
  return ok == true;
}

/// Box-lockout-guarded metadata summary dialog for a [VaultItem].
Future<void> showVaultItemInfoDialog({
  required BuildContext context,
  required VaultRepository vaultRepository,
  required String boxId,
  required VaultItem item,
}) {
  return GlassDialog.show<void>(
    context: context,
    title: item.name,
    content: BoxDialogLockoutGuard(
      vaultRepository: vaultRepository,
      boxId: boxId,
      child: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _VaultInfoLine(label: 'Type', value: item.kind.name.toUpperCase()),
            if (!item.isFolder)
              _VaultInfoLine(label: 'Size', value: item.formattedSize),
            if (item.width != null && item.height != null)
              _VaultInfoLine(
                label: 'Dimensions',
                value: '${item.width} × ${item.height}',
              ),
            if (item.formattedDuration != null)
              _VaultInfoLine(label: 'Duration', value: item.formattedDuration!),
            if (item.extension.isNotEmpty)
              _VaultInfoLine(label: 'Format', value: item.extension),
          ],
        ),
      ),
    ),
    actions: [
      GlassDialogAction(
        label: 'Done',
        isPrimary: true,
        onPressed: () => Navigator.of(context).pop(),
      ),
    ],
  );
}

/// Box-lockout-guarded nested folder destination picker with inline New Folder
/// creation.
Future<void> showVaultMoveToFolderDialog({
  required BuildContext context,
  required VaultRepository vaultRepository,
  required String boxId,
  required String title,
  required ValueChanged<String?> onSelectFolder,
}) async {
  var currentTree = await vaultRepository.listFolderTree(boxId);
  if (!context.mounted) return;
  await GlassDialog.show<void>(
    context: context,
    title: title,
    content: BoxDialogLockoutGuard(
      vaultRepository: vaultRepository,
      boxId: boxId,
      child: StatefulBuilder(
        builder: (ctx, setDialogState) => BrowserNestedFolderPicker(
          headerTitle: 'Destination',
          folderTree: currentTree,
          onSelectFolder: (folderId) {
            Navigator.of(ctx).pop();
            onSelectFolder(folderId);
          },
          onCreateFolder: () async {
            final name = await showBoxTextPromptDialog(
              context: ctx,
              vaultRepository: vaultRepository,
              boxId: boxId,
              title: 'New Folder',
              placeholder: 'Folder Name',
              confirmLabel: 'Create',
            );
            if (name == null ||
                name.trim().isEmpty ||
                !ctx.mounted ||
                vaultRepository.findBox(boxId)?.isUnlocked != true) {
              return;
            }
            await vaultRepository.createFolder(
              boxId: boxId,
              name: name.trim(),
            );
            final refreshed = await vaultRepository.listFolderTree(boxId);
            if (!ctx.mounted ||
                vaultRepository.findBox(boxId)?.isUnlocked != true) {
              return;
            }
            setDialogState(() => currentTree = refreshed);
          },
        ),
      ),
    ),
    actions: [
      GlassDialogAction(
        label: 'Cancel',
        onPressed: () => Navigator.of(context).pop(),
      ),
    ],
  );
}

/// Box-lockout-guarded multi-select collections dialog with inline New
/// Collection creation.
Future<void> showVaultCollectionsDialog({
  required BuildContext context,
  required VaultRepository vaultRepository,
  required String boxId,
  required String itemId,
  required Future<void> Function(String collectionId) onToggleCollection,
}) {
  return GlassDialog.show<void>(
    context: context,
    title: 'Collections',
    content: BoxDialogLockoutGuard(
      vaultRepository: vaultRepository,
      boxId: boxId,
      child: StatefulBuilder(
        builder: (ctx, setDialogState) {
          final collections = vaultRepository.collectionsForBox(boxId);
          final selectedIds = vaultRepository.collectionIdsForItem(
            boxId,
            itemId,
          );
          return BrowserCollectionsMultiSelectPopover(
            collections: collections,
            selectedIds: selectedIds,
            onToggle: (collectionId) async {
              await onToggleCollection(collectionId);
              if (ctx.mounted) setDialogState(() {});
            },
            onCreateCollection: () async {
              final name = await showBoxTextPromptDialog(
                context: ctx,
                vaultRepository: vaultRepository,
                boxId: boxId,
                title: 'New Collection',
                placeholder: 'Collection Name',
                confirmLabel: 'Create',
              );
              if (name == null ||
                  name.trim().isEmpty ||
                  !ctx.mounted ||
                  vaultRepository.findBox(boxId)?.isUnlocked != true) {
                return;
              }
              final created = await vaultRepository.createCollection(
                boxId: boxId,
                name: name.trim(),
              );
              if (!ctx.mounted ||
                  vaultRepository.findBox(boxId)?.isUnlocked != true) {
                return;
              }
              await onToggleCollection(created.id);
              if (ctx.mounted) setDialogState(() {});
            },
          );
        },
      ),
    ),
    actions: [
      GlassDialogAction(
        label: 'Done',
        isPrimary: true,
        onPressed: () => Navigator.of(context).pop(),
      ),
    ],
  );
}

class _VaultInfoLine extends StatelessWidget {
  const _VaultInfoLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 13, color: colors.labelSecondary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: colors.labelPrimary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
