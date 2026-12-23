import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/adaptive_glass_colors.dart';

/// Shows a native iOS 26/27 `GlassDialog` confirmation/alert platter.
Future<bool?> showGlassConfirmDialog({
  required BuildContext context,
  required String title,
  String? message,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
  bool destructive = false,
}) {
  final colors = AdaptiveGlassColors.of(context);
  return GlassDialog.show<bool>(
    context: context,
    title: title,
    message: message,
    barrierDismissible: true,
    actions: [
      GlassDialogAction(
        label: cancelLabel,
        onPressed: () => Navigator.of(context).pop(false),
      ),
      GlassDialogAction(
        label: confirmLabel,
        isPrimary: !destructive,
        isDestructive: destructive,
        tintColor: destructive ? null : colors.accent,
        onPressed: () => Navigator.of(context).pop(true),
      ),
    ],
  );
}

/// Shows a native iOS 26/27 `GlassDialog` single-field text prompt using a
/// shader-free solid [GlassTextField] well inside the dialog platter.
Future<String?> showGlassTextPromptDialog({
  required BuildContext context,
  required String title,
  String? message,
  String placeholder = '',
  String initialValue = '',
  String confirmLabel = 'Save',
  String cancelLabel = 'Cancel',
}) {
  final colors = AdaptiveGlassColors.of(context);
  var currentText = initialValue;
  return GlassDialog.show<String>(
    context: context,
    title: title,
    message: message,
    barrierDismissible: true,
    content: _GlassTextPromptField(
      initialValue: initialValue,
      placeholder: placeholder,
      onChanged: (v) => currentText = v,
    ),
    actions: [
      GlassDialogAction(
        label: cancelLabel,
        onPressed: () => Navigator.of(context).pop(null),
      ),
      GlassDialogAction(
        label: confirmLabel,
        isPrimary: true,
        tintColor: colors.accent,
        onPressed: () => Navigator.of(context).pop(currentText),
      ),
    ],
  );
}

class _GlassTextPromptField extends StatefulWidget {
  const _GlassTextPromptField({
    required this.initialValue,
    required this.placeholder,
    required this.onChanged,
  });

  final String initialValue;
  final String placeholder;
  final ValueChanged<String> onChanged;

  @override
  State<_GlassTextPromptField> createState() => _GlassTextPromptFieldState();
}

class _GlassTextPromptFieldState extends State<_GlassTextPromptField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: GlassTextField(
        controller: _controller,
        placeholder: widget.placeholder,
        autofocus: true,
        surfaceStyle: GlassSurfaceStyle.solid,
        shape: const LiquidRoundedSuperellipse(borderRadius: 14),
        textInputAction: TextInputAction.done,
        onChanged: widget.onChanged,
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
    );
  }
}
