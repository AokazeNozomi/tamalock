import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';

import '../controls/glass_button.dart';
import '../motion/glass_materialize.dart';
import '../motion/liquid_morph_physics.dart';
import '../theme/glass_presets.dart';
import '../theme/glass_theme.dart';
import 'glass_morph_overlay.dart';

/// Button descriptor for [GlassDialog].
class GlassDialogAction {
  const GlassDialogAction({
    required this.label,
    required this.onPressed,
    this.isPrimary = false,
    this.isDestructive = false,
    this.tintColor,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isPrimary;
  final bool isDestructive;
  final Color? tintColor;
}

/// Materialized floating `38pt` Apple iOS 26/27 Liquid Glass alert dialog.
class GlassDialog extends StatelessWidget {
  const GlassDialog({
    super.key,
    this.title,
    this.message,
    this.content,
    required this.actions,
    this.maxWidth = 320,
    this.borderRadius = 38,
  });

  final String? title;
  final String? message;
  final Widget? content;
  final List<GlassDialogAction> actions;
  final double maxWidth;
  final double borderRadius;

  /// Presents a materialized floating Liquid Glass alert dialog.
  static Future<T?> show<T>({
    required BuildContext context,
    String? title,
    String? message,
    Widget? content,
    required List<GlassDialogAction> actions,
    bool barrierDismissible = true,
    double maxWidth = 320,
    double borderRadius = 38,
    Color? barrierColor,
    bool useRootNavigator = true,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveBarrier = barrierColor ??
        (isDark ? const Color(0x6B000000) : const Color(0x3D000000));

    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierLabel: 'Dismiss dialog',
      barrierColor: effectiveBarrier,
      useRootNavigator: useRootNavigator,
      transitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (dialogCtx, _, _) => SafeArea(
        child: Center(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              20 + MediaQuery.viewInsetsOf(dialogCtx).bottom,
            ),
            child: GlassDialog(
              title: title,
              message: message,
              content: content,
              actions: actions,
              maxWidth: maxWidth,
              borderRadius: borderRadius,
            ),
          ),
        ),
      ),
      transitionBuilder: (_, anim, _, child) => GlassMaterializeTransition(
        animation: CurvedAnimation(
          parent: anim,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        ),
        scaleFrom: 1.08,
        child: child,
      ),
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
      role: GlassSurfaceRole.dialog,
      reduceTransparency: reduceTransparency,
    );

    final labelPrimary =
        isDark ? const Color(0xFFF5F5F7) : const Color(0xFF14161B);
    final labelSecondary =
        isDark ? const Color(0xFFA6A6AE) : const Color(0xFF5A5D66);

    final stacked = actions.length > 2;
    final buttonRadius = math.max(18.0, borderRadius - 16.0);
    final buttonShape = LiquidRoundedSuperellipse(borderRadius: buttonRadius);

    Widget buildActionButton(GlassDialogAction action) {
      final isProminent = action.isPrimary || action.isDestructive;
      final Color? tint = action.isDestructive
          ? const Color(0xFFFF453A)
          : (action.isPrimary ? (action.tintColor ?? theme.accentColor) : null);

      return GlassButton(
        label: action.label,
        height: 44,
        width: double.infinity,
        shape: buttonShape,
        style: isProminent ? GlassButtonStyle.prominent : GlassButtonStyle.filled,
        tintColor: tint,
        surfaceStyle: GlassSurfaceStyle.solid,
        onTap: action.onPressed,
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: LiquidGlass.withOwnLayer(
        shape: LiquidRoundedSuperellipse(borderRadius: borderRadius),
        settings: spec.settings,
        appearance: spec.appearance,
        shadows: spec.shadows,
        fake: reduceTransparency,
        clipBehavior: Clip.antiAlias,
        child: InheritedGlassSurfaceStyle(
          surfaceStyle: GlassSurfaceStyle.solid,
          child: Material(
            type: MaterialType.transparency,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (title != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
                      child: Text(
                        title!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.35,
                          color: labelPrimary,
                        ),
                      ),
                    ),
                  if (message != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                      child: Text(
                        message!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.35,
                          color: labelSecondary,
                        ),
                      ),
                    ),
                  ?content,
                  if (actions.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    if (stacked)
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < actions.length; i++) ...[
                            if (i > 0) const SizedBox(height: 8),
                            buildActionButton(actions[i]),
                          ],
                        ],
                      )
                    else
                      Row(
                        children: [
                          for (var i = 0; i < actions.length; i++) ...[
                            if (i > 0) const SizedBox(width: 8),
                            Expanded(child: buildActionButton(actions[i])),
                          ],
                        ],
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Action descriptor for [showGlassConfirmationDialog].
class GlassConfirmationDialogAction {
  const GlassConfirmationDialogAction({
    required this.label,
    this.icon,
    this.isDestructive = false,
    required this.onPressed,
  });

  final String label;
  final Widget? icon;
  final bool isDestructive;
  final VoidCallback onPressed;
}

/// Shows an iOS 26/27 confirmation menu/sheet:
/// - When [morphFromRect] is provided, morphs directly from that rect via the
///   dual-blob SDF metaball overlay engine clamped inside the viewport.
/// - Otherwise presents a materialized floating action sheet with a Cancel pill.
Future<void> showGlassConfirmationDialog({
  required BuildContext context,
  String? title,
  String? message,
  Rect? morphFromRect,
  required List<GlassConfirmationDialogAction> actions,
  bool barrierDismissible = true,
  String cancelLabel = 'Cancel',
}) {
  if (morphFromRect != null) {
    return _showMorphedConfirmationMenu(
      context: context,
      title: title,
      message: message,
      morphFromRect: morphFromRect,
      actions: actions,
      barrierDismissible: barrierDismissible,
    );
  }

  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: 'Dismiss confirmation',
    barrierColor: Theme.of(context).brightness == Brightness.dark
        ? const Color(0x6B000000)
        : const Color(0x3D000000),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (dialogCtx, _, _) => SafeArea(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
          child: _ConfirmationPlatter(
            title: title,
            message: message,
            actions: actions,
            cancelLabel: cancelLabel,
            onDismiss: () => Navigator.of(dialogCtx).maybePop(),
          ),
        ),
      ),
    ),
    transitionBuilder: (_, anim, _, child) => GlassMaterializeTransition(
      animation: CurvedAnimation(
        parent: anim,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      ),
      alignment: Alignment.bottomCenter,
      scaleFrom: 1.06,
      child: child,
    ),
  );
}

Future<void> _showMorphedConfirmationMenu({
  required BuildContext context,
  String? title,
  String? message,
  required Rect morphFromRect,
  required List<GlassConfirmationDialogAction> actions,
  required bool barrierDismissible,
}) async {
  final overlay = Overlay.of(context, rootOverlay: true);
  final overlayBox = overlay.context.findRenderObject() as RenderBox?;
  if (overlayBox == null || !overlayBox.hasSize) return;

  final completer = Completer<void>();
  var removed = false;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => _MorphedConfirmationOverlayHost(
      title: title,
      message: message,
      morphFromRect: morphFromRect,
      viewportSize: overlayBox.size,
      actions: actions,
      barrierDismissible: barrierDismissible,
      onRemoved: () {
        if (removed) return;
        removed = true;
        entry.remove();
        if (!completer.isCompleted) completer.complete();
      },
    ),
  );
  overlay.insert(entry);
  return completer.future;
}

