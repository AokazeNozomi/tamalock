import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';

import '../motion/liquid_morph_physics.dart';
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
Rect resolveMorphTargetRect({
  required Rect triggerRect,
  required Size viewportSize,
  required double width,
  required double height,
  required EdgeInsets screenPadding,
  GlassMenuAlignment alignment = GlassMenuAlignment.none,
  bool autoAdjustToScreen = true,
  double gap = 6.0,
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
  );

  double left;
  double top;

  switch (effectiveAlign) {
    case GlassMenuAlignment.topLeft:
      left = triggerRect.left;
      top = triggerRect.top - safeH - gap;
    case GlassMenuAlignment.topCenter:
      left = triggerRect.center.dx - safeW / 2;
      top = triggerRect.top - safeH - gap;
    case GlassMenuAlignment.topRight:
      left = triggerRect.right - safeW;
      top = triggerRect.top - safeH - gap;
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
      top = triggerRect.bottom + gap;
    case GlassMenuAlignment.bottomCenter:
      left = triggerRect.center.dx - safeW / 2;
      top = triggerRect.bottom + gap;
    case GlassMenuAlignment.bottomRight:
      left = triggerRect.right - safeW;
      top = triggerRect.bottom + gap;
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
}) {
  if (requested != GlassMenuAlignment.none && !autoAdjust) return requested;

  final spaceBelow =
      viewportSize.height - screenPadding.bottom - triggerRect.bottom - gap;
  final spaceAbove = triggerRect.top - screenPadding.top - gap;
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

                final safeAnchorScale = math.max(0.02, state.anchorScale);
                final safeContainerScale = math.max(0.02, state.containerScale);
                final safeTargetW = math.max(8.0, targetRect.width);
                final safeTargetH = math.max(8.0, targetRect.height);
                final effectiveMaxH = math.max(
                  safeTargetH,
                  contentMaxHeight ?? safeTargetH,
                );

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
