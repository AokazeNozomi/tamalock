import 'dart:async';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/vault_repository.dart';
import '../../../../data/services/tamalock_platform_bridge.dart';
import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import '../../box_browser/views/browser_nested_folder_picker.dart';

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

  final TextEditingController _passwordController = TextEditingController();
  String? _selectedBoxId;
  String? _selectedFolderId;
  String _selectedFolderLabel = 'Root';
  List<VaultFolderNode> _folderTree = const [];
  bool _folderPickerOpen = false;
  bool _isUnlocking = false;
  bool _isSaving = false;
  int _savedCount = 0;
  String? _error;

  BoxSummary? get _selectedBox {
    final boxes = widget.vaultRepository.boxes;
    if (boxes.isEmpty) return null;
    if (_selectedBoxId != null) {
      for (final b in boxes) {
        if (b.id == _selectedBoxId) return b;
      }
    }
    for (final b in boxes) {
      if (b.isUnlocked) return b;
    }
    return boxes.first;
  }

  @override
  void initState() {
    super.initState();
    _selectedBoxId = widget.initialBoxId ?? _selectedBox?.id;
    widget.vaultRepository.addListener(_onVaultChanged);
    _loadFolderTree();
  }

  @override
  void dispose() {
    widget.vaultRepository.removeListener(_onVaultChanged);
    _passwordController.dispose();
    super.dispose();
  }

  void _onVaultChanged() {
    if (!mounted) return;
    final box = _selectedBox;
    if (box == null || !box.isUnlocked) {
      _passwordController.clear();
      setState(() {
        _folderTree = const [];
        _selectedFolderId = null;
        _selectedFolderLabel = 'Root';
        _folderPickerOpen = false;
      });
    } else {
      setState(() {});
    }
  }

  Future<void> _loadFolderTree() async {
    final box = _selectedBox;
    if (box == null || !box.isUnlocked) {
      if (mounted) {
        setState(() {
          _folderTree = const [];
          _selectedFolderId = null;
          _selectedFolderLabel = 'Root';
          _folderPickerOpen = false;
        });
      }
      return;
    }
    final boxId = box.id;
    try {
      final tree = await widget.vaultRepository.listFolderTree(boxId);
      if (!mounted) return;
      final current = _selectedBox;
      if (current == null || current.id != boxId || !current.isUnlocked) {
        return;
      }
      setState(() => _folderTree = tree);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _folderTree = const [];
        _selectedFolderId = null;
        _selectedFolderLabel = 'Root';
        _folderPickerOpen = false;
      });
    }
  }

  Future<void> _unlockWithPassword() async {
    final box = _selectedBox;
    if (box == null || _isUnlocking || _passwordController.text.isEmpty) return;
    setState(() {
      _isUnlocking = true;
      _error = null;
    });
    try {
      await widget.vaultRepository.unlockBox(
        boxId: box.id,
        password: _passwordController.text,
      );
      _passwordController.clear();
      if (!mounted) return;
      setState(() => _isUnlocking = false);
      await _loadFolderTree();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isUnlocking = false;
        _error = VaultErrorFormatter.format(e);
      });
    }
  }

  Future<void> _unlockWithBiometric() async {
    final box = _selectedBox;
    if (box == null || _isUnlocking) return;
    setState(() {
      _isUnlocking = true;
      _error = null;
    });
    try {
      await widget.vaultRepository.unlockBox(boxId: box.id, useBiometric: true);
      if (!mounted) return;
      setState(() => _isUnlocking = false);
      await _loadFolderTree();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isUnlocking = false;
        _error = VaultErrorFormatter.format(e);
      });
    }
  }

  Future<void> _createFolder() async {
    final box = _selectedBox;
    if (box == null || !box.isUnlocked) return;
    final name = await showGlassTextPromptDialog(
      context: context,
      title: 'New Folder',
      placeholder: 'Folder Name',
      confirmLabel: 'Create',
    );
    if (!mounted ||
        name == null ||
        name.trim().isEmpty ||
        widget.vaultRepository.findBox(box.id)?.isUnlocked != true) {
      return;
    }
    try {
      final created = await widget.vaultRepository.createFolder(
        boxId: box.id,
        name: name.trim(),
        parentFolderId: _selectedFolderId,
      );
      if (!mounted) return;
      await _loadFolderTree();
      if (!mounted ||
          widget.vaultRepository.findBox(box.id)?.isUnlocked != true) {
        return;
      }
      setState(() {
        _selectedFolderId = created.id;
        _selectedFolderLabel = created.name;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = VaultErrorFormatter.format(e));
    }
  }

  Future<void> _saveItems() async {
    final box = _selectedBox;
    if (box == null || !box.isUnlocked || _isSaving) return;
    setState(() {
      _isSaving = true;
      _savedCount = 0;
      _error = null;
    });
    var importedAny = false;
    var allSucceeded = false;
    try {
      for (var i = 0; i < widget.files.length; i++) {
        await widget.vaultRepository.importStagedFile(
          boxId: box.id,
          file: widget.files[i],
          parentFolderId: _selectedFolderId,
          deferRefresh: i < widget.files.length - 1,
        );
        importedAny = true;
        if (!mounted) return;
        setState(() => _savedCount = i + 1);
      }
      allSucceeded = true;
      if (mounted) widget.onCompleted();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error = VaultErrorFormatter.format(e);
      });
    } finally {
      if (importedAny && !allSucceeded) {
        unawaited(widget.vaultRepository.refreshBoxes().catchError((_) {}));
      }
    }
  }

  String _findFolderName(List<VaultFolderNode> nodes, String? id) {
    if (id == null) return 'Root';
    for (final n in nodes) {
      if (n.id == id) return n.name;
      final nested = _findFolderName(n.children, id);
      if (nested != 'Root') return nested;
    }
    return 'Root';
  }

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final boxes = widget.vaultRepository.boxes;
    final selected = _selectedBox;
    final biometry = widget.vaultRepository.capabilities.biometryKind;
    final count = widget.files.length;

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
            enabled: !_isSaving,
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
                  setState(() {
                    _selectedBoxId = b.id;
                    _selectedFolderId = null;
                    _selectedFolderLabel = 'Root';
                    _error = null;
                  });
                  _loadFolderTree();
                },
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (!selected.isUnlocked) ...[
          GlassPasswordField(
            controller: _passwordController,
            placeholder: 'Password',
            enabled: !_isUnlocking,
            shape: _capsuleShape,
            height: 52,
            padding: (selected.unlockPolicy.usesBiometric &&
                    biometry.isAvailable)
                ? const EdgeInsets.fromLTRB(18, 0, 7, 0)
                : const EdgeInsets.fromLTRB(18, 0, 12, 0),
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _unlockWithPassword(),
            extraTrailing: (selected.unlockPolicy.usesBiometric &&
                    biometry.isAvailable)
                ? GlassIconButton(
                    size: 38,
                    semanticLabel: biometry.displayName,
                    surfaceStyle: GlassSurfaceStyle.solid,
                    icon: AppTheme.biometryIcon(
                      biometry,
                      size: 19,
                      color: colors.labelSecondary,
                    ),
                    onPressed: _isUnlocking ? null : _unlockWithBiometric,
                  )
                : null,
          ),
        ] else ...[
          GlassButton.custom(
            height: 48,
            width: double.infinity,
            shape: _capsuleShape,
            surfaceStyle: GlassSurfaceStyle.solid,
            enabled: !_isSaving,
            onTap: () => setState(() => _folderPickerOpen = !_folderPickerOpen),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(
                children: [
                  GlassIcon.folder(size: 16, color: colors.labelPrimary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _selectedFolderLabel,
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
                    _folderPickerOpen
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: colors.labelSecondary,
                  ),
                ],
              ),
            ),
          ),
          if (_folderPickerOpen) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 220,
              child: BrowserNestedFolderPicker(
                headerTitle: 'Destination Folder',
                folderTree: _folderTree,
                onSelectFolder: (folderId) {
                  setState(() {
                    _selectedFolderId = folderId;
                    _selectedFolderLabel = _findFolderName(
                      _folderTree,
                      folderId,
                    );
                    _folderPickerOpen = false;
                  });
                },
                onCreateFolder: _createFolder,
              ),
            ),
          ],
        ],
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
          enabled: !_isUnlocking && !_isSaving,
          onTap: selected.isUnlocked ? _saveItems : _unlockWithPassword,
          child: _isUnlocking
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
                      : (_isSaving
                            ? 'Encrypting ${_savedCount < count ? _savedCount + 1 : count} of $count…'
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
  }
}
