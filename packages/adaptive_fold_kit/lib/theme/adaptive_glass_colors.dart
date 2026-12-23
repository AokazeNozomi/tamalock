import 'package:material_ui/material_ui.dart';

/// Shared Apple Light + Dark semantic color tokens for Liquid Glass surfaces,
/// nested controls, cards, and media chrome across all workspace kits and apps.
@immutable
class AdaptiveGlassColors extends ThemeExtension<AdaptiveGlassColors> {
  const AdaptiveGlassColors({
    required this.labelPrimary,
    required this.labelSecondary,
    required this.labelTertiary,
    required this.accent,
    required this.accentLink,
    required this.destructive,
    required this.cardFill,
    required this.cardBorder,
    required this.trackFill,
    required this.selectedFill,
    required this.subtleBorder,
    required this.scrimBarrier,
  });

  final Color labelPrimary;
  final Color labelSecondary;
  final Color labelTertiary;
  final Color accent;
  final Color accentLink;
  final Color destructive;
  final Color cardFill;
  final Color cardBorder;
  final Color trackFill;
  final Color selectedFill;
  final Color subtleBorder;
  final Color scrimBarrier;

  static const AdaptiveGlassColors dark = AdaptiveGlassColors(
    labelPrimary: Color(0xFFF5F5F7),
    labelSecondary: Color(0xFF9898A0),
    labelTertiary: Color(0xFF636366),
    accent: Color(0xFF0A84FF),
    accentLink: Color(0xFF409CFF),
    destructive: Color(0xFFFF453A),
    cardFill: Color(0xFF16181F),
    cardBorder: Color(0x1EFFFFFF),
    trackFill: Color(0x16FFFFFF),
    selectedFill: Color(0x28FFFFFF),
    subtleBorder: Color(0x14FFFFFF),
    scrimBarrier: Color(0x78000000),
  );

  static const AdaptiveGlassColors light = AdaptiveGlassColors(
    labelPrimary: Color(0xFF1C1C1E),
    labelSecondary: Color(0xFF6E6E73),
    labelTertiary: Color(0xFF8E8E93),
    accent: Color(0xFF007AFF),
    accentLink: Color(0xFF007AFF),
    destructive: Color(0xFFFF3B30),
    cardFill: Color(0xFFEAECEF),
    cardBorder: Color(0x16000000),
    trackFill: Color(0x12000000),
    selectedFill: Color(0x1F000000),
    subtleBorder: Color(0x12000000),
    scrimBarrier: Color(0x42000000),
  );

  /// Resolves [AdaptiveGlassColors] from the ambient [Theme], falling back cleanly
  /// to [dark] or [light] by [Theme.brightness] even when not explicitly registered.
  static AdaptiveGlassColors of(BuildContext context) {
    final ext = Theme.of(context).extension<AdaptiveGlassColors>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  static AdaptiveGlassColors forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  @override
  AdaptiveGlassColors copyWith({
    Color? labelPrimary,
    Color? labelSecondary,
    Color? labelTertiary,
    Color? accent,
    Color? accentLink,
    Color? destructive,
    Color? cardFill,
    Color? cardBorder,
    Color? trackFill,
    Color? selectedFill,
    Color? subtleBorder,
    Color? scrimBarrier,
  }) {
    return AdaptiveGlassColors(
      labelPrimary: labelPrimary ?? this.labelPrimary,
      labelSecondary: labelSecondary ?? this.labelSecondary,
      labelTertiary: labelTertiary ?? this.labelTertiary,
      accent: accent ?? this.accent,
      accentLink: accentLink ?? this.accentLink,
      destructive: destructive ?? this.destructive,
      cardFill: cardFill ?? this.cardFill,
      cardBorder: cardBorder ?? this.cardBorder,
      trackFill: trackFill ?? this.trackFill,
      selectedFill: selectedFill ?? this.selectedFill,
      subtleBorder: subtleBorder ?? this.subtleBorder,
      scrimBarrier: scrimBarrier ?? this.scrimBarrier,
    );
  }

  @override
  AdaptiveGlassColors lerp(
    covariant ThemeExtension<AdaptiveGlassColors>? other,
    double t,
  ) {
    if (other is! AdaptiveGlassColors) return this;
    return AdaptiveGlassColors(
      labelPrimary: Color.lerp(labelPrimary, other.labelPrimary, t)!,
      labelSecondary: Color.lerp(labelSecondary, other.labelSecondary, t)!,
      labelTertiary: Color.lerp(labelTertiary, other.labelTertiary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentLink: Color.lerp(accentLink, other.accentLink, t)!,
      destructive: Color.lerp(destructive, other.destructive, t)!,
      cardFill: Color.lerp(cardFill, other.cardFill, t)!,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
      trackFill: Color.lerp(trackFill, other.trackFill, t)!,
      selectedFill: Color.lerp(selectedFill, other.selectedFill, t)!,
      subtleBorder: Color.lerp(subtleBorder, other.subtleBorder, t)!,
      scrimBarrier: Color.lerp(scrimBarrier, other.scrimBarrier, t)!,
    );
  }
}