class _MorphedConfirmationOverlayHost extends StatefulWidget {
  const _MorphedConfirmationOverlayHost({
    this.title,
    this.message,
    required this.morphFromRect,
    required this.viewportSize,
    required this.actions,
    required this.barrierDismissible,
    required this.onRemoved,
  });

  final String? title;
  final String? message;
  final Rect morphFromRect;
  final Size viewportSize;
  final List<GlassConfirmationDialogAction> actions;
  final bool barrierDismissible;
  final VoidCallback onRemoved;

  @override
  State<_MorphedConfirmationOverlayHost> createState() =>
      _MorphedConfirmationOverlayHostState();
}

class _MorphedConfirmationOverlayHostState
    extends State<_MorphedConfirmationOverlayHost>
    with SingleTickerProviderStateMixin {
  late final GlassMorphController _morph = GlassMorphController(vsync: this)
    ..recoilHalfTravelPx = LiquidMorphPhysics.menuRecoilHalfTravelPx;
  late final Rect _targetRect;
  bool _closing = false;
  bool _removedNotified = false;

  @override
  void initState() {
    super.initState();
    final headerH = (widget.title != null ? 28.0 : 0.0) +
        (widget.message != null ? 24.0 : 0.0) +
        ((widget.title != null || widget.message != null) ? 8.0 : 0.0);
    final estH = headerH + widget.actions.length * 44.0 + 18.0;
    _targetRect = resolveMorphTargetRect(
      triggerRect: widget.morphFromRect,
      viewportSize: widget.viewportSize,
      width: 224,
      height: estH,
      screenPadding: const EdgeInsets.all(14),
      autoAdjustToScreen: true,
    );
    _morph.addListener(_onTick);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _morph.setDisableAnimations(GlassTheme.reduceMotionOf(context));
      _morph.open();
    });
  }

  @override
  void dispose() {
    _morph.removeListener(_onTick);
    _morph.dispose();
    super.dispose();
  }

  void _notifyRemoved() {
    if (_removedNotified) return;
    _removedNotified = true;
    widget.onRemoved();
  }

  void _onTick() {
    if (_closing && !_morph.isShowing) {
      _notifyRemoved();
    }
  }

  void _dismiss([VoidCallback? action]) {
    if (_closing) return;
    _closing = true;
    _morph.setDisableAnimations(GlassTheme.reduceMotionOf(context));
    _morph.close();
    action?.call();
    if (!_morph.isShowing) {
      _notifyRemoved();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary =
        isDark ? const Color(0xFFF5F5F7) : const Color(0xFF14161B);
    final labelSecondary =
        isDark ? const Color(0xFFA6A6AE) : const Color(0xFF5A5D66);

    return GlassMorphOverlayFrame(
      morphController: _morph,
      triggerRect: widget.morphFromRect,
      targetRect: _targetRect,
      targetBorderRadius: 26,
      onDismiss: widget.barrierDismissible ? _dismiss : () {},
      showDismissBarrier: widget.barrierDismissible,
      morphFromZero: true,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.title != null || widget.message != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.title != null)
                      Text(
                        widget.title!,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: labelPrimary,
                        ),
                      ),
                    if (widget.message != null)
                      Text(
                        widget.message!,
                        style: TextStyle(fontSize: 12, color: labelSecondary),
                      ),
                  ],
                ),
              ),
            for (final action in widget.actions)
              _ConfirmationRow(
                action: action,
                isDark: isDark,
                onTap: () => _dismiss(action.onPressed),
              ),
          ],
        ),
      ),
    );
  }
}

