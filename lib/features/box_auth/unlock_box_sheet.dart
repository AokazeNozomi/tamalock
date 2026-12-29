import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../../i18n/strings.g.dart';
import '../../shared/localized_labels.dart';
import '../../shared/theme.dart';
import '../vault/box_catalog_controller.dart';
import 'unlock_box_controller.dart';

/// Attempts biometric unlock first when enabled on [box] and supported by the
/// device, falling back to [showUnlockBoxSheet] on cancel or error.
Future<BoxSummary?> tryUnlockBoxInteractively({
  required BuildContext context,
  required WidgetRef ref,
  required BoxSummary box,
  String? contextSubtitle,
}) async {
  final canAutoBiometric =
      box.unlockPolicy.usesBiometric &&
      ref.read(vaultCapabilitiesProvider).biometryKind.isAvailable;
  if (canAutoBiometric) {
    try {
      return await ref
          .read(boxCatalogControllerProvider.notifier)
          .unlockBox(boxId: box.id, useBiometric: true);
    } catch (_) {
      // Fall through to password/biometric unlock sheet on cancel or error.
    }
  }
  if (!context.mounted) return null;
  return showUnlockBoxSheet(
    context: context,
    box: box,
    contextSubtitle: contextSubtitle,
  );
}

/// Presents the unified floating concentric `38pt` Liquid Glass Unlock Box
/// sheet (fitted `GlassModalSheet` on flat/unfolded screens, hinge-safe
/// two-pane modal on Tabletop & Book-Pose foldables).
Future<BoxSummary?> showUnlockBoxSheet({
  required BuildContext context,
  required BoxSummary box,
  String? contextSubtitle,
}) {
  return showFoldAwareGlassModal<BoxSummary>(
    context: context,
    secondaryFoldPaneBuilder: (ctx) {
      final colors = GlassTheme.colorsOf(ctx);
      return Center(
        child: GlassEmptyState(
          emblem: GlassIcon.solidLock(size: 32, color: colors.labelPrimary),
          title: box.name,
          subtitle: ctx.t.app.common.lockedBox,
        ),
      );
    },
    builder: (ctx) => _UnlockBoxFormView(
      box: box,
      contextSubtitle: contextSubtitle,
      onUnlocked: (unlocked) => Navigator.of(ctx).pop(unlocked),
    ),
  );
}

/// Aidoku-inspired Locked Box Gate shown in the detail pane whenever the active
/// box is locked (zero cover leakage, borderless `#409CFF` `View Contents`).
class LockedBoxGateView extends ConsumerStatefulWidget {
  const LockedBoxGateView({
    super.key,
    required this.box,
    required this.onUnlocked,
    this.showSidebarButton = false,
    this.onShowSidebar,
  });

  final BoxSummary box;
  final ValueChanged<BoxSummary> onUnlocked;
  final bool showSidebarButton;
  final VoidCallback? onShowSidebar;

  @override
  ConsumerState<LockedBoxGateView> createState() => _LockedBoxGateViewState();
}

class _LockedBoxGateViewState extends ConsumerState<LockedBoxGateView> {
  bool _isAttemptingUnlock = false;

