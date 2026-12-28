import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/vault_models.dart';
import '../../../../domain/repositories/vault_repository.dart';
import '../../../../theme/app_theme.dart';
import '../../box_browser/views/browser_nested_folder_picker.dart';
import '../view_models/share_target_view_model.dart';

/// Unified cross-platform `38pt` smoked-crystal Liquid Glass **Save to Tamalock**
/// sheet powering Android Share Target (`ACTION_SEND`/`ACTION_SEND_MULTIPLE`),
/// Windows Explorer right-click `Save to Tamalock`, and Linux `.desktop`
/// `Save to Tamalock` with the exact approved two-step locked-box flow:
/// 1. Select any box (if locked: inline `52pt` Password + Biometric + `Unlock`).
/// 2. Pick optional nested folder via [BrowserNestedFolderPicker] (with `New Folder`).
/// 3. Tap sapphire `Save N Items` -> inline streaming encryption progress -> auto-close.
Future<bool?> showSaveToTamalockSheet({
  required BuildContext context,
  required VaultRepository vaultRepository,
  required List<StagedImportFile> files,
  String? initialBoxId,
}) {
  return showFoldAwareGlassModal<bool>(
    context: context,
    secondaryFoldPaneBuilder: (ctx) {
      final colors = GlassTheme.colorsOf(ctx);
      return Center(
        child: GlassEmptyState(
          emblem: GlassIcon.solidLock(size: 32, color: colors.labelPrimary),
          title: 'Save to Tamalock',
          subtitle:
              '${files.length} ${files.length == 1 ? 'item' : 'items'} ready to encrypt',
        ),
      );
    },
    builder: (ctx) => _SaveToTamalockContent(
      vaultRepository: vaultRepository,
      files: files,
      initialBoxId: initialBoxId,
      onCompleted: () => Navigator.of(ctx).pop(true),
    ),
  );
}

class _SaveToTamalockContent extends StatefulWidget {
  const _SaveToTamalockContent({
    required this.vaultRepository,
    required this.files,
    required this.onCompleted,
    this.initialBoxId,
  });

  final VaultRepository vaultRepository;
  final List<StagedImportFile> files;
  final VoidCallback onCompleted;
  final String? initialBoxId;

  @override
  State<_SaveToTamalockContent> createState() => _SaveToTamalockContentState();
}

class _SaveToTamalockContentState extends State<_SaveToTamalockContent> {
  static const _capsuleShape = LiquidRoundedSuperellipse(borderRadius: 26);

