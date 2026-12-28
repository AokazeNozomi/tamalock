/// Provably linear `O(L)` single-pass offline document sanitizers for HTML and
/// SVG content rendered strictly in RAM.
///
/// Replaces backtracking paired-tag regexes so crafted documents with thousands
/// of unclosed tags cannot trigger quadratic ReDoS or freeze the UI isolate.
library;

const Set<String> _blockedHtmlPairedTags = {
  'script',
  'iframe',
  'object',
  'embed',
  'video',
  'audio',
  'noscript',
};

const Set<String> _blockedHtmlVoidTags = {
  'link',
  'meta',
  'base',
  'embed',
};

const Set<String> _blockedSvgPairedTags = {
  'script',
  'foreignobject',
};

/// Strips active tags (`<script>`, `<iframe>`, `<object>`, `<embed>`, `<link>`,
/// `<meta>`, `<base>`, `<video>`, `<audio>`, `<noscript>`) and remote CSS
/// `@import` / `url(...)` rules in a single `O(L)` pass per transform.
String sanitizeOfflineHtml(String rawHtml) {
  final withoutTags = _stripTagsLinear(
    rawHtml,
    pairedTags: _blockedHtmlPairedTags,
    voidTags: _blockedHtmlVoidTags,
    rawTextTags: const {'script'},
  );
  final withoutImports = _stripCssImportsLinear(withoutTags);
  return _stripRemoteCssUrlsLinear(withoutImports);
}

/// Strips `<script>`, `<foreignObject>`, and external `href` / `xlink:href` /
/// CSS `url(...)` references from SVG markup in linear `O(L)` time while
/// preserving valid SVG camelCase attributes and elements (`viewBox`,
/// `linearGradient`, etc.).
String sanitizeOfflineSvg(String rawSvg) {
  final withoutTags = _stripTagsLinear(
    rawSvg,
    pairedTags: _blockedSvgPairedTags,
    rawTextTags: const {'script'},
  );
  final withoutHrefs = _stripRemoteSvgHrefsLinear(withoutTags);
  final withoutImports = _stripCssImportsLinear(withoutHrefs);
  return _stripRemoteCssUrlsLinear(withoutImports);
}

bool _isAsciiAlpha(int code) =>
    (code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A);

bool _isAsciiAlphaNumOrDash(int code) =>
    _isAsciiAlpha(code) ||
    (code >= 0x30 && code <= 0x39) ||
    code == 0x2D ||
    code == 0x5F ||
    code == 0x3A;

bool _isAsciiWhitespace(int code) =>
    code == 0x20 || code == 0x09 || code == 0x0A || code == 0x0D || code == 0x0C;

int _toLowerAscii(int code) =>
    (code >= 0x41 && code <= 0x5A) ? code + 0x20 : code;

bool _matchesAsciiInsensitive(String input, int offset, String lowerNeedle) {
  if (offset < 0 || offset + lowerNeedle.length > input.length) return false;
  for (var i = 0; i < lowerNeedle.length; i++) {
    if (_toLowerAscii(input.codeUnitAt(offset + i)) !=
        lowerNeedle.codeUnitAt(i)) {
      return false;
    }
  }
  return true;
}

bool _isTagNameBoundary(String input, int index) {
  if (index >= input.length) return true;
  final c = input.codeUnitAt(index);
  return c == 0x3E /* > */ || c == 0x2F /* / */ || _isAsciiWhitespace(c);
}

/// Scans forward from [start] (just after tag name) to find the closing `>`
/// respecting single/double quoted attribute values. Returns `(-1, false)` if
/// EOF is reached before `>`.
(int endIndex, bool selfClosing) _scanTagEnd(String input, int start) {
  var i = start;
  var quote = 0;
  var lastNonSpace = 0;
  while (i < input.length) {
    final c = input.codeUnitAt(i);
    if (quote != 0) {
      if (c == quote) quote = 0;
    } else if (c == 0x22 /* " */ || c == 0x27 /* ' */) {
      quote = c;
      lastNonSpace = c;
    } else if (c == 0x3E /* > */) {
      return (i, lastNonSpace == 0x2F /* / */);
    } else if (!_isAsciiWhitespace(c)) {
      lastNonSpace = c;
    }
    i++;
  }
  return (-1, false);
}

