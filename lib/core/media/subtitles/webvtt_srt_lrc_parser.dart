import 'html_subtitle_spans.dart';
import 'subtitle_models.dart';

const int _maxSubtitleCues = 50000;
const int _maxLrcTimestampsPerLine = 64;
final RegExp _whitespaceOnlyLine = RegExp(r'^[ \t]+$', multiLine: true);
final RegExp _blankLineSplit = RegExp(r'\n{2,}');
final RegExp _vttTopLineSetting = RegExp(r'line:\s*([0-2]?\d)%');
final RegExp _vttSrtTimingRegex = RegExp(
  r'(?:(\d+):)?(\d{2}):(\d{2})[.,](\d{1,3})\s*-->\s*(?:(\d+):)?(\d{2}):(\d{2})[.,](\d{1,3})',
);

/// Shared LRC timestamp regex reused by `SubtitleParser` auto-detection.
final RegExp lrcTimeTagRegex = RegExp(
  r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]',
);

/// Parses `.lrc` synchronized lyrics/audio transcripts (`[mm:ss.xx]Text`).
List<SubtitleCue> parseLrcSubtitles(String text) {
  final normalized = normalizeSubtitleText(text);
  const baseStyle = SubtitleStyle(
    name: 'LRC',
    fontSize: 47.0,
    outline: 2.0,
    shadow: 1.2,
    borderStyle: 1,
  );
  final rawEntries = <(Duration, List<SubtitleSpan>)>[];

  for (final rawLine in normalized.split('\n')) {
    if (rawEntries.length >= _maxSubtitleCues) break;
    final matches = lrcTimeTagRegex
        .allMatches(rawLine)
        .take(_maxLrcTimestampsPerLine)
        .toList();
    if (matches.isEmpty) continue;
    final lyricText = rawLine.replaceAll(lrcTimeTagRegex, '').trim();
    if (lyricText.isEmpty) continue;
    final parsed = parseHtmlRichSpans(lyricText, baseStyle);
    if (parsed.spans.isEmpty) continue;
    final sharedSpans = List<SubtitleSpan>.unmodifiable(parsed.spans);
    for (final m in matches) {
      if (rawEntries.length >= _maxSubtitleCues) break;
      final mins = int.tryParse(m.group(1)!) ?? 0;
      final secs = int.tryParse(m.group(2)!) ?? 0;
      final fracRaw = m.group(3);
      var millis = 0;
      if (fracRaw != null && fracRaw.isNotEmpty) {
        millis = int.tryParse(fracRaw.padRight(3, '0').substring(0, 3)) ?? 0;
      }
      rawEntries.add((
        Duration(minutes: mins, seconds: secs, milliseconds: millis),
        sharedSpans,
      ));
    }
  }

  rawEntries.sort((a, b) => a.$1.compareTo(b.$1));
  final cues = <SubtitleCue>[];
  for (var i = 0; i < rawEntries.length; i++) {
    final start = rawEntries[i].$1;
    final end = (i + 1 < rawEntries.length && rawEntries[i + 1].$1 > start)
        ? rawEntries[i + 1].$1
        : start + const Duration(seconds: 6);
    cues.add(
      SubtitleCue(
        start: start,
        end: end,
        spans: rawEntries[i].$2,
        baseStyle: baseStyle,
        alignment: 2,
      ),
    );
  }
  return cues;
}

/// Parses `.srt` SubRip subtitle text in a single pass with HTML inline styling.
List<SubtitleCue> parseSrtSubtitles(String text) {
  const baseStyle = SubtitleStyle(
    name: 'SRT',
    fontSize: 47.0,
    outline: 2.2,
    shadow: 1.2,
    borderStyle: 1,
    marginV: 36.0,
  );
  return _parseCueBlocks(text, isVtt: false, baseStyle: baseStyle);
}

