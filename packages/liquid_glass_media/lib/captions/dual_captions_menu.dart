import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../clips/clip_bookmark_models.dart';

/// Approved **Zero-Tab D1** Dual-Track Captions Menu built on
/// `liquid_glass_widgets`:
/// - Pick Primary (`①`) and optional Secondary (`②`) subtitle tracks directly
///   from one uncluttered list (zero separate Translate tab).
class DualCaptionsMenu extends StatelessWidget {
  const DualCaptionsMenu({
    super.key,
    required this.tracks,
    required this.primaryTrackId,
    this.secondaryTrackId,
    required this.onSelectPrimary,
    this.onToggleSecondary,
    this.onMoreLanguages,
    this.onImportSubtitles,
  });

  final List<CaptionTrackOption> tracks;
  final String? primaryTrackId;
  final String? secondaryTrackId;
  final ValueChanged<String?> onSelectPrimary;
  final ValueChanged<String?>? onToggleSecondary;
  final VoidCallback? onMoreLanguages;
  final VoidCallback? onImportSubtitles;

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

    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GlassMenuItem(
            title: 'Off',
            icon: Icon(
              Icons.subtitles_off_outlined,
              size: 17,
              color: primaryTrackId == null ? _accent : labelSecondary,
            ),
            isSelected: primaryTrackId == null,
            onTap: () => onSelectPrimary(null),
          ),
          const SizedBox(height: 4),
          for (final track in tracks)
            _TrackRow(
              track: track,
              isPrimary: track.id == primaryTrackId,
              isSecondary: track.id == secondaryTrackId,
              allowSecondary:
                  onToggleSecondary != null && primaryTrackId != null,
              onSelectPrimary: () => onSelectPrimary(track.id),
              onToggleSecondary: onToggleSecondary == null
                  ? null
                  : () => onToggleSecondary!(
                      track.id == secondaryTrackId ? null : track.id,
                    ),
            ),
          if (onMoreLanguages != null || onImportSubtitles != null)
            const SizedBox(height: 6),
          if (onMoreLanguages != null)
            GlassMenuItem(
              title: 'More Languages…',
              icon: GlassIcon.translate(size: 17, color: _accent),
              trailing: Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: labelTertiary,
              ),
              onTap: onMoreLanguages!,
            ),
          if (onImportSubtitles != null)
            GlassMenuItem(
              title: 'Import Subtitles…',
              icon: GlassIcon.folder(size: 16, color: labelPrimary),
              onTap: onImportSubtitles!,
            ),
        ],
      ),
    );
  }
}

class _TrackRow extends StatelessWidget {
  const _TrackRow({
    required this.track,
    required this.isPrimary,
    required this.isSecondary,
    required this.allowSecondary,
    required this.onSelectPrimary,
    this.onToggleSecondary,
  });

  final CaptionTrackOption track;
  final bool isPrimary;
  final bool isSecondary;
  final bool allowSecondary;
  final VoidCallback onSelectPrimary;
  final VoidCallback? onToggleSecondary;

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
      selected: isPrimary || isSecondary,
      label: track.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onSelectPrimary,
        child: SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11),
            child: Row(
              children: [
                SizedBox(
                  width: 24,
                  child: isPrimary
                      ? const _SlotBadge(label: '1', active: true)
                      : isSecondary
                      ? const _SlotBadge(label: '2', active: true)
                      : const SizedBox.shrink(),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: (isPrimary || isSecondary)
                              ? FontWeight.w600
                              : FontWeight.w500,
                          letterSpacing: -0.15,
                          color: labelPrimary,
                        ),
                      ),
                      if (track.subtitle != null)
                        Text(
                          track.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: labelTertiary),
                        ),
                    ],
                  ),
                ),
                if (track.formatBadge != null) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: trackFill,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      track.formatBadge!,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: labelSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                if (allowSecondary && !isPrimary && onToggleSecondary != null)
                  Semantics(
                    button: true,
                    selected: isSecondary,
                    label: 'Secondary track ${track.label}',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onToggleSecondary,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: _SlotBadge(label: '2', active: isSecondary),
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
}

class _SlotBadge extends StatelessWidget {
  const _SlotBadge({required this.label, required this.active});
  final String label;
  final bool active;

  static const Color _accent = Color(0xFF0A84FF);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final trackFill = isDark
        ? const Color(0x16FFFFFF)
        : const Color(0x0D000000);
    final border = isDark ? const Color(0x22FFFFFF) : const Color(0x16000000);
    final labelTertiary = isDark
        ? const Color(0xFF636366)
        : const Color(0xFF8E8E93);

    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: active ? _accent.withValues(alpha: 0.22) : trackFill,
        border: Border.all(
          color: active ? _accent.withValues(alpha: 0.6) : border,
          width: 0.85,
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: active ? _accent : labelTertiary,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
