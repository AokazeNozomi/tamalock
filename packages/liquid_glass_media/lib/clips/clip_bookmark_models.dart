import 'package:material_ui/material_ui.dart';

import '../utils/media_time_format.dart';

/// Saved audio/video clip or timestamp bookmark.
@immutable
class MediaClipBookmark {
  const MediaClipBookmark({
    required this.id,
    required this.title,
    required this.startSeconds,
    this.endSeconds,
    this.note,
    this.isLooping = false,
  });

  final String id;
  final String title;
  final double startSeconds;
  final double? endSeconds;
  final String? note;
  final bool isLooping;

  bool get isRange => endSeconds != null && endSeconds! > startSeconds;

  String formattedRange() =>
      MediaTimeFormat.formatRange(startSeconds, endSeconds);
}

/// Time-aligned lyric or subtitle cue for synced playback & transcript decks.
@immutable
class MediaTranscriptCue {
  const MediaTranscriptCue({
    required this.id,
    required this.startSeconds,
    required this.endSeconds,
    required this.primaryText,
    this.secondaryText,
  });

  final String id;
  final double startSeconds;
  final double endSeconds;
  final String primaryText;
  final String? secondaryText;

  bool containsTime(double seconds) =>
      seconds >= startSeconds && seconds < endSeconds;
}

/// Subtitle/caption track descriptor for [DualCaptionsMenu].
@immutable
class CaptionTrackOption {
  const CaptionTrackOption({
    required this.id,
    required this.label,
    this.subtitle,
    this.formatBadge,
    this.isGenerated = false,
  });

  final String id;
  final String label;
  final String? subtitle;
  final String? formatBadge;
  final bool isGenerated;
}
