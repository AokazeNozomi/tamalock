import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/error_formatter.dart';
import '../../app/i18n/strings.g.dart';
import '../../core/models/vault_models.dart';
import '../box_browser/browser_nested_folder_picker.dart';
import 'box_modal_lockout.dart';
import 'vault_items_service.dart';

/// Unified icon for Rename actions across browsers, menus, and viewers.
const IconData kVaultRenameIcon = Icons.drive_file_rename_outline_rounded;

/// Executes a user-triggered async vault action and surfaces any thrown error
/// via `ScaffoldMessenger` instead of leaking an unhandled async exception.
Future<T?> runVaultActionWithFeedback<T>(
  BuildContext context,
  Future<T> Function() action,
) async {
  try {
    return await action();
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(VaultErrorFormatter.format(e))));
    }
    return null;
  }
}

/// Box-scoped alert confirmation dialog automatically dismissed by
/// [BoxModalLockoutObserver] when [boxId] locks.
Future<bool?> showBoxAlertConfirmation({
  required BuildContext context,
  required String boxId,
  required String title,
  String? message,
  required String confirmLabel,
  String? cancelLabel,
  bool destructive = false,
  bool useRootNavigator = true,
}) {
  final colors = GlassTheme.colorsOf(context);
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  return showBoxScopedDialog<bool>(
    context: context,
    boxIds: {boxId},
    show: () => GlassDialog.show<bool>(
      context: context,
      title: title,
      message: message,
      barrierDismissible: true,
      useRootNavigator: useRootNavigator,
      actions: [
        GlassDialogAction(
          label: cancelLabel ?? t.app.common.cancel,
          onPressed: () => navigator.pop(false),
        ),
        GlassDialogAction(
          label: confirmLabel,
          isPrimary: !destructive,
          isDestructive: destructive,
          tintColor: destructive ? null : colors.accent,
          onPressed: () => navigator.pop(true),
        ),
      ],
    ),
  );
}

/// Box-scoped single-field text prompt dialog automatically dismissed by
/// [BoxModalLockoutObserver] when [boxId] locks.
Future<String?> showBoxTextPromptDialog({
  required BuildContext context,
  required String boxId,
  required String title,
  String? message,
  String placeholder = '',
  String initialValue = '',
  String? confirmLabel,
  String? cancelLabel,
  bool useRootNavigator = true,
}) {
  final colors = GlassTheme.colorsOf(context);
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  var currentText = initialValue;
  return showBoxScopedDialog<String>(
    context: context,
    boxIds: {boxId},
    show: () => GlassDialog.show<String>(
      context: context,
      title: title,
      message: message,
      barrierDismissible: true,
      useRootNavigator: useRootNavigator,
      content: _BoxTextPromptField(
        initialValue: initialValue,
        placeholder: placeholder,
        onChanged: (v) => currentText = v,
      ),
      actions: [
        GlassDialogAction(
          label: cancelLabel ?? t.app.common.cancel,
          onPressed: () => navigator.pop(null),
        ),
        GlassDialogAction(
          label: confirmLabel ?? t.app.common.save,
          isPrimary: true,
          tintColor: colors.accent,
          onPressed: () => navigator.pop(currentText),
        ),
      ],
    ),
  );
}

class _BoxTextPromptField extends StatefulWidget {
  const _BoxTextPromptField({
    required this.initialValue,
    required this.placeholder,
    required this.onChanged,
  });

  final String initialValue;
  final String placeholder;
  final ValueChanged<String> onChanged;

  @override
  State<_BoxTextPromptField> createState() => _BoxTextPromptFieldState();
}

class _BoxTextPromptFieldState extends State<_BoxTextPromptField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: GlassTextField(
        controller: _controller,
        placeholder: widget.placeholder,
        autofocus: true,
        surfaceStyle: GlassSurfaceStyle.solid,
        shape: const LiquidRoundedSuperellipse(borderRadius: 14),
        textInputAction: TextInputAction.done,
        onChanged: widget.onChanged,
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
    );
  }
}

/// Box-lockout-guarded rename prompt for items, folders, or collections.
Future<String?> showVaultRenameDialog({
  required BuildContext context,
  required String boxId,
  required String title,
  required String currentName,
}) {
  return showBoxTextPromptDialog(
    context: context,
    boxId: boxId,
    title: title,
    placeholder: currentName,
    initialValue: currentName,
    confirmLabel: context.t.app.common.rename,
  );
}

/// Box-lockout-guarded destructive confirmation dialog for deleting an item,
/// folder, collection, or selection.
Future<bool> showVaultDeleteDialog({
  required BuildContext context,
  required String boxId,
  required String title,
  required String message,
}) async {
  final ok = await showBoxAlertConfirmation(
    context: context,
    boxId: boxId,
    title: title,
    message: message,
    confirmLabel: context.t.app.common.delete,
    destructive: true,
  );
  return ok == true;
}

