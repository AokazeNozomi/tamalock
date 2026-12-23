import 'package:flutter/widgets.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';

/// Selectable optical glass material family across the application.
enum GlassOpticalProfile {
  /// Smoked-crystal dark / luminous-crystal light optical refraction profile
  /// matching Tamalock's signature crisp Liquid Glass aesthetic.
  clear,

  /// Apple iOS 27 `Glass.regular` fitted translucent material profile.
  regular,
}

/// Semantic surface role tuning frost, bevel refraction, tint, and shadows.
enum GlassSurfaceRole {
  /// Floating toolbars, pills, icon buttons, segmented controls, and docks.
  chrome,

  /// Persistent split-view navigation sidebars.
  sidebar,

  /// Compact morphing menus and anchored popovers.
  popover,

  /// Modal sheets and form decks.
  sheet,

  /// Alert and confirmation dialogs.
  dialog,

  /// Crystal-clear optical scrubbers, thumbs, and magnifying lenses.
  clearLens,
}

/// Fully resolved optical settings, appearance, and outer shadow stack for a
/// glass surface.
@immutable
class GlassStyleSpec {
  const GlassStyleSpec({
    required this.settings,
    required this.appearance,
    required this.shadows,
  });

  /// Material geometry, frost sigma, dispersion, and rim lighting parameters.
  final LiquidGlassSettings settings;

  /// Color model, tint color, and visibility multiplier.
  final LiquidGlassAppearance appearance;

  /// Outer elevation shadow stack cut cleanly around the glass silhouette.
  final List<BoxShadow> shadows;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GlassStyleSpec &&
          settings == other.settings &&
          appearance == other.appearance &&
          _listEquals(shadows, other.shadows);

  @override
  int get hashCode => Object.hash(settings, appearance, Object.hashAll(shadows));

