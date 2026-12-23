import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'clip_bookmark_models.dart';

/// Approved Tabletop / Book-Pose companion deck for Video & Audio players:
/// switches cleanly between **Clips** (saved A–B ranges & timestamps with
/// loop toggle — zero filmstrip waste) and **Transcript** (searchable synced
/// cues).
class MediaSplitDeck extends StatefulWidget {
  const MediaSplitDeck({
    super.key,
    required this.clips,
    required this.cues,
    required this.currentSeconds,
    this.selectedClipId,
    this.onSelectClip,
    this.onToggleLoopClip,
    this.onAddClip,
    this.onTapCue,
    this.initialTab = 0,
    this.tabIndex,
    this.onTabChanged,
  });

  final List<MediaClipBookmark> clips;
  final List<MediaTranscriptCue> cues;
  final double currentSeconds;
  final String? selectedClipId;
  final ValueChanged<MediaClipBookmark>? onSelectClip;
  final ValueChanged<MediaClipBookmark>? onToggleLoopClip;
  final VoidCallback? onAddClip;
  final ValueChanged<MediaTranscriptCue>? onTapCue;
  final int initialTab;
  final int? tabIndex;
  final ValueChanged<int>? onTabChanged;

  @override
  State<MediaSplitDeck> createState() => _MediaSplitDeckState();
}

class _MediaSplitDeckState extends State<MediaSplitDeck> {
  late int _internalTab = widget.initialTab.clamp(0, 1);

  int get _activeTab => (widget.tabIndex ?? _internalTab).clamp(0, 1);

  void _selectTab(int next) {
    final clamped = next.clamp(0, 1);
    if (widget.tabIndex == null) {
      setState(() => _internalTab = clamped);
    }
    widget.onTabChanged?.call(clamped);
  }

  static const _segments = [
    GlassSegment(label: 'Clips'),
    GlassSegment(label: 'Transcript'),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? const Color(0xFFF5F5F7)
        : const Color(0xFF1C1C1E);
    final activeTab = _activeTab;

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: GlassSegmentedControl(
                  segments: _segments,
                  selectedIndex: activeTab,
                  onSegmentSelected: _selectTab,
                  height: 38,
                ),
              ),
              if (activeTab == 0 && widget.onAddClip != null) ...[
                const SizedBox(width: 8),
                GlassIconButton(
                  size: 38,
                  semanticLabel: 'Save Clip',
                  surfaceStyle: GlassSurfaceStyle.solid,
                  icon: GlassIcon.bookmark(size: 16, color: labelPrimary),
                  onPressed: widget.onAddClip,
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: activeTab == 0
                ? _ClipsTab(
                    clips: widget.clips,
                    selectedClipId: widget.selectedClipId,
                    onSelectClip: widget.onSelectClip,
                    onToggleLoopClip: widget.onToggleLoopClip,
                  )
                : _TranscriptTab(
                    cues: widget.cues,
                    currentSeconds: widget.currentSeconds,
                    onTapCue: widget.onTapCue,
                  ),
          ),
        ],
      ),
    );
  }
}

class _ClipsTab extends StatelessWidget {
  const _ClipsTab({
    required this.clips,
    required this.selectedClipId,
    required this.onSelectClip,
    required this.onToggleLoopClip,
  });

  final List<MediaClipBookmark> clips;
  final String? selectedClipId;
  final ValueChanged<MediaClipBookmark>? onSelectClip;
  final ValueChanged<MediaClipBookmark>? onToggleLoopClip;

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
    final cardFill = isDark ? const Color(0xFF16181F) : const Color(0xFFFFFFFF);
    final cardBorder = isDark
        ? const Color(0x1EFFFFFF)
        : const Color(0x14000000);
    final trackFill = isDark
        ? const Color(0x16FFFFFF)
        : const Color(0x0D000000);

    if (clips.isEmpty) {
      return Center(
        child: Text(
          'No saved clips yet',
          style: TextStyle(fontSize: 14, color: labelSecondary),
        ),
      );
    }
    return ListView.separated(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.zero,
      itemCount: clips.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, index) {
        final clip = clips[index];
        final selected = clip.id == selectedClipId;
        return Semantics(
          button: onSelectClip != null,
          selected: selected,
          label: '${clip.title}, ${clip.formattedRange()}',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onSelectClip != null ? () => onSelectClip!(clip) : null,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: selected ? _accent.withValues(alpha: 0.2) : cardFill,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: selected
                      ? _accent.withValues(alpha: 0.55)
                      : cardBorder,
                  width: 0.75,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          clip.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.15,
                            color: labelPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          clip.formattedRange(),
                          style: TextStyle(
                            fontSize: 12,
                            color: selected ? _accent : labelSecondary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (clip.isRange && onToggleLoopClip != null)
                    Semantics(
                      button: true,
                      selected: clip.isLooping,
                      label: clip.isLooping ? 'Disable loop' : 'Loop clip',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onToggleLoopClip!(clip),
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: clip.isLooping
                                ? _accent.withValues(alpha: 0.22)
                                : trackFill,
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.repeat_rounded,
                            size: 16,
                            color: clip.isLooping ? _accent : labelSecondary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TranscriptTab extends StatelessWidget {
  const _TranscriptTab({
    required this.cues,
    required this.currentSeconds,
    required this.onTapCue,
  });

  final List<MediaTranscriptCue> cues;
  final double currentSeconds;
  final ValueChanged<MediaTranscriptCue>? onTapCue;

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
    final cardFill = isDark ? const Color(0xFF16181F) : const Color(0xFFFFFFFF);
    final cardBorder = isDark
        ? const Color(0x1EFFFFFF)
        : const Color(0x14000000);

    if (cues.isEmpty) {
      return Center(
        child: Text(
          'No transcript available',
          style: TextStyle(fontSize: 14, color: labelSecondary),
        ),
      );
    }
    return ListView.separated(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.zero,
      itemCount: cues.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (_, index) {
        final cue = cues[index];
        final active = cue.containsTime(currentSeconds);
        return Semantics(
          button: onTapCue != null,
          selected: active,
          label: cue.primaryText,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTapCue != null ? () => onTapCue!(cue) : null,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              decoration: BoxDecoration(
                color: active ? _accent.withValues(alpha: 0.2) : cardFill,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: active ? _accent.withValues(alpha: 0.55) : cardBorder,
                  width: 0.7,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    cue.primaryText,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: labelPrimary,
                    ),
                  ),
                  if (cue.secondaryText != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      cue.secondaryText!,
                      style: TextStyle(fontSize: 12.5, color: labelSecondary),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
