import 'subtitle_models.dart';

const int _maxAssCues = 50000;

double? _parseFiniteDouble(String? raw, {double min = -1e6, double max = 1e6}) {
  if (raw == null) return null;
  final v = double.tryParse(raw.trim());
  if (v == null || !v.isFinite) return null;
  return v.clamp(min, max).toDouble();
}

/// Parses Advanced SubStation Alpha (`.ass` / `.ssa`) subtitles including
/// `[Script Info]`, `[V4+ Styles]`, multi-layer `Dialogue:` cues, and override
/// tags (`\an`, `\pos`, `\move`, `\fad`, `\b`/`\i`/`\u`/`\s`, `\fn`/`\fs`,
/// `\c`/`\1c`/`\3c`/`\4c`/`\alpha`, `\bord`, `\shad`, `\frz`, `\r`).
List<SubtitleCue> parseAssSubtitles(String text) {
  final normalized = normalizeSubtitleText(text);
  final lines = normalized.split('\n');
  final cues = <SubtitleCue>[];

  var section = '';
  var playResX = 1280.0;
  var playResY = 720.0;

  final styles = <String, SubtitleStyle>{
    'default': const SubtitleStyle(name: 'Default'),
  };
  var styleColMap = <String, int>{};
  var eventColMap = <String, int>{};
  var eventColCount = 0;

  Map<String, int> parseFormatCols(String spec) {
    final cols = spec.split(',');
    final map = <String, int>{};
    final limit = cols.length < 64 ? cols.length : 64;
    for (var i = 0; i < limit; i++) {
      final k = cols[i].trim().toLowerCase();
      if (k.isNotEmpty) map.putIfAbsent(k, () => i);
    }
    return map;
  }

  for (final rawLine in lines) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith(';')) continue;
    if (line.startsWith('[') && line.endsWith(']')) {
      section = line.toLowerCase();
      continue;
    }

    if (section == '[script info]') {
      final colon = line.indexOf(':');
      if (colon > 0) {
        final key = line.substring(0, colon).trim().toLowerCase();
        final val = line.substring(colon + 1).trim();
        if (key == 'playresx') {
          final parsed = _parseFiniteDouble(val, min: 16, max: 16384);
          if (parsed != null) playResX = parsed;
        } else if (key == 'playresy') {
          final parsed = _parseFiniteDouble(val, min: 16, max: 16384);
          if (parsed != null) playResY = parsed;
        }
      }
      continue;
    }

    if (section == '[v4+ styles]' || section == '[v4 styles]') {
      if (line.toLowerCase().startsWith('format:')) {
        styleColMap = parseFormatCols(line.substring(7));
        continue;
      }
      if (line.toLowerCase().startsWith('style:')) {
        final parts = line
            .substring(6)
            .trimLeft()
            .split(',')
            .take(64)
            .map((s) => s.trim())
            .toList();
        final parsedStyle = _parseAssStyle(
          parts,
          styleColMap,
          isV4Plus: section == '[v4+ styles]',
        );
        if (parsedStyle != null) {
          styles[parsedStyle.name.toLowerCase()] = parsedStyle;
        }
      }
      continue;
    }

    if (section == '[events]') {
      if (line.toLowerCase().startsWith('format:')) {
        final rawCols = line.substring(7).split(',');
        eventColCount = rawCols.length < 64 ? rawCols.length : 64;
        eventColMap = parseFormatCols(line.substring(7));
        continue;
      }
      if (!line.toLowerCase().startsWith('dialogue:')) continue;
      if (cues.length >= _maxAssCues) break;

      final fieldCount = eventColCount == 0 ? 10 : eventColCount;
      final parts = _splitAssFields(line.substring(9).trimLeft(), fieldCount);

      String? getEventField(String name, int fallback) {
        final idx = eventColMap.isEmpty ? fallback : (eventColMap[name] ?? -1);
        if (idx < 0 || idx >= parts.length) return null;
        return parts[idx];
      }

      final startRaw = getEventField('start', 1);
      final endRaw = getEventField('end', 2);
      final textRaw = getEventField('text', 9);
      if (startRaw == null || endRaw == null || textRaw == null) continue;

      final start = _parseAssTimestamp(startRaw.trim());
      final end = _parseAssTimestamp(endRaw.trim());
      if (start == null || end == null || end <= start) continue;

      final layer = int.tryParse((getEventField('layer', 0) ?? '').trim()) ?? 0;
      final styleName = (getEventField('style', 3) ?? 'default')
          .trim()
          .toLowerCase();
      final baseStyle =
          styles[styleName] ?? styles['default'] ?? const SubtitleStyle();

      final overrideML = _parseFiniteDouble(
        getEventField('marginl', 5),
        min: 0,
        max: 4096,
      );
      final overrideMR = _parseFiniteDouble(
        getEventField('marginr', 6),
        min: 0,
        max: 4096,
      );
      final overrideMV = _parseFiniteDouble(
        getEventField('marginv', 7),
        min: 0,
        max: 4096,
      );

      final parsedLine = _parseAssDialogueSpans(textRaw, baseStyle, styles);
      if (parsedLine.spans.isEmpty) continue;

      cues.add(
        SubtitleCue(
          start: start,
          end: end,
          spans: parsedLine.spans,
          baseStyle: baseStyle.copyWith(
            alignment: parsedLine.alignment,
            rotationZ: parsedLine.rotationZ ?? baseStyle.rotationZ,
          ),
          layer: layer,
          alignment: parsedLine.alignment,
          posX: parsedLine.posX,
          posY: parsedLine.posY,
          playResX: playResX,
          playResY: playResY,
          marginL: (overrideML != null && overrideML > 0) ? overrideML : null,
          marginR: (overrideMR != null && overrideMR > 0) ? overrideMR : null,
          marginV: (overrideMV != null && overrideMV > 0) ? overrideMV : null,
          fadeInMs: parsedLine.fadeInMs,
          fadeOutMs: parsedLine.fadeOutMs,
        ),
      );
    }
  }

  cues.sort((a, b) {
    final byStart = a.start.compareTo(b.start);
    return byStart != 0 ? byStart : a.layer.compareTo(b.layer);
  });
  return cues;
}

