import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../../app/i18n/strings.g.dart';
import '../../app/localized_labels.dart';
import '../../app/theme.dart';
import '../box_browser/browser_nested_folder_picker.dart';
import '../vault/box_catalog_controller.dart';
import '../vault/vault_item_action_dialogs.dart';
import 'share_target_controller.dart';
import 'share_target_model.dart';

/// Unified cross-platform `38pt` smoked-crystal Liquid Glass **Save to Tamalock**
/// sheet powering Android Share Target (`ACTION_SEND`/`ACTION_SEND_MULTIPLE`),
/// Windows Explorer right-click `Save to Tamalock`, and Linux `.desktop`
/// `Save to Tamalock` with the exact approved two-step locked-box flow:
/// 1. Select any box (if locked: inline `52pt` Password + Biometric + `Unlock`).
/// 2. Pick optional nested folder via [BrowserNestedFolderPicker] (with `New Folder`).
/// 3. Tap sapphire `Save N Items` -> inline streaming encryption progress -> auto-close.
Future<bool?> showSaveToTamalockSheet({
  required BuildContext context,
  required List<StagedImportFile> files,
  String? initialBoxId,
  VoidCallback? onSaveEnqueued,
}) {
  return showFoldAwareGlassModal<bool>(
    context: context,
    secondaryFoldPaneBuilder: (ctx) {
      final colors = GlassTheme.colorsOf(ctx);
      return Center(
        child: GlassEmptyState(
          emblem: GlassIcon.solidLock(size: 32, color: colors.labelPrimary),
          title: ctx.t.shareTarget.title,
          subtitle: ctx.t.shareTarget.itemsReadyToEncrypt(count: files.length),
        ),
      );
    },
    builder: (ctx) => _SaveToTamalockContent(
      files: files,
      initialBoxId: initialBoxId,
      onSaveEnqueued: onSaveEnqueued,
      onCompleted: () => Navigator.of(ctx).pop(true),
    ),
  );
}

class _SaveToTamalockContent extends ConsumerStatefulWidget {
  const _SaveToTamalockContent({
    required this.files,
    required this.onCompleted,
    this.initialBoxId,
    this.onSaveEnqueued,
  });

  final List<StagedImportFile> files;
  final VoidCallback onCompleted;
  final String? initialBoxId;
  final VoidCallback? onSaveEnqueued;

  @override
  ConsumerState<_SaveToTamalockContent> createState() =>
      _SaveToTamalockContentState();
}

