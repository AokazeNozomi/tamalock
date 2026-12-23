/// Shared playback time formatting utilities (`m:ss` under one hour,
/// `h:mm:ss` for hour-long videos, podcasts, and audiobooks).
abstract final class MediaTimeFormat {
  /// Formats [totalSeconds] as `m:ss` (`< 1h`) or `h:mm:ss` (`>= 1h`).
  static String format(num totalSeconds) {
    if (!totalSeconds.isFinite || totalSeconds <= 0) return '0:00';
    final safe = totalSeconds.round();
    final hours = safe ~/ 3600;
    final mins = (safe % 3600) ~/ 60;
    final secs = safe % 60;
    final ss = secs.toString().padLeft(2, '0');
    if (hours > 0) {
      final mm = mins.toString().padLeft(2, '0');
      return '$hours:$mm:$ss';
    }
    return '$mins:$ss';
  }

  /// Formats a [Duration] using [format].
  static String formatDuration(Duration duration) => format(duration.inSeconds);

  /// Formats a single timestamp or an `A – B` clip range.
  static String formatRange(num startSeconds, num? endSeconds) {
    if (endSeconds != null && endSeconds > startSeconds) {
      return '${format(startSeconds)} – ${format(endSeconds)}';
    }
    return format(startSeconds);
  }
}