SubtitleStyle? _parseAssStyle(
  List<String> parts,
  Map<String, int> cols, {
  required bool isV4Plus,
}) {
  String? getField(String key, int fallbackIdx) {
    final idx = cols.isEmpty ? fallbackIdx : (cols[key] ?? -1);
    if (idx < 0 || idx >= parts.length) return null;
    return parts[idx];
  }

  final name = getField('name', 0);
  if (name == null || name.isEmpty) return null;

  final rawAlign = int.tryParse(getField('alignment', 18) ?? '') ?? 2;
  return SubtitleStyle(
    name: name,
    fontName: getField('fontname', 1),
    fontSize:
        _parseFiniteDouble(getField('fontsize', 2), min: 4, max: 512) ?? 48.0,
    primaryColorArgb:
        _parseAssColorArgb(getField('primarycolour', 3)) ?? 0xFFFFFFFF,
    outlineColorArgb:
        _parseAssColorArgb(getField('outlinecolour', 5)) ?? 0xFF000000,
    backColorArgb: _parseAssColorArgb(getField('backcolour', 6)) ?? 0x99000000,
    bold: (int.tryParse(getField('bold', 7) ?? '') ?? 0) != 0,
    italic: (int.tryParse(getField('italic', 8) ?? '') ?? 0) != 0,
    underline: (int.tryParse(getField('underline', 9) ?? '') ?? 0) != 0,
    strikeOut: (int.tryParse(getField('strikeout', 10) ?? '') ?? 0) != 0,
    rotationZ:
        _parseFiniteDouble(getField('angle', 14), min: -360, max: 360) ?? 0.0,
    borderStyle: int.tryParse(getField('borderstyle', 15) ?? '') ?? 1,
    outline:
        _parseFiniteDouble(getField('outline', 16), min: 0, max: 64) ?? 2.6,
    shadow: _parseFiniteDouble(getField('shadow', 17), min: 0, max: 64) ?? 1.6,
    alignment: isV4Plus ? rawAlign.clamp(1, 9) : _ssaToAssAlign(rawAlign),
    marginL:
        _parseFiniteDouble(getField('marginl', 19), min: 0, max: 4096) ?? 36.0,
    marginR:
        _parseFiniteDouble(getField('marginr', 20), min: 0, max: 4096) ?? 36.0,
    marginV:
        _parseFiniteDouble(getField('marginv', 21), min: 0, max: 4096) ?? 30.0,
  );
}

int _ssaToAssAlign(int ssa) => switch (ssa) {
  1 => 1,
  2 => 2,
  3 => 3,
  5 => 7,
  6 => 8,
  7 => 9,
  9 => 4,
  10 => 5,
  11 => 6,
  _ => 2,
};