/// Parses `.vtt` WebVTT subtitle text in a single pass, keeping cue settings
/// (`line:` / `align:`) tightly bound to their own cue block.
List<SubtitleCue> parseWebVttSubtitles(String text) {
  const baseStyle = SubtitleStyle(
    name: 'WebVTT',
    fontSize: 47.0,
    outline: 2.2,
    shadow: 1.2,
    borderStyle: 1,
    marginV: 36.0,
  );
  return _parseCueBlocks(text, isVtt: true, baseStyle: baseStyle);
}

List<SubtitleCue> _parseCueBlocks(
  String text, {
  required bool isVtt,
  required SubtitleStyle baseStyle,
}) {
  final normalized = normalizeSubtitleText(text)
      .replaceAll(_whitespaceOnlyLine, '');
  final cues = <SubtitleCue>[];

  for (final block in normalized.split(_blankLineSplit)) {
    if (cues.length >= _maxSubtitleCues) break;
    final trimmed = block.trim();
    if (trimmed.isEmpty) continue;
    final lines = trimmed.split('\n');
    final firstLine = lines.first;
    if (isVtt && _hasVttBlockKeyword(firstLine, 'NOTE')) {
      continue;
    }
    if (isVtt &&
        (_hasVttBlockKeyword(firstLine, 'WEBVTT') ||
            _hasVttBlockKeyword(firstLine, 'STYLE') ||
            _hasVttBlockKeyword(firstLine, 'REGION')) &&
        !lines.any(_vttSrtTimingRegex.hasMatch)) {
      continue;
    }

    final timingIdx = lines.indexWhere((l) => l.contains('-->'));
    if (timingIdx < 0 || timingIdx + 1 >= lines.length) continue;
    final timingLine = lines[timingIdx];
    final match = _vttSrtTimingRegex.firstMatch(timingLine);
    if (match == null) continue;

    final start = _durationFromMatch(match, 1);
    final end = _durationFromMatch(match, 5);
    if (end <= start) continue;

    final body = lines.sublist(timingIdx + 1).join('\n').trim();
    if (body.isEmpty) continue;

    final defaultAlignment = isVtt
        ? _alignmentFromVttSettings(timingLine.substring(match.end))
        : 2;
    final parsed = parseHtmlRichSpans(
      body,
      baseStyle.copyWith(alignment: defaultAlignment),
      defaultAlignment: defaultAlignment,
    );
    if (parsed.spans.isEmpty) continue;
    cues.add(
      SubtitleCue(
        start: start,
        end: end,
        spans: parsed.spans,
        baseStyle: baseStyle.copyWith(alignment: parsed.alignment),
        alignment: parsed.alignment,
      ),
    );
  }

  cues.sort((a, b) => a.start.compareTo(b.start));
  return cues;
}

bool _hasVttBlockKeyword(String line, String keyword) =>
    line == keyword ||
    line.startsWith('$keyword ') ||
    line.startsWith('$keyword\t');

Duration _durationFromMatch(RegExpMatch match, int groupOffset) {
  final hours = int.tryParse(match.group(groupOffset) ?? '') ?? 0;
  final minutes = int.tryParse(match.group(groupOffset + 1)!) ?? 0;
  final seconds = int.tryParse(match.group(groupOffset + 2)!) ?? 0;
  final fracRaw = match.group(groupOffset + 3)!;
  final millis = int.tryParse(fracRaw.padRight(3, '0').substring(0, 3)) ?? 0;
  return Duration(
    hours: hours,
    minutes: minutes,
    seconds: seconds,
    milliseconds: millis,
  );
}

int _alignmentFromVttSettings(String settingsPart) {
  final isTop = _vttTopLineSetting.hasMatch(settingsPart);
  if (settingsPart.contains('align:start') ||
      settingsPart.contains('align:left')) {
    return isTop ? 7 : 1;
  }
  if (settingsPart.contains('align:end') ||
      settingsPart.contains('align:right')) {
    return isTop ? 9 : 3;
  }
  return isTop ? 8 : 2;
}
