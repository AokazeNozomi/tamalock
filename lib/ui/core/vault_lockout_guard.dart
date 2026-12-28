import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/repositories/vault_repository.dart';

/// Declarative route guard that listens to [vaultRepository] and pops the
/// enclosing route once if [boxId] becomes locked (or deleted), replacing
/// imperative lockout polling across media viewers.
class VaultLockoutGuard extends StatefulWidget {
  const VaultLockoutGuard({
    super.key,
    required this.vaultRepository,
    required this.boxId,
    required this.child,
    this.onLocked,
    this.enabled = true,
  });

  final VaultRepository vaultRepository;
  final String boxId;
  final Widget child;
  final VoidCallback? onLocked;
  final bool enabled;

  @override
  State<VaultLockoutGuard> createState() => _VaultLockoutGuardState();
}

class _VaultLockoutGuardState extends State<VaultLockoutGuard> {
  bool _popped = false;

  @override
  void initState() {
    super.initState();
    if (widget.enabled) {
      widget.vaultRepository.addListener(_checkLockout);
    }
  }

  @override
  void didUpdateWidget(covariant VaultLockoutGuard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled ||
        oldWidget.vaultRepository != widget.vaultRepository) {
      if (oldWidget.enabled) {
        oldWidget.vaultRepository.removeListener(_checkLockout);
      }
      if (widget.enabled) {
        widget.vaultRepository.addListener(_checkLockout);
      }
    }
    if (oldWidget.boxId != widget.boxId ||
        (!oldWidget.enabled && widget.enabled)) {
      _popped = false;
    }
  }

  void _checkLockout() {
    if (!widget.enabled || _popped || !mounted) return;
    final box = widget.vaultRepository.findBox(widget.boxId);
    if (box == null || !box.isUnlocked) {
      _popped = true;
      widget.onLocked?.call();
      final route = ModalRoute.of(context);
      final nav = Navigator.of(context);
      if (route != null && route.isActive) {
        nav.popUntil((r) => r == route);
        if (!route.isFirst) {
          nav.maybePop();
        }
      }
    }
  }

  @override
  void dispose() {
    if (widget.enabled) {
      widget.vaultRepository.removeListener(_checkLockout);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Route-scoped lockout guard for box-owned modal dialogs opened from
/// `BoxBrowserView`, `BoxSettingsView`, or viewers. When [boxId] locks, it
/// removes **only** its own dialog route — never touching `WorkspaceView`,
/// `SettingsView`, `UnlockBoxSheet`, `CreateBoxSheet`, or `ShareTargetSheet`.
class BoxDialogLockoutGuard extends StatefulWidget {
  const BoxDialogLockoutGuard({
    super.key,
    required this.vaultRepository,
    required this.boxId,
    required this.child,
  });

  final VaultRepository vaultRepository;
  final String boxId;
  final Widget child;

  @override
  State<BoxDialogLockoutGuard> createState() => _BoxDialogLockoutGuardState();
}

class _BoxDialogLockoutGuardState extends State<BoxDialogLockoutGuard> {
  ModalRoute<dynamic>? _route;
  bool _removed = false;

  @override
  void initState() {
    super.initState();
    widget.vaultRepository.addListener(_checkLockout);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void didUpdateWidget(covariant BoxDialogLockoutGuard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.vaultRepository != widget.vaultRepository) {
      oldWidget.vaultRepository.removeListener(_checkLockout);
      widget.vaultRepository.addListener(_checkLockout);
    }
    if (oldWidget.boxId != widget.boxId) {
      _removed = false;
    }
  }

  void _checkLockout() {
    if (_removed || !mounted) return;
    final box = widget.vaultRepository.findBox(widget.boxId);
    if (box == null || !box.isUnlocked) {
      final route = _route ?? ModalRoute.of(context);
      if (route != null && route.isActive && !route.isFirst) {
        _removed = true;
        Navigator.of(context).removeRoute(route);
      }
    }
  }

  @override
  void dispose() {
    widget.vaultRepository.removeListener(_checkLockout);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Box-scoped alert confirmation dialog wrapped in [BoxDialogLockoutGuard] so
/// locking [boxId] cleanly dismisses only this dialog route.
Future<bool?> showBoxAlertConfirmation({
  required BuildContext context,
  required VaultRepository vaultRepository,
  required String boxId,
  required String title,
  String? message,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
  bool destructive = false,
  bool useRootNavigator = true,
}) {
  final colors = GlassTheme.colorsOf(context);
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  return GlassDialog.show<bool>(
    context: context,
    title: title,
    message: message,
    barrierDismissible: true,
    useRootNavigator: useRootNavigator,
    content: BoxDialogLockoutGuard(
      vaultRepository: vaultRepository,
      boxId: boxId,
      child: const SizedBox.shrink(),
    ),
    actions: [
      GlassDialogAction(
        label: cancelLabel,
        onPressed: () => navigator.pop(false),
      ),
      GlassDialogAction(
        label: confirmLabel,
        isPrimary: !destructive,
        isDestructive: destructive,
        tintColor: destructive ? null : colors.accent,
        onPressed: () => navigator.pop(true),
      ),
    ],
  );
}

/// Box-scoped single-field text prompt dialog wrapped in [BoxDialogLockoutGuard]
/// so locking [boxId] cleanly dismisses only this dialog route.
Future<String?> showBoxTextPromptDialog({
  required BuildContext context,
  required VaultRepository vaultRepository,
  required String boxId,
  required String title,
  String? message,
  String placeholder = '',
  String initialValue = '',
  String confirmLabel = 'Save',
  String cancelLabel = 'Cancel',
  bool useRootNavigator = true,
}) {
  final colors = GlassTheme.colorsOf(context);
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  var currentText = initialValue;
  return GlassDialog.show<String>(
    context: context,
    title: title,
    message: message,
    barrierDismissible: true,
    useRootNavigator: useRootNavigator,
    content: BoxDialogLockoutGuard(
      vaultRepository: vaultRepository,
      boxId: boxId,
      child: _BoxTextPromptField(
        initialValue: initialValue,
        placeholder: placeholder,
        onChanged: (v) => currentText = v,
      ),
    ),
    actions: [
      GlassDialogAction(
        label: cancelLabel,
        onPressed: () => navigator.pop(null),
      ),
      GlassDialogAction(
        label: confirmLabel,
        isPrimary: true,
        tintColor: colors.accent,
        onPressed: () => navigator.pop(currentText),
      ),
    ],
  );
}

class _BoxTextPromptField extends StatefulWidget {
  const _BoxTextPromptField({
    required this.initialValue,
    required this.placeholder,
    required this.onChanged,
  });

  final String initialValue;
  final String placeholder;
  final ValueChanged<String> onChanged;

  @override
  State<_BoxTextPromptField> createState() => _BoxTextPromptFieldState();
}

class _BoxTextPromptFieldState extends State<_BoxTextPromptField> {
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
