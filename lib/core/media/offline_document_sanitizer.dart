import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;
import 'package:xml/xml.dart';

const Set<String> _blockedHtmlTags = {
  'script',
  'iframe',
  'object',
  'embed',
  'video',
  'audio',
  'noscript',
  'link',
  'meta',
  'base',
};

final RegExp _validHtmlTagName = RegExp(r'^[a-z][a-z0-9:-]*$');

const Set<String> _blockedSvgTags = {'script', 'foreignobject'};

const Set<String> _htmlUrlAttrs = {
  'src',
  'href',
  'xlink:href',
  'action',
  'formaction',
  'poster',
  'background',
};

const List<String> _allowedRasterDataMimes = [
  'data:image/png',
  'data:image/jpeg',
  'data:image/jpg',
  'data:image/gif',
  'data:image/webp',
  'data:image/avif',
];

/// Sanitizes untrusted HTML strictly in RAM using `package:html`'s HTML5 DOM
/// parser, removing active elements, event handlers, external references, and
/// remote CSS `@import` / `url(...)` rules in linear time.
///
/// When [preserveImgSrcForWidgetInterception] is `true`, `img[src]` is left for
/// `OfflineVaultHtmlWidgetFactory` to intercept synchronously and render the
/// `"External media blocked"` badge; by default unsafe `img[src]` attributes
/// are stripped fail-closed.
String sanitizeOfflineHtml(
  String rawHtml, {
  bool preserveImgSrcForWidgetInterception = false,
}) {
  final fragment = html_parser.parseFragment(rawHtml);
  final stack = <html_dom.Node>[...fragment.nodes];

  while (stack.isNotEmpty) {
    final node = stack.removeLast();
    if (node is html_dom.Comment) {
      node.remove();
      continue;
    }
    if (node is html_dom.Text) {
      node.text = _sanitizeCssLinear(node.text);
      continue;
    }
    if (node is! html_dom.Element) continue;
    final tag = node.localName?.toLowerCase() ?? '';
    if (_blockedHtmlTags.contains(tag) || !_validHtmlTagName.hasMatch(tag)) {
      node.remove();
      continue;
    }

    final attrsToRemove = <Object>[];
    final attrsToUpdate = <Object, String>{};
    for (final entry in node.attributes.entries) {
      final key = entry.key.toString();
      final lowerKey = key.toLowerCase();
      if (lowerKey.startsWith('on')) {
        attrsToRemove.add(entry.key);
      } else if (lowerKey == 'style') {
        attrsToUpdate[entry.key] = _sanitizeCssLinear(entry.value);
      } else if (_htmlUrlAttrs.contains(lowerKey) ||
          lowerKey.endsWith(':href')) {
        if (preserveImgSrcForWidgetInterception &&
            tag == 'img' &&
            lowerKey == 'src') {
          continue;
        }
        if (!_isAllowedOfflineReference(entry.value)) {
          attrsToRemove.add(entry.key);
        }
      } else {
        final lowerVal = entry.value.toLowerCase();
        if (lowerVal.contains('url(') || lowerVal.contains('@import')) {
          attrsToUpdate[entry.key] = _sanitizeCssLinear(entry.value);
        }
      }
    }
    for (final k in attrsToRemove) {
      node.attributes.remove(k);
    }
    node.attributes.addAll(attrsToUpdate);
    stack.addAll(node.nodes);
  }

  return fragment.outerHtml;
}

/// Sanitizes untrusted SVG strictly in RAM using `package:xml` to preserve SVG
/// camelCase elements/attributes, XML declarations, and comments while failing
/// closed (`''`) on malformed XML, DTDs, bogus comments, or unclosed tokens.
String sanitizeOfflineSvg(String rawSvg) {
  final lowerRaw = rawSvg.toLowerCase();
  if (lowerRaw.contains('<!doctype') || lowerRaw.contains('<!entity')) {
    return '';
  }

  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(rawSvg);
  } on XmlException {
    return '';
  }

  final stack = <XmlNode>[...doc.children];
  while (stack.isNotEmpty) {
    final node = stack.removeLast();
    if (node is XmlDoctype) {
      return '';
    }
    if (node is XmlProcessing &&
        node.target.toLowerCase() == 'xml-stylesheet') {
      node.remove();
      continue;
    }
    if (node is XmlText) {
      node.value = _sanitizeCssLinear(node.value);
      continue;
    }
    if (node is XmlCDATA) {
      node.value = _sanitizeCssLinear(node.value);
      continue;
    }
    if (node is XmlComment) {
      node.value = _sanitizeCssLinear(node.value);
      continue;
    }
    if (node is! XmlElement) continue;
    final tag = node.localName.toLowerCase();
    if (_blockedSvgTags.contains(tag)) {
      node.remove();
      continue;
    }

    final toRemove = <XmlAttribute>[];
    for (final attr in node.attributes) {
      final local = attr.localName.toLowerCase();
      final full = attr.qualifiedName.toLowerCase();
      if (local.startsWith('on')) {
        toRemove.add(attr);
      } else if (local == 'style') {
        attr.value = _sanitizeCssLinear(attr.value);
      } else if (local == 'href' || full.endsWith(':href') || local == 'src') {
        if (!_isAllowedOfflineReference(attr.value)) {
          toRemove.add(attr);
        }
      } else {
        final lowerVal = attr.value.toLowerCase();
        if (lowerVal.contains('url(') || lowerVal.contains('@import')) {
          attr.value = _sanitizeCssLinear(attr.value);
        }
      }
    }
    for (final attr in toRemove) {
      node.attributes.remove(attr);
    }
    stack.addAll(node.children);
  }

  return doc.toXmlString();
}

