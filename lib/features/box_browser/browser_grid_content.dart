import 'dart:async';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../../i18n/strings.g.dart';
import '../../shared/theme.dart';
import 'box_browser_controller.dart';
import 'box_browser_model.dart';
import 'browser_drag_targets.dart';
import 'browser_item_cards.dart';

/// Layout metrics and transition metadata for [BrowserGridContent].
@immutable
class BrowserGridLayoutMetrics {
  const BrowserGridLayoutMetrics({
    required this.folderTransitionSeq,
    required this.topSafe,
    required this.topChromeH,
    required this.bottomInset,
    required this.bottomChromeClearance,
    required this.effectiveColumns,
    required this.spacing,
    required this.cornerRadius,
  });

  final int folderTransitionSeq;
  final double topSafe;
  final double topChromeH;
  final double bottomInset;
  final double bottomChromeClearance;
  final int effectiveColumns;
  final double spacing;
  final double cornerRadius;
}

/// Drag, drop, and manual-reorder configuration for [BrowserGridContent].
@immutable
class BrowserGridDragConfig {
  const BrowserGridDragConfig({
    required this.hoveredExternalFolderId,
    required this.folderDropRegions,
    required this.activeFolderIds,
    required this.folderIds,
    required this.mediaIds,
    required this.enableManualReorder,
  });

  final String? hoveredExternalFolderId;
  final FolderDropRegionRegistry folderDropRegions;
  final Set<String> activeFolderIds;
  final Set<String> folderIds;
  final Set<String> mediaIds;
  final bool enableManualReorder;
}

/// Cohesive callback bundle for [BrowserGridContent].
@immutable
class BrowserGridCallbacks {
  const BrowserGridCallbacks({
    required this.onColumnsChanged,
    required this.onOpenItem,
    required this.onShowContextMenu,
    required this.onDropPayloadToFolder,
    required this.onExternalDragStarted,
    required this.onImportPhotos,
    required this.onImportFromCamera,
    required this.onImportFiles,
    required this.onCreateFolder,
  });

  final ValueChanged<int> onColumnsChanged;
  final void Function(VaultItem item, List<VaultItem> siblingItems) onOpenItem;
  final void Function(VaultItem item, Offset globalPosition) onShowContextMenu;
  final void Function(VaultDragPayload payload, String? targetFolderId)
  onDropPayloadToFolder;
  final void Function(VaultDragPayload payload, Offset globalPosition)
  onExternalDragStarted;
  final VoidCallback onImportPhotos;
  final VoidCallback onImportFromCamera;
  final VoidCallback onImportFiles;
  final VoidCallback onCreateFolder;
}

/// Animated masonry content surface for [BoxBrowserView]: handles sliding
/// folder transitions, loading/error/empty states, inline error banners,
/// drag/drop tile wiring, and recursive folder count/preview helpers.
class BrowserGridContent extends ConsumerWidget {
  const BrowserGridContent({
    super.key,
    required this.boxId,
    required this.state,
    required this.items,
    required this.mediaItems,
    required this.metrics,
    required this.dragConfig,
    required this.callbacks,
    required this.supportsPhotoLibrary,
    required this.supportsCamera,
    required this.isApple,
  });

  final String boxId;
  final BoxBrowserState state;
  final List<VaultItem> items;
  final List<VaultItem> mediaItems;
  final BrowserGridLayoutMetrics metrics;
  final BrowserGridDragConfig dragConfig;
  final BrowserGridCallbacks callbacks;
  final bool supportsPhotoLibrary;
  final bool supportsCamera;
  final bool isApple;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = GlassTheme.colorsOf(context);
    final controller = ref.read(boxBrowserControllerProvider(boxId).notifier);
    final folderKey = ValueKey<String>(
      '$boxId:${state.currentFolderId ?? '__root__'}:${metrics.folderTransitionSeq}',
    );
    final reduceMotion = GlassTheme.reduceMotionOf(context);

