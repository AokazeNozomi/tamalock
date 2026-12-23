import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';

import '../surfaces/glass_container.dart';
import '../theme/glass_presets.dart';
import '../theme/glass_theme.dart';

/// Visual prominence style for [GlassButton].
enum GlassButtonStyle {
  /// Standard achromatic translucent glass capsule.
  filled,

  /// Tinted primary action button (selectively sapphire or custom tint).
  prominent,

  /// Borderless lightweight pressable button with subtle glow on touch.
  plain,
}

/// Tactile Liquid Glass button powered by [LiquidStretch] and [GlassGlow].
class GlassButton extends StatefulWidget {
  const GlassButton({
    super.key,
    this.label,
    this.child,
    this.icon,
    required this.onTap,
    this.style = GlassButtonStyle.filled,
    this.height = 44,
    this.width,
    this.shape = const LiquidRoundedSuperellipse(borderRadius: 22),
    this.padding,
    this.tintColor,
    this.color,
    this.enabled = true,
    this.surfaceStyle,
    this.useOwnLayer = false,
    this.grouped = false,
    this.stretch = 0.25,
    this.interactionScale = 1.04,
    this.enableGlow = true,
    this.semanticLabel,
  });

  /// Custom-content constructor matching Tamalock's capsule CTA and pill
  /// trigger call sites.
  const GlassButton.custom({
    super.key,
    required Widget this.child,
    required this.onTap,
    this.style = GlassButtonStyle.filled,
    this.height = 44,
    this.width,
    this.shape = const LiquidRoundedSuperellipse(borderRadius: 22),
    this.padding,
    this.tintColor,
    this.color,
    this.enabled = true,
    this.surfaceStyle,
    this.useOwnLayer = false,
    this.grouped = false,
    this.stretch = 0.25,
    this.interactionScale = 1.04,
    this.enableGlow = true,
    this.semanticLabel,
  }) : label = null,
       icon = null;

  /// Optional text label when [child] is omitted.
  final String? label;

  /// Optional custom child widget.
  final Widget? child;

  /// Optional leading icon when using the default label layout.
  final Widget? icon;

  /// Tap callback. Disabled when `null` or [enabled] is `false`.
  final VoidCallback? onTap;

  /// Visual style variant.
  final GlassButtonStyle style;

  /// Button height in logical pixels.
  final double? height;

  /// Optional explicit button width in logical pixels.
  final double? width;

  /// Continuous capsule/squircle/oval shape.
  final LiquidShape shape;

  /// Optional content padding.
  final EdgeInsetsGeometry? padding;

  /// Optional glass tint override.
  final Color? tintColor;

  /// Optional fallback color alias used when [tintColor] is omitted on
  /// [GlassButtonStyle.prominent].
  final Color? color;

  /// Whether the button accepts taps and interactive stretch/glow feedback.
  final bool enabled;

  /// Overrides [InheritedGlassSurfaceStyle.of].
  final GlassSurfaceStyle? surfaceStyle;

  /// Forces the button onto its own [LiquidGlassLayer].
  final bool useOwnLayer;

  /// Joins an ancestor [LiquidGlassBlendGroup].
  final bool grouped;

  /// Elastic drag-stretch factor passed to [LiquidStretch].
  final double stretch;

  /// Press scale factor passed to [LiquidStretch].
  final double interactionScale;

  /// Enables finger-tracking specular [GlassGlow] inside the glass surface.
  final bool enableGlow;

