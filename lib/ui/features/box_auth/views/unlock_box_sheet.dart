import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/vault_repository.dart';
import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import '../view_models/unlock_box_view_model.dart';

/// Presents the unified floating concentric `38pt` Liquid Glass Unlock Box
/// sheet (fitted `GlassModalSheet` on flat/unfolded screens, hinge-safe
/// two-pane modal on Tabletop & Book-Pose foldables).
Future<BoxSummary?> showUnlockBoxSheet({
  required BuildContext context,
  required VaultRepository vaultRepository,
  required BoxSummary box,
  String? contextSubtitle,
}) {
  return showFoldAwareGlassModal<BoxSummary>(
    context: context,
    secondaryFoldPaneBuilder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      return Center(
        child: GlassEmptyState(
          emblem: GlassIcon.solidLock(
            size: 32,
            color: isDark ? AppTheme.labelPrimary : const Color(0xFF1C1C1E),
          ),
          title: box.name,
          subtitle: 'Locked Box',
        ),
      );
    },
    builder: (ctx) => _UnlockBoxFormView(
      vaultRepository: vaultRepository,
      box: box,
      contextSubtitle: contextSubtitle,
      onUnlocked: (unlocked) => Navigator.of(ctx).pop(unlocked),
    ),
  );
}

/// Aidoku-inspired Locked Box Gate shown in the detail pane whenever the active
/// box is locked (zero cover leakage, borderless `#409CFF` `View Contents`).
class LockedBoxGateView extends StatelessWidget {
  const LockedBoxGateView({
    super.key,
    required this.vaultRepository,
    required this.box,
    required this.onUnlocked,
    this.showSidebarButton = false,
    this.onShowSidebar,
  });

  final VaultRepository vaultRepository;
  final BoxSummary box;
  final ValueChanged<BoxSummary> onUnlocked;
  final bool showSidebarButton;
  final VoidCallback? onShowSidebar;

  Future<void> _openUnlock(BuildContext context) async {
    final unlocked = await showUnlockBoxSheet(
      context: context,
      vaultRepository: vaultRepository,
      box: box,
    );
    if (unlocked != null) onUnlocked(unlocked);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);
    final topPad = MediaQuery.paddingOf(context).top;

    return Stack(
      fit: StackFit.expand,
      children: [
        FoldSafeCenter(
          topClearance: topPad + 12,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: GlassEmptyState(
              emblem: GlassIcon.solidLock(size: 32, color: labelPrimary),
              title: 'Box Locked',
              subtitle: box.name,
              linkActionLabel: 'View Contents',
              onLinkAction: () => _openUnlock(context),
            ),
          ),
        ),
        if (showSidebarButton && onShowSidebar != null)
          Positioned(
            top: topPad + 12,
            left: 16,
            child: GlassIconButton(
              semanticLabel: 'Show Sidebar',
              useOwnLayer: true,
              quality: GlassQuality.premium,
              icon: GlassIcon.sidebarLeft(size: 18, color: labelPrimary),
              onPressed: onShowSidebar,
            ),
          ),
      ],
    );
  }
}

class _UnlockBoxFormView extends StatefulWidget {
  const _UnlockBoxFormView({
    required this.vaultRepository,
    required this.box,
    required this.onUnlocked,
    this.contextSubtitle,
  });

  final VaultRepository vaultRepository;
  final BoxSummary box;
  final ValueChanged<BoxSummary> onUnlocked;
  final String? contextSubtitle;

  @override
  State<_UnlockBoxFormView> createState() => _UnlockBoxFormViewState();
}

class _UnlockBoxFormViewState extends State<_UnlockBoxFormView> {
  late final UnlockBoxViewModel _vm;
  final _passwordController = TextEditingController();

  static const _capsuleShape = LiquidRoundedSuperellipse(borderRadius: 26);

  @override
  void initState() {
    super.initState();
    _vm = UnlockBoxViewModel(
      vaultRepository: widget.vaultRepository,
      box: widget.box,
    );
  }

  @override
  void dispose() {
    _vm.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submitPassword() async {
    final unlocked = await _vm.unlockWithPassword(_passwordController.text);
    if (unlocked != null && mounted) widget.onUnlocked(unlocked);
  }

  Future<void> _handleBiometricTap() async {
    if (_vm.canEnrollBiometricOnUnlock) {
      _vm.toggleEnrollBiometric();
      return;
    }
    final unlocked = await _vm.unlockWithBiometric();
    if (unlocked != null && mounted) widget.onUnlocked(unlocked);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);
    final labelSecondary = isDark
        ? AppTheme.labelSecondary
        : const Color(0xFF6E6E73);
    final bioName = _vm.biometry.displayName;
    final showFaceId =
        _vm.canUnlockWithBiometric || _vm.canEnrollBiometricOnUnlock;

    return ListenableBuilder(
      listenable: _vm,
      builder: (context, _) {
        final s = _vm.state;
        final faceIdSelected =
            _vm.canEnrollBiometricOnUnlock && s.enableBiometricOnUnlock;

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: GlassIcon.solidLock(size: 28, color: labelPrimary)),
            const SizedBox(height: 10),
            Text(
              widget.box.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.45,
                color: labelPrimary,
              ),
            ),
            if (widget.contextSubtitle != null) ...[
              const SizedBox(height: 4),
              Text(
                widget.contextSubtitle!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: labelSecondary),
              ),
            ],
            const SizedBox(height: 18),
            AutofillGroup(
              child: GlassTextField(
                controller: _passwordController,
                placeholder: 'Password',
                obscureText: true,
                enabled: !s.isUnlocking,
                shape: _capsuleShape,
                height: 52,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                autofillHints: const [AutofillHints.password],
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submitPassword(),
                suffixIcon: showFaceId
                    ? GlassIconButton(
                        size: 36,
                        semanticLabel: _vm.canEnrollBiometricOnUnlock
                            ? 'Enable $bioName'
                            : bioName,
                        surfaceStyle: GlassSurfaceStyle.solid,
                        color: faceIdSelected
                            ? AppTheme.accentBlue.withValues(alpha: 0.24)
                            : null,
                        icon: AppTheme.biometryIcon(
                          _vm.biometry,
                          size: 19,
                          color: faceIdSelected
                              ? AppTheme.accentBlue
                              : labelSecondary,
                        ),
                        onPressed: s.isUnlocking ? null : _handleBiometricTap,
                      )
                    : null,
              ),
            ),
            if (s.errorMessage != null) ...[
              const SizedBox(height: 10),
              Text(
                s.errorMessage!,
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
              color: AppTheme.accentBlue,
              enabled: !s.isUnlocking,
              onTap: _submitPassword,
              child: s.isUnlocking
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text(
                      'Unlock',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}
