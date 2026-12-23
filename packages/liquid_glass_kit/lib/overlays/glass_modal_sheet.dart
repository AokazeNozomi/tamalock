import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/glass_presets.dart';
import '../theme/glass_theme.dart';

/// Height detent modes for [GlassModalSheet].
enum GlassSheetDetent {
  /// Shrink-wraps the sheet content up to the safe viewport height.
  fitted,

  /// Half-screen height detent (`~52%`).
  medium,

  /// Full-height safe detent (`~92%`).
  large,
}

/// Dismissal policy for [GlassModalSheet].
enum GlassSheetMode {
  /// Allows barrier tap and swipe-down dismissal.
  dismissible,

  /// Prevents barrier/drag dismissal unless popped programmatically.
  persistent,
}

/// Floating `38pt` Apple iOS 26/27 Liquid Glass modal sheet backed by
/// [LiquidGlass.withOwnLayer] + [LiquidGlassVisibility] with rubber-band drag
/// physics and automatic `InheritedGlassSurfaceStyle(solid)`.
class GlassModalSheet extends StatefulWidget {
  const GlassModalSheet({
    super.key,
    required this.child,
    this.detents = const {GlassSheetDetent.fitted},
    this.mode = GlassSheetMode.dismissible,
    this.isDismissible = true,
    this.showDragIndicator = true,
    this.topBorderRadius = 38,
    this.bottomBorderRadius = 38,
    this.horizontalMargin = 12,
    this.bottomMargin = 12,
    this.onRequestDismiss,
  });

  final Widget child;
  final Set<GlassSheetDetent> detents;
  final GlassSheetMode mode;
  final bool isDismissible;
  final bool showDragIndicator;
  final double topBorderRadius;
  final double bottomBorderRadius;
  final double horizontalMargin;
  final double bottomMargin;
  final VoidCallback? onRequestDismiss;

  /// Presents a floating Liquid Glass modal sheet route.
  static Future<T?> show<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    Set<GlassSheetDetent> detents = const {GlassSheetDetent.fitted},
    GlassSheetMode mode = GlassSheetMode.dismissible,
    bool isDismissible = true,
    bool showDragIndicator = true,
    double topBorderRadius = 38,
    double bottomBorderRadius = 38,
    double horizontalMargin = 12,
    double bottomMargin = 12,
    Color? barrierColor,
    bool useRootNavigator = true,
  }) {
    final canDismiss = isDismissible && mode == GlassSheetMode.dismissible;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveBarrier = barrierColor ??
        (isDark ? const Color(0x6B000000) : const Color(0x3D000000));

    return Navigator.of(context, rootNavigator: useRootNavigator).push<T>(
      _GlassModalSheetRoute<T>(
        builder: builder,
        detents: detents,
        mode: mode,
        isDismissible: canDismiss,
        showDragIndicator: showDragIndicator,
        topBorderRadius: topBorderRadius,
        bottomBorderRadius: bottomBorderRadius,
        horizontalMargin: horizontalMargin,
        bottomMargin: bottomMargin,
        barrierColor: effectiveBarrier,
      ),
    );
  }

  @override
  State<GlassModalSheet> createState() => _GlassModalSheetState();
}

