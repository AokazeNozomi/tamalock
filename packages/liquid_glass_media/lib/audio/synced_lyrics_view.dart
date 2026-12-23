import 'package:material_ui/material_ui.dart';

import '../clips/clip_bookmark_models.dart';

/// Time-synced Apple Music-style centered lyrics view supporting bilingual
/// primary + secondary cues, smooth active-line emphasis, and true horizontal +
/// vertical centering (including in 2-pane iPad/landscape layouts).
class SyncedLyricsView extends StatelessWidget {
  const SyncedLyricsView({
    super.key,
    required this.cues,
    required this.currentSeconds,
    this.onTapCue,
    this.centerVertically = true,
    this.contentPadding = const EdgeInsets.symmetric(
      horizontal: 24,
      vertical: 32,
    ),
  });

  final List<MediaTranscriptCue> cues;
  final double currentSeconds;
  final ValueChanged<MediaTranscriptCue>? onTapCue;
  final bool centerVertically;
  final EdgeInsets contentPadding;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelSecondary = isDark
        ? const Color(0xFF9898A0)
        : const Color(0xFF6E6E73);
    if (cues.isEmpty) {
      return Center(
        child: Text(
          'No synced lyrics available',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, color: labelSecondary),
        ),
      );
    }

    return ShaderMask(
      shaderCallback: (bounds) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          Colors.white,
          Colors.white,
          Colors.transparent,
        ],
        stops: [0.0, 0.12, 0.90, 1.0],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: LayoutBuilder(
        builder: (_, constraints) {
          var effectivePadding = contentPadding;
          if (centerVertically &&
              constraints.maxHeight.isFinite &&
              cues.length <= 8) {
            final estLineH = cues.any((c) => c.secondaryText != null)
                ? 76.0
                : 48.0;
            final estTotal = cues.length * estLineH;
            final avail = constraints.maxHeight - contentPadding.vertical;
            if (avail > estTotal) {
              final extraTop = (avail - estTotal) / 2.0;
              effectivePadding = contentPadding.copyWith(
                top: contentPadding.top + extraTop,
              );
            }
          }
          return ListView.builder(
            physics: const BouncingScrollPhysics(),
            padding: effectivePadding,
            itemCount: cues.length,
            itemBuilder: (_, i) {
              final cue = cues[i];
              return Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0.0 : 18.0),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: _LyricLine(
                      cue: cue,
                      active: cue.containsTime(currentSeconds),
                      past: currentSeconds >= cue.endSeconds,
                      onTap: onTapCue != null ? () => onTapCue!(cue) : null,
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _LyricLine extends StatelessWidget {
  const _LyricLine({
    required this.cue,
    required this.active,
    required this.past,
    this.onTap,
  });

  final MediaTranscriptCue cue;
  final bool active;
  final bool past;
  final VoidCallback? onTap;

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
    final primaryColor = active
        ? labelPrimary
        : labelPrimary.withValues(alpha: past ? 0.36 : 0.48);

    return Semantics(
      button: onTap != null,
      selected: active,
      label: cue.primaryText,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          scale: active ? 1.03 : 0.96,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                cue.primaryText,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: active ? 22 : 18.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  height: 1.32,
                  letterSpacing: -0.35,
                  color: primaryColor,
                ),
              ),
              if (cue.secondaryText != null) ...[
                const SizedBox(height: 4),
                Text(
                  cue.secondaryText!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: active ? 14.5 : 13.0,
                    fontWeight: FontWeight.w500,
                    height: 1.32,
                    color: active
                        ? labelSecondary
                        : labelTertiary.withValues(alpha: 0.72),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
