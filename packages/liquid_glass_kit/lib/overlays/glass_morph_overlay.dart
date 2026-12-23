import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';

import '../motion/liquid_morph_physics.dart';
import '../surfaces/glass_container.dart';
import '../theme/glass_layer.dart';
import '../theme/glass_presets.dart';
import '../theme/glass_theme.dart';

/// Placement alignment for anchored morphing menus and popovers.
enum GlassMenuAlignment {
  none,
  topLeft,
  topCenter,
  topRight,
  centerLeft,
  center,
  centerRight,
  bottomLeft,
  bottomCenter,
  bottomRight,
}

/// Computes a viewport-clamped target platter [Rect] anchored to [triggerRect].
///
/// When [inPlace] is `true` (matching Apple's native iOS 27.2 `UIMenu`), the
/// expanded platter anchors directly over the originating button's corner
/// (`triggerRect.top - 4` downward, `triggerRect.bottom + 4 - height` upward)
/// instead of detaching by [gap].
Rect resolveMorphTargetRect({
  required Rect triggerRect,
  required Size viewportSize,
  required double width,
  required double height,
  required EdgeInsets screenPadding,
  GlassMenuAlignment alignment = GlassMenuAlignment.none,
  bool autoAdjustToScreen = true,
  double gap = 6.0,
  bool inPlace = false,
}) {
  final safeW = math.max(
    64.0,
    math.min(width, viewportSize.width - screenPadding.horizontal),
  );
  final safeH = math.max(
    40.0,
    math.min(height, viewportSize.height - screenPadding.vertical),
  );

  final effectiveAlign = _resolveAlignment(
    triggerRect: triggerRect,
    viewportSize: viewportSize,
    platterWidth: safeW,
    platterHeight: safeH,
    screenPadding: screenPadding,
    requested: alignment,
    autoAdjust: autoAdjustToScreen,
    gap: gap,
    inPlace: inPlace,
  );

  double left;
  double top;

  switch (effectiveAlign) {
    case GlassMenuAlignment.topLeft:
      left = triggerRect.left;
      top = inPlace
          ? triggerRect.bottom + 4 - safeH
          : triggerRect.top - safeH - gap;
    case GlassMenuAlignment.topCenter:
      left = triggerRect.center.dx - safeW / 2;
      top = inPlace
          ? triggerRect.bottom + 4 - safeH
          : triggerRect.top - safeH - gap;
    case GlassMenuAlignment.topRight:
      left = triggerRect.right - safeW;
      top = inPlace
          ? triggerRect.bottom + 4 - safeH
          : triggerRect.top - safeH - gap;
    case GlassMenuAlignment.centerLeft:
      left = triggerRect.left - safeW - gap;
      top = triggerRect.center.dy - safeH / 2;
    case GlassMenuAlignment.center:
      left = triggerRect.center.dx - safeW / 2;
      top = triggerRect.center.dy - safeH / 2;
    case GlassMenuAlignment.centerRight:
      left = triggerRect.right + gap;
      top = triggerRect.center.dy - safeH / 2;
    case GlassMenuAlignment.bottomLeft:
    case GlassMenuAlignment.none:
      left = triggerRect.left;
      top = inPlace ? triggerRect.top - 4 : triggerRect.bottom + gap;
    case GlassMenuAlignment.bottomCenter:
      left = triggerRect.center.dx - safeW / 2;
      top = inPlace ? triggerRect.top - 4 : triggerRect.bottom + gap;
    case GlassMenuAlignment.bottomRight:
      left = triggerRect.right - safeW;
      top = inPlace ? triggerRect.top - 4 : triggerRect.bottom + gap;
  }

  final minLeft = screenPadding.left;
  final maxLeft = math.max(minLeft, viewportSize.width - screenPadding.right - safeW);
  final minTop = screenPadding.top;
  final maxTop = math.max(minTop, viewportSize.height - screenPadding.bottom - safeH);

  return Rect.fromLTWH(
    left.clamp(minLeft, maxLeft),
    top.clamp(minTop, maxTop),
    safeW,
    safeH,
  );
}

