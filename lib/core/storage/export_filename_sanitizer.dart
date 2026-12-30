import 'dart:io';

/// Cross-platform export filename sanitization and path-containment helpers.
abstract final class ExportFilenameSanitizer {
  static final RegExp _illegalExportChars = RegExp(
    r'[/\\:\x00-\x1F\x7F<>"|?*]',
  );
  static final RegExp _windowsReservedDevice = RegExp(
    r'^(?:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$',
    caseSensitive: false,
  );

  /// Cross-platform export filename sanitizer shared by `shareItems` and
  /// `VaultExternalDragExporter`:
  /// - Replaces `/`, `\`, `:`, control chars, and Windows illegal characters.
  /// - Strips leading dots and trailing dots/spaces.
  /// - Neutralizes Windows DOS reserved device names (`CON`, `NUL`, `COM1`..`9`,
  ///   `LPT1`..`9`, with or without extensions).
  /// - Caps total UTF-8 byte length to [maxUtf8Bytes] (preserving extension
  ///   when reasonable and never splitting multi-byte UTF-8 sequences).
  static String sanitizeExportFilename(
    String raw, {
    String fallback = 'item',
    int maxUtf8Bytes = 180,
  }) {
    var name = _trimExportEdges(
      raw.replaceAll(_illegalExportChars, '_').trim(),
    );
    if (name.isEmpty || name == '.' || name == '..') {
      name = fallback;
    }

    if (maxUtf8Bytes > 0 && _utf8ByteLength(name) > maxUtf8Bytes) {
      name = _truncatePreservingExtension(
        name,
        maxUtf8Bytes,
        fallback: fallback,
      );
    }

    final firstDot = name.indexOf('.');
    final stemForReserved = (firstDot >= 0 ? name.substring(0, firstDot) : name)
        .trimRight();
    if (_windowsReservedDevice.hasMatch(stemForReserved)) {
      name = '_$name';
      if (maxUtf8Bytes > 0 && _utf8ByteLength(name) > maxUtf8Bytes) {
        name = _truncatePreservingExtension(
          name,
          maxUtf8Bytes,
          fallback: fallback,
        );
      }
    }
    return name;
  }

  /// Sanitizes [raw] and guarantees case-insensitive uniqueness within
  /// [usedNames] while reserving UTF-8 byte budget for ` (N)` and the file
  /// extension so long colliding names never loop infinitely under truncation.
  /// Pass a per-directory [nextSuffixByStem] map to keep large collision
  /// batches amortized `O(1)` per item instead of re-probing from `2`.
  static String uniqueSanitizedExportFilename(
    String raw,
    Set<String> usedNames, {
    String fallback = 'item',
    int maxUtf8Bytes = 180,
    Map<String, int>? nextSuffixByStem,
  }) {
    final clean = sanitizeExportFilename(
      raw,
      fallback: fallback,
      maxUtf8Bytes: maxUtf8Bytes,
    );
    final baseKey = clean.toLowerCase();
    if (usedNames.add(baseKey)) {
      return clean;
    }

    final dot = clean.lastIndexOf('.');
    final rawExt = (dot > 0 && dot < clean.length - 1)
        ? clean.substring(dot)
        : '';
    final extBytes = _utf8ByteLength(rawExt);
    final keepExt = rawExt.isNotEmpty && extBytes <= (maxUtf8Bytes ~/ 2);
    final ext = keepExt ? rawExt : '';
    final stem = keepExt ? clean.substring(0, dot) : clean;

    var suffix = nextSuffixByStem?[baseKey] ?? 2;
    while (true) {
      final tag = ' ($suffix)';
      final tagBytes = _utf8ByteLength(tag);
      final stemBudget = maxUtf8Bytes - tagBytes - (keepExt ? extBytes : 0);
      final String candidate;
      final String bucketKey;
      if (stemBudget >= 1) {
        var trimmedStem = _stripTrailingDotsAndSpaces(
          _truncateUtf8OnRuneBoundary(stem, stemBudget),
        );
        if (trimmedStem.isEmpty) {
          trimmedStem = _stripTrailingDotsAndSpaces(
            _truncateUtf8OnRuneBoundary(fallback, stemBudget),
          );
        }
        if (trimmedStem.isEmpty) {
          trimmedStem = 'i';
        }
        bucketKey =
            '$stemBudget\u0000${trimmedStem.toLowerCase()}\u0000${ext.toLowerCase()}';
        final bucketNext = nextSuffixByStem?[bucketKey];
        if (bucketNext != null && bucketNext > suffix) {
          suffix = bucketNext;
          continue;
        }
        candidate = '$trimmedStem$tag$ext';
      } else {
        bucketKey = '0\u0000$maxUtf8Bytes';
        final bucketNext = nextSuffixByStem?[bucketKey];
        if (bucketNext != null && bucketNext > suffix) {
          suffix = bucketNext;
          continue;
        }
        final itemFallback = 'item_$suffix';
        candidate = maxUtf8Bytes >= _utf8ByteLength(itemFallback)
            ? itemFallback
            : '$suffix';
      }
      if (usedNames.add(candidate.toLowerCase())) {
        if (nextSuffixByStem != null) {
          final nextVal = suffix + 1;
          final currentBase = nextSuffixByStem[baseKey] ?? 0;
          if (nextVal > currentBase) {
            nextSuffixByStem[baseKey] = nextVal;
          }
          final currentBucket = nextSuffixByStem[bucketKey] ?? 0;
          if (nextVal > currentBucket) {
            nextSuffixByStem[bucketKey] = nextVal;
          }
        }
        return candidate;
      }
      if (nextSuffixByStem != null) {
        final nextVal = suffix + 1;
        final currentBucket = nextSuffixByStem[bucketKey] ?? 0;
        if (nextVal > currentBucket) {
          nextSuffixByStem[bucketKey] = nextVal;
        }
      }
      suffix++;
    }
  }

