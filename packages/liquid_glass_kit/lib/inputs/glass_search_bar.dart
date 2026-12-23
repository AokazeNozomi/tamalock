import 'package:flutter/services.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';

import '../controls/glass_button.dart';
import '../surfaces/glass_container.dart';
import '../theme/glass_presets.dart';
import '../theme/glass_theme.dart';

/// `44pt` Liquid Glass search capsule with animated clear glyph and sliding
/// Cancel button.
class GlassSearchBar extends StatefulWidget {
  const GlassSearchBar({
    super.key,
    this.controller,
    this.focusNode,
    this.placeholder = 'Search',
    this.autofocus = false,
    this.showsCancelButton = false,
    this.cancelButtonAlwaysVisible = false,
    this.cancelAsIcon = false,
    this.height = 44,
    this.onChanged,
    this.onSubmitted,
    this.onCancel,
    this.surfaceStyle,
    this.useOwnLayer = false,
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String placeholder;
  final bool autofocus;
  final bool showsCancelButton;
  final bool cancelButtonAlwaysVisible;
  final bool cancelAsIcon;
  final double height;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onCancel;
  final GlassSurfaceStyle? surfaceStyle;
  final bool useOwnLayer;

  @override
  State<GlassSearchBar> createState() => _GlassSearchBarState();
}

class _GlassSearchBarState extends State<GlassSearchBar> {
  TextEditingController? _internalController;
  FocusNode? _internalFocusNode;
  bool _hasFocus = false;
  bool _hasText = false;

  TextEditingController get _controller =>
      widget.controller ?? (_internalController ??= TextEditingController());
  FocusNode get _focusNode =>
      widget.focusNode ?? (_internalFocusNode ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _hasText = _controller.text.isNotEmpty;
    _hasFocus = _focusNode.hasFocus;
    _controller.addListener(_onTextChanged);
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(GlassSearchBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.removeListener(_onTextChanged);
      _controller.addListener(_onTextChanged);
      _hasText = _controller.text.isNotEmpty;
    }
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode?.removeListener(_onFocusChanged);
      _focusNode.addListener(_onFocusChanged);
      _hasFocus = _focusNode.hasFocus;
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _focusNode.removeListener(_onFocusChanged);
    _internalController?.dispose();
    _internalFocusNode?.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    final next = _controller.text.isNotEmpty;
    if (next != _hasText) setState(() => _hasText = next);
  }

  void _onFocusChanged() {
    final next = _focusNode.hasFocus;
    if (next != _hasFocus) setState(() => _hasFocus = next);
  }

  void _handleClear() {
    _controller.clear();
    widget.onChanged?.call('');
    _focusNode.requestFocus();
  }

  void _handleCancel() {
    _controller.clear();
    _focusNode.unfocus();
    widget.onChanged?.call('');
    widget.onCancel?.call();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF14161B);
    final secondary =
        isDark ? const Color(0xFF9E9EA6) : const Color(0xFF6B6E75);
    final showCancel =
        widget.cancelButtonAlwaysVisible || (widget.showsCancelButton && _hasFocus);

    final hasCancelAction = widget.onCancel != null ||
        widget.showsCancelButton ||
        widget.cancelButtonAlwaysVisible;
    Widget textField = TextField(
      controller: _controller,
      focusNode: _focusNode,
      autofocus: widget.autofocus,
      textInputAction: TextInputAction.search,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      style: TextStyle(
        fontSize: 15,
        letterSpacing: -0.15,
        color: fg,
      ),
      cursorColor: GlassTheme.of(context).accentColor,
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
        hintText: widget.placeholder,
        hintStyle: TextStyle(
          fontSize: 15,
          color: secondary,
        ),
      ),
    );
    if (hasCancelAction) {
      textField = CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): _handleCancel,
        },
        child: textField,
      );
    }

    final capsule = GlassContainer(
      height: widget.height,
      shape: LiquidRoundedSuperellipse(borderRadius: widget.height / 2),
      role: GlassSurfaceRole.chrome,
      surfaceStyle: widget.surfaceStyle,
      useOwnLayer: widget.useOwnLayer,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 19, color: secondary),
          const SizedBox(width: 8),
          Expanded(
            child: Material(
              type: MaterialType.transparency,
              child: textField,
            ),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 140),
            child: _hasText
                ? Semantics(
                    button: true,
                    label: 'Clear search',
                    child: GestureDetector(
                      key: const ValueKey('clear'),
                      behavior: HitTestBehavior.opaque,
                      onTap: _handleClear,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Icon(
                          Icons.cancel_rounded,
                          size: 18,
                          color: secondary,
                        ),
                      ),
                    ),
                  )
                : const SizedBox.shrink(key: ValueKey('empty')),
          ),
        ],
      ),
    );

    return Row(
      children: [
        Expanded(child: capsule),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.centerLeft,
          child: showCancel
              ? Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: widget.cancelAsIcon
                      ? GlassIconButton(
                          size: widget.height,
                          semanticLabel: 'Close search',
                          icon: Icon(Icons.close_rounded, size: 18, color: fg),
                          surfaceStyle: widget.surfaceStyle,
                          useOwnLayer: widget.useOwnLayer,
                          onPressed: _handleCancel,
                        )
                      : GlassButton(
                          label: 'Cancel',
                          height: widget.height,
                          shape: LiquidRoundedSuperellipse(
                            borderRadius: widget.height / 2,
                          ),
                          surfaceStyle: widget.surfaceStyle,
                          useOwnLayer: widget.useOwnLayer,
                          onTap: _handleCancel,
                        ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}
