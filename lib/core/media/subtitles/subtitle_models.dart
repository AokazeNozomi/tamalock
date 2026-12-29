import 'package:dart_mappable/dart_mappable.dart';

part 'subtitle_models.mapper.dart';

/// Origin of a subtitle or synchronized lyrics track.
@MappableEnum(defaultValue: SubtitleSourceKind.sidecar)
enum SubtitleSourceKind {
  /// Embedded inside the video container (MP4/MOV legible tracks or MKV tracks).
  @MappableValue('embedded')
  embedded('embedded'),

  /// Auto-matched encrypted sibling file in the same folder (matching stem).
  @MappableValue('sidecar')
  sidecar('sidecar'),

  /// Explicitly imported and encrypted inside the `.tamalock` vault.
  @MappableValue('imported')
  imported('imported');

  const SubtitleSourceKind(this.wireValue);
  final String wireValue;

  static SubtitleSourceKind fromWire(String value) {
    return SubtitleSourceKind.values.firstWhere(
      (e) => e.wireValue == value,
      orElse: () => SubtitleSourceKind.sidecar,
    );
  }
}

/// ASS `[V4+ Styles]` definition (or default cinema style for SRT/VTT/LRC).
///
/// Colors are stored as pure-Dart 32-bit `0xAARRGGBB` integers so `lib/core/`
/// stays free of `dart:ui` / Flutter imports.
@MappableClass()
class SubtitleStyle with SubtitleStyleMappable {
  const SubtitleStyle({
    this.name = 'Default',
    this.fontName,
    this.fontSize = 48.0,
    this.primaryColorArgb = 0xFFFFFFFF,
    this.outlineColorArgb = 0xFF000000,
    this.backColorArgb = 0x99000000,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strikeOut = false,
    this.borderStyle = 1,
    this.outline = 2.6,
    this.shadow = 1.6,
    this.alignment = 2,
    this.marginL = 36.0,
    this.marginR = 36.0,
    this.marginV = 30.0,
    this.rotationZ = 0.0,
  });

  final String name;
  final String? fontName;
  final double fontSize;
  final int primaryColorArgb;
  final int outlineColorArgb;
  final int backColorArgb;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strikeOut;

  /// `1` = crisp outline + drop shadow (standard fansub / cinema),
  /// `3` = opaque/translucent box backdrop (closed captions / signs).
  final int borderStyle;
  final double outline;
  final double shadow;

  /// Numpad alignment (`1`=BL, `2`=BC, `3`=BR, `4`=ML, `5`=MC, `6`=MR, `7`=TL, `8`=TC, `9`=TR).
  final int alignment;
  final double marginL;
  final double marginR;
  final double marginV;
  final double rotationZ;
}

/// A styled inline run within a subtitle cue.
class SubtitleSpan {
  const SubtitleSpan({required this.text, required this.style});

  final String text;
  final SubtitleStyle style;
}

class SubtitleCue {
  const SubtitleCue({
    required this.start,
    required this.end,
    required this.spans,
    required this.baseStyle,
    this.layer = 0,
    this.alignment = 2,
    this.posX,
    this.posY,
    this.playResX = 1280.0,
    this.playResY = 720.0,
    this.marginL,
    this.marginR,
    this.marginV,
    this.fadeInMs = 0,
    this.fadeOutMs = 0,
  });

  final Duration start;
  final Duration end;
  final List<SubtitleSpan> spans;
  final SubtitleStyle baseStyle;
  final int layer;
  final int alignment;
  final double? posX;
  final double? posY;
  final double playResX;
  final double playResY;
  final double? marginL;
  final double? marginR;
  final double? marginV;
  final int fadeInMs;
  final int fadeOutMs;

  String get plainText => spans.map((s) => s.text).join();
  bool get isPositioned => posX != null && posY != null;
  bool contains(Duration position) => position >= start && position <= end;

  /// Computes `\fad(in,out)` alpha multiplier `[0.0, 1.0]` at [position].
  double opacityAt(Duration position) {
    if (!contains(position)) return 0.0;
    var alpha = 1.0;
    if (fadeInMs > 0) {
      final elapsed = (position - start).inMilliseconds;
      alpha = (elapsed / fadeInMs).clamp(0.0, 1.0);
    }
    if (fadeOutMs > 0) {
      final remaining = (end - position).inMilliseconds;
      final outAlpha = (remaining / fadeOutMs).clamp(0.0, 1.0);
      if (outAlpha < alpha) alpha = outAlpha;
    }
    return alpha;
  }
}

class VideoCaptionTrack {
  const VideoCaptionTrack({
    required this.id,
    required this.label,
    required this.source,
    this.formatBadge,
    this.languageCode,
    this.vaultItemId,
    this.cues = const [],
  });

  final String id;
  final String label;
  final SubtitleSourceKind source;
  final String? formatBadge;
  final String? languageCode;
  final String? vaultItemId;
  final List<SubtitleCue> cues;

  List<SubtitleCue> activeCuesAt(Duration position) {
    if (cues.isEmpty) return const [];
    final active = <SubtitleCue>[];
    for (final cue in cues) {
      if (cue.start > position) break;
      if (cue.end >= position) {
        active.add(cue);
      }
    }
    if (active.length > 1) {
      active.sort((a, b) => a.layer.compareTo(b.layer));
    }
    return active;
  }

  String? cueTextAt(Duration position) {
    final active = activeCuesAt(position);
    if (active.isEmpty) return null;
    return active.map((c) => c.plainText).join('\n');
  }
}

/// Strips a leading UTF-8 BOM and normalizes CRLF/CR line endings to LF.
String normalizeSubtitleText(String raw) {
  final stripped = raw.isNotEmpty && raw.codeUnitAt(0) == 0xFEFF
      ? raw.substring(1)
      : raw;
  return stripped.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
}