/// Box-lockout-guarded metadata summary dialog for a [VaultItem].
Future<void> showVaultItemInfoDialog({
  required BuildContext context,
  required String boxId,
  required VaultItem item,
}) {
  final tr = context.t;
  return showBoxScopedDialog<void>(
    context: context,
    boxIds: {boxId},
    show: () => GlassDialog.show<void>(
      context: context,
      title: item.name,
      content: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _VaultInfoLine(
              label: tr.app.common.type,
              value: item.kind.name.toUpperCase(),
            ),
            if (!item.isFolder)
              _VaultInfoLine(
                label: tr.app.common.size,
                value: item.formattedSize,
              ),
            if (item.width != null && item.height != null)
              _VaultInfoLine(
                label: tr.app.common.dimensions,
                value: tr.app.common.dimensionsFormat(
                  width: item.width!,
                  height: item.height!,
                ),
              ),
            if (item.formattedDuration != null)
              _VaultInfoLine(
                label: tr.app.common.duration,
                value: item.formattedDuration!,
              ),
            if (item.extension.isNotEmpty)
              _VaultInfoLine(
                label: tr.app.common.format,
                value: item.extension,
              ),
          ],
        ),
      ),
      actions: [
        GlassDialogAction(
          label: tr.app.common.done,
          isPrimary: true,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
        ),
      ],
    ),
  );
}

/// Box-lockout-guarded nested folder destination picker with inline New Folder
/// creation.
Future<void> showVaultMoveToFolderDialog({
  required BuildContext context,
  required VaultItemsService itemsService,
  required String boxId,
  required String title,
  required ValueChanged<String?> onSelectFolder,
}) async {
  final tr = context.t;
  var currentTree = await itemsService.listFolderTree(boxId);
  if (!context.mounted) return;
  await showBoxScopedDialog<void>(
    context: context,
    boxIds: {boxId},
    show: () => GlassDialog.show<void>(
      context: context,
      title: title,
      content: StatefulBuilder(
        builder: (ctx, setDialogState) => BrowserNestedFolderPicker(
          headerTitle: tr.vault.destination,
          folderTree: currentTree,
          onSelectFolder: (folderId) {
            Navigator.of(ctx).pop();
            onSelectFolder(folderId);
          },
          onCreateFolder: () async {
            final name = await showBoxTextPromptDialog(
              context: ctx,
              boxId: boxId,
              title: tr.app.common.newFolder,
              placeholder: tr.app.common.folderName,
              confirmLabel: tr.app.common.create,
            );
            if (name == null ||
                name.trim().isEmpty ||
                !ctx.mounted ||
                !itemsService.isBoxUnlocked(boxId)) {
              return;
            }
            await itemsService.createFolder(boxId: boxId, name: name.trim());
            final refreshed = await itemsService.listFolderTree(boxId);
            if (!ctx.mounted || !itemsService.isBoxUnlocked(boxId)) return;
            setDialogState(() => currentTree = refreshed);
          },
        ),
      ),
      actions: [
        GlassDialogAction(
          label: tr.app.common.cancel,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
        ),
      ],
    ),
  );
}

/// Box-lockout-guarded multi-select collections dialog with inline New
/// Collection creation.
Future<void> showVaultCollectionsDialog({
  required BuildContext context,
  required VaultItemsService itemsService,
  required String boxId,
  required String itemId,
  required Future<void> Function(String collectionId) onToggleCollection,
}) {
  final tr = context.t;
  return showBoxScopedDialog<void>(
    context: context,
    boxIds: {boxId},
    show: () => GlassDialog.show<void>(
      context: context,
      title: tr.app.common.collections,
      content: StatefulBuilder(
        builder: (ctx, setDialogState) {
          final collections = itemsService.collectionsForBox(boxId);
          final selectedIds = itemsService.collectionIdsForItem(boxId, itemId);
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
                boxId: boxId,
                title: tr.app.common.newCollection,
                placeholder: tr.app.common.collectionName,
                confirmLabel: tr.app.common.create,
              );
              if (name == null ||
                  name.trim().isEmpty ||
                  !ctx.mounted ||
                  !itemsService.isBoxUnlocked(boxId)) {
                return;
              }
              final created = await itemsService.createCollection(
                boxId: boxId,
                name: name.trim(),
              );
              if (!ctx.mounted || !itemsService.isBoxUnlocked(boxId)) return;
              await onToggleCollection(created.id);
              if (ctx.mounted) setDialogState(() {});
            },
          );
        },
      ),
      actions: [
        GlassDialogAction(
          label: tr.app.common.done,
          isPrimary: true,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
        ),
      ],
    ),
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