/// Scans linearly for the closing `</tagName>` starting at [start]. Returns the
/// index immediately after `>`, or `input.length` if unclosed.
int _skipRawTextUntilClose(String input, int start, String lowerTagName) {
  var i = start;
  while (i < input.length) {
    final lt = input.indexOf('<', i);
    if (lt < 0) return input.length;
    if (lt + 1 < input.length &&
        input.codeUnitAt(lt + 1) == 0x2F /* / */ &&
        _matchesAsciiInsensitive(input, lt + 2, lowerTagName)) {
      final afterName = lt + 2 + lowerTagName.length;
      if (_isTagNameBoundary(input, afterName)) {
        final (endIdx, _) = _scanTagEnd(input, afterName);
        return endIdx < 0 ? input.length : endIdx + 1;
      }
    }
    i = lt + 1;
  }
  return input.length;
}

/// Scans linearly for a matching closing tag supporting same-tag nesting.
/// Returns the index immediately after the matching `>`, or `input.length` if
/// unclosed through EOF.
int _skipBalancedTagUntilClose(String input, int start, String lowerTagName) {
  var i = start;
  var depth = 1;
  while (i < input.length) {
    final lt = input.indexOf('<', i);
    if (lt < 0) return input.length;
    if (lt + 1 >= input.length) return input.length;

    final isClosing = input.codeUnitAt(lt + 1) == 0x2F /* / */;
    final nameStart = isClosing ? lt + 2 : lt + 1;
    if (_matchesAsciiInsensitive(input, nameStart, lowerTagName)) {
      final afterName = nameStart + lowerTagName.length;
      if (_isTagNameBoundary(input, afterName)) {
        final (endIdx, selfClosing) = _scanTagEnd(input, afterName);
        if (endIdx < 0) return input.length;
        if (isClosing) {
          depth--;
          if (depth <= 0) return endIdx + 1;
        } else if (!selfClosing) {
          depth++;
        }
        i = endIdx + 1;
        continue;
      }
    }
    i = lt + 1;
  }
  return input.length;
}

String _stripTagsLinear(
  String input, {
  required Set<String> pairedTags,
  Set<String> voidTags = const {},
  Set<String> rawTextTags = const {},
}) {
  if (input.isEmpty) return input;
  final out = StringBuffer();
  var i = 0;

  while (i < input.length) {
    final lt = input.indexOf('<', i);
    if (lt < 0) {
      out.write(input.substring(i));
      break;
    }
    out.write(input.substring(i, lt));

    if (lt + 1 >= input.length) {
      out.write('&lt;');
      break;
    }

    final next = input.codeUnitAt(lt + 1);
    if (next == 0x21 /* ! */ ||
        next == 0x3F /* ? */ ||
        _isAsciiWhitespace(next)) {
      out.write('<');
      i = lt + 1;
      continue;
    }

    final isClosing = next == 0x2F /* / */;
    final nameStart = isClosing ? lt + 2 : lt + 1;
    var nameEnd = nameStart;
    if (nameStart < input.length &&
        _isAsciiAlpha(input.codeUnitAt(nameStart))) {
      nameEnd++;
      while (nameEnd < input.length &&
          _isAsciiAlphaNumOrDash(input.codeUnitAt(nameEnd))) {
        nameEnd++;
      }
    }

    if (nameEnd == nameStart || !_isTagNameBoundary(input, nameEnd)) {
      out.write('&lt;');
      i = lt + 1;
      continue;
    }

    final tagLower = input.substring(nameStart, nameEnd).toLowerCase();
    final isPaired = pairedTags.contains(tagLower);
    final isVoid = voidTags.contains(tagLower);
    if (!isPaired && !isVoid) {
      out.write(input.substring(lt, nameEnd));
      i = nameEnd;
      continue;
    }

    final (endIdx, selfClosing) = _scanTagEnd(input, nameEnd);
    if (endIdx < 0) {
      // Unclosed blocked tag reaches EOF: drop the remainder.
      break;
    }

    if (isClosing || selfClosing || !isPaired) {
      i = endIdx + 1;
      continue;
    }

    if (rawTextTags.contains(tagLower)) {
      i = _skipRawTextUntilClose(input, endIdx + 1, tagLower);
    } else {
      i = _skipBalancedTagUntilClose(input, endIdx + 1, tagLower);
    }
  }

  return out.toString();
}

