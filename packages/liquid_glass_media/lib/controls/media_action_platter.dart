import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../captions/dual_captions_menu.dart';
import '../clips/clip_bookmark_models.dart';
import '../clips/clip_bookmarks_popover.dart';

/// Shared top-right `[Bookmark]` + merged `[Captions | Mute]` Liquid Glass
/// media action cluster used by both Audio and Video players, with bidirectional
/// morphing into [ClipBookmarksPopoverContent] and [DualCaptionsMenu].
///
/// All child surfaces stay grouped (`useOwnLayer: false`, default filled glass)
/// so they participate in the parent [AdaptiveLiquidGlassLayer]'s
/// `LiquidGlassBlendGroup` and optically merge together.
class MediaActionPlatter extends StatelessWidget {
  const MediaActionPlatter({
    super.key,
    required this.currentSeconds,
    required this.pendingMarkStartSeconds,
    required this.clips,
    required this.selectedClipId,
    required this.tracks,
    required this.primaryTrackId,
    required this.secondaryTrackId,
    required this.muted,
    required this.onMarkPoint,
    required this.onMarkRangeToggle,
    required this.onSelectClip,
    required this.onToggleLoopClip,
    required this.onDeleteClip,
    required this.onSelectPrimaryTrack,
    required this.onToggleSecondaryTrack,
    required this.onMoreLanguages,
    required this.onImportSubtitles,
    required this.onToggleMute,
    this.clear = false,
  });

  final double currentSeconds;
  final double? pendingMarkStartSeconds;
  final List<MediaClipBookmark> clips;
  final String? selectedClipId;
  final List<CaptionTrackOption> tracks;
  final String? primaryTrackId;
  final String? secondaryTrackId;
  final bool muted;
  final VoidCallback onMarkPoint;
  final VoidCallback onMarkRangeToggle;
  final ValueChanged<MediaClipBookmark> onSelectClip;
  final ValueChanged<MediaClipBookmark> onToggleLoopClip;
  final ValueChanged<MediaClipBookmark> onDeleteClip;
  final ValueChanged<String?> onSelectPrimaryTrack;
  final ValueChanged<String?> onToggleSecondaryTrack;
  final VoidCallback onMoreLanguages;
  final VoidCallback onImportSubtitles;
  final VoidCallback onToggleMute;
  final bool clear;

  @override
  Widget build(BuildContext context) {
    final colors = AdaptiveGlassColors.of(context);
    final fg = clear ? Colors.white : colors.labelPrimary;
    final accent = colors.accent;
    final hasSelectedClip =
        selectedClipId != null && clips.any((c) => c.id == selectedClipId);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlassPopover(
          popoverWidth: 268,
          popoverBorderRadius: 26,
          semanticLabel: 'Bookmarks',
          triggerBuilder: (_, toggle) => GlassIconButton(
            semanticLabel: 'Bookmarks',
            quality: GlassQuality.premium,
            icon: GlassIcon.bookmark(
              size: 17,
              filled: hasSelectedClip,
              color: hasSelectedClip ? accent : fg,
            ),
            onPressed: toggle,
          ),
          contentBuilder: (_, close) => InheritedGlassSurfaceStyle(
            surfaceStyle: GlassSurfaceStyle.solid,
            child: ClipBookmarksPopoverContent(
              currentSeconds: currentSeconds,
              pendingMarkStartSeconds: pendingMarkStartSeconds,
              clips: clips,
              selectedClipId: selectedClipId,
              onMarkPoint: () {
                close();
                onMarkPoint();
              },
              onMarkRangeToggle: () {
                close();
                onMarkRangeToggle();
              },
              onSelectClip: (c) {
                close();
                onSelectClip(c);
              },
              onToggleLoop: onToggleLoopClip,
              onDeleteClip: onDeleteClip,
            ),
          ),
        ),
        const SizedBox(width: 6),
        GlassContainer(
          height: 44,
          shape: const LiquidRoundedSuperellipse(borderRadius: 22),
          quality: GlassQuality.premium,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: InheritedGlassSurfaceStyle(
            surfaceStyle: GlassSurfaceStyle.solid,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GlassPopover(
                  popoverWidth: 256,
                  popoverBorderRadius: 26,
                  semanticLabel: 'Captions',
                  triggerBuilder: (_, toggle) => Semantics(
                    button: true,
                    label: 'Captions',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: toggle,
                      child: SizedBox(
                        width: 38,
                        height: 36,
                        child: Center(
                          child: GlassIcon.captions(
                            size: 17,
                            color: primaryTrackId != null ? accent : fg,
                          ),
                        ),
                      ),
                    ),
                  ),
                  contentBuilder: (_, close) => InheritedGlassSurfaceStyle(
                    surfaceStyle: GlassSurfaceStyle.solid,
                    child: DualCaptionsMenu(
                      tracks: tracks,
                      primaryTrackId: primaryTrackId,
                      secondaryTrackId: secondaryTrackId,
                      onSelectPrimary: (id) {
                        onSelectPrimaryTrack(id);
                        if (id == null) close();
                      },
                      onToggleSecondary: onToggleSecondaryTrack,
                      onMoreLanguages: () {
                        close();
                        onMoreLanguages();
                      },
                      onImportSubtitles: () {
                        close();
                        onImportSubtitles();
                      },
                    ),
                  ),
                ),
                Semantics(
                  button: true,
                  label: muted ? 'Unmute' : 'Mute',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onToggleMute,
                    child: SizedBox(
                      width: 38,
                      height: 36,
                      child: Center(
                        child: Icon(
                          muted
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded,
                          size: 18,
                          color: fg,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
