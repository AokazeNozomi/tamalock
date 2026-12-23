import 'dart:ui' as ui;

import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';

import '../motion/glass_materialize.dart';
import '../theme/glass_presets.dart';
import '../theme/glass_theme.dart';

/// Standard optical glass surface container with automatic `solid` fallback.
///
/// Honors [InheritedGlassSurfaceStyle] (unless [surfaceStyle] is explicitly
/// provided) so nested containers inside sheets, sidebars, popovers, and docks
/// render as crisp shader-free wells instead of stacking glass on glass.
class GlassContainer extends StatelessWidget {
  const GlassContainer({
    super.key,
    required this.child,
    this.shape = const LiquidRoundedSuperellipse(borderRadius: 24),
    this.role = GlassSurfaceRole.chrome,
    this.profile,
    this.settings,
    this.appearance,
    this.tintColor,
    this.shadows,
    this.width,
    this.height,
    this.padding,
    this.margin,
    this.alignment,
    this.constraints,
    this.clipBehavior = Clip.antiAlias,
    this.useOwnLayer = false,
    this.grouped = false,
    this.useBackdropGroup = false,
    this.backdropKey,
    this.surfaceStyle,
    this.prominentSheen = false,
  });

  /// Content painted above the glass or solid surface.
  final Widget child;

  /// Continuous capsule/squircle/oval shape.
  final LiquidShape shape;

  /// Semantic surface role for preset resolution.
  final GlassSurfaceRole role;

  /// Optional optical profile override.
  final GlassOpticalProfile? profile;

  /// Optional explicit renderer settings override.
  final LiquidGlassSettings? settings;

  /// Optional explicit appearance override.
  final LiquidGlassAppearance? appearance;

  /// Optional surface tint color.
  final Color? tintColor;

  /// Optional shadow stack override.
  final List<BoxShadow>? shadows;

  /// Optional fixed width.
  final double? width;

  /// Optional fixed height.
  final double? height;

  /// Inner content padding.
  final EdgeInsetsGeometry? padding;

  /// Outer margin around the container.
  final EdgeInsetsGeometry? margin;

  /// Optional alignment applied to [child].
  final AlignmentGeometry? alignment;

  /// Optional size constraints.
  final BoxConstraints? constraints;

  /// Clip behavior applied to [child].
  final Clip clipBehavior;

  /// Forces this shape onto its own [LiquidGlassLayer].
  final bool useOwnLayer;

  /// Joins the nearest ancestor [LiquidGlassBlendGroup].
  final bool grouped;

  /// Shares a [BackdropGroup] capture when creating an own layer.
  final bool useBackdropGroup;

  /// Explicit backdrop capture key when creating an own layer.
  final BackdropKey? backdropKey;

  /// Overrides [InheritedGlassSurfaceStyle.of] for this container.
  final GlassSurfaceStyle? surfaceStyle;

  /// Paints a subtle top-to-bottom luminous specular sheen and crisp top rim
  /// highlight when rendering in [GlassSurfaceStyle.solid] mode (matching
  /// Apple's `.buttonStyle(.glassProminent)` inside sheets and dialogs).
  final bool prominentSheen;

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = surfaceStyle ?? InheritedGlassSurfaceStyle.of(context);
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;

    Widget content = child;
    if (padding != null) {
      content = Padding(padding: padding!, child: content);
    }
    if (alignment != null) {
      content = Align(alignment: alignment!, child: content);
    }

    final materializeScope = GlassMaterializeContentScope.maybeOf(context);
    if (materializeScope != null &&
        (materializeScope.contentOpacity < 1.0 ||
            materializeScope.contentSigma > 0.0)) {
      Widget filtered = content;
      if (materializeScope.contentSigma > 0.05) {
        filtered = ImageFiltered(
          imageFilter: ui.ImageFilter.blur(
            sigmaX: materializeScope.contentSigma,
            sigmaY: materializeScope.contentSigma,
          ),
          child: filtered,
        );
      }
      if (materializeScope.contentOpacity < 0.999) {
        filtered = Opacity(
          opacity: materializeScope.contentOpacity.clamp(0.0, 1.0),
          child: filtered,
        );
      }
      // Reset scope for nested containers so they never double-apply blur/fade.
      content = GlassMaterializeContentScope(
        contentOpacity: 1.0,
        contentSigma: 0.0,
        child: filtered,
      );
    }

    Widget surface;
    if (effectiveStyle == GlassSurfaceStyle.solid) {
      final fillColor = tintColor ??
          (isDark ? const Color(0x16FFFFFF) : const Color(0x12000000));
      if (prominentSheen) {
        final sheenShape = shape.copyWith(
          side: const BorderSide(color: Color(0x44FFFFFF), width: 0.65),
        );
        surface = DecoratedBox(
          decoration: ShapeDecoration(
            shape: shape,
            color: fillColor,
            shadows: shadows,
          ),
          child: DecoratedBox(
            decoration: ShapeDecoration(
              shape: sheenShape,
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x2EFFFFFF),
                  Color(0x00FFFFFF),
                  Color(0x14000000),
                ],
                stops: [0.0, 0.52, 1.0],
              ),
            ),
            child: content,
          ),
        );
      } else {
        final borderColor =
            isDark ? const Color(0x1FFFFFFF) : const Color(0x14000000);
        final borderedShape = shape.copyWith(
          side: BorderSide(color: borderColor, width: 0.5),
        );
        surface = DecoratedBox(
          decoration: ShapeDecoration(
            shape: borderedShape,
            color: fillColor,
            shadows: shadows,
          ),
          child: content,
        );
      }
    } else {
      final theme = GlassTheme.of(context);
      final reduceTransparency = GlassTheme.reduceTransparencyOf(context);
      final spec = GlassPresets.resolve(
        brightness: brightness,
        profile: profile ?? theme.profile,
        role: role,
        tintOverride: tintColor,
        reduceTransparency: reduceTransparency,
      );
      final resolvedSettings = settings ?? spec.settings;
      final resolvedAppearance = appearance ?? spec.appearance;
      final resolvedShadows = shadows ?? spec.shadows;

      if (useOwnLayer) {
        surface = LiquidGlass.withOwnLayer(
          shape: shape,
          settings: resolvedSettings,
          appearance: resolvedAppearance,
          shadows: resolvedShadows,
          clipBehavior: clipBehavior,
          fake: reduceTransparency,
          useBackdropGroup: useBackdropGroup,
          backdropKey: backdropKey,
          child: content,
        );
      } else if (grouped) {
        surface = LiquidGlass.grouped(
          shape: shape,
          appearance: resolvedAppearance,
          shadows: resolvedShadows,
          clipBehavior: clipBehavior,
          child: content,
        );
      } else {
        surface = LiquidGlass.auto(
          shape: shape,
          settings: resolvedSettings,
          appearance: resolvedAppearance,
          shadows: resolvedShadows,
          clipBehavior: clipBehavior,
          fake: reduceTransparency,
          useBackdropGroup: useBackdropGroup,
          backdropKey: backdropKey,
          child: content,
        );
      }
    }

    if (width != null || height != null || constraints != null) {
      surface = ConstrainedBox(
        constraints: (constraints ?? const BoxConstraints()).tighten(
          width: width,
          height: height,
        ),
        child: surface,
      );
    }
    if (margin != null) {
      surface = Padding(padding: margin!, child: surface);
    }
    return surface;
  }
}
