import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';

import '../surfaces/glass_container.dart';
import '../theme/glass_presets.dart';
import '../theme/glass_theme.dart';

/// Text input styled as a recessed shader-free capsule inside solid surfaces
/// (sheets, dialogs, settings cards) and optical glass when explicitly `glass`.
class GlassTextField extends StatelessWidget {
  const GlassTextField({
    super.key,
    this.controller,
    this.focusNode,
    this.placeholder,
    this.obscureText = false,
    this.autofocus = false,
    this.enabled = true,
    this.height,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    this.shape = const LiquidRoundedSuperellipse(borderRadius: 24),
    this.surfaceStyle,
    this.prefixIcon,
    this.suffixIcon,
    this.onSuffixTap,
    this.autofillHints,
    this.keyboardType,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.maxLines = 1,
    this.useOwnLayer = false,
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? placeholder;
  final bool obscureText;
  final bool autofocus;
  final bool enabled;
  final double? height;
  final EdgeInsetsGeometry padding;
  final LiquidShape shape;
  final GlassSurfaceStyle? surfaceStyle;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final VoidCallback? onSuffixTap;
  final Iterable<String>? autofillHints;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final int maxLines;
  final bool useOwnLayer;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveStyle =
        surfaceStyle ?? InheritedGlassSurfaceStyle.of(context);
    final fg = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF14161B);
    final placeholderColor =
        isDark ? const Color(0xFF8E8E96) : const Color(0xFF7A7E86);

    Widget? trailing = suffixIcon;
    if (trailing != null && onSuffixTap != null) {
      trailing = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onSuffixTap : null,
        child: trailing,
      );
    }

    final fieldRow = Row(
      children: [
        if (prefixIcon != null) ...[
          IconTheme.merge(
            data: IconThemeData(size: 18, color: placeholderColor),
            child: prefixIcon!,
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Material(
            type: MaterialType.transparency,
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              obscureText: obscureText,
              autofocus: autofocus,
              enabled: enabled,
              maxLines: maxLines,
              autofillHints: autofillHints,
              keyboardType: keyboardType,
              textInputAction: textInputAction,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              cursorColor: GlassTheme.of(context).accentColor,
              style: TextStyle(
                fontSize: 15.5,
                letterSpacing: -0.15,
                color: enabled ? fg : fg.withValues(alpha: 0.45),
              ),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                fillColor: Colors.transparent,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                hintText: placeholder,
                hintStyle: TextStyle(
                  fontSize: 15.5,
                  color: placeholderColor,
                ),
              ),
            ),
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          trailing,
        ],
      ],
    );

    final resolvedPadding = padding.resolve(Directionality.of(context));
    final effectivePadding = height != null
        ? EdgeInsets.only(
            left: resolvedPadding.left,
            right: resolvedPadding.right,
          )
        : padding;

    if (effectiveStyle == GlassSurfaceStyle.solid) {
      final fillColor =
          isDark ? const Color(0x16FFFFFF) : const Color(0x0D000000);
      final borderColor =
          isDark ? const Color(0x1AFFFFFF) : const Color(0x12000000);
      return Container(
        height: height,
        padding: effectivePadding,
        alignment: height != null ? Alignment.center : null,
        decoration: ShapeDecoration(
          shape: shape.copyWith(
            side: BorderSide(color: borderColor, width: 0.5),
          ),
          color: fillColor,
        ),
        child: fieldRow,
      );
    }

    return GlassContainer(
      height: height,
      padding: effectivePadding,
      alignment: height != null ? Alignment.center : null,
      shape: shape,
      role: GlassSurfaceRole.chrome,
      surfaceStyle: GlassSurfaceStyle.glass,
      useOwnLayer: useOwnLayer,
      child: fieldRow,
    );
  }
}