  /// Optional accessibility label.
  final String? semanticLabel;

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton> {
  bool _pressed = false;

  bool get _interactive => widget.enabled && widget.onTap != null;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final theme = GlassTheme.of(context);
    final reduceMotion = GlassTheme.reduceMotionOf(context);
    final effectiveSurfaceStyle =
        widget.surfaceStyle ?? InheritedGlassSurfaceStyle.of(context);

    final effectiveTint = switch (widget.style) {
      GlassButtonStyle.prominent =>
        widget.tintColor ?? widget.color ?? theme.accentColor,
      GlassButtonStyle.filled => widget.tintColor,
      GlassButtonStyle.plain => null,
    };

    final fg = widget.style == GlassButtonStyle.prominent
        ? Colors.white
        : (isDark ? Colors.white : const Color(0xFF111318));

    Widget inner = widget.child ??
        Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (widget.icon != null) ...[
              IconTheme.merge(
                data: IconThemeData(color: fg, size: 17),
                child: widget.icon!,
              ),
              if (widget.label != null) const SizedBox(width: 7),
            ],
            if (widget.label != null)
              Flexible(
                child: Text(
                  widget.label!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    color: fg,
                  ),
                ),
              ),
          ],
        );

    if (widget.padding != null) {
      inner = Padding(padding: widget.padding!, child: inner);
    } else if (widget.child == null) {
      inner = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: inner,
      );
    }

    if (!widget.enabled) {
      inner = DefaultTextStyle.merge(
        style: TextStyle(color: fg.withValues(alpha: 0.42)),
        child: IconTheme.merge(
          data: IconThemeData(color: fg.withValues(alpha: 0.42)),
          child: inner,
        ),
      );
    }

    final centeredInner = Center(widthFactor: 1.0, child: inner);

    final interactiveContent = widget.enableGlow && _interactive
        ? GlassGlow(
            glowColor: widget.style == GlassButtonStyle.prominent
                ? const Color(0x38FFFFFF)
                : (isDark ? const Color(0x2BFFFFFF) : const Color(0x30FFFFFF)),
            child: centeredInner,
          )
        : centeredInner;

    Widget body;
    if (widget.style == GlassButtonStyle.plain) {
      body = AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        height: widget.height,
        width: widget.width,
        decoration: ShapeDecoration(
          shape: widget.shape,
          color: _pressed && _interactive
              ? (isDark ? const Color(0x1CFFFFFF) : const Color(0x12000000))
              : Colors.transparent,
        ),
        child: interactiveContent,
      );
    } else {
      body = GlassContainer(
        height: widget.height,
        width: widget.width,
        shape: widget.shape,
        role: GlassSurfaceRole.chrome,
        tintColor: effectiveTint,
        surfaceStyle: effectiveSurfaceStyle,
        useOwnLayer: widget.useOwnLayer,
        grouped: widget.grouped,
        prominentSheen: widget.style == GlassButtonStyle.prominent,
        child: interactiveContent,
      );
    }

    body = Semantics(
      button: true,
      enabled: _interactive,
      label: widget.semanticLabel ?? widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _interactive ? widget.onTap : null,
        onTapDown: _interactive ? (_) => setState(() => _pressed = true) : null,
        onTapUp: _interactive ? (_) => setState(() => _pressed = false) : null,
        onTapCancel:
            _interactive ? () => setState(() => _pressed = false) : null,
        child: body,
      ),
    );

    if (_interactive && !reduceMotion) {
      body = LiquidStretch(
        interactionScale: widget.interactionScale,
        stretch: widget.stretch,
        child: body,
      );
    }

    return body;
  }
}