String _stripCssImportsLinear(String input) {
  if (input.isEmpty) return input;
  final out = StringBuffer();
  var i = 0;

  while (i < input.length) {
    final at = input.indexOf('@', i);
    if (at < 0) {
      out.write(input.substring(i));
      break;
    }
    if (_matchesAsciiInsensitive(input, at, '@import')) {
      final after = at + 7;
      final boundaryOk =
          after >= input.length || !_isAsciiAlphaNumOrDash(input.codeUnitAt(after));
      if (boundaryOk) {
        out.write(input.substring(i, at));
        out.write('/* */');
        var j = after;
        while (j < input.length) {
          final c = input.codeUnitAt(j);
          j++;
          if (c == 0x3B /* ; */ || c == 0x0A /* \n */) break;
        }
        i = j;
        continue;
      }
    }
    out.write(input.substring(i, at + 1));
    i = at + 1;
  }

  return out.toString();
}

const List<String> _allowedRasterDataMimes = [
  'data:image/png',
  'data:image/jpeg',
  'data:image/jpg',
  'data:image/gif',
  'data:image/webp',
];

bool _isSafeFragmentChar(int c) =>
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A) ||
    (c >= 0x30 && c <= 0x39) ||
    c == 0x5F /* _ */ ||
    c == 0x2E /* . */ ||
    c == 0x2D /* - */;

bool _isBase64DataChar(int c) =>
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A) ||
    (c >= 0x30 && c <= 0x39) ||
    c == 0x2B /* + */ ||
    c == 0x2F /* / */;

bool _isSafeRawDataUriChar(int c) =>
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A) ||
    (c >= 0x30 && c <= 0x39) ||
    c == 0x2E /* . */ ||
    c == 0x5F /* _ */ ||
    c == 0x7E /* ~ */ ||
    c == 0x25 /* % */ ||
    c == 0x2D /* - */;

bool _isAllowedOfflineReference(String input, int start, int end) {
  var s = start;
  var e = end;
  while (s < e && _isAsciiWhitespace(input.codeUnitAt(s))) {
    s++;
  }
  while (e > s && _isAsciiWhitespace(input.codeUnitAt(e - 1))) {
    e--;
  }
  if (s >= e) return false;

  if (input.codeUnitAt(s) == 0x23 /* # */) {
    if (e <= s + 1) return false;
    for (var k = s + 1; k < e; k++) {
      if (!_isSafeFragmentChar(input.codeUnitAt(k))) {
        return false;
      }
    }
    return true;
  }

  String? matchedMime;
  for (final mime in _allowedRasterDataMimes) {
    if (s + mime.length <= e && _matchesAsciiInsensitive(input, s, mime)) {
      matchedMime = mime;
      break;
    }
  }
  if (matchedMime == null) return false;

  final pos = s + matchedMime.length;
  if (pos + 8 <= e && _matchesAsciiInsensitive(input, pos, ';base64,')) {
    final payloadStart = pos + 8;
    if (payloadStart >= e) return false;
    var padCount = 0;
    var seenPad = false;
    for (var k = payloadStart; k < e; k++) {
      final c = input.codeUnitAt(k);
      if (c == 0x3D /* = */) {
        seenPad = true;
        padCount++;
        if (padCount > 2) return false;
      } else if (seenPad || !_isBase64DataChar(c)) {
        return false;
      }
    }
    return (e - payloadStart) > padCount;
  }

  if (pos < e && input.codeUnitAt(pos) == 0x2C /* , */) {
    final payloadStart = pos + 1;
    if (payloadStart >= e) return false;
    for (var k = payloadStart; k < e; k++) {
      if (!_isSafeRawDataUriChar(input.codeUnitAt(k))) {
        return false;
      }
    }
    return true;
  }

  return false;
}

int _scanCssUrlEnd(String input, int afterOpenParen) {
  var i = afterOpenParen;
  var quote = 0;
  while (i < input.length) {
    final c = input.codeUnitAt(i);
    if (quote != 0) {
      if (c == 0x5C /* \ */) {
        i += 2;
        continue;
      }
      if (c == quote) {
        quote = 0;
      }
      i++;
    } else if (c == 0x22 /* " */ || c == 0x27 /* ' */) {
      quote = c;
      i++;
    } else if (c == 0x29 /* ) */) {
      return i;
    } else {
      i++;
    }
  }
  return -1;
}

bool _isAllowedCssUrlInner(String input, int start, int end) {
  var s = start;
  var e = end;
  while (s < e && _isAsciiWhitespace(input.codeUnitAt(s))) {
    s++;
  }
  while (e > s && _isAsciiWhitespace(input.codeUnitAt(e - 1))) {
    e--;
  }
  if (s >= e) return false;

  final first = input.codeUnitAt(s);
  if (first == 0x22 /* " */ || first == 0x27 /* ' */) {
    if (e - s < 2 || input.codeUnitAt(e - 1) != first) return false;
    return _isAllowedOfflineReference(input, s + 1, e - 1);
  }
  return _isAllowedOfflineReference(input, s, e);
}

