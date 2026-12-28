import 'dart:math' as math;

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import '../../../core/app_dependencies.dart';
import '../../../core/vault_audio_playback_controller.dart';
import '../../box_auth/views/unlock_box_sheet.dart';
import '../../box_browser/views/box_browser_view.dart';
import '../../settings/views/settings_view.dart';
import '../view_models/workspace_view_model.dart';
import 'compact_boxes_sheet.dart';
import 'vault_sidebar.dart';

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
    required this.state,
    required this.activeBox,
    required this.dependencies,
    required this.searchTrigger,
    required this.actions,
  });

  final double sidebarWidth;
  final WorkspaceState state;
  final BoxSummary activeBox;
  final AppDependencies dependencies;
  final ValueListenable<int> searchTrigger;
  final WorkspaceLayoutActions actions;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final topSafe = AppTheme.topChromeSafeInset(context);
    final isMac = !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);
    final sidebarVisible = !state.sidebarCollapsed;
    const inset = 12.0;
    final sidebarTop = isMac ? 8.0 : pad.top + 4.0;
    // Exact pinned coordinates matching VaultSidebar's top-left 40×40 slot
    // (left: 12 + 12 = 24, top: sidebarTop + (isMac ? 36 : 12) = topSafe + 16),
    // vertically centered with BrowserTopBar (topSafe + 14, height 44).
    final pinnedLeft = inset + 12.0;
    final pinnedTop = topSafe + 16.0;

    return ListenableBuilder(
      listenable: dependencies.audioPlaybackController,
      builder: (_, _) {
        final audioState = dependencies.audioPlaybackController.state;
        return Stack(
          fit: StackFit.expand,
          children: [
            AnimatedPadding(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              padding: EdgeInsets.only(
                left: sidebarVisible ? sidebarWidth + inset * 2 : 0,
              ),
              child: WorkspaceDetailContentPane(
                state: state,
                activeBox: activeBox,
                dependencies: dependencies,
                searchTrigger: searchTrigger,
                showSidebarButton: false,
                leadingChromeClearance: state.sidebarCollapsed ? 58.0 : 0.0,
                bottomChromeClearance: audioState.hasActiveTrack ? 86.0 : 0.0,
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
                    controller: dependencies.audioPlaybackController,
                    state: audioState,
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
                boxes: state.boxes,
                selectedBoxId: activeBox.id,
                settingsSelected:
                    state.destination == WorkspaceDestination.settings,
                unlockedCount: state.unlockedCount,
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
                      label: 'Hide Sidebar',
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
                      semanticLabel: 'Show Sidebar',
                      useOwnLayer: true,
                      icon: GlassIcon.sidebarLeft(
                        size: 17,
                        color: labelPrimary,
                      ),
                      onPressed: actions.onToggleSidebar,
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// Foldable Book Pose workspace layout splitting sidebar left of hinge and
/// browser + floating mini-player right of hinge.
class BookPoseWorkspaceLayout extends StatelessWidget {
  const BookPoseWorkspaceLayout({
    super.key,
    required this.fold,
    required this.state,
    required this.activeBox,
    required this.dependencies,
    required this.searchTrigger,
    required this.actions,
  });

  final FoldPostureGeometry fold;
  final WorkspaceState state;
  final BoxSummary activeBox;
  final AppDependencies dependencies;
  final ValueListenable<int> searchTrigger;
  final WorkspaceLayoutActions actions;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return ListenableBuilder(
      listenable: dependencies.audioPlaybackController,
      builder: (_, _) {
        final audioState = dependencies.audioPlaybackController.state;
        return HingeSplitDeckLayout(
          postureOverride: fold,
          primaryPane: Padding(
            padding: EdgeInsets.fromLTRB(12, pad.top + 12, 12, pad.bottom + 12),
            child: LayoutBuilder(
              builder: (_, box) => VaultSidebar(
                width: box.maxWidth,
                boxes: state.boxes,
                selectedBoxId: activeBox.id,
                settingsSelected:
                    state.destination == WorkspaceDestination.settings,
                unlockedCount: state.unlockedCount,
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
              WorkspaceDetailContentPane(
                state: state,
                activeBox: activeBox,
                dependencies: dependencies,
                searchTrigger: searchTrigger,
                showSidebarButton: false,
                onShowSidebar: null,
                bottomChromeClearance: audioState.hasActiveTrack ? 86.0 : 0.0,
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
                      controller: dependencies.audioPlaybackController,
                      state: audioState,
                      onOpen: actions.onOpenAudioPlayer,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Compact/medium bottom Liquid Glass dock workspace layout (`width < 840pt`).
class CompactDockWorkspaceLayout extends StatefulWidget {
  const CompactDockWorkspaceLayout({
    super.key,
    required this.spec,
    required this.bottomPadding,
    required this.state,
    required this.activeBox,
    required this.dependencies,
    required this.searchTrigger,
    required this.actions,
  });

  final AdaptiveLayoutSpec spec;
  final double bottomPadding;
  final WorkspaceState state;
  final BoxSummary activeBox;
  final AppDependencies dependencies;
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);
    final labelSecondary = isDark
        ? AppTheme.labelSecondary
        : const Color(0xFF6E6E73);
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

    return ListenableBuilder(
      listenable: widget.dependencies.audioPlaybackController,
      builder: (_, _) {
        final audioState = widget.dependencies.audioPlaybackController.state;
        final extraMiniClearance = audioState.hasActiveTrack ? 76.0 : 0.0;
        return BackdropGroup(
          child: Stack(
            fit: StackFit.expand,
            children: [
              WorkspaceDetailContentPane(
                state: widget.state,
                activeBox: widget.activeBox,
                dependencies: widget.dependencies,
                searchTrigger: widget.searchTrigger,
                showSidebarButton: false,
                onShowSidebar: null,
                bottomChromeClearance: dockH + 24.0 + extraMiniClearance,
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
                      controller: widget.dependencies.audioPlaybackController,
                      state: audioState,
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
                              semanticLabel: 'Switch Box',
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
                                final kbInset = MediaQuery.viewInsetsOf(
                                  popCtx,
                                ).bottom;
                                final lift = math.max(
                                  0.0,
                                  kbInset - bottomOffset,
                                );
                                return Material(
                                  type: MaterialType.transparency,
                                  child: InheritedGlassSurfaceStyle(
                                    surfaceStyle: GlassSurfaceStyle.solid,
                                    child: AnimatedPadding(
                                      duration: const Duration(
                                        milliseconds: 180,
                                      ),
                                      curve: Curves.easeOutCubic,
                                      padding: EdgeInsets.fromLTRB(
                                        18,
                                        16,
                                        18,
                                        18 + lift,
                                      ),
                                      child: CompactBoxesPopoverContent(
                                        boxes: widget.state.boxes,
                                        selectedBoxId: widget.activeBox.id,
                                        unlockedCount:
                                            widget.state.unlockedCount,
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
                                semanticLabel: 'Settings',
                                icon: GlassIcon.gear(
                                  size: 19,
                                  color: labelPrimary,
                                ),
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
      },
    );
  }
}

/// Floating Liquid Glass mini-player bar shown when an audio queue is active.
class WorkspaceAudioMiniPlayer extends StatelessWidget {
  const WorkspaceAudioMiniPlayer({
    super.key,
    required this.controller,
    required this.state,
    required this.onOpen,
  });

  final VaultAudioPlaybackController controller;
  final VaultAudioPlaybackState state;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return GlassMaterialize(
      visible: state.hasActiveTrack,
      scaleFrom: 0.96,
      maintainState: false,
      child: ValueListenableBuilder<double>(
        valueListenable: controller.positionSecondsListenable,
        builder: (_, pos, _) {
          final progress = state.durationSeconds <= 0
              ? 0.0
              : (pos / state.durationSeconds).clamp(0.0, 1.0);
          final artwork = state.artworkBytes;
          return AudioMiniPlayerBar(
            title: state.title,
            artist: state.artist,
            artwork: artwork != null && artwork.isNotEmpty
                ? Image.memory(
                    artwork,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  )
                : null,
            isPlaying: state.isPlaying,
            progress: progress,
            onTap: onOpen,
            onTogglePlay: controller.togglePlay,
            onNext: state.hasNext ? controller.skipNext : null,
            onClose: controller.stopAll,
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
    required this.state,
    required this.activeBox,
    required this.dependencies,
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

  final WorkspaceState state;
  final BoxSummary activeBox;
  final AppDependencies dependencies;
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
    if (state.destination == WorkspaceDestination.settings) {
      return SettingsView(
        preferencesRepository: dependencies.preferencesRepository,
        vaultRepository: dependencies.vaultRepository,
        embedded: true,
        onToggleSidebar: showSidebarButton ? onShowSidebar : null,
        leadingChromeClearance: leadingChromeClearance,
      );
    }

    if (!activeBox.isUnlocked) {
      return LockedBoxGateView(
        vaultRepository: dependencies.vaultRepository,
        box: activeBox,
        showSidebarButton: showSidebarButton,
        onShowSidebar: onShowSidebar,
        onUnlocked: onSelectUnlocked,
      );
    }

    return BoxBrowserView(
      vaultRepository: dependencies.vaultRepository,
      preferencesRepository: dependencies.preferencesRepository,
      batchImportUseCase: dependencies.batchImportUseCase,
      moveAndOrganizeUseCase: dependencies.moveAndOrganizeItemsUseCase,
      desktopDropService: dependencies.desktopDropService,
      externalDragExporter: dependencies.externalDragExporter,
      crossBoxTransferUseCase: dependencies.crossBoxTransferUseCase,
      searchTrigger: searchTrigger,
      boxId: activeBox.id,
      showSidebarButton: showSidebarButton,
      onShowSidebar: onShowSidebar,
      leadingChromeClearance: leadingChromeClearance,
      bottomChromeClearance: bottomChromeClearance,
      onOpenItem: onOpenItem,
      onOpenBoxSettings: onOpenBoxSettings,
      onLockBox: onLockBox,
    );
  }
}
