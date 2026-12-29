import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../box_browser/browser_nested_folder_picker.dart';
import 'box_catalog_controller.dart';
import 'vault_items_service.dart';

/// Unified icon for Rename actions across browsers, menus, and viewers.
const IconData kVaultRenameIcon = Icons.drive_file_rename_outline_rounded;

/// Declarative Riverpod route guard watching `boxCatalogControllerProvider`
/// and popping the enclosing route once if [boxId] locks or disappears.
class VaultBoxLockoutGuard extends ConsumerStatefulWidget {
  const VaultBoxLockoutGuard({
    super.key,
    required this.boxId,
    required this.child,
    this.onLocked,
    this.enabled = true,
  });

  final String boxId;
  final Widget child;
  final VoidCallback? onLocked;
  final bool enabled;

  @override
  ConsumerState<VaultBoxLockoutGuard> createState() =>
      _VaultBoxLockoutGuardState();
}

class _VaultBoxLockoutGuardState extends ConsumerState<VaultBoxLockoutGuard> {
  bool _popped = false;

  @override
  void didUpdateWidget(covariant VaultBoxLockoutGuard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boxId != widget.boxId ||
        (!oldWidget.enabled && widget.enabled)) {
      _popped = false;
    }
  }

  void _handleLockout() {
    if (!widget.enabled || _popped || !mounted) return;
    _popped = true;
    widget.onLocked?.call();
    final route = ModalRoute.of(context);
    final nav = Navigator.of(context);
    if (route != null && route.isActive) {
      nav.popUntil((r) => r == route);
      if (!route.isFirst) {
        nav.maybePop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.enabled) {
      ref.listen<bool>(
        boxCatalogControllerProvider.select((s) => s.isUnlocked(widget.boxId)),
        (prev, next) {
          if (!next) _handleLockout();
        },
      );
    }
    return widget.child;
  }
}

/// Route-scoped Riverpod lockout guard for box-owned modal dialogs. When
/// [boxId] locks, it removes **only** its own dialog route.
class BoxDialogLockoutGuard extends ConsumerStatefulWidget {
  const BoxDialogLockoutGuard({
    super.key,
    required this.boxId,
    required this.child,
  });

  final String boxId;
  final Widget child;

  @override
  ConsumerState<BoxDialogLockoutGuard> createState() =>
      _BoxDialogLockoutGuardState();
}

class _BoxDialogLockoutGuardState extends ConsumerState<BoxDialogLockoutGuard> {
  ModalRoute<dynamic>? _route;
  bool _removed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void didUpdateWidget(covariant BoxDialogLockoutGuard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boxId != widget.boxId) {
      _removed = false;
    }
  }

  void _handleLockout() {
    if (_removed || !mounted) return;
    final route = _route ?? ModalRoute.of(context);
    if (route != null && route.isActive && !route.isFirst) {
      _removed = true;
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(
      boxCatalogControllerProvider.select((s) => s.isUnlocked(widget.boxId)),
      (prev, next) {
        if (!next) _handleLockout();
      },
    );
    return widget.child;
  }
}

/// Box-scoped alert confirmation dialog wrapped in [BoxDialogLockoutGuard].
Future<bool?> showBoxAlertConfirmation({
  required BuildContext context,
  required String boxId,
  required String title,
  String? message,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
  bool destructive = false,
  bool useRootNavigator = true,
}) {
  final colors = GlassTheme.colorsOf(context);
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  return GlassDialog.show<bool>(
    context: context,
    title: title,
    message: message,
    barrierDismissible: true,
    useRootNavigator: useRootNavigator,
    content: BoxDialogLockoutGuard(
      boxId: boxId,
      child: const SizedBox.shrink(),
    ),
    actions: [
      GlassDialogAction(
        label: cancelLabel,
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
  );
}

/// Box-scoped single-field text prompt dialog wrapped in [BoxDialogLockoutGuard].
Future<String?> showBoxTextPromptDialog({
  required BuildContext context,
  required String boxId,
  required String title,
  String? message,
  String placeholder = '',
  String initialValue = '',
  String confirmLabel = 'Save',
  String cancelLabel = 'Cancel',
  bool useRootNavigator = true,
}) {
  final colors = GlassTheme.colorsOf(context);
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  var currentText = initialValue;
  return GlassDialog.show<String>(
    context: context,
    title: title,
    message: message,
    barrierDismissible: true,
    useRootNavigator: useRootNavigator,
    content: BoxDialogLockoutGuard(
      boxId: boxId,
      child: _BoxTextPromptField(
        initialValue: initialValue,
        placeholder: placeholder,
        onChanged: (v) => currentText = v,
      ),
    ),
    actions: [
      GlassDialogAction(
        label: cancelLabel,
        onPressed: () => navigator.pop(null),
      ),
      GlassDialogAction(
        label: confirmLabel,
        isPrimary: true,
        tintColor: colors.accent,
        onPressed: () => navigator.pop(currentText),
      ),
    ],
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
    confirmLabel: 'Rename',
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
    confirmLabel: 'Delete',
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
  return GlassDialog.show<void>(
    context: context,
    title: item.name,
    content: BoxDialogLockoutGuard(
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
  required VaultItemsService itemsService,
  required String boxId,
  required String title,
  required ValueChanged<String?> onSelectFolder,
}) async {
  var currentTree = await itemsService.listFolderTree(boxId);
  if (!context.mounted) return;
  await GlassDialog.show<void>(
    context: context,
    title: title,
    content: BoxDialogLockoutGuard(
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
              boxId: boxId,
              title: 'New Folder',
              placeholder: 'Folder Name',
              confirmLabel: 'Create',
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
  required VaultItemsService itemsService,
  required String boxId,
  required String itemId,
  required Future<void> Function(String collectionId) onToggleCollection,
}) {
  return GlassDialog.show<void>(
    context: context,
    title: 'Collections',
    content: BoxDialogLockoutGuard(
      boxId: boxId,
      child: StatefulBuilder(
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
                title: 'New Collection',
                placeholder: 'Collection Name',
                confirmLabel: 'Create',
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
