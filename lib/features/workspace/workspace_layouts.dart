import 'dart:math' as math;

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../../app/i18n/strings.g.dart';
import '../../app/theme.dart';
import '../box_auth/unlock_box_sheet.dart';
import '../box_browser/box_browser_view.dart';
import '../media_playback/audio_player/audio_playback_controller.dart';
import '../settings/settings_view.dart';
import 'compact_boxes_sheet.dart';
import 'vault_sidebar.dart';
import 'workspace_model.dart';

/// Cohesive callback bundle shared across sidebar, book-pose, and compact-dock
/// workspace layouts.
@immutable
class WorkspaceLayoutActions {
  const WorkspaceLayoutActions({
    required this.onToggleSidebar,
    required this.onOpenSettings,
    required this.onCreateBox,
    required this.onOpenExisting,
    required this.onLockAll,
    required this.onSelectBox,
    required this.onOpenBoxSettings,
    required this.onLockBox,
    required this.onDropItemsToBox,
    required this.onOpenAudioPlayer,
    required this.onOpenItem,
  });

  final VoidCallback onToggleSidebar;
  final VoidCallback onOpenSettings;
  final VoidCallback onCreateBox;
  final VoidCallback onOpenExisting;
  final VoidCallback onLockAll;
  final ValueChanged<BoxSummary> onSelectBox;
  final ValueChanged<BoxSummary> onOpenBoxSettings;
  final ValueChanged<BoxSummary> onLockBox;
  final void Function(VaultDragPayload, BoxSummary, bool) onDropItemsToBox;
  final VoidCallback onOpenAudioPlayer;
  final void Function(VaultItem item, List<VaultItem> siblings) onOpenItem;
}

/// Wide-screen floating collapsible Liquid Glass sidebar workspace layout.
class SidebarWorkspaceLayout extends StatelessWidget {
  const SidebarWorkspaceLayout({
    super.key,
    required this.sidebarWidth,
    required this.boxes,
    required this.unlockedCount,
    required this.state,
    required this.activeBox,
    required this.searchTrigger,
    required this.actions,
  });

  final double sidebarWidth;
  final List<BoxSummary> boxes;
  final int unlockedCount;
  final WorkspaceState state;
  final BoxSummary activeBox;
  final ValueListenable<int> searchTrigger;
  final WorkspaceLayoutActions actions;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final topSafe = AppTheme.topChromeSafeInset(context);
    final isMac = !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;
    final labelPrimary = GlassTheme.colorsOf(context).labelPrimary;
    final sidebarVisible = !state.sidebarCollapsed;
    const inset = 12.0;
    final sidebarTop = isMac ? 8.0 : pad.top + 4.0;
    // Exact pinned coordinates matching VaultSidebar's top-left 40×40 slot
    // (left: 12 + 12 = 24, top: sidebarTop + (isMac ? 36 : 12) = topSafe + 16),
    // vertically centered with BrowserTopBar (topSafe + 14, height 44).
    final pinnedLeft = inset + 12.0;
    final pinnedTop = topSafe + 16.0;

    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedPadding(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.only(
            left: sidebarVisible ? sidebarWidth + inset * 2 : 0,
          ),
          child: _WorkspaceDetailWithAudioClearance(
            destination: state.destination,
            activeBox: activeBox,
            searchTrigger: searchTrigger,
            showSidebarButton: false,
            leadingChromeClearance: state.sidebarCollapsed ? 58.0 : 0.0,
            baseBottomClearance: 0.0,
            activeAudioClearance: 86.0,
            onShowSidebar: actions.onToggleSidebar,
            onOpenBoxSettings: () => actions.onOpenBoxSettings(activeBox),
            onLockBox: () => actions.onLockBox(activeBox),
            onSelectUnlocked: actions.onSelectBox,
            onOpenItem: actions.onOpenItem,
          ),
        ),
        Positioned(
          left: (sidebarVisible ? sidebarWidth + inset * 2 : 0) + 16,
          right: 16,
          bottom: pad.bottom + 14,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: WorkspaceAudioMiniPlayer(
                onOpen: actions.onOpenAudioPlayer,
              ),
            ),
          ),
        ),
        AnimatedPositioned(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          left: sidebarVisible ? inset : -(sidebarWidth + 24),
          top: sidebarTop,
          bottom: pad.bottom + inset,
          child: VaultSidebar(
            width: sidebarWidth,
            boxes: boxes,
            selectedBoxId: activeBox.id,
            settingsSelected:
                state.destination == WorkspaceDestination.settings,
            unlockedCount: unlockedCount,
            pinnedLeadingToggle: true,
            onToggleSidebar: actions.onToggleSidebar,
            onOpenSettings: actions.onOpenSettings,
            onCreateBox: actions.onCreateBox,
            onOpenExisting: actions.onOpenExisting,
            onLockAll: actions.onLockAll,
            onSelectBox: actions.onSelectBox,
            onOpenBoxSettings: actions.onOpenBoxSettings,
            onLockBox: actions.onLockBox,
            onDropItemsToBox: actions.onDropItemsToBox,
          ),
        ),
        // Single persistent sidebar toggle pinned above VaultSidebar so the
        // sidebar slides smoothly out from behind it without shifting a pixel.
        Positioned(
          left: pinnedLeft,
          top: pinnedTop,
          width: 40,
          height: 40,
          child: sidebarVisible
              ? Semantics(
                  button: true,
                  label: context.t.app.common.hideSidebar,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: actions.onToggleSidebar,
                    child: Center(
                      child: GlassIcon.sidebarLeft(
                        size: 17,
                        color: labelPrimary,
                      ),
                    ),
                  ),
                )
              : GlassIconButton(
                  size: 40,
                  semanticLabel: context.t.app.common.showSidebar,
                  useOwnLayer: true,
                  icon: GlassIcon.sidebarLeft(size: 17, color: labelPrimary),
                  onPressed: actions.onToggleSidebar,
                ),
        ),
      ],
    );
  }
}

