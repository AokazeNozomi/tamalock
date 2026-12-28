import 'dart:ui' show Color;

import 'subtitle_models.dart';

class ParsedHtmlLine {
  const ParsedHtmlLine({required this.spans, required this.alignment});

  final List<SubtitleSpan> spans;
  final int alignment;
}

/// Parses inline HTML tags (`<i>`, `<b>`, `<u>`, `<font color>`), HTML entities,
/// and `{\an1}`–`{\an9}` alignment overrides used across SRT, WebVTT, and LRC.
ParsedHtmlLine parseHtmlRichSpans(
  String raw,
  SubtitleStyle baseStyle, {
  int defaultAlignment = 2,
}) {
  var alignment = defaultAlignment;

  // Linear O(N) stripping of `{\...}` override blocks (avoids O(N^2) regex
  // backtracking on unclosed `{\` sequences) while capturing `{\an1}`-`{\an9}`.
  final strippedBuf = StringBuffer();
  var scan = 0;
  while (scan < raw.length) {
    final open = raw.indexOf(r'{\', scan);
    if (open < 0) {
      strippedBuf.write(raw.substring(scan));
      break;
    }
    final close = raw.indexOf('}', open + 2);
    if (close < 0) {
      strippedBuf.write(raw.substring(scan));
      break;
    }
    if (open > scan) {
      strippedBuf.write(raw.substring(scan, open));
    }
    final tagBody = raw.substring(open + 2, close);
    if (tagBody.length == 3 &&
        tagBody.startsWith('an') &&
        tagBody.codeUnitAt(2) >= 0x31 &&
        tagBody.codeUnitAt(2) <= 0x39) {
      alignment = tagBody.codeUnitAt(2) - 0x30;
    }
    scan = close + 1;
  }
  final text = strippedBuf.toString();

  final spans = <SubtitleSpan>[];
  final colorStack = <Color>[];
  var boldDepth = 0;
  var italicDepth = 0;
  var underlineDepth = 0;

  SubtitleStyle activeStyle() => baseStyle.copyWith(
    bold: baseStyle.bold || boldDepth > 0,
    italic: baseStyle.italic || italicDepth > 0,
    underline: baseStyle.underline || underlineDepth > 0,
    primaryColor: colorStack.isNotEmpty
        ? colorStack.last
        : baseStyle.primaryColor,
  );

  // Linear O(N) scanner for `<tag>` spans (avoids O(N^2) backtracking on
  // unclosed `<` floods) while emitting unrecognized `<...>` literally.
  var cursor = 0;
  var cachedClose = -1;
  while (cursor < text.length) {
    final open = text.indexOf('<', cursor);
    if (open < 0) break;
    if (cachedClose <= open) {
      cachedClose = text.indexOf('>', open + 1);
      if (cachedClose < 0) break;
    }
    final close = cachedClose;
    if (open > cursor) {
      final chunk = _decodeEntities(text.substring(cursor, open));
      if (chunk.isNotEmpty) {
        spans.add(SubtitleSpan(text: chunk, style: activeStyle()));
      }
    }
    final inner = text.substring(open + 1, close).trim();
    final lower = inner.toLowerCase();
    final isHtmlTag =
        lower == 'i' ||
        lower == '/i' ||
        lower == 'b' ||
        lower == '/b' ||
        lower == 'u' ||
        lower == '/u' ||
        lower == '/font' ||
        lower == 'font' ||
        (lower.startsWith('font') &&
            lower.length > 4 &&
            RegExp(r'\s').hasMatch(lower[4]));
    final isVttCueTag =
        lower == '/v' ||
        lower == '/c' ||
        lower == '/lang' ||
        lower == 'ruby' ||
        lower == '/ruby' ||
        lower == 'rt' ||
        lower == '/rt' ||
        lower == 'c' ||
        lower.startsWith('c.') ||
        lower == 'v' ||
        (lower.startsWith('v') &&
            lower.length > 1 &&
            (lower[1] == '.' || RegExp(r'\s').hasMatch(lower[1]))) ||
        (lower.startsWith('lang') &&
            lower.length > 4 &&
            RegExp(r'\s').hasMatch(lower[4]));
    if (!isHtmlTag && !isVttCueTag) {
      final nextOpen = text.indexOf('<', open + 1);
      final literalEnd =
          (nextOpen >= 0 && nextOpen < close) ? nextOpen : close + 1;
      final chunk = _decodeEntities(text.substring(open, literalEnd));
      if (chunk.isNotEmpty) {
        spans.add(SubtitleSpan(text: chunk, style: activeStyle()));
      }
      cursor = literalEnd;
      continue;
    }
    if (lower == 'i') {
      italicDepth++;
    } else if (lower == '/i') {
      italicDepth = (italicDepth - 1).clamp(0, 99);
    } else if (lower == 'b') {
      boldDepth++;
    } else if (lower == '/b') {
      boldDepth = (boldDepth - 1).clamp(0, 99);
    } else if (lower == 'u') {
      underlineDepth++;
    } else if (lower == '/u') {
      underlineDepth = (underlineDepth - 1).clamp(0, 99);
    } else if (lower.startsWith('font') && inner.length <= 256) {
      final colMatch = RegExp(
        r'''color\s*=\s*["']?([^"'\s>]+)["']?''',
        caseSensitive: false,
      ).firstMatch(inner);
      final parsed = colMatch == null ? null : parseCssColor(colMatch.group(1)!);
      if (parsed != null) colorStack.add(parsed);
    } else if (lower == '/font') {
      if (colorStack.isNotEmpty) colorStack.removeLast();
    }
    cursor = close + 1;
  }
  if (cursor < text.length) {
    final tail = _decodeEntities(text.substring(cursor));
    if (tail.isNotEmpty) {
      spans.add(SubtitleSpan(text: tail, style: activeStyle()));
    }
  }

  var trimStart = 0;
  var trimEnd = spans.length;
  while (trimStart < trimEnd && spans[trimStart].text.trim().isEmpty) {
    trimStart++;
  }
  while (trimEnd > trimStart && spans[trimEnd - 1].text.trim().isEmpty) {
    trimEnd--;
  }
  final trimmed = (trimStart == 0 && trimEnd == spans.length)
      ? spans
      : spans.sublist(trimStart, trimEnd);

  return ParsedHtmlLine(spans: trimmed, alignment: alignment);
}

Color? parseCssColor(String raw) {
  final s = raw.trim().toLowerCase();
  if (s.startsWith('#')) {
    final hex = s.substring(1);
    if (hex.length == 6) {
      final v = int.tryParse(hex, radix: 16);
      if (v != null) return Color(0xFF000000 | v);
    } else if (hex.length == 3) {
      final expanded =
          '${hex[0]}${hex[0]}${hex[1]}${hex[1]}${hex[2]}${hex[2]}';
      final v = int.tryParse(expanded, radix: 16);
      if (v != null) return Color(0xFF000000 | v);
    }
  }
  return switch (s) {
    'yellow' => const Color(0xFFFFE566),
    'cyan' || 'aqua' => const Color(0xFF66E8FF),
    'red' => const Color(0xFFFF5C5C),
    'lime' || 'green' => const Color(0xFF7BE882),
    'magenta' || 'pink' => const Color(0xFFFF7CE5),
    'orange' => const Color(0xFFFFA952),
    'white' => const Color(0xFFFFFFFF),
    _ => null,
  };
}

(Duration, Duration)? parseSubtitleTimingLine(String line) {
  final idx = line.indexOf('-->');
  if (idx < 0) return null;
  final left = line.substring(0, idx).trim();
  final rightRaw = line.substring(idx + 3).trim();
  final right = rightRaw.split(RegExp(r'\s+')).first;
  final start = parseSubtitleTimestamp(left);
  final end = parseSubtitleTimestamp(right);
  if (start == null || end == null || end <= start) return null;
  return (start, end);
}

Duration? parseSubtitleTimestamp(String token) {
  final clean = token.trim().replaceAll(',', '.');
  final parts = clean.split(':');
  if (parts.length < 2 || parts.length > 3) return null;
  final hours = parts.length == 3 ? int.tryParse(parts[0]) : 0;
  final minutes = int.tryParse(parts[parts.length - 2]);
  final secParts = parts.last.split('.');
  final seconds = int.tryParse(secParts[0]);
  if (hours == null || minutes == null || seconds == null) return null;
  var millis = 0;
  if (secParts.length > 1) {
    final frac = secParts[1].padRight(3, '0').substring(0, 3);
    millis = int.tryParse(frac) ?? 0;
  }
  return Duration(
    hours: hours,
    minutes: minutes,
    seconds: seconds,
    milliseconds: millis,
  );
}

String _decodeEntities(String raw) => raw
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&amp;', '&');
