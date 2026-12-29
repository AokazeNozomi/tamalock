import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/models/vault_models.dart';
import '../../../../theme/app_theme.dart';

/// Tracks screen rects of visible folder tiles so external Finder/desktop file
/// drops carrying window coordinates can target a specific folder directly.
class FolderDropRegionRegistry {
  final Map<String, GlobalKey> _keys = {};

  GlobalKey keyFor(String folderId) =>
      _keys.putIfAbsent(folderId, GlobalKey.new);

  void prune(Set<String> activeFolderIds) {
    _keys.removeWhere((id, _) => !activeFolderIds.contains(id));
  }

  String? hitTest(Offset globalPosition) {
    for (final entry in _keys.entries) {
      final render = entry.value.currentContext?.findRenderObject();
      if (render is RenderBox && render.hasSize) {
        final origin = render.localToGlobal(Offset.zero);
        final bounds = origin & render.size;
        if (bounds.contains(globalPosition)) {
          return entry.key;
        }
      }
    }
    return null;
  }

  void clear() => _keys.clear();
}

/// Cohesive drag-source and drop-target wrapper for masonry browser tiles:
/// - Allows dragging single items or multi-selected batches in **all** sort modes
/// - Wraps folder tiles with a concentric sapphire drop halo, `1.03×` hover
///   scale, and `750ms` spring-load timer to open nested folders while dragging
/// - Supports outer-edge insertion indicator vs. folder-center drop in
///   [BrowserSortMode.manual]
/// - Triggers optional [onExternalDragStarted] on desktop platforms once drag
///   motion passes threshold so macOS/iOS native drag sessions carry lazy file
///   promises alongside internal move payloads.
class BrowserDraggableTile extends StatefulWidget {
  const BrowserDraggableTile({
    super.key,
    required this.boxId,
    required this.item,
    required this.payload,
    required this.borderRadius,
    required this.enableManualReorder,
    required this.sameKindIds,
    required this.externalHovered,
    required this.onMoveIntoFolder,
    required this.onSpringLoadFolder,
    required this.onReorderItem,
    this.folderRegionKey,
    this.onExternalDragStarted,
    this.onStationaryLongPress,
    required this.child,
  });

  final String boxId;
  final VaultItem item;
  final VaultDragPayload payload;
  final double borderRadius;
  final bool enableManualReorder;
  final Set<String> sameKindIds;
  final bool externalHovered;
  final void Function(VaultDragPayload payload, String targetFolderId)
  onMoveIntoFolder;
  final ValueChanged<VaultItem> onSpringLoadFolder;
  final void Function(String draggedItemId, String targetItemId) onReorderItem;
  final GlobalKey? folderRegionKey;
  final void Function(VaultDragPayload payload, Offset globalPosition)?
  onExternalDragStarted;
  final VoidCallback? onStationaryLongPress;
  final Widget child;

  @override
  State<BrowserDraggableTile> createState() => _BrowserDraggableTileState();
}

class _BrowserDraggableTileState extends State<BrowserDraggableTile> {
  Timer? _springLoadTimer;
  bool _isHoveringCenter = false;
  bool _isHoveringEdge = false;
  bool _externalDragInvoked = false;
  bool _dragMovedPastSlop = false;
  Offset? _dragStartPosition;