String _sanitizeCssLinear(String input) =>
    _stripRemoteCssUrlsLinear(_stripCssImportsLinear(input));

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
      if (after >= input.length ||
          !_isAsciiAlphaNumOrDash(input.codeUnitAt(after))) {
        out.write(input.substring(i, at));
        out.write('/* */');
        var j = after;
        while (j < input.length) {
          final c = input.codeUnitAt(j++);
          if (c == 0x3B /* ; */ || c == 0x0A /* \n */ ) break;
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

String _stripRemoteCssUrlsLinear(String input) {
  if (input.isEmpty) return input;
  final out = StringBuffer();
  var i = 0;
  while (i < input.length) {
    var hit = -1;
    for (var scan = i; scan < input.length; scan++) {
      if (_toLowerAscii(input.codeUnitAt(scan)) == 0x75 &&
          _matchesAsciiInsensitive(input, scan, 'url(')) {
        hit = scan;
        break;
      }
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
    final inner = input.substring(hit + 4, closeParen).trim();
    if (_isAllowedCssUrlInner(inner)) {
      out.write(input.substring(hit, closeParen + 1));
    } else {
      out.write('none');
    }
    i = closeParen + 1;
  }
  return out.toString();
}

int _scanCssUrlEnd(String input, int afterOpenParen) {
  var i = afterOpenParen;
  var quote = 0;
  while (i < input.length) {
    final c = input.codeUnitAt(i);
    if (quote != 0) {
      if (c == 0x5C /* \ */ ) {
        i += 2;
        continue;
      }
      if (c == quote) quote = 0;
      i++;
    } else if (c == 0x22 /* " */ || c == 0x27 /* ' */ ) {
      quote = c;
      i++;
    } else if (c == 0x29 /* ) */ ) {
      return i;
    } else {
      i++;
    }
  }
  return -1;
}

bool _isAllowedCssUrlInner(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return false;
  if (s.startsWith('"') || s.startsWith("'")) {
    if (s.length < 2 || !s.endsWith(s[0])) return false;
    return _isAllowedOfflineReference(s.substring(1, s.length - 1));
  }
  return _isAllowedOfflineReference(s);
}

bool _isAllowedOfflineReference(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return false;
  if (s.startsWith('#')) {
    if (s.length < 2) return false;
    for (var i = 1; i < s.length; i++) {
      final c = s.codeUnitAt(i);
      final ok =
          (c >= 0x41 && c <= 0x5A) ||
          (c >= 0x61 && c <= 0x7A) ||
          (c >= 0x30 && c <= 0x39) ||
          c == 0x5F ||
          c == 0x2E ||
          c == 0x2D;
      if (!ok) return false;
    }
    return true;
  }

  final lower = s.toLowerCase();
  String? mime;
  for (final allowed in _allowedRasterDataMimes) {
    if (lower.startsWith(allowed)) {
      mime = allowed;
      break;
    }
  }
  if (mime == null) return false;
  final pos = mime.length;
  if (lower.startsWith(';base64,', pos)) {
    final dataStart = pos + 8;
    if (dataStart >= s.length) return false;
    var pad = 0;
    var seenPad = false;
    for (var i = dataStart; i < s.length; i++) {
      final c = s.codeUnitAt(i);
      if (c == 0x3D /* = */ ) {
        seenPad = true;
        if (++pad > 2) return false;
      } else if (seenPad ||
          !((c >= 0x41 && c <= 0x5A) ||
              (c >= 0x61 && c <= 0x7A) ||
              (c >= 0x30 && c <= 0x39) ||
              c == 0x2B ||
              c == 0x2F)) {
        return false;
      }
    }
    return (s.length - dataStart) > pad;
  }
  if (pos < s.length && s.codeUnitAt(pos) == 0x2C /* , */ ) {
    if (pos + 1 >= s.length) return false;
    for (var i = pos + 1; i < s.length; i++) {
      final c = s.codeUnitAt(i);
      final ok =
          (c >= 0x41 && c <= 0x5A) ||
          (c >= 0x61 && c <= 0x7A) ||
          (c >= 0x30 && c <= 0x39) ||
          c == 0x2E ||
          c == 0x5F ||
          c == 0x7E ||
          c == 0x25 ||
          c == 0x2D;
      if (!ok) return false;
    }
    return true;
  }
  return false;
}

bool _isAsciiAlphaNumOrDash(int c) =>
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A) ||
    (c >= 0x30 && c <= 0x39) ||
    c == 0x2D ||
    c == 0x5F ||
    c == 0x3A;

int _toLowerAscii(int c) => (c >= 0x41 && c <= 0x5A) ? c + 0x20 : c;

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