  /// Normalizes a filesystem path for cross-platform prefix comparison
  /// (handles Windows backslashes and case-insensitive drive letters).
  static String normalizeForCompare(String rawPath) {
    var p = rawPath.replaceAll('\\', '/');
    while (p.length > 1 && p.endsWith('/')) {
      p = p.substring(0, p.length - 1);
    }
    if (Platform.isWindows) {
      p = p.toLowerCase();
    }
    return p;
  }

  static bool isPathInsideRoot(String childPath, String rootPath) {
    final child = normalizeForCompare(childPath);
    final root = normalizeForCompare(rootPath);
    if (child == root) return true;
    return child.startsWith('$root/');
  }

  static String _truncatePreservingExtension(
    String name,
    int maxUtf8Bytes, {
    required String fallback,
  }) {
    final lastDot = name.lastIndexOf('.');
    final rawExt = lastDot > 0 ? name.substring(lastDot) : '';
    final extBytes = _utf8ByteLength(rawExt);
    final keepExt = rawExt.isNotEmpty && extBytes <= maxUtf8Bytes ~/ 2;
    final ext = keepExt ? rawExt : '';
    final stemBudget = maxUtf8Bytes - (keepExt ? extBytes : 0);
    final stemSource = keepExt ? name.substring(0, lastDot) : name;

    final truncatedStem = _stripTrailingDotsAndSpaces(
      _truncateUtf8OnRuneBoundary(stemSource, stemBudget),
    );
    final candidate = _trimExportEdges(
      truncatedStem.isEmpty ? fallback : '$truncatedStem$ext',
    );
    if (candidate.isEmpty || candidate == '.' || candidate == '..') {
      return fallback;
    }
    return candidate;
  }

  static String _trimExportEdges(String value) {
    var s = value;
    while (s.startsWith('.') || s.startsWith(' ')) {
      s = s.substring(1);
    }
    return _stripTrailingDotsAndSpaces(s);
  }

  static String _stripTrailingDotsAndSpaces(String value) {
    var s = value;
    while (s.endsWith('.') || s.endsWith(' ')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  static int _utf8ByteLengthForRune(int rune) {
    if (rune <= 0x7F) return 1;
    if (rune <= 0x7FF) return 2;
    if (rune <= 0xFFFF) return 3;
    return 4;
  }

  static int _utf8ByteLength(String value) {
    var bytes = 0;
    for (final rune in value.runes) {
      bytes += _utf8ByteLengthForRune(rune);
    }
    return bytes;
  }

  static String _truncateUtf8OnRuneBoundary(String value, int maxBytes) {
    if (maxBytes <= 0 || value.isEmpty) return '';
    final buf = StringBuffer();
    var used = 0;
    for (final rune in value.runes) {
      final chBytes = _utf8ByteLengthForRune(rune);
      if (used + chBytes > maxBytes) break;
      buf.writeCharCode(rune);
      used += chBytes;
    }
    return buf.toString();
  }
}
