import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';

import '../motion/liquid_morph_physics.dart';
import '../theme/glass_layer.dart';
import '../theme/glass_presets.dart';
import '../theme/glass_theme.dart';
import 'glass_morph_overlay.dart';

/// Descriptor for one action inside a [GlassContextMenu].
class GlassContextMenuAction {
  const GlassContextMenuAction({
    required this.child,
    this.icon,
    this.isDestructive = false,
    required this.onPressed,
  });

  /// Action label widget.
  final Widget child;

  /// Optional leading icon widget.
  final Widget? icon;

  /// Renders the action in destructive system red.
  final bool isDestructive;

  /// Callback executed after the context menu dismisses.
  final VoidCallback onPressed;
}

/// Long-press (and desktop secondary-click) context menu that lifts the item
/// preview over a soft blurred scrim and morphs a Liquid Glass action card
/// beside it.
class GlassContextMenu extends StatefulWidget {
  const GlassContextMenu({
    super.key,
    required this.child,
    required this.actions,
    this.menuWidth = 216,
    this.onOpen,
    this.onClose,
  });

  /// Target widget lifted on long-press or secondary tap.
  final Widget child;

  /// Actions shown in the floating glass card.
  final List<GlassContextMenuAction> actions;

  /// Width of the floating action card.
  final double menuWidth;

  /// Called when the context menu opens.
  final VoidCallback? onOpen;

  /// Called when the context menu closes.
  final VoidCallback? onClose;

  @override
  State<GlassContextMenu> createState() => _GlassContextMenuState();
}