/// Circular or squircle floating Liquid Glass icon button.
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.size = 44,
    this.semanticLabel,
    this.tooltip,
    this.shape = const LiquidOval(),
    this.surfaceStyle,
    this.useOwnLayer = false,
    this.grouped = false,
    this.tintColor,
    this.enabled = true,
    this.interactionScale = 1.05,
    this.stretch = 0.25,
    this.enableGlow = true,
  });

  /// Icon glyph rendered centered inside the button.
  final Widget icon;

  /// Tap callback.
  final VoidCallback? onPressed;

  /// Width and height in logical pixels (defaults to `44pt`).
  final double size;

  /// Accessibility label for screen readers.
  final String? semanticLabel;

  /// Optional hover/long-press tooltip.
  final String? tooltip;

  /// Button silhouette shape.
  final LiquidShape shape;

  /// Overrides [InheritedGlassSurfaceStyle.of].
  final GlassSurfaceStyle? surfaceStyle;

  /// Forces the button onto its own [LiquidGlassLayer].
  final bool useOwnLayer;

  /// Joins an ancestor [LiquidGlassBlendGroup].
  final bool grouped;

  /// Optional tint override.
  final Color? tintColor;

  /// Whether taps and tactile animations are active.
  final bool enabled;

  /// Press scale factor for [LiquidStretch].
  final double interactionScale;

  /// Drag-stretch factor for [LiquidStretch].
  final double stretch;

  /// Enables finger-tracking specular [GlassGlow].
  final bool enableGlow;

  @override
  Widget build(BuildContext context) {
    Widget button = GlassButton.custom(
      height: size,
      width: size,
      shape: shape,
      padding: EdgeInsets.zero,
      onTap: onPressed,
      enabled: enabled,
      tintColor: tintColor,
      surfaceStyle: surfaceStyle,
      useOwnLayer: useOwnLayer,
      grouped: grouped,
      interactionScale: interactionScale,
      stretch: stretch,
      enableGlow: enableGlow,
      semanticLabel: semanticLabel ?? tooltip,
      child: Center(child: icon),
    );

    if (tooltip != null && tooltip!.isNotEmpty) {
      button = Tooltip(message: tooltip!, child: button);
    }
    return button;
  }
}

/// Item descriptor for [GlassButtonGroup].
@immutable
class GlassButtonGroupItem {
  const GlassButtonGroupItem({
    required this.icon,
    this.label,
    required this.onPressed,
    this.isSelected = false,
    this.tintColor,
    this.enabled = true,
  });

  /// Icon glyph displayed inside the shared capsule group.
  final Widget icon;

  /// Optional accessibility label / tooltip for the item.
  final String? label;

  /// Tap callback.
  final VoidCallback? onPressed;

  /// Highlights the item with a subtle frosted selection capsule.
  final bool isSelected;

  /// Optional per-item selection fill color override.
  final Color? tintColor;

  /// Whether the item accepts taps.
  final bool enabled;
}

/// Shared single-surface Liquid Glass capsule grouping multiple related
/// controls without stacking glass on glass.
class GlassButtonGroup extends StatelessWidget {
  const GlassButtonGroup({
    super.key,
    required this.items,
    this.borderRadius = 22,
    this.iconSize = 18,
    this.itemPadding,
    this.height = 44,
    this.useOwnLayer = false,
    this.grouped = false,
    this.surfaceStyle,
    this.spacing = 0.0,
    this.enableGlow = true,
    this.interactionScale = 1.02,
    this.stretch = 0.20,
  });

  /// Convenience constructor matching Tamalock's compact icon-action capsules.
  const GlassButtonGroup.icons({
    super.key,
    required this.items,
    this.borderRadius = 22,
    this.iconSize = 18,
    this.itemPadding,
    this.height = 44,
    this.useOwnLayer = false,
    this.grouped = false,
    this.surfaceStyle,
    this.spacing = 0.0,
    this.enableGlow = true,
    this.interactionScale = 1.02,
    this.stretch = 0.20,
  });

  /// Items rendered inside the shared glass capsule.
  final List<GlassButtonGroupItem> items;

  /// Outer continuous superellipse corner radius.
  final double borderRadius;

  /// Default icon size merged into item icons.
  final double iconSize;

  /// Padding around each item's icon.
  final EdgeInsetsGeometry? itemPadding;

  /// Group height in logical pixels.
  final double height;

  /// Forces the shared platter onto its own [LiquidGlassLayer].
  final bool useOwnLayer;

  /// Joins an ancestor [LiquidGlassBlendGroup].
  final bool grouped;