/// Password input wrapping [GlassTextField] with a built-in visibility toggle.
class GlassPasswordField extends StatefulWidget {
  const GlassPasswordField({
    super.key,
    this.controller,
    this.focusNode,
    this.placeholder = 'Password',
    this.autofocus = false,
    this.enabled = true,
    this.height,
    this.padding,
    this.shape = const LiquidRoundedSuperellipse(borderRadius: 24),
    this.surfaceStyle,
    this.autofillHints = const [AutofillHints.password],
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.useOwnLayer = false,
    this.extraTrailing,
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? placeholder;
  final bool autofocus;
  final bool enabled;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final LiquidShape shape;
  final GlassSurfaceStyle? surfaceStyle;
  final Iterable<String>? autofillHints;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool useOwnLayer;

  /// Optional trailing control (e.g. a `38×38` circular biometric unlock
  /// button) placed concentrically beside the password visibility toggle.
  final Widget? extraTrailing;

  @override
  State<GlassPasswordField> createState() => _GlassPasswordFieldState();
}

class _GlassPasswordFieldState extends State<GlassPasswordField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final iconColor =
        isDark ? const Color(0xFFA0A0A8) : const Color(0xFF6A6E75);

    final eyeToggle = Semantics(
      button: true,
      label: _obscure ? 'Show password' : 'Hide password',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap:
            widget.enabled ? () => setState(() => _obscure = !_obscure) : null,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Center(
            child: Icon(
              _obscure
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              size: 19,
              color: iconColor,
            ),
          ),
        ),
      ),
    );

    final effectivePadding = widget.padding ??
        (widget.extraTrailing != null
            ? const EdgeInsets.fromLTRB(18, 0, 7, 0)
            : const EdgeInsets.symmetric(horizontal: 16, vertical: 12));

    final trailing = widget.extraTrailing != null
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              eyeToggle,
              const SizedBox(width: 4),
              widget.extraTrailing!,
            ],
          )
        : eyeToggle;

    return GlassTextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      placeholder: widget.placeholder,
      obscureText: _obscure,
      autofocus: widget.autofocus,
      enabled: widget.enabled,
      height: widget.height,
      padding: effectivePadding,
      shape: widget.shape,
      surfaceStyle: widget.surfaceStyle,
      autofillHints: widget.autofillHints,
      textInputAction: widget.textInputAction,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      useOwnLayer: widget.useOwnLayer,
      suffixIcon: trailing,
    );
  }
}

/// Clean display picker pill matching Tamalock's form sheets.
class GlassPicker extends StatelessWidget {
  const GlassPicker({
    super.key,
    required this.value,
    this.icon,
    this.semanticLabel,
    this.height = 48,
    this.shape = const LiquidRoundedSuperellipse(borderRadius: 24),
    this.surfaceStyle,
    this.onTap,
    this.trailing,
  });

  final String value;
  final Widget? icon;
  final String? semanticLabel;
  final double height;
  final LiquidShape shape;
  final GlassSurfaceStyle? surfaceStyle;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveStyle =
        surfaceStyle ?? InheritedGlassSurfaceStyle.of(context);
    final fg = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF14161B);
    final secondary =
        isDark ? const Color(0xFF9E9EA6) : const Color(0xFF6B6E75);

    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        children: [
          if (icon != null) ...[
            IconTheme.merge(
              data: IconThemeData(size: 17, color: fg),
              child: icon!,
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: fg,
              ),
            ),
          ),
          if (trailing != null)
            trailing!
          else if (onTap != null)
            Icon(Icons.unfold_more_rounded, size: 17, color: secondary),
        ],
      ),
    );

    Widget pill;
    if (effectiveStyle == GlassSurfaceStyle.solid) {
      final fillColor =
          isDark ? const Color(0x16FFFFFF) : const Color(0x10000000);
      final borderColor =
          isDark ? const Color(0x20FFFFFF) : const Color(0x14000000);
      pill = Container(
        height: height,
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          shape: shape.copyWith(
            side: BorderSide(color: borderColor, width: 0.6),
          ),
          color: fillColor,
        ),
        child: content,
      );
    } else {
      pill = GlassContainer(
        height: height,
        shape: shape,
        role: GlassSurfaceRole.chrome,
        surfaceStyle: GlassSurfaceStyle.glass,
        alignment: Alignment.center,
        child: content,
      );
    }

    return Semantics(
      button: onTap != null,
      label: semanticLabel ?? value,
      child: onTap != null
          ? GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: pill,
            )
          : pill,
    );
  }
}