/// Parses ASS `&HAABBGGRR` or `&HBBGGRR&` color strings into pure-Dart
/// `0xAARRGGBB` integers (ASS alpha `00` = opaque).
int? _parseAssColorArgb(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final s = raw
      .trim()
      .toUpperCase()
      .replaceAll('&H', '')
      .replaceAll('&', '')
      .replaceAll('#', '');
  final value = int.tryParse(s, radix: 16);
  if (value == null) return null;
  final b = (value >> 16) & 0xFF;
  final g = (value >> 8) & 0xFF;
  final r = value & 0xFF;
  if (s.length <= 6) return (0xFF << 24) | (r << 16) | (g << 8) | b;
  final a = 255 - ((value >> 24) & 0xFF);
  return ((a & 0xFF) << 24) | (r << 16) | (g << 8) | b;
}

_ParsedAssLine _parseAssDialogueSpans(
  String rawText,
  SubtitleStyle baseStyle,
  Map<String, SubtitleStyle> styles,
) {
  final state = _AssDialogueState(baseStyle: baseStyle, styles: styles);
  final spans = <SubtitleSpan>[];
  final buf = StringBuffer();

  void flush() {
    if (buf.isEmpty) return;
    final text = buf
        .toString()
        .replaceAll(r'\N', '\n')
        .replaceAll(r'\n', '\n')
        .replaceAll(r'\h', '\u00A0');
    buf.clear();
    if (text.isNotEmpty && !state.drawingMode) {
      spans.add(SubtitleSpan(text: text, style: state.current));
    }
  }

  var i = 0;
  while (i < rawText.length) {
    if (rawText.codeUnitAt(i) == 123 /* { */ ) {
      final close = rawText.indexOf('}', i + 1);
      if (close < 0) {
        // No closing '}' remains: append remainder verbatim in O(N).
        buf.write(rawText.substring(i));
        break;
      }
      flush();
      final tagBlock = rawText.substring(i + 1, close);
      final firstSlash = tagBlock.indexOf(r'\');
      if (firstSlash >= 0) {
        final tagsPart = tagBlock.substring(firstSlash + 1);
        for (final rawTag in tagsPart.split(r'\')) {
          final tag = rawTag.trim();
          if (tag.isNotEmpty) state.applyTag(tag);
        }
      }
      i = close + 1;
      continue;
    }
    buf.writeCharCode(rawText.codeUnitAt(i));
    i++;
  }
  flush();

  return _ParsedAssLine(
    spans: spans,
    alignment: state.alignment,
    posX: state.posX,
    posY: state.posY,
    rotationZ: state.rotationZ,
    fadeInMs: state.fadeInMs,
    fadeOutMs: state.fadeOutMs,
  );
}

final class _AssDialogueState {
  _AssDialogueState({required this.baseStyle, required this.styles})
    : current = baseStyle,
      alignment = baseStyle.alignment;

  final SubtitleStyle baseStyle;
  final Map<String, SubtitleStyle> styles;
  SubtitleStyle current;
  int alignment;
  double? posX;
  double? posY;
  double? rotationZ;
  int fadeInMs = 0;
  int fadeOutMs = 0;
  bool drawingMode = false;

  void applyTag(String tag) {
    if (tag.startsWith('an')) {
      final v = int.tryParse(tag.substring(2));
      if (v != null && v >= 1 && v <= 9) alignment = v;
    } else if ((tag.startsWith('pos(') || tag.startsWith('move(')) &&
        tag.endsWith(')')) {
      final start = tag.indexOf('(') + 1;
      final coords = tag.substring(start, tag.length - 1).split(',');
      if (coords.length >= 2) {
        posX = _parseFiniteDouble(coords[0], min: -16384, max: 32768);
        posY = _parseFiniteDouble(coords[1], min: -16384, max: 32768);
      }
    } else if (tag.startsWith('fad(') && tag.endsWith(')')) {
      final parts = tag.substring(4, tag.length - 1).split(',');
      if (parts.length >= 2) {
        fadeInMs = (int.tryParse(parts[0].trim()) ?? 0).clamp(0, 60000);
        fadeOutMs = (int.tryParse(parts[1].trim()) ?? 0).clamp(0, 60000);
      }
    } else if (tag.startsWith('bord')) {
      final v = _parseFiniteDouble(tag.substring(4), min: 0, max: 64);
      if (v != null) current = current.copyWith(outline: v);
    } else if (tag.startsWith('b')) {
      final rest = tag.substring(1);
      if (rest.isEmpty || rest == '0') {
        current = current.copyWith(bold: false);
      } else if (rest == '1' || (int.tryParse(rest) ?? 0) >= 500) {
        current = current.copyWith(bold: true);
      }
    } else if (tag == 'i1' || tag == 'i0') {
      current = current.copyWith(italic: tag == 'i1');
    } else if (tag == 'u1' || tag == 'u0') {
      current = current.copyWith(underline: tag == 'u1');
    } else if (tag == 's1' || tag == 's0') {
      current = current.copyWith(strikeOut: tag == 's1');
    } else if (tag.startsWith('fs')) {
      final v = _parseFiniteDouble(tag.substring(2), min: 4, max: 512);
      if (v != null) current = current.copyWith(fontSize: v);
    } else if (tag.startsWith('fn')) {
      final fn = tag.substring(2).trim();
      if (fn.isNotEmpty) current = current.copyWith(fontName: fn);
    } else if (tag.startsWith('frz')) {
      final v = _parseFiniteDouble(tag.substring(3), min: -360, max: 360);
      if (v != null) {
        rotationZ = v;
        current = current.copyWith(rotationZ: v);
      }
    } else if (tag.startsWith('shad')) {
      final v = _parseFiniteDouble(tag.substring(4), min: 0, max: 64);
      if (v != null) current = current.copyWith(shadow: v);
    } else if (tag.startsWith('1c') || tag.startsWith('c&')) {
      final hex = tag.startsWith('1c') ? tag.substring(2) : tag.substring(1);
      final col = _parseAssColorArgb(hex);
      if (col != null) current = current.copyWith(primaryColorArgb: col);
    } else if (tag.startsWith('3c')) {
      final col = _parseAssColorArgb(tag.substring(2));
      if (col != null) current = current.copyWith(outlineColorArgb: col);
    } else if (tag.startsWith('4c')) {
      final col = _parseAssColorArgb(tag.substring(2));
      if (col != null) current = current.copyWith(backColorArgb: col);
    } else if (tag.startsWith('alpha') || tag.startsWith('1a')) {
      final rawA = tag.startsWith('alpha')
          ? tag.substring(5)
          : tag.substring(2);
      final cleanHex = rawA
          .toUpperCase()
          .replaceAll('&H', '')
          .replaceAll('&', '')
          .trim();
      final assA = int.tryParse(cleanHex, radix: 16);
      if (assA != null) {
        final alphaByte = (255 - assA.clamp(0, 255)) & 0xFF;
        final rgb = current.primaryColorArgb & 0x00FFFFFF;
        current = current.copyWith(primaryColorArgb: (alphaByte << 24) | rgb);
      }
    } else if (tag == 'p0') {
      drawingMode = false;
    } else if (tag.startsWith('p') &&
        tag.length == 2 &&
        (int.tryParse(tag.substring(1)) ?? 0) > 0) {
      drawingMode = true;
    } else if (tag.startsWith('r')) {
      final resetName = tag.substring(1).trim().toLowerCase();
      current = resetName.isEmpty
          ? baseStyle
          : (styles[resetName] ?? baseStyle);
    }
  }
}

Duration? _parseAssTimestamp(String token) {
  final parts = token.split(':');
  if (parts.length != 3) return null;
  final hours = int.tryParse(parts[0]);
  final minutes = int.tryParse(parts[1]);
  final secParts = parts[2].split('.');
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

List<String> _splitAssFields(String line, int maxFields) {
  final out = <String>[];
  var start = 0;
  for (var i = 0; i < line.length && out.length < maxFields - 1; i++) {
    if (line.codeUnitAt(i) == 44) {
      out.add(line.substring(start, i));
      start = i + 1;
    }
  }
  out.add(line.substring(start));
  return out;
}

class _ParsedAssLine {
  const _ParsedAssLine({
    required this.spans,
    required this.alignment,
    this.posX,
    this.posY,
    this.rotationZ,
    this.fadeInMs = 0,
    this.fadeOutMs = 0,
  });

  final List<SubtitleSpan> spans;
  final int alignment;
  final double? posX;
  final double? posY;
  final double? rotationZ;
  final int fadeInMs;
  final int fadeOutMs;
}