class _ConfirmationPlatter extends StatelessWidget {
  const _ConfirmationPlatter({
    this.title,
    this.message,
    required this.actions,
    required this.cancelLabel,
    required this.onDismiss,
  });

  final String? title;
  final String? message;
  final List<GlassConfirmationDialogAction> actions;
  final String cancelLabel;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final theme = GlassTheme.of(context);
    final reduceTransparency = GlassTheme.reduceTransparencyOf(context);
    final spec = GlassPresets.resolve(
      brightness: brightness,
      profile: theme.profile,
      role: GlassSurfaceRole.dialog,
      reduceTransparency: reduceTransparency,
    );
    final labelPrimary =
        isDark ? const Color(0xFFF5F5F7) : const Color(0xFF14161B);
    final labelSecondary =
        isDark ? const Color(0xFFA6A6AE) : const Color(0xFF5A5D66);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): onDismiss,
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: LiquidGlass.withOwnLayer(
          shape: const LiquidRoundedSuperellipse(borderRadius: 34),
          settings: spec.settings,
          appearance: spec.appearance,
          shadows: spec.shadows,
          fake: reduceTransparency,
          clipBehavior: Clip.antiAlias,
          child: InheritedGlassSurfaceStyle(
            surfaceStyle: GlassSurfaceStyle.solid,
            child: Material(
              type: MaterialType.transparency,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (title != null || message != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
                        child: Column(
                          children: [
                            if (title != null)
                              Text(
                                title!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: labelPrimary,
                                ),
                              ),
                            if (message != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                message!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: labelSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    for (final action in actions)
                      _ConfirmationRow(
                        action: action,
                        isDark: isDark,
                        onTap: () {
                          onDismiss();
                          action.onPressed();
                        },
                      ),
                    const SizedBox(height: 8),
                    GlassButton(
                      label: cancelLabel,
                      height: 44,
                      width: double.infinity,
                      shape: const LiquidRoundedSuperellipse(borderRadius: 22),
                      surfaceStyle: GlassSurfaceStyle.solid,
                      onTap: onDismiss,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ConfirmationRow extends StatefulWidget {
  const _ConfirmationRow({
    required this.action,
    required this.isDark,
    required this.onTap,
  });

  final GlassConfirmationDialogAction action;
  final bool isDark;
  final VoidCallback onTap;

  @override
  State<_ConfirmationRow> createState() => _ConfirmationRowState();
}

class _ConfirmationRowState extends State<_ConfirmationRow> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final fg = widget.action.isDestructive
        ? const Color(0xFFFF453A)
        : (widget.isDark ? const Color(0xFFF5F5F7) : const Color(0xFF14161B));
    final bg = _pressed
        ? (widget.isDark ? const Color(0x28FFFFFF) : const Color(0x18000000))
        : (_hovered
            ? (widget.isDark ? const Color(0x18FFFFFF) : const Color(0x0E000000))
            : Colors.transparent);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          constraints: const BoxConstraints(minHeight: 42),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: ShapeDecoration(
            shape: const RoundedSuperellipseBorder(
              borderRadius: BorderRadius.all(Radius.circular(18)),
            ),
            color: bg,
          ),
          child: Row(
            children: [
              if (widget.action.icon != null) ...[
                IconTheme.merge(
                  data: IconThemeData(size: 17, color: fg),
                  child: widget.action.icon!,
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  widget.action.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
