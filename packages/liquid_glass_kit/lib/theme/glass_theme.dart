import 'package:flutter/widgets.dart';

import 'glass_presets.dart';

/// Rendering mode for glass surfaces to prevent glass-on-glass stacking.
///
/// Inside floating containers (sheets, sidebars, popovers, docks), enforce
/// [GlassSurfaceStyle.solid] via [InheritedGlassSurfaceStyle] so nested
/// grouped rows and controls render as clean shader-free wells.
enum GlassSurfaceStyle {
  /// Render using the optical Liquid Glass shader layer.
  glass,

  /// Render using a crisp, shader-free translucent/solid surface well.
  solid,
}

/// Propagates a [GlassSurfaceStyle] override to descendant glass containers
/// and controls.
class InheritedGlassSurfaceStyle extends InheritedWidget {
  const InheritedGlassSurfaceStyle({
    super.key,
    required this.surfaceStyle,
    required super.child,
  });

  /// Effective surface style for descendants unless locally overridden.
  final GlassSurfaceStyle surfaceStyle;

  /// Returns the nearest inherited [GlassSurfaceStyle], defaulting to
  /// [GlassSurfaceStyle.glass] when none is present.
  static GlassSurfaceStyle of(BuildContext context) {
    return maybeOf(context) ?? GlassSurfaceStyle.glass;
  }

  /// Returns the nearest inherited [GlassSurfaceStyle], or `null` if none is
  /// present in the ancestor chain.
  static GlassSurfaceStyle? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<InheritedGlassSurfaceStyle>()
        ?.surfaceStyle;
  }

  @override
  bool updateShouldNotify(InheritedGlassSurfaceStyle oldWidget) {
    return surfaceStyle != oldWidget.surfaceStyle;
  }
}

/// Theme configuration for [GlassTheme].
@immutable
class GlassThemeData {
  const GlassThemeData({
    this.profile = GlassOpticalProfile.regular,
    this.respectSystemAccessibility = true,
    this.accentColor = const Color(0xFF0A84FF),
  });

  /// Optical glass material family applied across surfaces in this subtree.
  final GlassOpticalProfile profile;

  /// Whether system high-contrast / reduced-transparency and reduced-motion
  /// preferences automatically adjust glass rendering and transitions.
  final bool respectSystemAccessibility;

  /// Accent tint reserved selectively for primary CTAs and active states.
  final Color accentColor;

  GlassThemeData copyWith({
    GlassOpticalProfile? profile,
    bool? respectSystemAccessibility,
    Color? accentColor,
  }) {
    return GlassThemeData(
      profile: profile ?? this.profile,
      respectSystemAccessibility:
          respectSystemAccessibility ?? this.respectSystemAccessibility,
      accentColor: accentColor ?? this.accentColor,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GlassThemeData &&
          profile == other.profile &&
          respectSystemAccessibility == other.respectSystemAccessibility &&
          accentColor == other.accentColor;

  @override
  int get hashCode =>
      Object.hash(profile, respectSystemAccessibility, accentColor);
}

/// Inherited theme scope providing [GlassThemeData] and accessibility helpers
/// to all `liquid_glass_kit` widgets.
class GlassTheme extends InheritedWidget {
  const GlassTheme({
    super.key,
    required this.data,
    required super.child,
  });

  /// Theme configuration for this subtree.
  final GlassThemeData data;

  /// Returns the nearest [GlassThemeData], falling back to the default
  /// [GlassThemeData] (`profile: GlassOpticalProfile.regular`).
  static GlassThemeData of(BuildContext context) {
    return maybeOf(context) ?? const GlassThemeData();
  }

  /// Returns the nearest [GlassThemeData], or `null` if no [GlassTheme] exists.
  static GlassThemeData? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<GlassTheme>()?.data;
  }

  /// Whether surfaces should degrade to higher-opacity fake glass for clarity.
  static bool reduceTransparencyOf(BuildContext context) {
    final data = of(context);
    if (!data.respectSystemAccessibility) return false;
    return MediaQuery.maybeHighContrastOf(context) ?? false;
  }

  /// Whether motion choreography should collapse to minimal cross-dissolves.
  static bool reduceMotionOf(BuildContext context) {
    final data = of(context);
    if (!data.respectSystemAccessibility) return false;
    return MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  }

  @override
  bool updateShouldNotify(GlassTheme oldWidget) => data != oldWidget.data;
}
