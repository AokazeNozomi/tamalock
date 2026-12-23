import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';

import 'glass_presets.dart';
import 'glass_theme.dart';

/// Theme-aware wrapper around [LiquidGlassLayer] with optional SDF blending.
///
/// Resolves [GlassPresets.resolve] from the enclosing [GlassTheme] and
/// [Theme.of] brightness, and automatically routes to `fake: true` when
/// [GlassTheme.reduceTransparencyOf] is enabled.
class GlassLayer extends StatelessWidget {
  const GlassLayer({
    super.key,
    required this.child,
    this.role = GlassSurfaceRole.chrome,
    this.profile,
    this.tintOverride,
    this.settings,
    this.defaultAppearance,
    this.blendAmount = 0.0,
    this.fake = false,
    this.useBackdropGroup = false,
    this.backdropKey,
  });

  /// Subtree containing [LiquidGlass] shapes or kit surfaces/controls.
  final Widget child;

  /// Semantic surface role used when resolving default optical settings.
  final GlassSurfaceRole role;

  /// Optional optical profile override; defaults to [GlassTheme.of].
  final GlassOpticalProfile? profile;

  /// Optional tint override blended by [GlassPresets.resolve].
  final Color? tintOverride;

  /// Explicit settings override bypassing [GlassPresets.resolve] settings.
  final LiquidGlassSettings? settings;

  /// Explicit default appearance override bypassing preset appearance.
  final LiquidGlassAppearance? defaultAppearance;

  /// SDF smooth-union blend distance in logical pixels. When `> 0`, wraps
  /// [child] in a [LiquidGlassBlendGroup].
  final double blendAmount;

  /// Forces the shader-free [FakeGlass] rendering path.
  final bool fake;

  /// Shares a [BackdropGroup] capture with sibling layers.
  final bool useBackdropGroup;

  /// Explicit backdrop capture key shared across non-overlapping layers.
  final BackdropKey? backdropKey;

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    final brightness = Theme.of(context).brightness;
    final reduceTransparency = GlassTheme.reduceTransparencyOf(context);
    final spec = GlassPresets.resolve(
      brightness: brightness,
      profile: profile ?? theme.profile,
      role: role,
      tintOverride: tintOverride,
      reduceTransparency: reduceTransparency,
    );

    final effectiveChild = blendAmount > 0
        ? LiquidGlassBlendGroup(blend: blendAmount, child: child)
        : child;

    return LiquidGlassLayer(
      settings: settings ?? spec.settings,
      defaultAppearance: defaultAppearance ?? spec.appearance,
      fake: fake || reduceTransparency,
      useBackdropGroup: useBackdropGroup,
      backdropKey: backdropKey,
      child: effectiveChild,
    );
  }
}
