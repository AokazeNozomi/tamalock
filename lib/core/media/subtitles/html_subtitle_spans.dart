import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'subtitle_models.dart';

class ParsedHtmlLine {
  const ParsedHtmlLine({required this.spans, required this.alignment});

  final List<SubtitleSpan> spans;
  final int alignment;
}

const Set<String> _strippedVttTags = {'v', 'c', 'lang', 'ruby', 'rt'};

/// Parses inline HTML tags (`<i>`, `<b>`, `<u>`, `<font color>`), WebVTT cue
/// tags (`<v Speaker>`, `<c>`, `<lang>`, `<ruby>`, `<rt>`), HTML entities, and
/// `{\an1}`–`{\an9}` alignment overrides using `package:html` DOM traversal.
ParsedHtmlLine parseHtmlRichSpans(
  String raw,
  SubtitleStyle baseStyle, {
  int defaultAlignment = 2,
}) {
  final stripped = _stripAssAlignmentOverrides(raw, defaultAlignment);
  final fragment = html_parser.parseFragment(stripped.text);

  final spans = <SubtitleSpan>[];
  final styleStack = <SubtitleStyle>[baseStyle];
  final visitStack = <(dom.Node, SubtitleStyle?)>[];
  for (var i = fragment.nodes.length - 1; i >= 0; i--) {
    visitStack.add((fragment.nodes[i], null));
  }

  while (visitStack.isNotEmpty) {
    final (node, popStyle) = visitStack.removeLast();
    if (popStyle != null) {
      styleStack.removeLast();
      continue;
    }
    if (node is dom.Text) {
      if (node.text.isNotEmpty) {
        spans.add(SubtitleSpan(text: node.text, style: styleStack.last));
      }
      continue;
    }
    if (node is! dom.Element) continue;

    final tag = node.localName?.toLowerCase() ?? '';
    SubtitleStyle? nextStyle;
    var recognized = false;
    final current = styleStack.last;
    switch (tag) {
      case 'i':
        recognized = true;
        nextStyle = current.copyWith(italic: true);
      case 'b':
        recognized = true;
        nextStyle = current.copyWith(bold: true);
      case 'u':
        recognized = true;
        nextStyle = current.copyWith(underline: true);
      case 'font':
        recognized = true;
        final colorAttr = node.attributes['color'];
        final argb = colorAttr == null ? null : parseCssColorArgb(colorAttr);
        nextStyle = argb == null
            ? current
            : current.copyWith(primaryColorArgb: argb);
      default:
        if (_strippedVttTags.contains(tag)) {
          recognized = true;
        }
    }

    if (recognized) {
      if (nextStyle != null) {
        styleStack.add(nextStyle);
        visitStack.add((node, nextStyle));
      }
      for (var i = node.nodes.length - 1; i >= 0; i--) {
        visitStack.add((node.nodes[i], null));
      }
    } else {
      // Unrecognized `<...>` elements (e.g. non-VTT angle brackets) render
      // their text children without silently dropping content.
      for (var i = node.nodes.length - 1; i >= 0; i--) {
        visitStack.add((node.nodes[i], null));
      }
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

  return ParsedHtmlLine(spans: trimmed, alignment: stripped.alignment);
}

({String text, int alignment}) _stripAssAlignmentOverrides(
  String raw,
  int defaultAlignment,
) {
  var alignment = defaultAlignment;
  final out = StringBuffer();
  var scan = 0;
  while (scan < raw.length) {
    final open = raw.indexOf(r'{\', scan);
    if (open < 0) {
      out.write(raw.substring(scan));
      break;
    }
    final close = raw.indexOf('}', open + 2);
    if (close < 0) {
      out.write(raw.substring(scan));
      break;
    }
    if (open > scan) {
      out.write(raw.substring(scan, open));
    }
    final body = raw.substring(open + 2, close);
    if (body.length == 3 &&
        body.startsWith('an') &&
        body.codeUnitAt(2) >= 0x31 &&
        body.codeUnitAt(2) <= 0x39) {
      alignment = body.codeUnitAt(2) - 0x30;
    }
    scan = close + 1;
  }
  return (text: out.toString(), alignment: alignment);
}

int? parseCssColorArgb(String raw) {
  final s = raw.trim().toLowerCase();
  if (s.startsWith('#')) {
    final hex = s.substring(1);
    if (hex.length == 6) {
      final v = int.tryParse(hex, radix: 16);
      if (v != null) return 0xFF000000 | v;
    } else if (hex.length == 3) {
      final expanded = '${hex[0]}${hex[0]}${hex[1]}${hex[1]}${hex[2]}${hex[2]}';
      final v = int.tryParse(expanded, radix: 16);
      if (v != null) return 0xFF000000 | v;
    }
  }
  return switch (s) {
    'yellow' => 0xFFFFE566,
    'cyan' || 'aqua' => 0xFF66E8FF,
    'red' => 0xFFFF5C5C,
    'lime' || 'green' => 0xFF7BE882,
    'magenta' || 'pink' => 0xFFFF7CE5,
    'orange' => 0xFFFFA952,
    'white' => 0xFFFFFFFF,
    _ => null,
  };
}