class _GlassModalSheetState extends State<GlassModalSheet>
    with SingleTickerProviderStateMixin {
  static const SpringDescription _snapSpring = SpringDescription(
    mass: 1.0,
    stiffness: 340.0,
    damping: 30.0,
  );

  late final AnimationController _dragOffsetController =
      AnimationController.unbounded(vsync: this, value: 0.0);

  bool get _canDismiss =>
      widget.isDismissible && widget.mode == GlassSheetMode.dismissible;

  @override
  void dispose() {
    _dragOffsetController.dispose();
    super.dispose();
  }

  void _handleVerticalDragUpdate(DragUpdateDetails details) {
    final raw = _dragOffsetController.value + details.delta.dy;
    if (raw < 0) {
      // Rubber-band resistance when pulling upward past rest.
      final resisted = -raw.abs() / (1.0 + raw.abs() / 120.0);
      _dragOffsetController.value = resisted;
    } else if (_canDismiss) {
      _dragOffsetController.value = raw;
    } else {
      final resisted = raw / (1.0 + raw / 90.0);
      _dragOffsetController.value = resisted;
    }
  }

  void _handleVerticalDragEnd(DragEndDetails details) {
    final velocity = details.velocity.pixelsPerSecond.dy;
    final offset = _dragOffsetController.value;
    if (_canDismiss && (velocity > 550 || offset > 96)) {
      if (widget.onRequestDismiss != null) {
        widget.onRequestDismiss!();
      } else {
        Navigator.of(context).maybePop();
      }
      return;
    }
    _dragOffsetController.animateWith(
      SpringSimulation(_snapSpring, offset, 0.0, velocity / 600.0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final theme = GlassTheme.of(context);
    final reduceTransparency = GlassTheme.reduceTransparencyOf(context);
    final spec = GlassPresets.resolve(
      brightness: brightness,
      profile: theme.profile,
      role: GlassSurfaceRole.sheet,
      reduceTransparency: reduceTransparency,
    );

    final media = MediaQuery.of(context);
    final maxAllowedHeight = math.max(
      180.0,
      media.size.height - media.padding.top - widget.bottomMargin - 20,
    );
    final primaryDetent = widget.detents.contains(GlassSheetDetent.fitted)
        ? GlassSheetDetent.fitted
        : widget.detents.contains(GlassSheetDetent.large)
            ? GlassSheetDetent.large
            : GlassSheetDetent.medium;

    final double? fixedHeight = switch (primaryDetent) {
      GlassSheetDetent.fitted => null,
      GlassSheetDetent.medium =>
        math.min(maxAllowedHeight, media.size.height * 0.52),
      GlassSheetDetent.large =>
        math.min(maxAllowedHeight, media.size.height * 0.92),
    };

    final radius = math.min(widget.topBorderRadius, widget.bottomBorderRadius);
    final sheetShape = LiquidRoundedSuperellipse(borderRadius: radius);

    Widget content = InheritedGlassSurfaceStyle(
      surfaceStyle: GlassSurfaceStyle.solid,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize:
              fixedHeight == null ? MainAxisSize.min : MainAxisSize.max,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.showDragIndicator)
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 2),
                child: Center(
                  child: Container(
                    width: 38,
                    height: 5,
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0x4DFFFFFF)
                          : const Color(0x38000000),
                      borderRadius: BorderRadius.circular(2.5),
                    ),
                  ),
                ),
              ),
            if (fixedHeight == null)
              Flexible(
                child: SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: widget.child,
                ),
              )
            else
              Expanded(child: widget.child),
          ],
        ),
      ),
    );

    Widget sheet = ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxAllowedHeight,
        minHeight: fixedHeight ?? 0,
      ),
      child: SizedBox(
        height: fixedHeight,
        child: LiquidGlass.withOwnLayer(
          shape: sheetShape,
          settings: spec.settings,
          appearance: spec.appearance,
          shadows: spec.shadows,
          fake: reduceTransparency,
          clipBehavior: Clip.antiAlias,
          child: content,
        ),
      ),
    );

    sheet = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragUpdate: _handleVerticalDragUpdate,
      onVerticalDragEnd: _handleVerticalDragEnd,
      onVerticalDragCancel: () => _dragOffsetController.animateWith(
        SpringSimulation(_snapSpring, _dragOffsetController.value, 0.0, 0.0),
      ),
      child: sheet,
    );

    return AnimatedBuilder(
      animation: _dragOffsetController,
      child: sheet,
      builder: (context, child) {
        return Transform.translate(
          offset: Offset(0, _dragOffsetController.value),
          child: child,
        );
      },
    );
  }
}

class _GlassModalSheetRoute<T> extends PopupRoute<T> {
  _GlassModalSheetRoute({
    required this.builder,
    required this.detents,
    required this.mode,
    required this.isDismissible,
    required this.showDragIndicator,
    required this.topBorderRadius,
    required this.bottomBorderRadius,
    required this.horizontalMargin,
    required this.bottomMargin,
    required this._barrierColor,
  });

  final WidgetBuilder builder;
  final Set<GlassSheetDetent> detents;
  final GlassSheetMode mode;
  final bool isDismissible;
  final bool showDragIndicator;
  final double topBorderRadius;
  final double bottomBorderRadius;
  final double horizontalMargin;
  final double bottomMargin;
  final Color _barrierColor;

  @override
  Color? get barrierColor => _barrierColor;

  @override
  bool get barrierDismissible => isDismissible;

  @override
  String? get barrierLabel => 'Dismiss sheet';

  @override
  Duration get transitionDuration => const Duration(milliseconds: 340);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 260);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final viewInsetBottom = MediaQuery.viewInsetsOf(context).bottom;
    final bottomPad = math.max(bottomMargin, safeBottom > 0 ? safeBottom : bottomMargin);

    return CallbackShortcuts(
      bindings: isDismissible
          ? {
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  Navigator.of(context).maybePop(),
            }
          : const {},
      child: Focus(
        autofocus: true,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              horizontalMargin,
              0,
              horizontalMargin,
              viewInsetBottom > 0 ? bottomMargin : bottomPad,
            ),
            child: GlassModalSheet(
              detents: detents,
              mode: mode,
              isDismissible: isDismissible,
              showDragIndicator: showDragIndicator,
              topBorderRadius: topBorderRadius,
              bottomBorderRadius: bottomBorderRadius,
              horizontalMargin: horizontalMargin,
              bottomMargin: bottomMargin,
              onRequestDismiss: () => Navigator.of(context).maybePop(),
              child: Builder(builder: builder),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final reduceMotion = GlassTheme.reduceMotionOf(context);
    final vis = curved.value.clamp(0.0, 1.0);
    if (reduceMotion) {
      return LiquidGlassVisibility(visibility: vis, child: child);
    }
    final slideY = (1.0 - curved.value) * 96.0;
    final scale = 0.96 + 0.04 * curved.value;
    return Transform.translate(
      offset: Offset(0, slideY),
      child: Transform.scale(
        scale: scale,
        alignment: Alignment.bottomCenter,
        child: LiquidGlassVisibility(
          visibility: (curved.value * 1.15).clamp(0.0, 1.0),
          child: child,
        ),
      ),
    );
  }
}