class _SaveToTamalockContentState
    extends ConsumerState<_SaveToTamalockContent> {
  static const _capsuleShape = LiquidRoundedSuperellipse(borderRadius: 26);

  late ShareTargetArgs _args;
  final TextEditingController _passwordController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _args = _buildArgs();
  }

  ShareTargetArgs _buildArgs() => ShareTargetArgs(
    initialBoxId: widget.initialBoxId,
    filePaths: List<String>.unmodifiable(widget.files.map((f) => f.path)),
  );

  @override
  void didUpdateWidget(covariant _SaveToTamalockContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextArgs = _buildArgs();
    if (nextArgs != _args) {
      _args = nextArgs;
    }
  }

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _unlockWithPassword() async {
    final unlocked = await ref
        .read(shareTargetControllerProvider(_args).notifier)
        .unlockWithPassword(_passwordController.text);
    if (unlocked && mounted) _passwordController.clear();
  }

  Future<void> _createFolder(String boxId) async {
    final tr = context.t;
    final name = await showBoxTextPromptDialog(
      context: context,
      boxId: boxId,
      title: tr.app.common.newFolder,
      placeholder: tr.app.common.folderName,
      confirmLabel: tr.app.common.create,
    );
    if (!mounted || name == null || name.trim().isEmpty) return;
    await ref
        .read(shareTargetControllerProvider(_args).notifier)
        .createFolder(name);
  }

  Future<void> _saveItems() async {
    final ok = await ref
        .read(shareTargetControllerProvider(_args).notifier)
        .saveItems(
          widget.files,
          onEnqueued: (_) => widget.onSaveEnqueued?.call(),
        );
    if (ok && mounted) widget.onCompleted();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<List<BoxSummary>>(vaultBoxesProvider, (prev, next) {
      final currentState = ref.read(shareTargetControllerProvider(_args));
      final prevSelected = prev == null
          ? null
          : currentState.resolveSelectedBox(prev);
      final currentSelected = currentState.resolveSelectedBox(next);
      final lockedTransition =
          prevSelected?.isUnlocked == true &&
          (currentSelected == null || !currentSelected.isUnlocked);
      final removedTransition = prevSelected != null && currentSelected == null;
      // Clear sensitive password field only on lock or removal, never while typing.
      if ((lockedTransition || removedTransition) &&
          _passwordController.text.isNotEmpty &&
          !currentState.isUnlocking) {
        _passwordController.clear();
      }
    });

    final boxes = ref.watch(vaultBoxesProvider);
    final biometry = ref.watch(
      vaultCapabilitiesProvider.select((c) => c.biometryKind),
    );
    final s = ref.watch(shareTargetControllerProvider(_args));
    final controller = ref.read(shareTargetControllerProvider(_args).notifier);
    final selected = s.resolveSelectedBox(boxes);
    final tr = context.t;
    final colors = GlassTheme.colorsOf(context);
    final count = widget.files.length;

    if (boxes.isEmpty || selected == null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GlassIcon.solidLock(size: 28, color: colors.labelPrimary),
          const SizedBox(height: 10),
          Text(
            tr.shareTarget.noBoxesYet,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: colors.labelPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            tr.shareTarget.noBoxesBody,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: colors.labelSecondary),
          ),
        ],
      );
    }

    final showBio = selected.unlockPolicy.usesBiometric && biometry.isAvailable;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr.shareTarget.title,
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
          tr.shareTarget.itemCount(count: count),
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
            enabled: !s.isSaving,
            onTap: toggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(
                children: [
                  selected.isUnlocked
                      ? GlassIcon.lockOpen(size: 16, color: colors.labelPrimary)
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
                    ? GlassIcon.lockOpen(size: 15, color: colors.labelPrimary)
                    : GlassIcon.lockClosed(
                        size: 15,
                        color: colors.labelSecondary,
                      ),
                isSelected: b.id == selected.id,
                onTap: () {
                  if (b.id != selected.id) {
                    _passwordController.clear();
                  }
                  controller.selectBox(b.id);
                },
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (!selected.isUnlocked) ...[
          AutofillGroup(
            child: GlassPasswordField(
              controller: _passwordController,
              placeholder: tr.app.common.password,
              enabled: !s.isUnlocking,
              autofillHints: const [AutofillHints.password],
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
                      semanticLabel: biometry.localizedName(tr),
                      surfaceStyle: GlassSurfaceStyle.solid,
                      icon: AppTheme.biometryIcon(
                        biometry,
                        size: 19,
                        color: colors.labelSecondary,
                      ),
                      onPressed: s.isUnlocking
                          ? null
                          : controller.unlockWithBiometric,
                    )
                  : null,
            ),
          ),
        ] else ...[
          GlassButton.custom(
            height: 48,
            width: double.infinity,
            shape: _capsuleShape,
            surfaceStyle: GlassSurfaceStyle.solid,
            enabled: !s.isSaving,
            onTap: controller.toggleFolderPicker,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(
                children: [
                  GlassIcon.folder(size: 16, color: colors.labelPrimary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      s.selectedFolderLabel,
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
                    s.folderPickerOpen
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: colors.labelSecondary,
                  ),
                ],
              ),
            ),
          ),
          if (s.folderPickerOpen) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 220,
              child: BrowserNestedFolderPicker(
                headerTitle: tr.shareTarget.destinationFolder,
                folderTree: s.folderTree,
                onSelectFolder: controller.selectFolder,
                onCreateFolder: () => _createFolder(selected.id),
              ),
            ),
          ],
        ],
        if (s.error != null) ...[
          const SizedBox(height: 10),
          Text(
            s.error!,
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
          enabled: !s.isUnlocking && !s.isSaving,
          onTap: selected.isUnlocked ? _saveItems : _unlockWithPassword,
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
                  !selected.isUnlocked
                      ? tr.app.common.unlock
                      : (s.isSaving
                            ? tr.app.progress.encrypting(
                                current: s.savedCount < count
                                    ? s.savedCount + 1
                                    : count,
                                total: count,
                              )
                            : tr.shareTarget.saveItems(count: count)),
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