/// Foldable Book Pose workspace layout splitting sidebar left of hinge and
/// browser + floating mini-player right of hinge.
class BookPoseWorkspaceLayout extends StatelessWidget {
  const BookPoseWorkspaceLayout({
    super.key,
    required this.fold,
    required this.boxes,
    required this.unlockedCount,
    required this.state,
    required this.activeBox,
    required this.searchTrigger,
    required this.actions,
  });

  final FoldPostureGeometry fold;
  final List<BoxSummary> boxes;
  final int unlockedCount;
  final WorkspaceState state;
  final BoxSummary activeBox;
  final ValueListenable<int> searchTrigger;
  final WorkspaceLayoutActions actions;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return HingeSplitDeckLayout(
      postureOverride: fold,
      primaryPane: Padding(
        padding: EdgeInsets.fromLTRB(12, pad.top + 12, 12, pad.bottom + 12),
        child: LayoutBuilder(
          builder: (_, box) => VaultSidebar(
            width: box.maxWidth,
            boxes: boxes,
            selectedBoxId: activeBox.id,
            settingsSelected:
                state.destination == WorkspaceDestination.settings,
            unlockedCount: unlockedCount,
            onToggleSidebar: actions.onToggleSidebar,
            onOpenSettings: actions.onOpenSettings,
            onCreateBox: actions.onCreateBox,
            onOpenExisting: actions.onOpenExisting,
            onLockAll: actions.onLockAll,
            onSelectBox: actions.onSelectBox,
            onOpenBoxSettings: actions.onOpenBoxSettings,
            onLockBox: actions.onLockBox,
            onDropItemsToBox: actions.onDropItemsToBox,
          ),
        ),
      ),
      secondaryDeck: Stack(
        fit: StackFit.expand,
        children: [
          _WorkspaceDetailWithAudioClearance(
            destination: state.destination,
            activeBox: activeBox,
            searchTrigger: searchTrigger,
            showSidebarButton: false,
            onShowSidebar: null,
            baseBottomClearance: 0.0,
            activeAudioClearance: 86.0,
            onOpenBoxSettings: () => actions.onOpenBoxSettings(activeBox),
            onLockBox: () => actions.onLockBox(activeBox),
            onSelectUnlocked: actions.onSelectBox,
            onOpenItem: actions.onOpenItem,
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: pad.bottom + 14,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: WorkspaceAudioMiniPlayer(
                  onOpen: actions.onOpenAudioPlayer,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact/medium bottom Liquid Glass dock workspace layout (`width < 840pt`).
class CompactDockWorkspaceLayout extends StatefulWidget {
  const CompactDockWorkspaceLayout({
    super.key,
    required this.spec,
    required this.bottomPadding,
    required this.boxes,
    required this.unlockedCount,
    required this.state,
    required this.activeBox,
    required this.searchTrigger,
    required this.actions,
  });

  final AdaptiveLayoutSpec spec;
  final double bottomPadding;
  final List<BoxSummary> boxes;
  final int unlockedCount;
  final WorkspaceState state;
  final BoxSummary activeBox;
  final ValueListenable<int> searchTrigger;
  final WorkspaceLayoutActions actions;

  @override
  State<CompactDockWorkspaceLayout> createState() =>
      _CompactDockWorkspaceLayoutState();
}

class _CompactDockWorkspaceLayoutState
    extends State<CompactDockWorkspaceLayout> {
  bool _boxesPopoverOpen = false;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final labelPrimary = colors.labelPrimary;
    final labelSecondary = colors.labelSecondary;
    final dockH = widget.spec.bottomDockHeight;
    final dockMaxW = switch (widget.spec.sizeClass) {
      GlassSizeClass.compact => double.infinity,
      GlassSizeClass.medium => 360.0,
      GlassSizeClass.expanded => 380.0,
    };
    final effectiveDockW = math.min(widget.spec.size.width - 32.0, dockMaxW);
    final bottomOffset =
        widget.bottomPadding +
        (widget.spec.sizeClass == GlassSizeClass.expanded ? 16.0 : 10.0);

    return BackdropGroup(
      child: Stack(
        fit: StackFit.expand,
        children: [
          _WorkspaceDetailWithAudioClearance(
            destination: widget.state.destination,
            activeBox: widget.activeBox,
            searchTrigger: widget.searchTrigger,
            showSidebarButton: false,
            onShowSidebar: null,
            baseBottomClearance: dockH + 24.0,
            activeAudioClearance: 76.0,
            onOpenBoxSettings: () =>
                widget.actions.onOpenBoxSettings(widget.activeBox),
            onLockBox: () => widget.actions.onLockBox(widget.activeBox),
            onSelectUnlocked: widget.actions.onSelectBox,
            onOpenItem: widget.actions.onOpenItem,
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: bottomOffset + dockH + 10,
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: dockMaxW),
                child: WorkspaceAudioMiniPlayer(
                  onOpen: widget.actions.onOpenAudioPlayer,
                ),
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: bottomOffset,
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: dockMaxW),
                child: GlassLayer(
                  role: GlassSurfaceRole.chrome,
                  blendAmount: 0.0,
                  useBackdropGroup: true,
                  child: Row(
                    children: [
                      Expanded(
                        child: GlassPopover(
                          inPlaceMorph: true,
                          popoverWidth: effectiveDockW,
                          popoverBorderRadius: 30,
                          alignment: GlassMenuAlignment.topLeft,
                          semanticLabel: context.t.workspace.switchBox,
                          onOpen: () {
                            if (mounted) {
                              setState(() => _boxesPopoverOpen = true);
                            }
                          },
                          onClose: () {
                            if (mounted) {
                              setState(() => _boxesPopoverOpen = false);
                            }
                          },
                          triggerBuilder: (_, toggle) => GlassButton.custom(
                            height: dockH,
                            shape: LiquidRoundedSuperellipse(
                              borderRadius: dockH / 2,
                            ),
                            onTap: toggle,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                              ),
                              child: Row(
                                children: [
                                  widget.activeBox.isUnlocked
                                      ? GlassIcon.lockOpen(
                                          size: 16,
                                          color: labelPrimary,
                                        )
                                      : GlassIcon.lockClosed(
                                          size: 16,
                                          color: labelSecondary,
                                        ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      widget.activeBox.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: -0.2,
                                        color: labelPrimary,
                                        decoration: TextDecoration.none,
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    Icons.unfold_more_rounded,
                                    size: 17,
                                    color: labelSecondary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          contentBuilder: (popCtx, close) {
                            final kbInset = MediaQuery.viewInsetsOf(popCtx)
                                .bottom;
                            final lift = math.max(0.0, kbInset - bottomOffset);
                            return Material(
                              type: MaterialType.transparency,
                              child: InheritedGlassSurfaceStyle(
                                surfaceStyle: GlassSurfaceStyle.solid,
                                child: AnimatedPadding(
                                  duration: const Duration(milliseconds: 180),
                                  curve: Curves.easeOutCubic,
                                  padding: EdgeInsets.fromLTRB(
                                    18,
                                    16,
                                    18,
                                    18 + lift,
                                  ),
                                  child: CompactBoxesPopoverContent(
                                    boxes: widget.boxes,
                                    selectedBoxId: widget.activeBox.id,
                                    unlockedCount: widget.unlockedCount,
                                    onSelectBox: (b) {
                                      close();
                                      widget.actions.onSelectBox(b);
                                    },
                                    onOpenBoxSettings: (b) {
                                      close();
                                      widget.actions.onOpenBoxSettings(b);
                                    },
                                    onCreateBox: () {
                                      close();
                                      widget.actions.onCreateBox();
                                    },
                                    onOpenExisting: () {
                                      close();
                                      widget.actions.onOpenExisting();
                                    },
                                    onLockAll: () {
                                      close();
                                      widget.actions.onLockAll();
                                    },
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      GlassMaterialize(
                        visible: !_boxesPopoverOpen,
                        duration: const Duration(milliseconds: 200),
                        exitDuration: const Duration(milliseconds: 180),
                        scaleFrom: 1.04,
                        child: IgnorePointer(
                          ignoring: _boxesPopoverOpen,
                          child: GlassIconButton(
                            size: dockH,
                            semanticLabel: context.t.app.common.settings,
                            icon: GlassIcon.gear(size: 19, color: labelPrimary),
                            onPressed: widget.actions.onOpenSettings,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Narrow Riverpod leaf isolating `hasActiveTrack` bottom-clearance updates so
/// audio metadata, play/pause, position ticks, and sleep timer ticks never
/// rebuild parent layouts or `BoxBrowserView`.
class _WorkspaceDetailWithAudioClearance extends ConsumerWidget {
  const _WorkspaceDetailWithAudioClearance({
    required this.destination,
    required this.activeBox,
    required this.searchTrigger,
    required this.showSidebarButton,
    required this.onShowSidebar,
    required this.baseBottomClearance,
    required this.activeAudioClearance,
    required this.onOpenBoxSettings,
    required this.onLockBox,
    required this.onSelectUnlocked,
    required this.onOpenItem,
    this.leadingChromeClearance = 0.0,
  });

  final WorkspaceDestination destination;
  final BoxSummary activeBox;
  final ValueListenable<int> searchTrigger;
  final bool showSidebarButton;
  final VoidCallback? onShowSidebar;
  final double baseBottomClearance;
  final double activeAudioClearance;
  final VoidCallback onOpenBoxSettings;
  final VoidCallback onLockBox;
  final ValueChanged<BoxSummary> onSelectUnlocked;
  final void Function(VaultItem item, List<VaultItem> siblings) onOpenItem;
  final double leadingChromeClearance;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasActiveTrack = ref.watch(
      audioPlaybackControllerProvider.select((s) => s.hasActiveTrack),
    );
    return WorkspaceDetailContentPane(
      destination: destination,
      activeBox: activeBox,
      searchTrigger: searchTrigger,
      showSidebarButton: showSidebarButton,
      onShowSidebar: onShowSidebar,
      leadingChromeClearance: leadingChromeClearance,
      bottomChromeClearance:
          baseBottomClearance + (hasActiveTrack ? activeAudioClearance : 0.0),
      onOpenBoxSettings: onOpenBoxSettings,
      onLockBox: onLockBox,
      onSelectUnlocked: onSelectUnlocked,
      onOpenItem: onOpenItem,
    );
  }
}

/// Floating Liquid Glass mini-player bar observing only coarse playback fields
/// and isolating 100ms position updates inside [ValueListenableBuilder].
class WorkspaceAudioMiniPlayer extends ConsumerWidget {
  const WorkspaceAudioMiniPlayer({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mini = ref.watch(
      audioPlaybackControllerProvider.select(
        (s) => (
          hasActiveTrack: s.hasActiveTrack,
          title: s.title,
          artist: s.artist,
          isPlaying: s.isPlaying,
          artworkBytes: s.artworkBytes,
          hasNext: s.hasNext,
        ),
      ),
    );

    final artwork = mini.artworkBytes;
    final artworkWidget = artwork != null && artwork.isNotEmpty
        ? Image.memory(artwork, fit: BoxFit.cover, gaplessPlayback: true)
        : null;

    return GlassMaterialize(
      visible: mini.hasActiveTrack,
      scaleFrom: 0.96,
      maintainState: false,
      child: Consumer(
        builder: (context, ref, _) {
          final durationSeconds = ref.watch(
            audioPlaybackControllerProvider.select((s) => s.durationSeconds),
          );
          final controller = ref.read(audioPlaybackControllerProvider.notifier);
          return ValueListenableBuilder<double>(
            valueListenable: controller.positionSecondsListenable,
            builder: (_, pos, _) {
              final progress = durationSeconds <= 0
                  ? 0.0
                  : (pos / durationSeconds).clamp(0.0, 1.0);
              return AudioMiniPlayerBar(
                title: mini.title,
                artist: mini.artist,
                artwork: artworkWidget,
                isPlaying: mini.isPlaying,
                progress: progress,
                onTap: onOpen,
                onTogglePlay: controller.togglePlay,
                onNext: mini.hasNext ? controller.skipNext : null,
                onClose: controller.stopAll,
              );
            },
          );
        },
      ),
    );
  }
}

/// Active workspace detail pane switching between embedded Settings, the locked
/// box gate, and the unlocked [BoxBrowserView].
class WorkspaceDetailContentPane extends StatelessWidget {
  const WorkspaceDetailContentPane({
    super.key,
    required this.destination,
    required this.activeBox,
    required this.searchTrigger,
    required this.showSidebarButton,
    required this.onShowSidebar,
    required this.onOpenBoxSettings,
    required this.onLockBox,
    required this.onSelectUnlocked,
    required this.onOpenItem,
    this.leadingChromeClearance = 0.0,
    this.bottomChromeClearance = 0.0,
  });

  final WorkspaceDestination destination;
  final BoxSummary activeBox;
  final ValueListenable<int> searchTrigger;
  final bool showSidebarButton;
  final VoidCallback? onShowSidebar;
  final VoidCallback onOpenBoxSettings;
  final VoidCallback onLockBox;
  final ValueChanged<BoxSummary> onSelectUnlocked;
  final void Function(VaultItem item, List<VaultItem> siblings) onOpenItem;
  final double leadingChromeClearance;
  final double bottomChromeClearance;

  @override
  Widget build(BuildContext context) {
    if (destination == WorkspaceDestination.settings) {
      return SettingsView(
        embedded: true,
        onToggleSidebar: showSidebarButton ? onShowSidebar : null,
        leadingChromeClearance: leadingChromeClearance,
      );
    }

    if (!activeBox.isUnlocked) {
      return LockedBoxGateView(
        box: activeBox,
        showSidebarButton: showSidebarButton,
        onShowSidebar: onShowSidebar,
        onUnlocked: onSelectUnlocked,
      );
    }

    return BoxBrowserView(
      boxId: activeBox.id,
      onOpenItem: onOpenItem,
      onOpenBoxSettings: onOpenBoxSettings,
      onLockBox: onLockBox,
      showSidebarButton: showSidebarButton,
      onShowSidebar: onShowSidebar,
      leadingChromeClearance: leadingChromeClearance,
      bottomChromeClearance: bottomChromeClearance,
      searchTrigger: searchTrigger,
    );
  }
}
