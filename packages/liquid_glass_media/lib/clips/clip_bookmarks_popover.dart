import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/media_time_format.dart';
import 'clip_bookmark_models.dart';

/// Shared smoked-crystal Clip Bookmarks popover morphed from the top-right
/// `[Bookmark | Captions | Mute]` cluster in both Video and Audio players.
class ClipBookmarksPopoverContent extends StatelessWidget {
  const ClipBookmarksPopoverContent({
    super.key,
    required this.currentSeconds,
    required this.pendingMarkStartSeconds,
    required this.clips,
    required this.selectedClipId,
    required this.onMarkPoint,
    required this.onMarkRangeToggle,
    required this.onSelectClip,
    required this.onToggleLoop,
    required this.onDeleteClip,
  });

  final double currentSeconds;
  final double? pendingMarkStartSeconds;
  final List<MediaClipBookmark> clips;
  final String? selectedClipId;
  final VoidCallback onMarkPoint;
  final VoidCallback onMarkRangeToggle;
  final ValueChanged<MediaClipBookmark> onSelectClip;
  final ValueChanged<MediaClipBookmark> onToggleLoop;
  final ValueChanged<MediaClipBookmark> onDeleteClip;

  static const Color _accent = Color(0xFF0A84FF);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? const Color(0xFFF5F5F7)
        : const Color(0xFF1C1C1E);
    final nowLabel = MediaTimeFormat.format(currentSeconds.round());
    final markingB = pendingMarkStartSeconds != null;
    final rangeLabel = markingB
        ? 'End Clip (${MediaTimeFormat.format(pendingMarkStartSeconds!.round())} – $nowLabel)'
        : 'Mark A–B Loop';

    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GlassMenuItem(
            title: 'Mark $nowLabel',
            icon: GlassIcon.bookmark(size: 16, color: _accent),
            onTap: onMarkPoint,
          ),
          GlassMenuItem(
            title: rangeLabel,
            icon: Icon(
              markingB
                  ? Icons.check_circle_outline_rounded
                  : Icons.repeat_rounded,
              size: 17,
              color: markingB ? _accent : labelPrimary,
            ),
            isSelected: markingB,
            onTap: onMarkRangeToggle,
          ),
          if (clips.isNotEmpty) ...[
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: clips.length,
                separatorBuilder: (_, _) => const SizedBox(height: 2),
                itemBuilder: (_, idx) {
                  final clip = clips[idx];
                  final selected = clip.id == selectedClipId;
                  return _ClipBookmarkPopoverRow(
                    clip: clip,
                    selected: selected,
                    onTap: () => onSelectClip(clip),
                    onToggleLoop: () => onToggleLoop(clip),
                    onDelete: () => onDeleteClip(clip),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ClipBookmarkPopoverRow extends StatelessWidget {
  const _ClipBookmarkPopoverRow({
    required this.clip,
    required this.selected,
    required this.onTap,
    required this.onToggleLoop,
    required this.onDelete,
  });

  final MediaClipBookmark clip;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onToggleLoop;
  final VoidCallback onDelete;

  static const Color _accent = Color(0xFF0A84FF);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? const Color(0xFFF5F5F7)
        : const Color(0xFF1C1C1E);
    final labelSecondary = isDark
        ? const Color(0xFF9898A0)
        : const Color(0xFF6E6E73);
    final labelTertiary = isDark
        ? const Color(0xFF636366)
        : const Color(0xFF8E8E93);
    final trackFill = isDark
        ? const Color(0x16FFFFFF)
        : const Color(0x0D000000);

    return Semantics(
      button: true,
      selected: selected,
      label: '${clip.title}, ${clip.formattedRange()}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? _accent.withValues(alpha: 0.2)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      clip.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: labelPrimary,
                      ),
                    ),
                    Text(
                      clip.formattedRange(),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: labelSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              if (clip.isRange)
                Semantics(
                  button: true,
                  selected: clip.isLooping,
                  label: clip.isLooping ? 'Stop looping' : 'Loop clip',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onToggleLoop,
                    child: Container(
                      height: 24,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: clip.isLooping ? _accent : trackFill,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        clip.isLooping ? 'Looping' : 'A–B',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: clip.isLooping ? Colors.white : labelPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 4),
              Semantics(
                button: true,
                label: 'Delete clip',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onDelete,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: GlassIcon.trash(size: 14, color: labelTertiary),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