GlassMenuAlignment _resolveAlignment({
  required Rect triggerRect,
  required Size viewportSize,
  required double platterWidth,
  required double platterHeight,
  required EdgeInsets screenPadding,
  required GlassMenuAlignment requested,
  required bool autoAdjust,
  required double gap,
  required bool inPlace,
}) {
  if (requested != GlassMenuAlignment.none && !autoAdjust) return requested;

  final spaceBelow = inPlace
      ? viewportSize.height - screenPadding.bottom - (triggerRect.top - 4)
      : viewportSize.height - screenPadding.bottom - triggerRect.bottom - gap;
  final spaceAbove = inPlace
      ? (triggerRect.bottom + 4) - screenPadding.top
      : triggerRect.top - screenPadding.top - gap;
  final spaceRight =
      viewportSize.width - screenPadding.right - triggerRect.left;
  final spaceLeft = triggerRect.right - screenPadding.left;

  if (requested == GlassMenuAlignment.none) {
    final openBelow = spaceBelow >= platterHeight || spaceBelow >= spaceAbove;
    final alignLeft = spaceRight >= platterWidth || spaceRight >= spaceLeft;
    if (openBelow) {
      return alignLeft
          ? GlassMenuAlignment.bottomLeft
          : GlassMenuAlignment.bottomRight;
    }
    return alignLeft
        ? GlassMenuAlignment.topLeft
        : GlassMenuAlignment.topRight;
  }

  if (!autoAdjust) return requested;

  return switch (requested) {
    GlassMenuAlignment.bottomLeft when spaceBelow < platterHeight && spaceAbove > spaceBelow =>
      spaceRight >= platterWidth
          ? GlassMenuAlignment.topLeft
          : GlassMenuAlignment.topRight,
    GlassMenuAlignment.bottomLeft when spaceRight < platterWidth && spaceLeft > spaceRight =>
      GlassMenuAlignment.bottomRight,
    GlassMenuAlignment.bottomRight when spaceBelow < platterHeight && spaceAbove > spaceBelow =>
      spaceLeft >= platterWidth
          ? GlassMenuAlignment.topRight
          : GlassMenuAlignment.topLeft,
    GlassMenuAlignment.bottomRight when spaceLeft < platterWidth && spaceRight > spaceLeft =>
      GlassMenuAlignment.bottomLeft,
    GlassMenuAlignment.bottomCenter when spaceBelow < platterHeight && spaceAbove > spaceBelow =>
      GlassMenuAlignment.topCenter,
    GlassMenuAlignment.topLeft when spaceAbove < platterHeight && spaceBelow > spaceAbove =>
      spaceRight >= platterWidth
          ? GlassMenuAlignment.bottomLeft
          : GlassMenuAlignment.bottomRight,
    GlassMenuAlignment.topRight when spaceAbove < platterHeight && spaceBelow > spaceAbove =>
      spaceLeft >= platterWidth
          ? GlassMenuAlignment.bottomRight
          : GlassMenuAlignment.bottomLeft,
    GlassMenuAlignment.topCenter when spaceAbove < platterHeight && spaceBelow > spaceAbove =>
      GlassMenuAlignment.bottomCenter,
    _ => requested,
  };
}

/// Shared dual-blob SDF metaball morph overlay painted inside a single
/// [GlassLayer] + [LiquidGlassBlendGroup] so Blob A (trigger ghost) and
/// Blob B (expanding platter) seamlessly merge and separate without ever
/// remounting the blend group or wrapping glass in `Opacity`.
class GlassMorphOverlayFrame extends StatelessWidget {
  const GlassMorphOverlayFrame({
    super.key,
    required this.morphController,
    required this.triggerRect,
    required this.targetRect,
    required this.targetBorderRadius,
    required this.onDismiss,
    required this.child,
    this.showDismissBarrier = true,
    this.barrierColor = const Color(0x01000000),
    this.morphFromZero = false,
    this.inPlace = false,
    this.triggerIcon,
    this.triggerPlaceholder,
    this.semanticLabel,
    this.role = GlassSurfaceRole.popover,
    this.contentClipBehavior = Clip.antiAlias,
    this.fitContentHeight = false,
    this.contentMaxHeight,
  });

