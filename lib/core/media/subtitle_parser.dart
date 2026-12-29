import 'subtitles/ass_subtitle_parser.dart';
import 'subtitles/subtitle_models.dart';
import 'subtitles/subtitle_track_namer.dart';
import 'subtitles/webvtt_srt_lrc_parser.dart';

export 'subtitles/subtitle_models.dart';

/// In-memory rich subtitle & synced-lyric parser facade for Tamalock.
///
/// Delegates to format-specific parsers under `lib/core/media/subtitles/`
/// (ASS/SSA, SRT, WebVTT, LRC) — all parsing runs strictly in memory from
/// decrypted bytes with zero plaintext files written to disk.
class SubtitleParser {
  SubtitleParser._();

  static const Set<String> supportedExtensions = {
    'ass',
    'ssa',
    'srt',
    'vtt',
    'lrc',
  };

  static final RegExp _lrcLinePrefix = RegExp(
    '^${lrcTimeTagRegex.pattern}',
    multiLine: true,
  );

  static bool isSupportedFilename(String filename) {
    final ext = _extensionOf(filename);
    return ext.isNotEmpty && supportedExtensions.contains(ext);
  }

  /// Parses `.ass`, `.ssa`, `.srt`, `.vtt`, or `.lrc` text strictly in memory.
  static List<SubtitleCue> parse(String raw, {String? filename}) {
    final cleaned = normalizeSubtitleText(raw);
    final ext = _extensionOf(filename);
    if (ext == 'lrc' || (ext.isEmpty && _lrcLinePrefix.hasMatch(cleaned))) {
      return parseLrc(cleaned);
    }
    if (ext == 'ass' ||
        ext == 'ssa' ||
        cleaned.contains('[Events]') ||
        cleaned.contains('[V4+ Styles]')) {
      return parseAss(cleaned);
    }
    if (ext == 'vtt' || cleaned.trimLeft().startsWith('WEBVTT')) {
      return parseWebVtt(cleaned);
    }
    return parseSrt(cleaned);
  }

  static List<SubtitleCue> parseLrc(String text) => parseLrcSubtitles(text);
  static List<SubtitleCue> parseSrt(String text) => parseSrtSubtitles(text);
  static List<SubtitleCue> parseWebVtt(String text) =>
      parseWebVttSubtitles(text);
  static List<SubtitleCue> parseAss(String text) => parseAssSubtitles(text);

  static String inferTrackLabel(String subtitleName, {String? videoName}) =>
      inferSubtitleTrackLabel(subtitleName, videoName: videoName);

  static String _extensionOf(String? filename) {
    if (filename == null) return '';
    final dot = filename.lastIndexOf('.');
    if (dot < 0 || dot == filename.length - 1) return '';
    return filename.substring(dot + 1).toLowerCase();
  }
}
