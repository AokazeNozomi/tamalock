import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_kit/liquid_glass_kit.dart';
import 'package:material_ui/material_ui.dart';

import '../captions/dual_captions_menu.dart';
import '../clips/clip_bookmark_models.dart';
import '../clips/clip_bookmarks_popover.dart';

/// Shared top-right `[Bookmark]` + merged `[Captions | Mute]` Liquid Glass
/// media action cluster used by both Audio and Video players, with bidirectional
/// morphing into [ClipBookmarksPopoverContent] and [DualCaptionsMenu].
///
/// All child surfaces stay grouped (`useOwnLayer: false`, default filled glass)
/// so they participate in the parent [GlassLayer]'s
/// `LiquidGlassBlendGroup` and optically merge together.
class MediaActionPlatter extends StatefulWidget {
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
  State<MediaActionPlatter> createState() => _MediaActionPlatterState();
}

class _MediaActionPlatterState extends State<MediaActionPlatter> {
  final GlobalKey _captionsPillKey = GlobalKey();
  bool _captionsOverlayActive = false;

  @override
  Widget build(BuildContext context) {
    final colors = AdaptiveGlassColors.of(context);
    final fg = widget.clear ? Colors.white : colors.labelPrimary;
    final accent = colors.accent;
    final captionsColor = widget.primaryTrackId != null ? accent : fg;
    final hasSelectedClip = widget.selectedClipId != null &&
        widget.clips.any((c) => c.id == widget.selectedClipId);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlassPopover(
          popoverWidth: 268,
          popoverBorderRadius: 30,
          inPlaceMorph: true,
          alignment: GlassMenuAlignment.bottomRight,
          semanticLabel: 'Bookmarks',
          triggerBuilder: (_, toggle) => GlassIconButton(
            semanticLabel: 'Bookmarks',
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
              currentSeconds: widget.currentSeconds,
              pendingMarkStartSeconds: widget.pendingMarkStartSeconds,
              clips: widget.clips,
              selectedClipId: widget.selectedClipId,
              onMarkPoint: () {
                close();
                widget.onMarkPoint();
              },
              onMarkRangeToggle: () {
                close();
                widget.onMarkRangeToggle();
              },
              onSelectClip: (c) {
                close();
                widget.onSelectClip(c);
              },
              onToggleLoop: widget.onToggleLoopClip,
              onDeleteClip: widget.onDeleteClip,
            ),
          ),
        ),
        const SizedBox(width: 6),
        SizedBox(
          key: _captionsPillKey,
          height: 44,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (!_captionsOverlayActive)
                const Positioned.fill(
                  child: GlassContainer(
                    key: ValueKey('media-captions-pill-glass'),
                    height: 44,
                    shape: LiquidRoundedSuperellipse(borderRadius: 22),
                    child: SizedBox.expand(),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Opacity(
                  opacity: _captionsOverlayActive ? 0.0 : 1.0,
                  child: IgnorePointer(
                    ignoring: _captionsOverlayActive,
                    child: InheritedGlassSurfaceStyle(
                      surfaceStyle: GlassSurfaceStyle.solid,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          GlassPopover(
                            inPlaceMorph: true,
                            morphSourceKey: _captionsPillKey,
                            onOverlayActiveChanged: (active) {
                              if (mounted) {
                                setState(
                                  () => _captionsOverlayActive = active,
                                );
                              }
                            },
                            morphPlaceholderBuilder: (_) =>
                                _CaptionsPillIcons(
                                  captionsColor: captionsColor,
                                  muteColor: fg,
                                  muted: widget.muted,
                                ),
                            popoverWidth: 256,
                            popoverBorderRadius: 30,
                            alignment: GlassMenuAlignment.bottomRight,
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
                                      color: captionsColor,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            contentBuilder: (_, close) =>
                                InheritedGlassSurfaceStyle(
                                  surfaceStyle: GlassSurfaceStyle.solid,
                                  child: DualCaptionsMenu(
                                    tracks: widget.tracks,
                                    primaryTrackId: widget.primaryTrackId,
                                    secondaryTrackId: widget.secondaryTrackId,
                                    onSelectPrimary: (id) {
                                      widget.onSelectPrimaryTrack(id);
                                      if (id == null) close();
                                    },
                                    onToggleSecondary:
                                        widget.onToggleSecondaryTrack,
                                    onMoreLanguages: () {
                                      close();
                                      widget.onMoreLanguages();
                                    },
                                    onImportSubtitles: () {
                                      close();
                                      widget.onImportSubtitles();
                                    },
                                  ),
                                ),
                          ),
                          Semantics(
                            button: true,
                            label: widget.muted ? 'Unmute' : 'Mute',
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: widget.onToggleMute,
                              child: SizedBox(
                                width: 38,
                                height: 36,
                                child: Center(
                                  child: Icon(
                                    widget.muted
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
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CaptionsPillIcons extends StatelessWidget {
  const _CaptionsPillIcons({
    required this.captionsColor,
    required this.muteColor,
    required this.muted,
  });

  final Color captionsColor;
  final Color muteColor;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 38,
            height: 36,
            child: Center(
              child: GlassIcon.captions(
                size: 17,
                color: captionsColor,
              ),
            ),
          ),
          SizedBox(
            width: 38,
            height: 36,
            child: Center(
              child: Icon(
                muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                size: 18,
                color: muteColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
