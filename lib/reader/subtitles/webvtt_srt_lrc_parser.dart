import 'html_subtitle_spans.dart';
import 'subtitle_models.dart';

const int _maxSubtitleCues = 50000;
const int _maxLrcTimestampsPerLine = 64;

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
  final timeTag = RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]');
  final rawEntries = <(Duration, List<SubtitleSpan>)>[];

  for (final rawLine in normalized.split('\n')) {
    if (rawEntries.length >= _maxSubtitleCues) break;
    final matches = timeTag.allMatches(rawLine).take(_maxLrcTimestampsPerLine).toList();
    if (matches.isEmpty) continue;
    final lyricText = rawLine.replaceAll(timeTag, '').trim();
    if (lyricText.isEmpty) continue;
    // Parse spans ONCE per line and share the immutable list across repeated timestamps.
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

/// Parses `.srt` SubRip subtitle text into styled [SubtitleCue]s.
List<SubtitleCue> parseSrtSubtitles(String text) {
  final normalized = normalizeSubtitleText(text);
  final blocks = normalized.split(RegExp(r'\n[ \t]*\n+'));
  final cues = <SubtitleCue>[];
  const baseStyle = SubtitleStyle(
    name: 'SRT',
    fontSize: 47.0,
    outline: 2.2,
    shadow: 1.2,
    borderStyle: 1,
    marginV: 36.0,
  );

  for (final block in blocks) {
    if (cues.length >= _maxSubtitleCues) break;
    final lines = block
        .split('\n')
        .map((l) => l.trimRight())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) continue;

    final timingIdx = lines.indexWhere((l) => l.contains('-->'));
    if (timingIdx < 0 || timingIdx + 1 >= lines.length) continue;

    final range = parseSubtitleTimingLine(lines[timingIdx]);
    if (range == null) continue;

    final rawBody = lines.sublist(timingIdx + 1).join('\n');
    final parsed = parseHtmlRichSpans(rawBody, baseStyle);
    if (parsed.spans.isEmpty) continue;

    cues.add(
      SubtitleCue(
        start: range.$1,
        end: range.$2,
        spans: parsed.spans,
        baseStyle: baseStyle.copyWith(alignment: parsed.alignment),
        alignment: parsed.alignment,
      ),
    );
  }

  cues.sort((a, b) => a.start.compareTo(b.start));
  return cues;
}

/// Parses `.vtt` WebVTT subtitle text into styled [SubtitleCue]s.
List<SubtitleCue> parseWebVttSubtitles(String text) {
  final normalized = normalizeSubtitleText(text);
  final blocks = normalized.split(RegExp(r'\n[ \t]*\n+'));
  final cues = <SubtitleCue>[];
  const baseStyle = SubtitleStyle(
    name: 'WebVTT',
    fontSize: 47.0,
    outline: 2.2,
    shadow: 1.2,
    borderStyle: 1,
    marginV: 36.0,
  );

  for (final block in blocks) {
    if (cues.length >= _maxSubtitleCues) break;
    final trimmed = block.trim();
    if (trimmed.isEmpty ||
        trimmed.startsWith('WEBVTT') ||
        trimmed.startsWith('NOTE') ||
        trimmed.startsWith('STYLE') ||
        trimmed.startsWith('REGION')) {
      continue;
    }

    final lines = block
        .split('\n')
        .map((l) => l.trimRight())
        .where((l) => l.isNotEmpty)
        .toList();
    final timingIdx = lines.indexWhere((l) => l.contains('-->'));
    if (timingIdx < 0 || timingIdx + 1 >= lines.length) continue;

    final timingLine = lines[timingIdx];
    final range = parseSubtitleTimingLine(timingLine);
    if (range == null) continue;

    final settingsPart = timingLine.substring(timingLine.indexOf('-->') + 3);
    var alignment = 2;
    final isTop = RegExp(r'line:\s*([0-2]?\d)%').hasMatch(settingsPart);
    if (settingsPart.contains('align:start') ||
        settingsPart.contains('align:left')) {
      alignment = isTop ? 7 : 1;
    } else if (settingsPart.contains('align:end') ||
        settingsPart.contains('align:right')) {
      alignment = isTop ? 9 : 3;
    } else if (isTop) {
      alignment = 8;
    }

    final rawBody = lines.sublist(timingIdx + 1).join('\n');
    final parsed = parseHtmlRichSpans(
      rawBody,
      baseStyle.copyWith(alignment: alignment),
      defaultAlignment: alignment,
    );
    if (parsed.spans.isEmpty) continue;

    cues.add(
      SubtitleCue(
        start: range.$1,
        end: range.$2,
        spans: parsed.spans,
        baseStyle: baseStyle.copyWith(alignment: parsed.alignment),
        alignment: parsed.alignment,
      ),
    );
  }

  cues.sort((a, b) => a.start.compareTo(b.start));
  return cues;
}