class _GlassContextMenuState extends State<GlassContextMenu>
    with SingleTickerProviderStateMixin {
  final GlobalKey _anchorKey = GlobalKey();
  late final GlassMorphController _morph = GlassMorphController(vsync: this);

  OverlayEntry? _overlayEntry;
  bool _isOpen = false;
  Rect _anchorRect = Rect.zero;
  Rect _menuRect = Rect.zero;

  @override
  void initState() {
    super.initState();
    _morph.addListener(_onMorphTick);
  }

  @override
  void dispose() {
    _removeOverlay();
    _morph.removeListener(_onMorphTick);
    _morph.dispose();
    super.dispose();
  }

  void _onMorphTick() {
    if (_morph.isClosing && !_morph.isShowing && _overlayEntry != null) {
      _removeOverlay();
      if (mounted) setState(() {});
    }
  }

  void _open({Offset? pointerGlobal}) {
    if (widget.actions.isEmpty) return;
    final box = _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayBox = overlay.context.findRenderObject() as RenderBox?;
    if (overlayBox == null || !overlayBox.hasSize) return;

    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlayBox);
    _anchorRect = topLeft & box.size;

    final screenPadding = MediaQuery.paddingOf(context) + const EdgeInsets.all(14);
    final estHeight = widget.actions.length * 44.0 + 16.0;
    final anchorForMenu = pointerGlobal != null
        ? Rect.fromCenter(center: pointerGlobal, width: 8, height: 8)
        : _anchorRect;

    _menuRect = resolveMorphTargetRect(
      triggerRect: anchorForMenu,
      viewportSize: overlayBox.size,
      width: widget.menuWidth,
      height: estHeight,
      screenPadding: screenPadding,
      autoAdjustToScreen: true,
      gap: 10.0,
    );

    HapticFeedback.mediumImpact();
    _morph.setDisableAnimations(GlassTheme.reduceMotionOf(context));
    _isOpen = true;
    _removeOverlay();
    _overlayEntry = OverlayEntry(builder: _buildOverlay);
    overlay.insert(_overlayEntry!);
    _morph.open();
    widget.onOpen?.call();
    if (mounted) setState(() {});
  }

  void _close([VoidCallback? after]) {
    if (!_isOpen && _overlayEntry == null) return;
    _isOpen = false;
    _morph.setDisableAnimations(GlassTheme.reduceMotionOf(context));
    _morph.close();
    if (!_morph.isShowing) {
      _removeOverlay();
    }
    widget.onClose?.call();
    after?.call();
    if (mounted) setState(() {});
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  Widget _buildOverlay(BuildContext overlayContext) {
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final spec = GlassPresets.resolve(
      brightness: brightness,
      profile: GlassTheme.of(context).profile,
      role: GlassSurfaceRole.popover,
      reduceTransparency: GlassTheme.reduceTransparencyOf(context),
    );

    final finalDx = _menuRect.center.dx - _anchorRect.center.dx;
    final finalDy = _menuRect.center.dy - _anchorRect.center.dy;
    final scaleDelta = LiquidMorphPhysics.computeScaleDelta(
      sourceSize: _anchorRect.size,
      targetSize: _menuRect.size,
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _close,
      },
      child: Focus(
        autofocus: true,
        child: AnimatedBuilder(
          animation: _morph,
          builder: (context, _) {
            final t = _morph.value.clamp(0.0, 1.0);
            final state = _morph.computeState(
              finalDx: finalDx,
              finalDy: finalDy,
              scaleDelta: scaleDelta,
            );
            final scrimSigma = 6.0 * t;
            final scrimColor = (isDark
                    ? const Color(0x52000000)
                    : const Color(0x28000000))
                .withValues(alpha: (isDark ? 0.32 : 0.16) * t);
            final previewScale = ui.lerpDouble(1.0, 1.03, t)!;

            final cardLeft =
                ui.lerpDouble(_anchorRect.center.dx - _menuRect.width / 2, _menuRect.left, state.pathT.clamp(0.0, 1.1))!;
            final cardTop =
                ui.lerpDouble(_anchorRect.center.dy - _menuRect.height / 2, _menuRect.top, state.pathT.clamp(0.0, 1.1))!;
            final cardScale = ui.lerpDouble(0.76, 1.0, state.sizeT.clamp(0.0, 1.04))!;

            return Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _close,
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(
                        sigmaX: math.max(0.001, scrimSigma),
                        sigmaY: math.max(0.001, scrimSigma),
                      ),
                      child: ColoredBox(color: scrimColor),
                    ),
                  ),
                ),
                Positioned(
                  left: _anchorRect.left,
                  top: _anchorRect.top,
                  width: _anchorRect.width,
                  height: _anchorRect.height,
                  child: IgnorePointer(
                    child: Transform.scale(
                      scale: previewScale,
                      child: Material(
                        type: MaterialType.transparency,
                        child: widget.child,
                      ),
                    ),
                  ),
                ),
                if (state.isPlatterActive)
                  Positioned(
                    left: cardLeft,
                    top: cardTop,
                    width: _menuRect.width,
                    child: Transform.scale(
                      scale: cardScale,
                      alignment: Alignment.topLeft,
                      child: GlassLayer(
                        role: GlassSurfaceRole.popover,
                        child: LiquidGlassVisibility(
                          visibility: state.platterOpacity.clamp(0.0, 1.0),
                          child: LiquidGlass(
                            shape: const LiquidRoundedSuperellipse(
                              borderRadius: 24,
                            ),
                            appearance: spec.appearance,
                            shadows: spec.shadows,
                            child: InheritedGlassSurfaceStyle(
                              surfaceStyle: GlassSurfaceStyle.solid,
                              child: Material(
                                type: MaterialType.transparency,
                                child: Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      for (final action in widget.actions)
                                        _ContextActionRow(
                                          action: action,
                                          isDark: isDark,
                                          onTap: () => _close(action.onPressed),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: _anchorKey,
      behavior: HitTestBehavior.opaque,
      onLongPress: _open,
      onSecondaryTapUp: (d) => _open(pointerGlobal: d.globalPosition),
      child: widget.child,
    );
  }
}

class _ContextActionRow extends StatefulWidget {
  const _ContextActionRow({
    required this.action,
    required this.isDark,
    required this.onTap,
  });

  final GlassContextMenuAction action;
  final bool isDark;
  final VoidCallback onTap;

  @override
  State<_ContextActionRow> createState() => _ContextActionRowState();
}

class _ContextActionRowState extends State<_ContextActionRow> {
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
              borderRadius: BorderRadius.all(Radius.circular(16)),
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
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.15,
                    color: fg,
                  ),
                  child: widget.action.child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
