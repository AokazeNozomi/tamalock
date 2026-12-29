import 'package:subtitle/subtitle.dart' as sub;

import 'html_subtitle_spans.dart';
import 'subtitle_models.dart';

const int _maxSubtitleCues = 50000;
const int _maxLrcTimestampsPerLine = 64;
final RegExp _whitespaceBlankLine = RegExp(r'\n[ \t]+\n');
final RegExp _lrcTimeTag = RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]');
final RegExp _vttTopLineSetting = RegExp(r'line:\s*([0-2]?\d)%');
final RegExp _vttSrtTimingRegex = RegExp(
  r'(?:(\d+):)?(\d{2}):(\d{2})([.,])(\d{1,3})\s*-->\s*(?:(\d+):)?(\d{2}):(\d{2})([.,])(\d{1,3})',
);

String _normalizeTimingFractions(String normalized) {
  final lines = normalized.split('\n');
  var changed = false;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (!line.contains('-->')) continue;
    final match = _vttSrtTimingRegex.firstMatch(line);
    if (match == null) continue;
    final startFrac = match.group(5)!;
    final endFrac = match.group(10)!;
    if (startFrac.length == 3 && endFrac.length == 3) continue;
    final startH = match.group(1) != null ? '${match.group(1)}:' : '';
    final endH = match.group(6) != null ? '${match.group(6)}:' : '';
    final rewritten =
        '$startH${match.group(2)}:${match.group(3)}${match.group(4)}${startFrac.padRight(3, '0')}'
        ' --> '
        '$endH${match.group(7)}:${match.group(8)}${match.group(9)}${endFrac.padRight(3, '0')}';
    lines[i] =
        '${line.substring(0, match.start)}$rewritten${line.substring(match.end)}';
    changed = true;
  }
  return changed ? lines.join('\n') : normalized;
}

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
    final matches = _lrcTimeTag
        .allMatches(rawLine)
        .take(_maxLrcTimestampsPerLine)
        .toList();
    if (matches.isEmpty) continue;
    final lyricText = rawLine.replaceAll(_lrcTimeTag, '').trim();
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

/// Parses `.srt` SubRip subtitle text via `package:subtitle` and maps inline
/// styling via `package:html`.
List<SubtitleCue> parseSrtSubtitles(String text) {
  final normalized = _normalizeTimingFractions(
    normalizeSubtitleText(text).replaceAll(_whitespaceBlankLine, '\n\n'),
  );
  const baseStyle = SubtitleStyle(
    name: 'SRT',
    fontSize: 47.0,
    outline: 2.2,
    shadow: 1.2,
    borderStyle: 1,
    marginV: 36.0,
  );
  final rawCues = sub.SubtitleParser(
    sub.SubtitleObject(data: normalized, type: sub.SubtitleType.srt),
  ).parsing(shouldNormalizeText: false);

  final cues = <SubtitleCue>[];
  for (final raw in rawCues) {
    if (cues.length >= _maxSubtitleCues) break;
    if (raw.end <= raw.start) continue;
    final parsed = parseHtmlRichSpans(raw.data, baseStyle);
    if (parsed.spans.isEmpty) continue;
    cues.add(
      SubtitleCue(
        start: raw.start,
        end: raw.end,
        spans: parsed.spans,
        baseStyle: baseStyle.copyWith(alignment: parsed.alignment),
        alignment: parsed.alignment,
      ),
    );
  }

  cues.sort((a, b) => a.start.compareTo(b.start));
  return cues;
}

/// Parses `.vtt` WebVTT subtitle text via `package:subtitle`, preserving
/// cue-settings alignment (`line:` / `align:`) and inline styling via
/// `package:html`.
List<SubtitleCue> parseWebVttSubtitles(String text) {
  final normalized = _normalizeTimingFractions(
    normalizeSubtitleText(text).replaceAll(_whitespaceBlankLine, '\n\n'),
  );
  const baseStyle = SubtitleStyle(
    name: 'WebVTT',
    fontSize: 47.0,
    outline: 2.2,
    shadow: 1.2,
    borderStyle: 1,
    marginV: 36.0,
  );
  final rawCues = sub.SubtitleParser(
    sub.SubtitleObject(data: normalized, type: sub.SubtitleType.vtt),
  ).parsing(shouldNormalizeText: false);
  final alignments = _extractVttCueAlignments(normalized);

  final cues = <SubtitleCue>[];
  for (var i = 0; i < rawCues.length && cues.length < _maxSubtitleCues; i++) {
    final raw = rawCues[i];
    if (raw.end <= raw.start) continue;
    final defaultAlignment = i < alignments.length ? alignments[i] : 2;
    final parsed = parseHtmlRichSpans(
      raw.data,
      baseStyle.copyWith(alignment: defaultAlignment),
      defaultAlignment: defaultAlignment,
    );
    if (parsed.spans.isEmpty) continue;
    cues.add(
      SubtitleCue(
        start: raw.start,
        end: raw.end,
        spans: parsed.spans,
        baseStyle: baseStyle.copyWith(alignment: parsed.alignment),
        alignment: parsed.alignment,
      ),
    );
  }

  cues.sort((a, b) => a.start.compareTo(b.start));
  return cues;
}

List<int> _extractVttCueAlignments(String normalized) {
  final result = <int>[];
  for (final block in normalized.split(RegExp(r'\n{2,}'))) {
    final trimmed = block.trim();
    if (trimmed.isEmpty ||
        trimmed.startsWith('WEBVTT') ||
        trimmed.startsWith('NOTE') ||
        trimmed.startsWith('STYLE') ||
        trimmed.startsWith('REGION')) {
      continue;
    }
    final lines = trimmed.split('\n');
    final timingIdx = lines.indexWhere((l) => l.contains('-->'));
    if (timingIdx < 0 || timingIdx + 1 >= lines.length) continue;
    final match = _vttSrtTimingRegex.firstMatch(lines[timingIdx]);
    if (match == null) continue;
    if (lines.sublist(timingIdx + 1).join('\n').trim().isEmpty) continue;
    final settingsPart = lines[timingIdx].substring(match.end);
    final isTop = _vttTopLineSetting.hasMatch(settingsPart);
    if (settingsPart.contains('align:start') ||
        settingsPart.contains('align:left')) {
      result.add(isTop ? 7 : 1);
    } else if (settingsPart.contains('align:end') ||
        settingsPart.contains('align:right')) {
      result.add(isTop ? 9 : 3);
    } else if (isTop) {
      result.add(8);
    } else {
      result.add(2);
    }
  }
  return result;
}