  late ShareTargetViewModel _vm;
  final TextEditingController _passwordController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _vm = _createVm();
    _vm.addListener(_onVmChanged);
  }

  ShareTargetViewModel _createVm() => ShareTargetViewModel(
    vaultRepository: widget.vaultRepository,
    files: widget.files,
    initialBoxId: widget.initialBoxId,
  );

  @override
  void didUpdateWidget(covariant _SaveToTamalockContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.vaultRepository != widget.vaultRepository ||
        oldWidget.initialBoxId != widget.initialBoxId ||
        oldWidget.files != widget.files) {
      _vm.removeListener(_onVmChanged);
      _vm.dispose();
      _vm = _createVm();
      _vm.addListener(_onVmChanged);
    }
  }

  void _onVmChanged() {
    final box = _vm.selectedBox;
    if (box == null || !box.isUnlocked) {
      // Clear sensitive password field when box locks out externally.
      if (_passwordController.text.isNotEmpty && !_vm.isUnlocking) {
        _passwordController.clear();
      }
    }
  }

  @override
  void dispose() {
    _vm.removeListener(_onVmChanged);
    _vm.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _unlockWithPassword() async {
    final unlocked = await _vm.unlockWithPassword(_passwordController.text);
    if (unlocked) _passwordController.clear();
  }

  Future<void> _createFolder() async {
    final name = await showGlassTextPromptDialog(
      context: context,
      title: 'New Folder',
      placeholder: 'Folder Name',
      confirmLabel: 'Create',
    );
    if (!mounted || name == null || name.trim().isEmpty) return;
    await _vm.createFolder(name);
  }

  Future<void> _saveItems() async {
    final ok = await _vm.saveItems();
    if (ok && mounted) widget.onCompleted();
  }

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final biometry = widget.vaultRepository.capabilities.biometryKind;
    final count = widget.files.length;

    return ListenableBuilder(
      listenable: _vm,
      builder: (context, _) {
        final boxes = widget.vaultRepository.boxes;
        final selected = _vm.selectedBox;

        if (boxes.isEmpty || selected == null) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassIcon.solidLock(size: 28, color: colors.labelPrimary),
              const SizedBox(height: 10),
              Text(
                'No Boxes Yet',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: colors.labelPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Create a box in Tamalock before saving files.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: colors.labelSecondary),
              ),
            ],
          );
        }

        final showBio =
            selected.unlockPolicy.usesBiometric && biometry.isAvailable;

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Save to Tamalock',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.45,
                color: colors.labelPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '$count ${count == 1 ? 'item' : 'items'}',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: colors.labelSecondary),
            ),
            const SizedBox(height: 14),
            GlassMenu(
              menuWidth: 260,
              menuBorderRadius: 30,
              useRootOverlay: true,
              triggerBuilder: (_, toggle) => GlassButton.custom(
                height: 48,
                width: double.infinity,
                shape: _capsuleShape,
                surfaceStyle: GlassSurfaceStyle.solid,
                enabled: !_vm.isSaving,
                onTap: toggle,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    children: [
                      selected.isUnlocked
                          ? GlassIcon.lockOpen(
                              size: 16,
                              color: colors.labelPrimary,
                            )
                          : GlassIcon.lockClosed(
                              size: 16,
                              color: colors.labelSecondary,
                            ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          selected.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: colors.labelPrimary,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.unfold_more_rounded,
                        size: 17,
                        color: colors.labelSecondary,
                      ),
                    ],
                  ),
                ),
              ),
              items: [
                for (final b in boxes)
                  GlassMenuItem(
                    title: b.name,
                    icon: b.isUnlocked
                        ? GlassIcon.lockOpen(
                            size: 15,
                            color: colors.labelPrimary,
                          )
                        : GlassIcon.lockClosed(
                            size: 15,
                            color: colors.labelSecondary,
                          ),
                    isSelected: b.id == selected.id,
                    onTap: () => _vm.selectBox(b.id),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (!selected.isUnlocked) ...[
              GlassPasswordField(
                controller: _passwordController,
                placeholder: 'Password',
                enabled: !_vm.isUnlocking,
                shape: _capsuleShape,
                height: 52,
                padding: showBio
                    ? const EdgeInsets.fromLTRB(18, 0, 7, 0)
                    : const EdgeInsets.fromLTRB(18, 0, 12, 0),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _unlockWithPassword(),
                extraTrailing: showBio
                    ? GlassIconButton(
                        size: 38,
                        semanticLabel: biometry.displayName,
                        surfaceStyle: GlassSurfaceStyle.solid,
                        icon: AppTheme.biometryIcon(
                          biometry,
                          size: 19,
                          color: colors.labelSecondary,
                        ),
                        onPressed: _vm.isUnlocking
                            ? null
                            : _vm.unlockWithBiometric,
                      )
                    : null,
              ),
            ] else ...[
              GlassButton.custom(
                height: 48,
                width: double.infinity,
                shape: _capsuleShape,
                surfaceStyle: GlassSurfaceStyle.solid,
                enabled: !_vm.isSaving,
                onTap: _vm.toggleFolderPicker,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    children: [
                      GlassIcon.folder(size: 16, color: colors.labelPrimary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _vm.selectedFolderLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: colors.labelPrimary,
                          ),
                        ),
                      ),
                      Icon(
                        _vm.folderPickerOpen
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: colors.labelSecondary,
                      ),
                    ],
                  ),
                ),
              ),
              if (_vm.folderPickerOpen) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 220,
                  child: BrowserNestedFolderPicker(
                    headerTitle: 'Destination Folder',
                    folderTree: _vm.folderTree,
                    onSelectFolder: _vm.selectFolder,
                    onCreateFolder: _createFolder,
                  ),
                ),
              ],
            ],
            if (_vm.error != null) ...[
              const SizedBox(height: 10),
              Text(
                _vm.error!,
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
              enabled: !_vm.isUnlocking && !_vm.isSaving,
              onTap: selected.isUnlocked ? _saveItems : _unlockWithPassword,
              child: _vm.isUnlocking
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      !selected.isUnlocked
                          ? 'Unlock'
                          : (_vm.isSaving
                                ? 'Encrypting ${_vm.savedCount < count ? _vm.savedCount + 1 : count} of $count…'
                                : 'Save $count ${count == 1 ? 'Item' : 'Items'}'),
                      style: const TextStyle(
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