  static bool _listEquals<T>(List<T> a, List<T> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Canonical optical presets for both [GlassOpticalProfile.clear] and
/// [GlassOpticalProfile.regular] in Light and Dark themes.
abstract final class GlassPresets {
  /// Resolves the complete [GlassStyleSpec] for the given theme [brightness],
  /// optical [profile], surface [role], optional [tintOverride], and
  /// [reduceTransparency] accessibility preference.
  static GlassStyleSpec resolve({
    required Brightness brightness,
    required GlassOpticalProfile profile,
    GlassSurfaceRole role = GlassSurfaceRole.chrome,
    Color? tintOverride,
    bool reduceTransparency = false,
  }) {
    final isDark = brightness == Brightness.dark;
    final dispersion = isDark ? -0.05 : -0.04;

    if (role == GlassSurfaceRole.clearLens) {
      final baseTint = isDark ? const Color(0x1EFFFFFF) : const Color(0x48FFFFFF);
      final tint = _resolveTint(
        baseTint: baseTint,
        tintOverride: tintOverride,
        isDark: isDark,
        reduceTransparency: reduceTransparency,
      );
      return GlassStyleSpec(
        settings: LiquidGlassSettings.ios27Clear(frost: 0.2).copyWith(
          refractionHeight: 11.5,
          refractionAmount: 26,
          refractionFitsShape: false,
          dispersion: -0.05,
          highlight: 1.05,
        ),
        appearance: LiquidGlassAppearance.ios27Clear(tint: tint),
        shadows: _shadowsFor(role: role, isDark: isDark),
      );
    }

    final shadows = _shadowsFor(role: role, isDark: isDark);

    if (profile == GlassOpticalProfile.clear) {
      final (frost, refractionHeight, refractionAmount, baseTint) = switch (role) {
        GlassSurfaceRole.chrome => (
          4.5,
          20.0,
          54.0,
          isDark ? const Color(0x66101218) : const Color(0x58FFFFFF),
        ),
        GlassSurfaceRole.sidebar => (
          8.0,
          22.0,
          58.0,
          isDark ? const Color(0x6C0D1017) : const Color(0x68F5F7FB),
        ),
        GlassSurfaceRole.popover => (
          9.0,
          20.0,
          56.0,
          isDark ? const Color(0x720C0E15) : const Color(0x70F7F8FC),
        ),
        GlassSurfaceRole.sheet || GlassSurfaceRole.dialog => (
          11.0,
          22.0,
          60.0,
          isDark ? const Color(0x6E0B0D14) : const Color(0x72F7F8FC),
        ),
        GlassSurfaceRole.clearLens => throw StateError('Handled above'),
      };

      final tint = _resolveTint(
        baseTint: baseTint,
        tintOverride: tintOverride,
        isDark: isDark,
        reduceTransparency: reduceTransparency,
      );

      return GlassStyleSpec(
        settings: LiquidGlassSettings.ios27Clear(frost: frost).copyWith(
          refractionHeight: refractionHeight,
          refractionAmount: refractionAmount,
          refractionFitsShape: true,
          dispersion: dispersion,
        ),
        appearance: LiquidGlassAppearance.ios27Clear(tint: tint),
        shadows: shadows,
      );
    }

    // GlassOpticalProfile.regular
    final frost = switch (role) {
      GlassSurfaceRole.chrome => 4.5,
      GlassSurfaceRole.sidebar => 8.0,
      GlassSurfaceRole.popover => 9.0,
      GlassSurfaceRole.sheet || GlassSurfaceRole.dialog => 11.0,
      GlassSurfaceRole.clearLens => throw StateError('Handled above'),
    };

    final baseAppearance = LiquidGlassAppearance.ios27Regular(
      brightness: brightness,
    );
    final resolvedTint = _resolveRegularTint(
      baseTint: baseAppearance.tint,
      tintOverride: tintOverride,
      isDark: isDark,
      reduceTransparency: reduceTransparency,
    );

    return GlassStyleSpec(
      settings: LiquidGlassSettings.ios27Regular(
        brightness: brightness,
        frost: frost,
      ),
      appearance: baseAppearance.copyWith(tint: resolvedTint),
      shadows: shadows,
    );
  }

  static Color _resolveTint({
    required Color baseTint,
    required Color? tintOverride,
    required bool isDark,
    required bool reduceTransparency,
  }) {
    if (tintOverride != null) {
      final blended = _blendOverride(tintOverride, isDark: isDark);
      if (!reduceTransparency) return blended;
      return blended.withValues(alpha: blended.a.clamp(0.86, 0.96));
    }
    if (!reduceTransparency) return baseTint;
    return baseTint.withValues(alpha: isDark ? 0.90 : 0.92);
  }

  static Color _resolveRegularTint({
    required Color baseTint,
    required Color? tintOverride,
    required bool isDark,
    required bool reduceTransparency,
  }) {
    if (tintOverride != null) {
      final blended = _blendOverride(tintOverride, isDark: isDark);
      if (!reduceTransparency) return blended;
      return blended.withValues(alpha: blended.a.clamp(0.86, 0.96));
    }
    if (!reduceTransparency) return baseTint;
    return isDark ? const Color(0xE61C1E26) : const Color(0xEBF4F6FA);
  }

  static Color _blendOverride(Color override, {required bool isDark}) {
    if (override.a >= 0.999) {
      return override.withValues(alpha: isDark ? 0.56 : 0.80);
    }
    return override;
  }

  static List<BoxShadow> _shadowsFor({
    required GlassSurfaceRole role,
    required bool isDark,
  }) {
    return switch (role) {
      GlassSurfaceRole.chrome => [
        BoxShadow(
          color: isDark ? const Color(0x42000000) : const Color(0x1A000000),
          blurRadius: isDark ? 20 : 18,
          offset: Offset(0, isDark ? 6 : 5),
        ),
      ],
      GlassSurfaceRole.sidebar => [
        BoxShadow(
          color: isDark ? const Color(0x4A000000) : const Color(0x1F000000),
          blurRadius: 24,
          offset: const Offset(0, 8),
        ),
      ],
      GlassSurfaceRole.popover => [
        BoxShadow(
          color: isDark ? const Color(0x52000000) : const Color(0x22000000),
          blurRadius: 28,
          offset: const Offset(0, 10),
        ),
      ],
      GlassSurfaceRole.sheet || GlassSurfaceRole.dialog => [
        BoxShadow(
          color: isDark ? const Color(0x5C000000) : const Color(0x26000000),
          blurRadius: 34,
          offset: const Offset(0, 12),
        ),
      ],
      GlassSurfaceRole.clearLens => [
        BoxShadow(
          color: isDark ? const Color(0x36000000) : const Color(0x1C000000),
          blurRadius: 12,
          offset: const Offset(0, 3),
        ),
      ],
    };
  }
}
