import 'dart:async';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/error_formatter.dart';
import '../../i18n/strings.g.dart';
import '../../core/crypto/pq_crypto.dart';
import '../../core/models/vault_models.dart';
import '../../shared/theme.dart';
import '../vault/box_catalog_controller.dart';
import '../vault/box_modal_lockout.dart';
import '../vault/vault_item_action_dialogs.dart';
import '../vault/vault_media_data_service.dart';
import '../vault/vault_providers.dart';
import '../work/work_controller.dart';
import 'box_browser_controller.dart';

/// Stateless item/collection action helpers for [BoxBrowserView]: context
/// menus, rename/delete/create dialogs, cross-box & in-box move feedback,
/// clipboard/import snackbars, and native external drag-out initiation with
/// strict buffer zeroization.
abstract final class BrowserItemActions {
  static void showImportFeedback(
    BuildContext context,
    WidgetRef ref,
    ImportResult? res, {
    required String targetBoxId,
    bool Function()? isActiveBox,
  }) {
    if (!context.mounted ||
        res == null ||
        res.duplicateCount <= 0 ||
        (isActiveBox != null && !isActiveBox()) ||
        !ref.read(boxCatalogControllerProvider).isUnlocked(targetBoxId)) {
      return;
    }
    final t = context.t;
    final message = res.importedItems.isEmpty
        ? t.boxBrowser.duplicatesSkipped(count: res.duplicateCount)
        : t.boxBrowser.importedWithDuplicates(
            importedCount: res.importedItems.length,
            count: res.duplicateCount,
          );
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  static void importPhotos(
    BuildContext context,
    WidgetRef ref,
    String boxId, {
    bool Function()? isActiveBox,
  }) {
    unawaited(
      runVaultActionWithFeedback(
        context,
        () => ref
            .read(boxBrowserControllerProvider(boxId).notifier)
            .importPhotos(),
      ).then((res) {
        if (!context.mounted) return;
        showImportFeedback(
          context,
          ref,
          res,
          targetBoxId: boxId,
          isActiveBox: isActiveBox,
        );
      }),
    );
  }

  static void importFromCamera(
    BuildContext context,
    WidgetRef ref,
    String boxId, {
    bool Function()? isActiveBox,
  }) {
    unawaited(
      runVaultActionWithFeedback(
        context,
        () => ref
            .read(boxBrowserControllerProvider(boxId).notifier)
            .importFromCamera(),
      ).then((res) {
        if (!context.mounted) return;
        showImportFeedback(
          context,
          ref,
          res,
          targetBoxId: boxId,
          isActiveBox: isActiveBox,
        );
      }),
    );
  }

  static void importFiles(
    BuildContext context,
    WidgetRef ref,
    String boxId, {
    bool Function()? isActiveBox,
  }) {
    unawaited(
      runVaultActionWithFeedback(
        context,
        () => ref
            .read(boxBrowserControllerProvider(boxId).notifier)
            .importFiles(),
      ).then((res) {
        if (!context.mounted) return;
        showImportFeedback(
          context,
          ref,
          res,
          targetBoxId: boxId,
          isActiveBox: isActiveBox,
        );
      }),
    );
  }

  static void pasteFromClipboard(
    BuildContext context,
    WidgetRef ref,
    String boxId, {
    bool Function()? isActiveBox,
  }) {
    unawaited(() async {
      var failed = false;
      final res = await runVaultActionWithFeedback(context, () async {
        try {
          return await ref
              .read(boxBrowserControllerProvider(boxId).notifier)
              .pasteFromClipboard();
        } catch (_) {
          failed = true;
          rethrow;
        }
      });
      if (failed ||
          !context.mounted ||
          (isActiveBox != null && !isActiveBox()) ||
          !ref.read(boxCatalogControllerProvider).isUnlocked(boxId)) {
        return;
      }
      if (res == null) {
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(context.t.boxBrowser.noClipboardContent)),
          );
        return;
      }
      showImportFeedback(
        context,
        ref,
        res,
        targetBoxId: boxId,
        isActiveBox: isActiveBox,
      );
    }());
  }

  static Future<void> promptRenameItem(
    BuildContext context,
    WidgetRef ref,
    String boxId,
    VaultItem item,
  ) async {
    final nextName = await showVaultRenameDialog(
      context: context,
      boxId: boxId,
      title: context.t.app.common.rename,
      currentName: item.name,
    );
    if (nextName != null && nextName.trim().isNotEmpty && context.mounted) {
      await runVaultActionWithFeedback(
        context,
        () => ref
            .read(boxBrowserControllerProvider(boxId).notifier)
            .renameItem(item.id, nextName),
      );
    }
  }

  static Future<void> promptRenameCollection(
    BuildContext context,
    WidgetRef ref,
    String boxId,
    VaultCollection collection,
  ) async {
    final nextName = await showVaultRenameDialog(
      context: context,
      boxId: boxId,
      title: context.t.boxBrowser.renameCollection,
      currentName: collection.name,
    );
    if (nextName != null && nextName.trim().isNotEmpty && context.mounted) {
      await runVaultActionWithFeedback(
        context,
        () => ref
            .read(boxBrowserControllerProvider(boxId).notifier)
            .renameCollection(collection.id, nextName),
      );
    }
  }

  static Future<void> confirmDeleteCollection(
    BuildContext context,
    WidgetRef ref,
    String boxId,
    VaultCollection collection,
  ) async {
    final ok = await showVaultDeleteDialog(
      context: context,
      boxId: boxId,
      title: context.t.boxBrowser.deleteCollectionConfirm.title(
        name: collection.name,
      ),
      message: context.t.boxBrowser.deleteCollectionConfirm.message,
    );
    if (ok && context.mounted) {
      await runVaultActionWithFeedback(
        context,
        () => ref
            .read(boxBrowserControllerProvider(boxId).notifier)
            .deleteCollection(collection.id),
      );
    }
  }

  static Future<void> promptCreateFolder(
    BuildContext context,
    WidgetRef ref,
    String boxId,
  ) async {
    final name = await showBoxTextPromptDialog(
      context: context,
      boxId: boxId,
      title: context.t.app.common.newFolder,
      placeholder: context.t.app.common.folderName,
      confirmLabel: context.t.app.common.create,
    );
    if (name != null && name.trim().isNotEmpty && context.mounted) {
      await runVaultActionWithFeedback(
        context,
        () => ref
            .read(boxBrowserControllerProvider(boxId).notifier)
            .createFolder(name),
      );
    }
  }

  static Future<void> promptCreateCollection(
    BuildContext context,
    WidgetRef ref,
    String boxId,
  ) async {
    final name = await showBoxTextPromptDialog(
      context: context,
      boxId: boxId,
      title: context.t.app.common.newCollection,
      placeholder: context.t.app.common.collectionName,
      confirmLabel: context.t.app.common.create,
    );
    if (name != null && name.trim().isNotEmpty && context.mounted) {
      await runVaultActionWithFeedback(
        context,
        () => ref
            .read(boxBrowserControllerProvider(boxId).notifier)
            .createCollection(name),
      );
    }
  }

  static Future<void> confirmDeleteSelected(
    BuildContext context,
    WidgetRef ref,
    String boxId,
  ) async {
    final count = ref
        .read(boxBrowserControllerProvider(boxId))
        .selectedIds
        .length;
    if (count == 0) return;
    final ok = await showVaultDeleteDialog(
      context: context,
      boxId: boxId,
      title: context.t.boxBrowser.deleteSelectedTitle(count: count),
      message: context.t.boxBrowser.deleteSelectedMessage,
    );
    if (ok && context.mounted) {
      await runVaultActionWithFeedback(
        context,
        () => ref
            .read(boxBrowserControllerProvider(boxId).notifier)
            .deleteSelected(),
      );
    }
  }

  static Future<void> moveSelectedToFolder(
    BuildContext context,
    WidgetRef ref,
    String boxId,
    String? targetFolderId,
  ) async {
    final err = await ref
        .read(boxBrowserControllerProvider(boxId).notifier)
        .moveSelectedToFolder(targetFolderId);
    if (err != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  static Future<void> dropPayloadToFolder(
    BuildContext context,
    WidgetRef ref,
    String boxId,
    VaultDragPayload payload,
    String? targetFolderId,
  ) async {
    if (payload.boxId == boxId) {
      final err = await ref
          .read(boxBrowserControllerProvider(boxId).notifier)
          .moveItemsToFolder(payload.itemIds, targetFolderId);
      if (err != null && context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(err)));
      }
      return;
    }
    try {
      await ref
          .read(workControllerProvider.notifier)
          .copyItems(
            sourceBoxId: payload.boxId,
            destinationBoxId: boxId,
            itemIds: payload.itemIds,
            destinationFolderId: targetFolderId,
          );
      if (context.mounted) {
        await ref
            .read(boxBrowserControllerProvider(boxId).notifier)
            .load(showSpinner: false);
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(VaultErrorFormatter.format(e))));
      }
    }
  }

  static Future<void> showItemContextMenu(
    BuildContext context,
    WidgetRef ref, {
    required String boxId,
    required VaultItem item,
    required List<VaultItem> siblings,
    required Offset globalPosition,
    required void Function(VaultItem item, List<VaultItem> siblings) onOpenItem,
  }) async {
    final t = context.t;
    final state = ref.read(boxBrowserControllerProvider(boxId));
    final controller = ref.read(boxBrowserControllerProvider(boxId).notifier);
    final isSelected = state.selectedIds.contains(item.id);
    await showBoxScopedDialog<void>(
      context: context,
      boxIds: {boxId},
      show: () => showGlassConfirmationDialog(
        context: context,
        actions: [
          GlassConfirmationDialogAction(
            label: t.app.common.open,
            icon: item.isFolder
                ? GlassIcon.folder(size: 16)
                : GlassIcon.photoLibrary(size: 16),
            onPressed: () {
              if (item.isFolder) {
                controller.openFolder(item);
              } else {
                onOpenItem(item, siblings);
              }
            },
          ),
          GlassConfirmationDialogAction(
            label: isSelected ? t.boxBrowser.deselect : t.boxBrowser.select,
            icon: GlassIcon.checkmark(size: 15),
            onPressed: () => controller.toggleSelection(item.id),
          ),
          GlassConfirmationDialogAction(
            label: t.app.common.renameEllipsis,
            icon: const Icon(kVaultRenameIcon, size: 15),
            onPressed: () => promptRenameItem(context, ref, boxId, item),
          ),
          GlassConfirmationDialogAction(
            label: t.app.common.info,
            icon: GlassIcon.document(size: 15),
            onPressed: () => showVaultItemInfoDialog(
              context: context,
              boxId: boxId,
              item: item,
            ),
          ),
          if (state.sortMode == BrowserSortMode.manual)
            GlassConfirmationDialogAction(
              label: t.boxBrowser.moveToFront,
              icon: GlassIcon.filterSort(size: 15),
              onPressed: () => controller.moveItemToFront(item.id),
            ),
          if (!item.isFolder)
            GlassConfirmationDialogAction(
              label: t.app.common.exportEllipsis,
              icon: GlassIcon.share(size: 16),
              onPressed: () => unawaited(
                runVaultActionWithFeedback(
                  context,
                  () => controller.exportItem(item.id),
                ),
              ),
            ),
          GlassConfirmationDialogAction(
            label: t.app.common.delete,
            icon: GlassIcon.trash(size: 16, color: AppTheme.destructive),
            isDestructive: true,
            onPressed: () async {
              final ok = await showVaultDeleteDialog(
                context: context,
                boxId: boxId,
                title: t.boxBrowser.deleteNamedConfirm.title(name: item.name),
                message: item.isFolder
                    ? t.boxBrowser.deleteNamedConfirm.folderMessage
                    : t.boxBrowser.deleteNamedConfirm.itemMessage,
              );
              if (ok && context.mounted) {
                await runVaultActionWithFeedback(
                  context,
                  () => controller.deleteItem(item.id),
                );
              }
            },
          ),
        ],
      ),
    );
  }

  static Future<void> startExternalDrag(
    BuildContext context,
    WidgetRef ref, {
    required VaultDragPayload payload,
    required Offset origin,
  }) async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.macOS &&
            defaultTargetPlatform != TargetPlatform.windows &&
            defaultTargetPlatform != TargetPlatform.linux &&
            defaultTargetPlatform != TargetPlatform.android)) {
      return;
    }

    final exporter = ref.read(externalDragExporterProvider);
    final dropService = ref.read(desktopDropServiceProvider);
    final mediaService = ref.read(vaultMediaDataServiceProvider);
    final dragId = exporter.registerSession(
      boxId: payload.boxId,
      itemIds: payload.itemIds,
    );
    final itemsMeta = <Map<String, dynamic>>[];
    final allVisible = ref.read(boxBrowserVisibleItemsProvider(payload.boxId));
    for (final id in payload.itemIds) {
      final item = allVisible.where((i) => i.id == id).firstOrNull;
      if (item == null) continue;
      if (defaultTargetPlatform == TargetPlatform.android && item.isFolder) {
        continue;
      }
      itemsMeta.add({
        'id': item.id,
        'name': item.name,
        'kind': item.kind.wireValue,
        'sizeBytes': item.sizeBytes,
        'mimeType': item.mimeType,
      });
    }
    if (itemsMeta.isEmpty) {
      unawaited(exporter.cancelSession(dragId));
      return;
    }
    Uint8List? previewPng;
    try {
      previewPng = await mediaService.loadThumbnail(
        payload.boxId,
        payload.itemIds.first,
      );
      if (!context.mounted ||
          !ref.read(boxCatalogControllerProvider).isUnlocked(payload.boxId)) {
        unawaited(exporter.cancelSession(dragId));
        return;
      }
      final started = await dropService.startExternalDrag(
        dragId: dragId,
        boxId: payload.boxId,
        items: itemsMeta,
        origin: origin,
        previewPng: previewPng,
      );
      if (!started) {
        unawaited(exporter.cancelSession(dragId));
      }
    } catch (_) {
      unawaited(exporter.cancelSession(dragId));
    } finally {
      if (previewPng != null) {
        PqCrypto.zeroize(previewPng);
      }
    }
  }
}