  final GlassMorphController morphController;
  final Rect triggerRect;
  final Rect targetRect;
  final double targetBorderRadius;
  final VoidCallback onDismiss;
  final Widget child;
  final bool showDismissBarrier;
  final Color barrierColor;
  final bool morphFromZero;
  final bool inPlace;
  final Widget? triggerIcon;
  final Widget? triggerPlaceholder;
  final String? semanticLabel;
  final GlassSurfaceRole role;
  final Clip contentClipBehavior;
  final bool fitContentHeight;
  final double? contentMaxHeight;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final theme = GlassTheme.of(context);
    final reduceTransparency = GlassTheme.reduceTransparencyOf(context);
    final spec = GlassPresets.resolve(
      brightness: brightness,
      profile: theme.profile,
      role: role,
      reduceTransparency: reduceTransparency,
    );

    final effectiveTriggerRect = morphFromZero
        ? Rect.fromCenter(center: triggerRect.center, width: 12, height: 12)
        : triggerRect;
    final triggerRadius = math.min(
      effectiveTriggerRect.width,
      effectiveTriggerRect.height,
    ) /
        2.0;

    final finalDx = targetRect.center.dx - effectiveTriggerRect.center.dx;
    final finalDy = targetRect.center.dy - effectiveTriggerRect.center.dy;
    final scaleDelta = LiquidMorphPhysics.computeScaleDelta(
      sourceSize: effectiveTriggerRect.size,
      targetSize: targetRect.size,
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): onDismiss,
      },
      child: Focus(
        autofocus: true,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (showDismissBarrier)
              Positioned.fill(
                child: ColoredBox(color: barrierColor),
              ),
            AnimatedBuilder(
              animation: morphController,
              builder: (context, _) {
                final state = morphController.computeState(
                  finalDx: finalDx,
                  finalDy: finalDy,
                  scaleDelta: scaleDelta,
                );

                final safeTargetW = math.max(8.0, targetRect.width);
                final safeTargetH = math.max(8.0, targetRect.height);
                final effectiveMaxH = math.max(
                  safeTargetH,
                  contentMaxHeight ?? safeTargetH,
                );

                if (inPlace) {
                  // Single-body corner-anchored Apple Liquid Glass morph
                  // (Safari `•••` / Photos `Filter` style): the circular orb
                  // itself expands in-place with its originating corner pinned
                  // and contracts cleanly back into the orb on dismiss.
                  final rawT = morphController.value;
                  final t = rawT.clamp(0.0, 1.08);
                  final tUnit = rawT.clamp(0.0, 1.0);
                  final left = ui.lerpDouble(
                    effectiveTriggerRect.left,
                    targetRect.left,
                    t,
                  )!;
                  final top = ui.lerpDouble(
                    effectiveTriggerRect.top,
                    targetRect.top,
                    t,
                  )!;
                  final right = ui.lerpDouble(
                    effectiveTriggerRect.right,
                    targetRect.right,
                    t,
                  )!;
                  final bottom = ui.lerpDouble(
                    effectiveTriggerRect.bottom,
                    targetRect.bottom,
                    t,
                  )!;
                  final rectW = math.max(8.0, right - left);
                  final rectH = math.max(8.0, bottom - top);
                  final platterRect = Rect.fromLTWH(left, top, rectW, rectH);
                  final maxRadius = math.min(rectW, rectH) / 2.0;
                  final platterRadius = math.min(
                    maxRadius,
                    ui.lerpDouble(triggerRadius, targetBorderRadius, tUnit)!,
                  );

                  final ax = ((effectiveTriggerRect.center.dx - targetRect.left) /
                              safeTargetW *
                              2.0 -
                          1.0)
                      .clamp(-1.0, 1.0);
                  final ay = ((effectiveTriggerRect.center.dy - targetRect.top) /
                              safeTargetH *
                              2.0 -
                          1.0)
                      .clamp(-1.0, 1.0);
                  final cornerAlignment = Alignment(
                    ax >= 0 ? 1.0 : -1.0,
                    ay >= 0 ? 1.0 : -1.0,
                  );

                  final contentOpacity = morphController.isClosing
                      ? ((tUnit - 0.24) / 0.56).clamp(0.0, 1.0)
                      : ((tUnit - 0.10) / 0.44).clamp(0.0, 1.0);
                  // Match horizontal expansion ratio so menu rows never clip
                  // letters along the expanding side during mid-morph.
                  final contentScale = (rectW / safeTargetW).clamp(0.45, 1.0);
                  final blurSigma = morphController.isClosing
                      ? ui.lerpDouble(6.0, 0.0, tUnit)!
                      : ui.lerpDouble(5.0, 0.0, (tUnit / 0.52).clamp(0.0, 1.0))!;

                  final iconOpacity = morphController.isClosing
                      ? (1.0 - (tUnit / 0.30)).clamp(0.0, 1.0)
                      : (1.0 - (tUnit / 0.24)).clamp(0.0, 1.0);
                  final iconScale = ui.lerpDouble(1.0, 0.72, (tUnit / 0.30).clamp(0.0, 1.0))!;

                  Widget innerContent = InheritedGlassSurfaceStyle(
                    surfaceStyle: GlassSurfaceStyle.solid,
                    child: Material(
                      type: MaterialType.transparency,
                      child: OverflowBox(
                        alignment: cornerAlignment,
                        minWidth: safeTargetW,
                        maxWidth: safeTargetW,
                        minHeight: 0,
                        maxHeight: fitContentHeight ? effectiveMaxH : safeTargetH,
                        child: Transform.scale(
                          scale: contentScale,
                          alignment: cornerAlignment,
                          child: fitContentHeight
                              ? ConstrainedBox(
                                  constraints: BoxConstraints(
                                    minWidth: safeTargetW,
                                    maxWidth: safeTargetW,
                                    maxHeight: effectiveMaxH,
                                  ),
                                  child: child,
                                )
                              : SizedBox(
                                  width: safeTargetW,
                                  height: safeTargetH,
                                  child: child,
                                ),
                        ),
                      ),
                    ),
                  );

                  if (blurSigma > 0.08) {
                    innerContent = ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(
                        sigmaX: blurSigma,
                        sigmaY: blurSigma,
                      ),
                      child: innerContent,
                    );
                  }
                  if (contentOpacity < 0.999) {
                    innerContent = Opacity(
                      opacity: contentOpacity,
                      child: innerContent,
                    );
                  }

                  final Widget? morphStartWidget = triggerPlaceholder ??
                      (triggerIcon != null ? Center(child: triggerIcon) : null);
                  final Widget platterBody =
                      (morphStartWidget != null && iconOpacity > 0.01)
                      ? Stack(
                          fit: StackFit.expand,
                          clipBehavior: Clip.none,
                          children: [
                            innerContent,
                            Positioned(
                              left: effectiveTriggerRect.left - platterRect.left,
                              top: effectiveTriggerRect.top - platterRect.top,
                              width: effectiveTriggerRect.width,
                              height: effectiveTriggerRect.height,
                              child: IgnorePointer(
                                child: Opacity(
                                  opacity: iconOpacity,
                                  child: Transform.scale(
                                    scale: iconScale,
                                    child: morphStartWidget,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        )
                      : innerContent;

                  return GlassLayer(
                    role: role,
                    blendAmount: 0.0,
                    child: Stack(
                      fit: StackFit.expand,
                      clipBehavior: Clip.none,
                      children: [
                        if (showDismissBarrier)
                          Positioned.fill(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: onDismiss,
                              child: const SizedBox.expand(),
                            ),
                          ),
                        Positioned(
                          left: platterRect.left,
                          top: platterRect.top,
                          width: platterRect.width,
                          height: platterRect.height,
                          child: Semantics(
                            container: true,
                            label: semanticLabel,
                            child: LiquidGlass.grouped(
                              shape: LiquidRoundedSuperellipse(
                                borderRadius: platterRadius,
                              ),
                              appearance: spec.appearance,
                              shadows: spec.shadows,
                              clipBehavior: contentClipBehavior,
                              child: platterBody,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }

                final safeAnchorScale = math.max(0.02, state.anchorScale);
                final safeContainerScale = math.max(0.02, state.containerScale);

                final anchorVis = morphFromZero
                    ? 0.0
                    : (state.anchorScale * (morphController.isClosing ? 0.92 : 1.0))
                        .clamp(0.0, 1.0);
                final anchorW =
                    math.max(8.0, effectiveTriggerRect.width * safeAnchorScale);
                final anchorH =
                    math.max(8.0, effectiveTriggerRect.height * safeAnchorScale);
                final anchorLeft = effectiveTriggerRect.center.dx +
                    state.pushDx -
                    anchorW / 2;
                final anchorTop = effectiveTriggerRect.center.dy +
                    state.pushDy -
                    anchorH / 2;
                final anchorRadius = math.min(anchorW, anchorH) / 2;

                Rect platterRect;
                double platterRadius;
                if (morphController.isClosing) {
                  final rawClosing = LiquidMorphPhysics.computeClosingPlatterRect(
                    pivot: effectiveTriggerRect.center,
                    restingRect: targetRect,
                    platterScale: state.platterScale,
                    maxHeight: LiquidMorphPhysics.computeCloseHeightEnvelope(
                      coreHeight: effectiveTriggerRect.height,
                      rawValue: morphController.value,
                      restingHeight: safeTargetH,
                    ),
                  );
                  platterRect = Rect.fromCenter(
                    center: rawClosing.center,
                    width: math.max(8.0, rawClosing.width),
                    height: math.max(8.0, rawClosing.height),
                  );
                  platterRadius = LiquidMorphPhysics.computeCloseCornerRadius(
                    currentSize: platterRect.size,
                    restingSize: Size(safeTargetW, safeTargetH),
                    targetRadius: targetBorderRadius,
                    sizeProgress: morphController.value,
                  );
                } else {
                  final s = state.sizeT.clamp(0.0, 1.08);
                  final w = math.max(
                    8.0,
                    ui.lerpDouble(effectiveTriggerRect.width, safeTargetW, s)!,
                  );
                  final h = math.max(
                    8.0,
                    ui.lerpDouble(
                      effectiveTriggerRect.height,
                      safeTargetH,
                      s,
                    )!,
                  );
                  final cx = effectiveTriggerRect.center.dx + state.currentDx;
                  final cy = effectiveTriggerRect.center.dy + state.currentDy;
                  platterRect = Rect.fromCenter(
                    center: Offset(cx, cy),
                    width: math.max(8.0, w * safeContainerScale),
                    height: math.max(8.0, h * safeContainerScale),
                  );
                  platterRadius = LiquidMorphPhysics.computeCornerRadius(
                    currentSize: platterRect.size,
                    triggerRadius: triggerRadius,
                    targetRadius: targetBorderRadius,
                    progress: s,
                  );
                }

                Widget innerContent = InheritedGlassSurfaceStyle(
                  surfaceStyle: GlassSurfaceStyle.solid,
                  child: Material(
                    type: MaterialType.transparency,
                    child: OverflowBox(
                      alignment: Alignment.topCenter,
                      minWidth: safeTargetW,
                      maxWidth: safeTargetW,
                      minHeight: 0,
                      maxHeight: fitContentHeight ? effectiveMaxH : safeTargetH,
                      child: fitContentHeight
                          ? ConstrainedBox(
                              constraints: BoxConstraints(
                                minWidth: safeTargetW,
                                maxWidth: safeTargetW,
                                maxHeight: effectiveMaxH,
                              ),
                              child: child,
                            )
                          : SizedBox(
                              width: safeTargetW,
                              height: safeTargetH,
                              child: child,
                            ),
                    ),
                  ),
                );

                if (state.contentBlurSigma > 0.08) {
                  innerContent = ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(
                      sigmaX: state.contentBlurSigma,
                      sigmaY: state.contentBlurSigma,
                    ),
                    child: innerContent,
                  );
                }
                if (state.contentOpacity < 0.999) {
                  innerContent = Opacity(
                    opacity: state.contentOpacity.clamp(0.0, 1.0),
                    child: innerContent,
                  );
                }

                final blendAmount = morphController.isClosing
                    ? LiquidMorphPhysics.computeCloseBlend(
                        rawValue: morphController.value,
                      )
                    : state.blend;

                return GlassLayer(
                  role: role,
                  blendAmount: 0.0,
                  child: LiquidGlassBlendGroup(
                    blend: blendAmount,
                    child: Stack(
                      fit: StackFit.expand,
                      clipBehavior: Clip.none,
                      children: [
                        if (showDismissBarrier)
                          Positioned.fill(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: onDismiss,
                              child: const SizedBox.expand(),
                            ),
                          ),
                        if (anchorVis > 0.01)
                          Positioned(
                            left: anchorLeft,
                            top: anchorTop,
                            width: anchorW,
                            height: anchorH,
                            child: IgnorePointer(
                              child: LiquidGlassVisibility(
                                visibility: anchorVis,
                                child: LiquidGlass.grouped(
                                  shape: LiquidRoundedSuperellipse(
                                    borderRadius: anchorRadius,
                                  ),
                                  appearance: spec.appearance,
                                  child: const SizedBox.expand(),
                                ),
                              ),
                            ),
                          ),
                        if (state.isPlatterActive)
                          Positioned(
                            left: platterRect.left,
                            top: platterRect.top,
                            width: platterRect.width,
                            height: platterRect.height,
                            child: Semantics(
                              container: true,
                              label: semanticLabel,
                              child: LiquidGlassVisibility(
                                visibility: state.platterOpacity.clamp(0.0, 1.0),
                                child: LiquidGlass.grouped(
                                  shape: LiquidRoundedSuperellipse(
                                    borderRadius: platterRadius,
                                  ),
                                  appearance: spec.appearance,
                                  shadows: spec.shadows,
                                  clipBehavior: contentClipBehavior,
                                  child: innerContent,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Spring curve backed by [LiquidMorphPhysics.openSpring] for in-place glass
/// morphing transitions.
class _OpenMorphSpringCurve extends Curve {
  const _OpenMorphSpringCurve();

  static final SpringSimulation _sim = SpringSimulation(
    LiquidMorphPhysics.openSpring,
    0.0,
    1.0,
    0.0,
  );

  @override
  double transformInternal(double t) => _sim.x(t * 0.45).clamp(0.0, 1.08);
}

/// Flutter counterpart to SwiftUI's `GlassEffectContainer` + `.glassEffectID`.
///
/// Smoothly animates size, corner radius, and content crossfade in-place inside
/// a single [LiquidGlass] surface using [AnimatedSize] with a spring curve
/// derived from [LiquidMorphPhysics.openSpring], without wrapping glass in
/// `Opacity`.
class GlassMorphContainer extends StatelessWidget {
  const GlassMorphContainer({
    super.key,
    required this.child,
    this.borderRadius = 24.0,
    this.padding,
    this.alignment = Alignment.center,
    this.duration = const Duration(milliseconds: 360),
    this.curve = const _OpenMorphSpringCurve(),
    this.role = GlassSurfaceRole.chrome,
    this.surfaceStyle,
    this.tintColor,
    this.useOwnLayer = false,
    this.grouped = false,
    this.clipBehavior = Clip.antiAlias,
  });

  /// Active content inside the morphing glass container. Assign distinct keys
  /// to crossfade between states.
  final Widget child;

  /// Continuous superellipse corner radius, smoothly animated on change.
  final double borderRadius;

  /// Optional inner padding applied inside the glass surface.
  final EdgeInsetsGeometry? padding;

  /// Alignment used when resizing between states.
  final AlignmentGeometry alignment;

  /// Duration for size, radius, and content crossfade animations.
  final Duration duration;

  /// Spring or easing curve for size and radius transitions.
  final Curve curve;

  /// Semantic surface role for optical preset resolution.
  final GlassSurfaceRole role;

  /// Overrides [InheritedGlassSurfaceStyle.of].
  final GlassSurfaceStyle? surfaceStyle;

  /// Optional glass tint color override.
  final Color? tintColor;

  /// Forces the container onto its own [LiquidGlassLayer].
  final bool useOwnLayer;

  /// Joins an ancestor [LiquidGlassBlendGroup].
  final bool grouped;

  /// Clip behavior applied to the glass surface.
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = GlassTheme.reduceMotionOf(context);
    final effectiveDuration = reduceMotion ? Duration.zero : duration;

    final innerContent = InheritedGlassSurfaceStyle(
      surfaceStyle: GlassSurfaceStyle.solid,
      child: Material(
        type: MaterialType.transparency,
        child: AnimatedSize(
          duration: effectiveDuration,
          curve: curve,
          alignment: alignment,
          clipBehavior: clipBehavior,
          child: AnimatedSwitcher(
            duration: effectiveDuration,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: child,
          ),
        ),
      ),
    );

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: math.max(0.0, borderRadius)),
      duration: effectiveDuration,
      curve: curve,
      builder: (context, animatedRadius, content) {
        return GlassContainer(
          shape: LiquidRoundedSuperellipse(
            borderRadius: math.max(0.0, animatedRadius),
          ),
          role: role,
          surfaceStyle: surfaceStyle,
          tintColor: tintColor,
          padding: padding,
          useOwnLayer: useOwnLayer,
          grouped: grouped,
          clipBehavior: clipBehavior,
          child: content!,
        );
      },
      child: innerContent,
    );
  }
}
