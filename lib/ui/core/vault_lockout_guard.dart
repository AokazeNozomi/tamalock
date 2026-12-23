import 'package:material_ui/material_ui.dart';

import '../../data/repositories/vault_repository.dart';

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
  });

  final VaultRepository vaultRepository;
  final String boxId;
  final Widget child;
  final VoidCallback? onLocked;

  @override
  State<VaultLockoutGuard> createState() => _VaultLockoutGuardState();
}

class _VaultLockoutGuardState extends State<VaultLockoutGuard> {
  bool _popped = false;

  @override
  void initState() {
    super.initState();
    widget.vaultRepository.addListener(_checkLockout);
  }

  @override
  void didUpdateWidget(covariant VaultLockoutGuard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.vaultRepository != widget.vaultRepository) {
      oldWidget.vaultRepository.removeListener(_checkLockout);
      widget.vaultRepository.addListener(_checkLockout);
    }
    if (oldWidget.boxId != widget.boxId) {
      _popped = false;
    }
  }

  void _checkLockout() {
    if (_popped || !mounted) return;
    final box = widget.vaultRepository.findBox(widget.boxId);
    if (box == null || !box.isUnlocked) {
      _popped = true;
      widget.onLocked?.call();
      Navigator.of(context).maybePop();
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
