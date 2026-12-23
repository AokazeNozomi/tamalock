import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/vault_repository.dart';
import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import '../view_models/create_box_view_model.dart';

/// Presents the unified floating concentric `38pt` Liquid Glass Create Box
/// sheet (fitted `GlassModalSheet` on flat/unfolded screens, hinge-safe
/// two-pane modal on Tabletop & Book-Pose foldables).
Future<BoxSummary?> showCreateBoxSheet({
  required BuildContext context,
  required VaultRepository vaultRepository,
  String? initialName,
}) {
  return showFoldAwareGlassModal<BoxSummary>(
    context: context,
    secondaryFoldPaneBuilder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      return Center(
        child: GlassEmptyState(
          emblem: GlassIcon.newKey(
            size: 32,
            color: isDark ? AppTheme.labelPrimary : const Color(0xFF1C1C1E),
          ),
          title: 'New Box',
        ),
      );
    },
    builder: (ctx) => _CreateBoxFormView(
      vaultRepository: vaultRepository,
      initialName: initialName,
      onCreated: (box) => Navigator.of(ctx).pop(box),
    ),
  );
}

class _CreateBoxFormView extends StatefulWidget {
  const _CreateBoxFormView({
    required this.vaultRepository,
    required this.onCreated,
    this.initialName,
  });

  final VaultRepository vaultRepository;
  final ValueChanged<BoxSummary> onCreated;
  final String? initialName;

  @override
  State<_CreateBoxFormView> createState() => _CreateBoxFormViewState();
}

class _CreateBoxFormViewState extends State<_CreateBoxFormView> {
  late final CreateBoxViewModel _vm;
  late final TextEditingController _nameController;
  final _passwordController = TextEditingController();

  static const _capsuleShape = LiquidRoundedSuperellipse(borderRadius: 26);

  @override
  void initState() {
    super.initState();
    _vm = CreateBoxViewModel(vaultRepository: widget.vaultRepository);
    _nameController = TextEditingController(text: widget.initialName ?? '');
  }

  @override
  void dispose() {
    _vm.dispose();
    _nameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final created = await _vm.submit(
      name: _nameController.text,
      password: _passwordController.text,
    );
    if (created != null && mounted) widget.onCreated(created);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AdaptiveGlassColors.of(context);
    final labelPrimary = colors.labelPrimary;
    final labelSecondary = colors.labelSecondary;
    final localDeviceLabel = AppTheme.localDeviceLabel(context);

    return ListenableBuilder(
      listenable: _vm,
      builder: (context, _) {
        final s = _vm.state;
        final isSynced = s.storageMode.isSynced;
        final locationLabel = isSynced
            ? _vm.syncStorageLabel
            : localDeviceLabel;
        final syncedIcon = _vm.syncStorageMode == StorageMode.icloud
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
              'New Box',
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
              placeholder: 'Name',
              enabled: !s.isSubmitting,
              shape: _capsuleShape,
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 10),
            AutofillGroup(
              child: GlassTextField(
                controller: _passwordController,
                placeholder: 'Password',
                obscureText: true,
                enabled: !s.isSubmitting,
                shape: _capsuleShape,
                height: 52,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                autofillHints: const [AutofillHints.newPassword],
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                suffixIcon: _vm.biometry.isAvailable
                    ? GlassIconButton(
                        size: 36,
                        semanticLabel: _vm.biometry.displayName,
                        surfaceStyle: GlassSurfaceStyle.solid,
                        color: s.enableBiometric
                            ? AppTheme.accentBlue.withValues(alpha: 0.24)
                            : null,
                        icon: AppTheme.biometryIcon(
                          _vm.biometry,
                          size: 19,
                          color: s.enableBiometric
                              ? AppTheme.accentBlue
                              : labelSecondary,
                        ),
                        onPressed: s.isSubmitting ? null : _vm.toggleBiometric,
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 10),
            if (_vm.hasSyncedStorage)
              GlassMenu(
                menuWidth: 240,
                menuBorderRadius: 26,
                quality: GlassQuality.premium,
                useRootOverlay: true,
                triggerBuilder: (_, toggle) => GlassButton.custom(
                  height: 48,
                  width: double.infinity,
                  shape: _capsuleShape,
                  surfaceStyle: GlassSurfaceStyle.solid,
                  onTap: toggle,
                  child: Semantics(
                    button: true,
                    label: 'Storage location: $locationLabel',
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
                    title: _vm.syncStorageLabel,
                    icon: syncedIcon,
                    isSelected: isSynced,
                    onTap: () => _vm.setStorageMode(_vm.syncStorageMode),
                  ),
                  GlassMenuItem(
                    title: localDeviceLabel,
                    icon: GlassIcon.device(size: 16, color: labelPrimary),
                    isSelected: s.storageMode == StorageMode.local,
                    onTap: () => _vm.setStorageMode(StorageMode.local),
                  ),
                ],
              )
            else
              GlassPicker(
                value: localDeviceLabel,
                semanticLabel: 'Storage location: $localDeviceLabel',
                icon: locationIcon,
                height: 48,
                shape: _capsuleShape,
                surfaceStyle: GlassSurfaceStyle.solid,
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
                  : const Text(
                      'Create Box',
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