String _stripRemoteCssUrlsLinear(String input) {
  if (input.isEmpty) return input;
  final out = StringBuffer();
  var i = 0;

  while (i < input.length) {
    var hit = -1;
    var scan = i;
    while (scan < input.length) {
      final c = _toLowerAscii(input.codeUnitAt(scan));
      if (c == 0x75 /* u */ && _matchesAsciiInsensitive(input, scan, 'url(')) {
        hit = scan;
        break;
      }
      scan++;
    }
    if (hit < 0) {
      out.write(input.substring(i));
      break;
    }

    out.write(input.substring(i, hit));
    final closeParen = _scanCssUrlEnd(input, hit + 4);
    if (closeParen < 0) {
      out.write('none');
      break;
    }

    if (_isAllowedCssUrlInner(input, hit + 4, closeParen)) {
      out.write(input.substring(hit, closeParen + 1));
    } else {
      out.write('none');
    }
    i = closeParen + 1;
  }

  return out.toString();
}

bool _isXmlPrefixChar(int code) =>
    _isAsciiAlphaNumOrDash(code) || code == 0x2E /* . */ || code >= 0x80;

int _findCommentEnd(String input, int start) {
  var j = start;
  while (j + 2 < input.length) {
    if (input.codeUnitAt(j) == 0x2D /* - */ &&
        input.codeUnitAt(j + 1) == 0x2D /* - */) {
      final next = input.codeUnitAt(j + 2);
      if (next == 0x3E /* > */) return j + 3;
      if (next == 0x21 /* ! */ &&
          j + 3 < input.length &&
          input.codeUnitAt(j + 3) == 0x3E /* > */) {
        return j + 4;
      }
    }
    j++;
  }
  return -1;
}