  Future<void> _openUnlock() async {
    if (_isAttemptingUnlock) return;
    setState(() => _isAttemptingUnlock = true);
    try {
      final unlocked = await tryUnlockBoxInteractively(
        context: context,
        ref: ref,
        box: widget.box,
      );
      if (unlocked != null && mounted) {
        widget.onUnlocked(unlocked);
      }
    } finally {
      if (mounted) {
        setState(() => _isAttemptingUnlock = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final labelPrimary = GlassTheme.colorsOf(context).labelPrimary;
    final topPad = AppTheme.topChromeSafeInset(context);

    return Stack(
      fit: StackFit.expand,
      children: [
        FoldSafeCenter(
          topClearance: topPad + 12,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: GlassEmptyState(
              emblem: GlassIcon.solidLock(size: 32, color: labelPrimary),
              title: context.t.boxAuth.boxLocked,
              subtitle: widget.box.name,
              linkActionLabel: context.t.boxAuth.viewContents,
              onLinkAction: _openUnlock,
            ),
          ),
        ),
        if (widget.showSidebarButton && widget.onShowSidebar != null)
          Positioned(
            top: topPad + 12,
            left: 16,
            child: GlassIconButton(
              semanticLabel: context.t.app.common.showSidebar,
              useOwnLayer: true,
              icon: GlassIcon.sidebarLeft(size: 18, color: labelPrimary),
              onPressed: widget.onShowSidebar,
            ),
          ),
      ],
    );
  }
}

class _UnlockBoxFormView extends ConsumerStatefulWidget {
  const _UnlockBoxFormView({
    required this.box,
    required this.onUnlocked,
    this.contextSubtitle,
  });

  final BoxSummary box;
  final ValueChanged<BoxSummary> onUnlocked;
  final String? contextSubtitle;

  @override
  ConsumerState<_UnlockBoxFormView> createState() => _UnlockBoxFormViewState();
}

class _UnlockBoxFormViewState extends ConsumerState<_UnlockBoxFormView> {
  final _passwordController = TextEditingController();

  static const _capsuleShape = LiquidRoundedSuperellipse(borderRadius: 26);

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submitPassword() async {
    final unlocked = await ref
        .read(unlockBoxControllerProvider(widget.box.id).notifier)
        .unlockWithPassword(_passwordController.text);
    if (unlocked != null && mounted) widget.onUnlocked(unlocked);
  }

  Future<void> _handleBiometricTap(bool canEnrollBiometricOnUnlock) async {
    final controller = ref.read(
      unlockBoxControllerProvider(widget.box.id).notifier,
    );
    if (canEnrollBiometricOnUnlock) {
      controller.toggleEnrollBiometric();
      return;
    }
    final unlocked = await controller.unlockWithBiometric();
    if (unlocked != null && mounted) widget.onUnlocked(unlocked);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(unlockBoxControllerProvider(widget.box.id));
    final biometry = ref.watch(
      vaultCapabilitiesProvider.select((c) => c.biometryKind),
    );
    final activeBox =
        ref.watch(boxSummaryProvider(widget.box.id)) ?? widget.box;
    final canUnlockWithBiometric =
        activeBox.unlockPolicy.usesBiometric && biometry.isAvailable;
    final canEnrollBiometricOnUnlock =
        !activeBox.unlockPolicy.usesBiometric && biometry.isAvailable;

    final tr = context.t;
    final colors = GlassTheme.colorsOf(context);
    final labelPrimary = colors.labelPrimary;
    final labelSecondary = colors.labelSecondary;
    final bioName = biometry.localizedName(tr);
    final showFaceId = canUnlockWithBiometric || canEnrollBiometricOnUnlock;
    final faceIdSelected =
        canEnrollBiometricOnUnlock && s.enableBiometricOnUnlock;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: GlassIcon.solidLock(size: 28, color: labelPrimary)),
        const SizedBox(height: 10),
        Text(
          activeBox.name,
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
          child: GlassPasswordField(
            controller: _passwordController,
            placeholder: tr.app.common.password,
            enabled: !s.isUnlocking,
            shape: _capsuleShape,
            height: 52,
            padding: showFaceId
                ? const EdgeInsets.fromLTRB(18, 0, 7, 0)
                : const EdgeInsets.fromLTRB(18, 0, 12, 0),
            autofillHints: const [AutofillHints.password],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submitPassword(),
            extraTrailing: showFaceId
                ? GlassIconButton(
                    size: 38,
                    semanticLabel: canEnrollBiometricOnUnlock
                        ? tr.boxAuth.enableBiometry(biometry: bioName)
                        : bioName,
                    surfaceStyle: GlassSurfaceStyle.solid,
                    tintColor: faceIdSelected
                        ? AppTheme.accentBlue.withValues(alpha: 0.24)
                        : null,
                    icon: AppTheme.biometryIcon(
                      biometry,
                      size: 19,
                      color: faceIdSelected
                          ? AppTheme.accentBlue
                          : labelSecondary,
                    ),
                    onPressed: s.isUnlocking
                        ? null
                        : () => _handleBiometricTap(canEnrollBiometricOnUnlock),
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
              : Text(
                  tr.app.common.unlock,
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