  /// Overrides [InheritedGlassSurfaceStyle.of].
  final GlassSurfaceStyle? surfaceStyle;

  /// Horizontal spacing between adjacent items.
  final double spacing;

  /// Enables shared finger-tracking [GlassGlow] across the capsule.
  final bool enableGlow;

  /// Press scale factor for [LiquidStretch].
  final double interactionScale;

  /// Drag-stretch factor for [LiquidStretch].
  final double stretch;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = GlassTheme.reduceMotionOf(context);
    final pad = itemPadding ??
        const EdgeInsets.symmetric(horizontal: 12, vertical: 10);
    final innerRadius = (borderRadius - 4).clamp(4.0, borderRadius);

    final rowChildren = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      if (i > 0 && spacing > 0) {
        rowChildren.add(SizedBox(width: spacing));
      }
      rowChildren.add(
        _GroupItemButton(
          item: items[i],
          iconSize: iconSize,
          padding: pad,
          innerRadius: innerRadius,
          isDark: isDark,
        ),
      );
    }

    Widget content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: rowChildren,
      ),
    );

    if (enableGlow) {
      content = GlassGlow(
        glowColor:
            isDark ? const Color(0x28FFFFFF) : const Color(0x2EFFFFFF),
        child: content,
      );
    }

    Widget capsule = GlassContainer(
      height: height,
      shape: LiquidRoundedSuperellipse(borderRadius: borderRadius),
      role: GlassSurfaceRole.chrome,
      useOwnLayer: useOwnLayer,
      grouped: grouped,
      surfaceStyle: surfaceStyle,
      child: content,
    );

    if (!reduceMotion && items.any((item) => item.enabled && item.onPressed != null)) {
      capsule = LiquidStretch(
        interactionScale: interactionScale,
        stretch: stretch,
        child: capsule,
      );
    }

    return capsule;
  }
}

class _GroupItemButton extends StatefulWidget {
  const _GroupItemButton({
    required this.item,
    required this.iconSize,
    required this.padding,
    required this.innerRadius,
    required this.isDark,
  });

  final GlassButtonGroupItem item;
  final double iconSize;
  final EdgeInsetsGeometry padding;
  final double innerRadius;
  final bool isDark;

  @override
  State<_GroupItemButton> createState() => _GroupItemButtonState();
}

class _GroupItemButtonState extends State<_GroupItemButton> {
  bool _pressed = false;

  bool get _interactive => widget.item.enabled && widget.item.onPressed != null;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final selectedFill = item.tintColor ??
        (widget.isDark ? const Color(0x28FFFFFF) : const Color(0x1E000000));
    final pressedFill =
        widget.isDark ? const Color(0x1EFFFFFF) : const Color(0x14000000);
    final bg = item.isSelected
        ? selectedFill
        : (_pressed && _interactive ? pressedFill : Colors.transparent);

    Widget child = AnimatedContainer(
      duration: const Duration(milliseconds: 110),
      decoration: ShapeDecoration(
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.all(Radius.circular(widget.innerRadius)),
        ),
        color: bg,
      ),
      padding: widget.padding,
      child: Center(
        widthFactor: 1.0,
        child: IconTheme.merge(
          data: IconThemeData(size: widget.iconSize),
          child: Opacity(
            opacity: item.enabled ? 1.0 : 0.42,
            child: item.icon,
          ),
        ),
      ),
    );

    child = Semantics(
      button: true,
      enabled: _interactive,
      selected: item.isSelected,
      label: item.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _interactive ? item.onPressed : null,
        onTapDown: _interactive ? (_) => setState(() => _pressed = true) : null,
        onTapUp: _interactive ? (_) => setState(() => _pressed = false) : null,
        onTapCancel:
            _interactive ? () => setState(() => _pressed = false) : null,
        child: child,
      ),
    );

    if (item.label != null && item.label!.isNotEmpty) {
      child = Tooltip(message: item.label!, child: child);
    }

    return child;
  }
}
