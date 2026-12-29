import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../../i18n/strings.g.dart';
import '../../shared/localized_labels.dart';
import '../../shared/theme.dart';
import '../vault/box_catalog_controller.dart';
import 'create_box_controller.dart';

/// Presents the unified floating concentric `38pt` Liquid Glass Create Box
/// sheet (fitted `GlassModalSheet` on flat/unfolded screens, hinge-safe
/// two-pane modal on Tabletop & Book-Pose foldables).
Future<BoxSummary?> showCreateBoxSheet({
  required BuildContext context,
  String? initialName,
}) {
  return showFoldAwareGlassModal<BoxSummary>(
    context: context,
    secondaryFoldPaneBuilder: (ctx) {
      final colors = GlassTheme.colorsOf(ctx);
      return Center(
        child: GlassEmptyState(
          emblem: GlassIcon.newKey(size: 32, color: colors.labelPrimary),
          title: ctx.t.app.common.newBox,
        ),
      );
    },
    builder: (ctx) => _CreateBoxFormView(
      initialName: initialName,
      onCreated: (box) => Navigator.of(ctx).pop(box),
    ),
  );
}

class _CreateBoxFormView extends ConsumerStatefulWidget {
  const _CreateBoxFormView({required this.onCreated, this.initialName});

  final ValueChanged<BoxSummary> onCreated;
  final String? initialName;

  @override
  ConsumerState<_CreateBoxFormView> createState() => _CreateBoxFormViewState();
}

class _CreateBoxFormViewState extends ConsumerState<_CreateBoxFormView> {
  late final TextEditingController _nameController;
  final _passwordController = TextEditingController();

  static const _capsuleShape = LiquidRoundedSuperellipse(borderRadius: 26);

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final created = await ref
        .read(createBoxControllerProvider.notifier)
        .submit(name: _nameController.text, password: _passwordController.text);
    if (created != null && mounted) widget.onCreated(created);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(createBoxControllerProvider);
    final caps = ref.watch(vaultCapabilitiesProvider);
    final controller = ref.read(createBoxControllerProvider.notifier);

    final colors = GlassTheme.colorsOf(context);
    final labelPrimary = colors.labelPrimary;
    final labelSecondary = colors.labelSecondary;
    final tr = context.t;
    final localDeviceLabel = AppTheme.localDeviceLabel(context);
    final biometry = caps.biometryKind;
    final bioName = biometry.localizedName(tr);
    final syncLabel = caps.localizedSyncStorageLabel(tr);
    final isSynced = s.storageMode.isSynced;
    final locationLabel = isSynced ? syncLabel : localDeviceLabel;
    final syncedIcon = caps.syncStorageMode == StorageMode.icloud
        ? GlassIcon.cloud(size: 16, color: labelPrimary)
        : GlassIcon.folderSync(size: 16, color: labelPrimary);
    final locationIcon = isSynced
        ? syncedIcon
        : GlassIcon.device(size: 16, color: labelPrimary);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr.app.common.newBox,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.45,
            color: labelPrimary,
          ),
        ),
        const SizedBox(height: 16),
        GlassTextField(
          controller: _nameController,
          placeholder: tr.app.common.name,
          enabled: !s.isSubmitting,
          shape: _capsuleShape,
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 10),
        AutofillGroup(
          child: GlassPasswordField(
            controller: _passwordController,
            placeholder: tr.app.common.password,
            enabled: !s.isSubmitting,
            shape: _capsuleShape,
            height: 52,
            padding: biometry.isAvailable
                ? const EdgeInsets.fromLTRB(18, 0, 7, 0)
                : const EdgeInsets.fromLTRB(18, 0, 12, 0),
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            extraTrailing: biometry.isAvailable
                ? GlassIconButton(
                    size: 38,
                    semanticLabel: bioName,
                    surfaceStyle: GlassSurfaceStyle.solid,
                    tintColor: s.enableBiometric
                        ? AppTheme.accentBlue.withValues(alpha: 0.24)
                        : null,
                    icon: AppTheme.biometryIcon(
                      biometry,
                      size: 19,
                      color: s.enableBiometric
                          ? AppTheme.accentBlue
                          : labelSecondary,
                    ),
                    onPressed: s.isSubmitting
                        ? null
                        : controller.toggleBiometric,
                  )
                : null,
          ),
        ),
        if (caps.hasSyncedStorage) ...[
          const SizedBox(height: 10),
          GlassMenu(
            menuWidth: 240,
            menuBorderRadius: 30,
            useRootOverlay: true,
            triggerBuilder: (_, toggle) => GlassButton.custom(
              height: 48,
              width: double.infinity,
              shape: _capsuleShape,
              surfaceStyle: GlassSurfaceStyle.solid,
              onTap: toggle,
              child: Semantics(
                button: true,
                label: tr.boxAuth.storageLocationLabel(
                  locationLabel: locationLabel,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    children: [
                      locationIcon,
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          locationLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: labelPrimary,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.unfold_more_rounded,
                        size: 17,
                        color: labelSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            items: [
              GlassMenuItem(
                title: syncLabel,
                icon: syncedIcon,
                isSelected: isSynced,
                onTap: () => controller.setStorageMode(caps.syncStorageMode),
              ),
              GlassMenuItem(
                title: localDeviceLabel,
                icon: GlassIcon.device(size: 16, color: labelPrimary),
                isSelected: s.storageMode == StorageMode.local,
                onTap: () => controller.setStorageMode(StorageMode.local),
              ),
            ],
          ),
        ],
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
          enabled: !s.isSubmitting,
          onTap: _submit,
          child: s.isSubmitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(
                  tr.boxAuth.createBox,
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