String _stripRemoteSvgHrefsLinear(String input) {
  if (input.isEmpty) return input;
  final out = StringBuffer();
  var i = 0;
  var scan = 0;

  while (scan < input.length) {
    final lt = input.indexOf('<', scan);
    if (lt < 0) break;

    if (lt + 1 >= input.length) {
      break;
    }
    if (input.startsWith('<!--', lt)) {
      if (input.startsWith('<!-->', lt)) {
        scan = lt + 5;
        continue;
      }
      if (input.startsWith('<!--->', lt)) {
        scan = lt + 6;
        continue;
      }
      final commentEnd = _findCommentEnd(input, lt + 4);
      if (commentEnd < 0) {
        out.write(input.substring(i, lt));
        i = input.length;
        break;
      }
      scan = commentEnd;
      continue;
    }
    if (input.startsWith('<![CDATA[', lt)) {
      final closeCdata = input.indexOf(']]>', lt + 9);
      if (closeCdata < 0) {
        out.write(input.substring(i, lt));
        i = input.length;
        break;
      }
      scan = closeCdata + 3;
      continue;
    }
    final next = input.codeUnitAt(lt + 1);
    if (next == 0x21 /* ! */) {
      var decl = lt + 2;
      var declQuote = 0;
      var bracketDepth = 0;
      var declClosed = false;
      while (decl < input.length) {
        if (declQuote != 0) {
          if (input.codeUnitAt(decl) == declQuote) {
            declQuote = 0;
          }
          decl++;
          continue;
        }
        if (input.startsWith('<!--', decl)) {
          if (input.startsWith('<!-->', decl)) {
            decl += 5;
            continue;
          }
          if (input.startsWith('<!--->', decl)) {
            decl += 6;
            continue;
          }
          final innerEnd = _findCommentEnd(input, decl + 4);
          if (innerEnd < 0) break;
          decl = innerEnd;
          continue;
        }
        final dc = input.codeUnitAt(decl);
        if (dc == 0x22 /* " */ || dc == 0x27 /* ' */) {
          declQuote = dc;
        } else if (dc == 0x5B /* [ */) {
          bracketDepth++;
        } else if (dc == 0x5D /* ] */) {
          if (bracketDepth > 0) bracketDepth--;
        } else if (dc == 0x3E /* > */ && bracketDepth == 0) {
          decl++;
          declClosed = true;
          break;
        }
        decl++;
      }
      if (!declClosed) {
        out.write(input.substring(i, lt));
        i = input.length;
        break;
      }
      out.write(input.substring(i, lt));
      i = decl;
      scan = decl;
      continue;
    }
    if (next == 0x3F /* ? */) {
      final closePi = input.indexOf('?>', lt + 2);
      if (closePi < 0) {
        out.write(input.substring(i, lt));
        i = input.length;
        break;
      }
      final isXmlDecl =
          _matchesAsciiInsensitive(input, lt + 2, 'xml') &&
          (lt + 5 == closePi || _isAsciiWhitespace(input.codeUnitAt(lt + 5)));
      if (!isXmlDecl) {
        out.write(input.substring(i, lt));
        i = closePi + 2;
      }
      scan = closePi + 2;
      continue;
    }
    if (next == 0x2F /* / */ || !_isXmlPrefixChar(next)) {
      scan = lt + 1;
      continue;
    }

    // Inside start tag: skip tag name, then scan attributes strictly forward.
    scan = lt + 1;
    while (scan < input.length && _isXmlPrefixChar(input.codeUnitAt(scan))) {
      scan++;
    }

    while (scan < input.length) {
      while (scan < input.length &&
          _isAsciiWhitespace(input.codeUnitAt(scan))) {
        scan++;
      }
      if (scan >= input.length) break;

      final c = input.codeUnitAt(scan);
      if (c == 0x3E /* > */) {
        scan++;
        break;
      }
      if (c == 0x2F /* / */ &&
          scan + 1 < input.length &&
          input.codeUnitAt(scan + 1) == 0x3E /* > */) {
        scan += 2;
        break;
      }
      if (!_isXmlPrefixChar(c)) {
        scan++;
        continue;
      }

      final nameStart = scan;
      while (scan < input.length && _isXmlPrefixChar(input.codeUnitAt(scan))) {
        scan++;
      }
      final nameEnd = scan;
      final tokenLen = nameEnd - nameStart;
      final isHref =
          (tokenLen == 4 && _matchesAsciiInsensitive(input, nameStart, 'href')) ||
          (tokenLen >= 5 &&
              input.codeUnitAt(nameEnd - 5) == 0x3A /* : */ &&
              _matchesAsciiInsensitive(input, nameEnd - 4, 'href'));

      while (scan < input.length &&
          _isAsciiWhitespace(input.codeUnitAt(scan))) {
        scan++;
      }
      if (scan >= input.length || input.codeUnitAt(scan) != 0x3D /* = */) {
        continue;
      }
      scan++;
      while (scan < input.length &&
          _isAsciiWhitespace(input.codeUnitAt(scan))) {
        scan++;
      }
      if (scan >= input.length) {
        if (isHref) {
          out.write(input.substring(i, nameStart));
          out.write(' ');
          i = input.length;
        }
        break;
      }

      final valStart = scan;
      final valFirst = input.codeUnitAt(valStart);
      if (valFirst == 0x22 /* " */ || valFirst == 0x27 /* ' */) {
        final closeQuote = input.indexOf(
          String.fromCharCode(valFirst),
          valStart + 1,
        );
        if (closeQuote < 0) {
          out.write(input.substring(i, nameStart));
          out.write(' ');
          i = input.length;
          scan = input.length;
          break;
        }
        if (isHref && !_isAllowedOfflineReference(input, valStart + 1, closeQuote)) {
          out.write(input.substring(i, nameStart));
          out.write(' ');
          i = closeQuote + 1;
        }
        scan = closeQuote + 1;
      } else {
        var valEnd = valStart;
        while (valEnd < input.length) {
          final vc = input.codeUnitAt(valEnd);
          if (_isAsciiWhitespace(vc) ||
              vc == 0x3E /* > */ ||
              vc == 0x22 /* " */ ||
              vc == 0x27 /* ' */) {
            break;
          }
          valEnd++;
        }
        if (valEnd > valStart &&
            valEnd < input.length &&
            input.codeUnitAt(valEnd) == 0x3E /* > */ &&
            input.codeUnitAt(valEnd - 1) == 0x2F /* / */) {
          valEnd--;
        }
        if (isHref && !_isAllowedOfflineReference(input, valStart, valEnd)) {
          out.write(input.substring(i, nameStart));
          out.write(' ');
          i = valEnd;
        }
        scan = valEnd;
      }
    }
  }

  if (i < input.length) {
    out.write(input.substring(i));
  }
  return out.toString();
}