    final Widget folderContent;
    if (state.isLoading && items.isEmpty) {
      folderContent = FoldSafeCenter(
        topClearance: metrics.topChromeH,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: colors.labelSecondary,
        ),
      );
    } else if (state.errorMessage != null && items.isEmpty) {
      folderContent = FoldSafeCenter(
        topClearance: metrics.topChromeH,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: GlassEmptyState(
            emblem: GlassIcon.folder(size: 32, color: colors.labelSecondary),
            title: context.t.boxBrowser.unableToLoadItems,
            subtitle: state.errorMessage!,
            action: GlassButton(
              label: context.t.app.common.retry,
              style: GlassButtonStyle.prominent,
              height: 44,
              shape: const LiquidRoundedSuperellipse(borderRadius: 22),
              onTap: () => unawaited(controller.load()),
            ),
          ),
        ),
      );
    } else if (items.isEmpty) {
      folderContent = FoldSafeCenter(
        topClearance: metrics.topChromeH,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: EmptyBoxContent(
            isFolder: state.currentFolder != null,
            supportsPhotoLibrary: supportsPhotoLibrary,
            supportsCamera: supportsCamera,
            onImportPhotos: callbacks.onImportPhotos,
            onImportFromCamera: callbacks.onImportFromCamera,
            onImportFiles: callbacks.onImportFiles,
            onCreateFolder: callbacks.onCreateFolder,
          ),
        ),
      );
    } else {
      final isDesktopPlatform =
          !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.macOS ||
              defaultTargetPlatform == TargetPlatform.windows ||
              defaultTargetPlatform == TargetPlatform.linux);
      final grid = BackdropGroup(
        child: GlassScrollEdgeEffect(
          fadeTop: true,
          fadeBottom: metrics.bottomChromeClearance > 0,
          topFadeHeight: metrics.topSafe + 72,
          child: MinimalistMasonryGrid(
            key: PageStorageKey<String>(
              'vault-grid-$boxId-${state.currentFolderId ?? '__root__'}',
            ),
            columns: metrics.effectiveColumns,
            onColumnsChanged: callbacks.onColumnsChanged,
            spacing: metrics.spacing,
            padding: EdgeInsets.fromLTRB(
              14,
              metrics.topChromeH + (state.errorMessage != null ? 44.0 : 0.0),
              14,
              metrics.bottomInset + (state.isSelectionMode ? 96 : 120),
            ),
            itemCount: items.length,
            itemAspectRatio: (index) =>
                BrowserMasonryTile.aspectRatioFor(items[index]),
            itemBuilder: (ctx, index) {
              final item = items[index];
              final isSelected = state.selectedIds.contains(item.id);
              final folderCount = item.isFolder
                  ? recursiveFolderItemCount(state.folderTree, item.id)
                  : 0;
              final previewIds = item.isFolder
                  ? recursiveFolderPreviewIds(state.folderTree, item.id)
                  : const <String>[];
              final pathParts = controller.searchFolderPathFor(item.id);
              final dragIds = isSelected && state.selectedIds.isNotEmpty
                  ? state.selectedIds.toList(growable: false)
                  : <String>[item.id];
              final payload = VaultDragPayload(
                boxId: boxId,
                itemIds: dragIds,
                includesFolders: dragIds.any(
                  dragConfig.activeFolderIds.contains,
                ),
              );

              final tile = BrowserMasonryTile(
                boxId: boxId,
                item: item,
                selected: isSelected,
                selectionMode: state.isSelectionMode,
                cornerRadius: metrics.cornerRadius,
                folderItemCount: folderCount,
                folderPreviewItemIds: previewIds,
                searchFolderPath: pathParts.isNotEmpty
                    ? pathParts.join(context.t.app.common.breadcrumbSeparator)
                    : null,
                loadThumbnail: controller.loadThumbnail,
                onToggleSelect: () => controller.toggleSelection(item.id),
                onTap: () {
                  final cmdOrCtrl = isApple
                      ? HardwareKeyboard.instance.isMetaPressed
                      : HardwareKeyboard.instance.isControlPressed;
                  final shift = HardwareKeyboard.instance.isShiftPressed;
                  if (shift) {
                    controller.selectRangeTo(item.id);
                  } else if (cmdOrCtrl || state.isSelectionMode) {
                    controller.toggleSelection(item.id);
                  } else if (item.isFolder) {
                    controller.openFolder(item);
                  } else {
                    callbacks.onOpenItem(item, mediaItems);
                  }
                },
                onLongPress: isDesktopPlatform
                    ? () => controller.toggleSelection(item.id)
                    : null,
                onSecondaryTapDown: (d) =>
                    callbacks.onShowContextMenu(item, d.globalPosition),
              );

              return BrowserDraggableTile(
                boxId: boxId,
                item: item,
                payload: payload,
                borderRadius: metrics.cornerRadius,
                enableManualReorder: dragConfig.enableManualReorder,
                sameKindIds: item.isFolder
                    ? dragConfig.folderIds
                    : dragConfig.mediaIds,
                externalHovered: dragConfig.hoveredExternalFolderId == item.id,
                folderRegionKey: item.isFolder
                    ? dragConfig.folderDropRegions.keyFor(item.id)
                    : null,
                onMoveIntoFolder: callbacks.onDropPayloadToFolder,
                onSpringLoadFolder: controller.openFolder,
                onReorderItem: (draggedId, targetId) => controller.reorderItem(
                  draggedId: draggedId,
                  targetId: targetId,
                ),
                onExternalDragStarted: callbacks.onExternalDragStarted,
                onStationaryLongPress: !isDesktopPlatform
                    ? () => controller.toggleSelection(item.id)
                    : null,
                child: tile,
              );
            },
          ),
        ),
      );
      folderContent = state.errorMessage == null
          ? grid
          : Stack(
              fit: StackFit.expand,
              children: [
                grid,
                Positioned(
                  top: metrics.topChromeH,
                  left: 14,
                  right: 14,
                  child: _BrowserErrorBanner(
                    message: state.errorMessage!,
                    onRetry: () => unawaited(controller.load()),
                  ),
                ),
              ],
            );
    }

    return ClipRect(
      child: AnimatedSwitcher(
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 280),
        layoutBuilder: (currentChild, previousChildren) => Stack(
          fit: StackFit.expand,
          children: [...previousChildren, ?currentChild],
        ),
        transitionBuilder: (child, animation) {
          final dir = state.folderTransitionDirection;
          if (dir == 0 || reduceMotion) return child;
          final isIncoming = child.key == folderKey;
          final beginOffset = isIncoming
              ? Offset(dir.toDouble(), 0.0)
              : Offset(-dir.toDouble(), 0.0);
          return SlideTransition(
            position: Tween<Offset>(begin: beginOffset, end: Offset.zero)
                .animate(
                  CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                    reverseCurve: Curves.easeInCubic,
                  ),
                ),
            child: child,
          );
        },
        child: KeyedSubtree(key: folderKey, child: folderContent),
      ),
    );
  }
}