  bool get _isDesktopPointer =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux);

  @override
  void dispose() {
    _springLoadTimer?.cancel();
    super.dispose();
  }

  void _startSpringLoad() {
    if (!widget.item.isFolder || _springLoadTimer != null) return;
    _springLoadTimer = Timer(const Duration(milliseconds: 750), () {
      _springLoadTimer = null;
      if (mounted && _isHoveringCenter) {
        widget.onSpringLoadFolder(widget.item);
      }
    });
  }

  void _cancelSpringLoad() {
    _springLoadTimer?.cancel();
    _springLoadTimer = null;
  }

  bool _canAcceptPayload(VaultDragPayload? data) {
    if (data == null || data.itemIds.isEmpty) return false;
    if (widget.item.isFolder) {
      return data.boxId != widget.boxId ||
          !data.itemIds.contains(widget.item.id);
    }
    return widget.enableManualReorder &&
        data.boxId == widget.boxId &&
        data.itemIds.length == 1 &&
        data.itemIds.first != widget.item.id &&
        widget.sameKindIds.contains(data.itemIds.first);
  }

  bool _isInCenterZone(Offset localPosition, Size size) {
    if (!widget.enableManualReorder || !widget.item.isFolder) return true;
    final dx = size.width > 0 ? localPosition.dx / size.width : 0.5;
    return dx >= 0.2 && dx <= 0.8;
  }

  void _updateHover(DragTargetDetails<VaultDragPayload> details) {
    final render = context.findRenderObject();
    if (render is! RenderBox || !render.hasSize) return;
    final local = render.globalToLocal(details.offset);
    final isCenter =
        widget.item.isFolder && _isInCenterZone(local, render.size);
    final isEdge =
        widget.enableManualReorder &&
        details.data.boxId == widget.boxId &&
        details.data.itemIds.length == 1 &&
        details.data.itemIds.first != widget.item.id &&
        widget.sameKindIds.contains(details.data.itemIds.first) &&
        !isCenter;

    if (isCenter != _isHoveringCenter || isEdge != _isHoveringEdge) {
      setState(() {
        _isHoveringCenter = isCenter;
        _isHoveringEdge = isEdge;
      });
    }
    if (isCenter) {
      _startSpringLoad();
    } else {
      _cancelSpringLoad();
    }
  }

  void _clearHover() {
    _cancelSpringLoad();
    if (_isHoveringCenter || _isHoveringEdge) {
      setState(() {
        _isHoveringCenter = false;
        _isHoveringEdge = false;
      });
    }
  }

  Widget _buildFeedback(BoxConstraints constraints) {
    final count = widget.payload.itemIds.length;
    final card = constraints.hasBoundedWidth && constraints.hasBoundedHeight
        ? SizedBox.fromSize(size: constraints.biggest, child: widget.child)
        : constraints.hasBoundedWidth
        ? SizedBox(width: constraints.maxWidth, child: widget.child)
        : ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180, maxHeight: 180),
            child: widget.child,
          );
    return IgnorePointer(
      child: Material(
        type: MaterialType.transparency,
        child: FractionalTranslation(
          translation: const Offset(-0.5, -0.5),
          child: Transform.scale(
            scale: 1.03,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                card,
                if (count > 1)
                  Positioned(
                    right: -8,
                    top: -8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.accentBlue,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      child: Text(
                        '$count',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final shape = RoundedSuperellipseBorder(
      borderRadius: BorderRadius.circular(widget.borderRadius),
    );

    final targetContent = LayoutBuilder(
      builder: (context, constraints) {
        final feedback = _buildFeedback(constraints);
        final placeholder = DecoratedBox(
          decoration: ShapeDecoration(color: colors.trackFill, shape: shape),
          child: const SizedBox.expand(),
        );

        final Widget draggable = _isDesktopPointer
            ? Draggable<VaultDragPayload>(
                data: widget.payload,
                dragAnchorStrategy: pointerDragAnchorStrategy,
                feedback: feedback,
                childWhenDragging: placeholder,
                onDragStarted: () {
                  _externalDragInvoked = false;
                },
                onDragUpdate: (details) {
                  if (_externalDragInvoked ||
                      widget.onExternalDragStarted == null) {
                    return;
                  }
                  final windowSize = MediaQuery.sizeOf(context);
                  final pos = details.globalPosition;
                  final atWindowEdge =
                      pos.dx <= 10 ||
                      pos.dy <= 10 ||
                      pos.dx >= windowSize.width - 10 ||
                      pos.dy >= windowSize.height - 10;
                  if (atWindowEdge) {
                    _externalDragInvoked = true;
                    widget.onExternalDragStarted!(widget.payload, pos);
                  }
                },
                child: widget.child,
              )
            : LongPressDraggable<VaultDragPayload>(
                data: widget.payload,
                dragAnchorStrategy: pointerDragAnchorStrategy,
                feedback: feedback,
                childWhenDragging: placeholder,
                onDragStarted: () {
                  _externalDragInvoked = false;
                  _dragMovedPastSlop = false;
                  _dragStartPosition = null;
                },
                onDragUpdate: (details) {
                  final pos = details.globalPosition;
                  final start = _dragStartPosition ??= pos;
                  if ((pos - start).distance > 8.0) {
                    _dragMovedPastSlop = true;
                  }
                  if (_externalDragInvoked ||
                      widget.onExternalDragStarted == null ||
                      kIsWeb ||
                      defaultTargetPlatform != TargetPlatform.android) {
                    return;
                  }
                  final windowSize = MediaQuery.sizeOf(context);
                  final atWindowEdge =
                      pos.dx <= 14 ||
                      pos.dy <= 14 ||
                      pos.dx >= windowSize.width - 14 ||
                      pos.dy >= windowSize.height - 14;
                  if (atWindowEdge) {
                    _externalDragInvoked = true;
                    widget.onExternalDragStarted!(widget.payload, pos);
                  }
                },
                onDraggableCanceled: (_, _) {
                  if (!_dragMovedPastSlop && !_externalDragInvoked) {
                    widget.onStationaryLongPress?.call();
                  }
                },
                child: widget.child,
              );

        return DragTarget<VaultDragPayload>(
          onWillAcceptWithDetails: (details) => _canAcceptPayload(details.data),
          onMove: _updateHover,
          onLeave: (_) => _clearHover(),
          onAcceptWithDetails: (details) {
            final wasCenter = _isHoveringCenter;
            final wasEdge = _isHoveringEdge;
            _clearHover();
            if (widget.item.isFolder && (wasCenter || !wasEdge)) {
              widget.onMoveIntoFolder(details.data, widget.item.id);
            } else if (widget.enableManualReorder &&
                details.data.boxId == widget.boxId &&
                details.data.itemIds.length == 1) {
              widget.onReorderItem(details.data.itemIds.first, widget.item.id);
            }
          },
          builder: (context, _, _) {
            final showFolderHalo =
                widget.item.isFolder &&
                (_isHoveringCenter || widget.externalHovered);
            final showInsertEdge = _isHoveringEdge && !showFolderHalo;

            return AnimatedScale(
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              scale: showFolderHalo ? 1.03 : 1.0,
              child: Stack(
                fit: StackFit.passthrough,
                children: [
                  draggable,
                  if (showFolderHalo)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            color: AppTheme.accentBlue.withValues(alpha: 0.14),
                            shape: RoundedSuperellipseBorder(
                              borderRadius: BorderRadius.circular(
                                widget.borderRadius,
                              ),
                              side: const BorderSide(
                                color: AppTheme.accentBlue,
                                width: 2.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (showInsertEdge)
                    Positioned(
                      left: 0,
                      top: 4,
                      bottom: 4,
                      width: 3.5,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: AppTheme.accentBlue,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );

    if (widget.folderRegionKey != null) {
      return KeyedSubtree(key: widget.folderRegionKey, child: targetContent);
    }
    return targetContent;
  }
}
