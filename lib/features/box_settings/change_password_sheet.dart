import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/i18n/strings.g.dart';
import '../../app/theme.dart';
import '../vault/box_modal_lockout.dart';

/// Unified `38pt` concentric Liquid Glass Change Password modal (`52pt` solid
/// Current / New / Confirm capsules + translucent sapphire primary CTA).
Future<bool?> showChangePasswordSheet({
  required BuildContext context,
  required String boxId,
  required Future<String?> Function({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  })
  onSubmit,
}) {
  return showBoxScopedModal<bool>(
    context: context,
    boxIds: {boxId},
    builder: (ctx) => _ChangePasswordForm(onSubmit: onSubmit),
  );
}

class _ChangePasswordForm extends StatefulWidget {
  const _ChangePasswordForm({required this.onSubmit});

  final Future<String?> Function({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  })
  onSubmit;

  @override
  State<_ChangePasswordForm> createState() => _ChangePasswordFormState();
}

class _ChangePasswordFormState extends State<_ChangePasswordForm> {
  final _currentCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _submitting = false;
  String? _error;

  static const _capsuleShape = LiquidRoundedSuperellipse(borderRadius: 26);

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final err = await widget.onSubmit(
      currentPassword: _currentCtrl.text,
      newPassword: _newCtrl.text,
      confirmPassword: _confirmCtrl.text,
    );
    if (!mounted) return;
    if (err == null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _submitting = false;
        _error = err;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.t;
    final labelPrimary = GlassTheme.colorsOf(context).labelPrimary;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr.boxSettings.changePassword,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
            color: labelPrimary,
          ),
        ),
        const SizedBox(height: 16),
        AutofillGroup(
          child: Column(
            children: [
              GlassPasswordField(
                controller: _currentCtrl,
                placeholder: tr.boxSettings.currentPassword,
                enabled: !_submitting,
                shape: _capsuleShape,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 14,
                ),
                autofillHints: const [AutofillHints.password],
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 10),
              GlassPasswordField(
                controller: _newCtrl,
                placeholder: tr.boxSettings.newPassword,
                enabled: !_submitting,
                shape: _capsuleShape,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 14,
                ),
                autofillHints: const [AutofillHints.newPassword],
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 10),
              GlassPasswordField(
                controller: _confirmCtrl,
                placeholder: tr.boxSettings.confirmPassword,
                enabled: !_submitting,
                shape: _capsuleShape,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 14,
                ),
                autofillHints: const [AutofillHints.newPassword],
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
              ),
            ],
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppTheme.destructive,
            ),
          ),
        ],
        const SizedBox(height: 16),
        GlassButton.custom(
          height: 50,
          width: double.infinity,
          shape: _capsuleShape,
          style: GlassButtonStyle.prominent,
          tintColor: AppTheme.accentBlue,
          enabled: !_submitting,
          onTap: _submit,
          child: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(
                  tr.boxSettings.updatePassword,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
        ),
      ],
    );
  }
}