class _BrowserErrorBanner extends StatelessWidget {
  const _BrowserErrorBanner({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = GlassTheme.colorsOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          colors.destructive.withValues(alpha: isDark ? 0.16 : 0.10),
          colors.cardFill,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppTheme.destructive.withValues(alpha: 0.45),
          width: 0.8,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            const Icon(
              Icons.error_outline_rounded,
              size: 16,
              color: AppTheme.destructive,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.destructive,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                minimumSize: Size.zero,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                context.t.app.common.retry,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

int recursiveFolderItemCount(List<VaultFolderNode> nodes, String targetId) {
  final node = _findFolderNode(nodes, targetId);
  return node == null ? 0 : _sumNodeItems(node);
}

List<String> recursiveFolderPreviewIds(
  List<VaultFolderNode> tree,
  String folderId,
) {
  final node = _findFolderNode(tree, folderId);
  if (node == null || node.previewItemIds.isEmpty) return const [];
  return node.previewItemIds.length <= 4
      ? node.previewItemIds
      : node.previewItemIds.sublist(0, 4);
}

VaultFolderNode? _findFolderNode(List<VaultFolderNode> nodes, String targetId) {
  for (final n in nodes) {
    if (n.id == targetId) return n;
    final nested = _findFolderNode(n.children, targetId);
    if (nested != null) return nested;
  }
  return null;
}

int _sumNodeItems(VaultFolderNode node) {
  var total = node.itemCount;
  for (final c in node.children) {
    total += _sumNodeItems(c);
  }
  return total;
}

class EmptyBoxContent extends StatelessWidget {
  const EmptyBoxContent({
    super.key,
    required this.isFolder,
    required this.supportsPhotoLibrary,
    required this.supportsCamera,
    required this.onImportPhotos,
    required this.onImportFromCamera,
    required this.onImportFiles,
    required this.onCreateFolder,
  });

  final bool isFolder;
  final bool supportsPhotoLibrary;
  final bool supportsCamera;
  final VoidCallback onImportPhotos;
  final VoidCallback onImportFromCamera;
  final VoidCallback onImportFiles;
  final VoidCallback onCreateFolder;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final isDesktop = !supportsPhotoLibrary && !supportsCamera;

    return GlassEmptyState(
      emblem: isFolder
          ? GlassIcon.folder(size: 32, color: colors.labelPrimary)
          : GlassIcon.photoLibrary(size: 32, color: colors.labelPrimary),
      title: isFolder
          ? context.t.boxBrowser.emptyFolder
          : context.t.boxBrowser.emptyBox,
      subtitle: isDesktop ? context.t.boxBrowser.dropOrPasteHere : null,
      action: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: GlassLayer(
          role: GlassSurfaceRole.chrome,
          useBackdropGroup: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (supportsPhotoLibrary) ...[
                GlassButton(
                  label: context.t.app.common.photoLibrary,
                  icon: GlassIcon.photoLibrary(size: 18, color: Colors.white),
                  style: GlassButtonStyle.prominent,
                  height: 48,
                  width: double.infinity,
                  shape: const LiquidRoundedSuperellipse(borderRadius: 24),
                  onTap: onImportPhotos,
                ),
                const SizedBox(height: 10),
                Row(
                  children: supportsCamera
                      ? [
                          Expanded(
                            child: GlassButton(
                              label: context.t.app.common.camera,
                              icon: GlassIcon.camera(
                                size: 17,
                                color: colors.labelPrimary,
                              ),
                              height: 44,
                              shape: const LiquidRoundedSuperellipse(
                                borderRadius: 22,
                              ),
                              onTap: onImportFromCamera,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: GlassButton(
                              label: context.t.app.common.files,
                              icon: GlassIcon.document(
                                size: 17,
                                color: colors.labelPrimary,
                              ),
                              height: 44,
                              shape: const LiquidRoundedSuperellipse(
                                borderRadius: 22,
                              ),
                              onTap: onImportFiles,
                            ),
                          ),
                        ]
                      : [
                          Expanded(
                            child: GlassButton(
                              label: context.t.app.common.files,
                              icon: GlassIcon.document(
                                size: 17,
                                color: colors.labelPrimary,
                              ),
                              height: 44,
                              shape: const LiquidRoundedSuperellipse(
                                borderRadius: 22,
                              ),
                              onTap: onImportFiles,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: GlassButton(
                              label: context.t.app.common.newFolder,
                              icon: GlassIcon.folder(
                                size: 17,
                                color: colors.labelPrimary,
                              ),
                              height: 44,
                              shape: const LiquidRoundedSuperellipse(
                                borderRadius: 22,
                              ),
                              onTap: onCreateFolder,
                            ),
                          ),
                        ],
                ),
              ] else ...[
                GlassButton(
                  label: context.t.app.common.files,
                  icon: GlassIcon.document(size: 18, color: Colors.white),
                  style: GlassButtonStyle.prominent,
                  height: 48,
                  width: double.infinity,
                  shape: const LiquidRoundedSuperellipse(borderRadius: 24),
                  onTap: onImportFiles,
                ),
                const SizedBox(height: 10),
                GlassButton(
                  label: context.t.app.common.newFolder,
                  icon: GlassIcon.folder(size: 17, color: colors.labelPrimary),
                  height: 44,
                  width: double.infinity,
                  shape: const LiquidRoundedSuperellipse(borderRadius: 22),
                  onTap: onCreateFolder,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
