import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/vault_repository.dart';
import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import '../view_models/box_settings_view_model.dart';
import 'change_password_sheet.dart';

/// Per-box General, Security, Export & Delete settings screen with Light/Dark
/// parity, HIG top-left Back (`<`), and Tabletop / Book-Pose 2-pane splits.
class BoxSettingsView extends StatefulWidget {
  const BoxSettingsView({
    super.key,
    required this.vaultRepository,
    required this.box,
    this.postureOverride,
  });

  final VaultRepository vaultRepository;
  final BoxSummary box;
  final FoldPostureGeometry? postureOverride;

  @override
  State<BoxSettingsView> createState() => _BoxSettingsViewState();
}

class _BoxSettingsViewState extends State<BoxSettingsView> {
  late final BoxSettingsViewModel _vm;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _vm = BoxSettingsViewModel(
      vaultRepository: widget.vaultRepository,
      initialBox: widget.box,
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _vm.dispose();
    super.dispose();
  }

  Future<void> _promptRename() async {
    final next = await showGlassTextPromptDialog(
      context: context,
      title: 'Rename Box',
      placeholder: 'Box Name',
      initialValue: _vm.state.box.name,
      confirmLabel: 'Save',
    );
    if (next != null && next.trim().isNotEmpty) {
      await _vm.renameBox(next);
    }
  }

  Future<void> _openChangePassword() async {
    final changed = await showChangePasswordSheet(
      context: context,
      onSubmit: _vm.changePassword,
    );
    if (changed == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Password updated')));
    }
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showGlassConfirmDialog(
      context: context,
      title: 'Delete "${_vm.state.box.name}"?',
      message:
          'Permanently deletes this encrypted box and all items inside. This cannot be undone.',
      confirmLabel: 'Delete Box',
      destructive: true,
    );
    if (confirmed == true) {
      final deleted = await _vm.deleteBox();
      if (deleted && mounted) Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fold = widget.postureOverride ?? FoldPostureGeometry.of(context);
    final localLabel = AppTheme.localDeviceLabel(context);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const StudioAdaptiveBackdrop(),
          ListenableBuilder(
            listenable: _vm,
            builder: (context, _) {
              final s = _vm.state;
              final generalCard = _BoxGeneralCard(
                box: s.box,
                sizeBytes: s.sizeBytes,
                localLabel: localLabel,
                syncStorageLabel: _vm.capabilities.syncStorageLabel,
                onRename: s.box.isUnlocked ? _promptRename : null,
                onToggleStorage:
                    s.box.isUnlocked && _vm.capabilities.hasSyncedStorage
                    ? () => _vm.setStorageMode(
                        s.box.storageMode.isSynced
                            ? StorageMode.local
                            : _vm.capabilities.syncStorageMode,
                      )
                    : null,
              );
              final securityAndDanger = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _BoxSecurityCard(
                    box: s.box,
                    biometry: _vm.capabilities.biometryKind,
                    onChangePassword: s.box.isUnlocked
                        ? _openChangePassword
                        : null,
                    onBiometricChanged:
                        s.box.isUnlocked &&
                            _vm.capabilities.biometryKind.isAvailable
                        ? _vm.setBiometricEnabled
                        : null,
                  ),
                  const SizedBox(height: 22),
                  _BoxActionsCard(
                    onExport: _vm.exportBox,
                    onDelete: _confirmDelete,
                  ),
                  if (s.errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      s.errorMessage!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppTheme.destructive,
                      ),
                    ),
                  ],
                ],
              );

              if (fold.isHalfOpened) {
                final pad = MediaQuery.paddingOf(context);
                return HingeSplitDeckLayout(
                  postureOverride: fold,
                  primaryPane: Padding(
                    padding: EdgeInsets.fromLTRB(20, pad.top + 12, 20, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _BoxSettingsHeader(title: s.box.name),
                        const SizedBox(height: 16),
                        Expanded(
                          child: SingleChildScrollView(child: generalCard),
                        ),
                      ],
                    ),
                  ),
                  secondaryDeck: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      fold.isBookHalfOpened ? pad.top + 16 : 16,
                      20,
                      pad.bottom + 20,
                    ),
                    child: securityAndDanger,
                  ),
                );
              }

              final topSafe = MediaQuery.paddingOf(context).top;
              final topChromeH = topSafe + 68.0;
              return SafeArea(
                top: false,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
                        child: GlassScrollEdgeEffect(
                          style: GlassScrollEdgeStyle.blur,
                          fadeBottom: false,
                          topFadeHeight: topChromeH + 18,
                          maxSigma: 12,
                          child: ListView(
                            controller: _scrollController,
                            padding: EdgeInsets.fromLTRB(
                              20,
                              topChromeH + 14,
                              20,
                              36,
                            ),
                            children: [
                              generalCard,
                              const SizedBox(height: 22),
                              securityAndDanger,
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: topSafe,
                      left: 0,
                      right: 0,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                        child: _BoxSettingsHeader(title: s.box.name),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _BoxSettingsHeader extends StatelessWidget {
  const _BoxSettingsHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);

    return Row(
      children: [
        GlassIconButton(
          semanticLabel: 'Back',
          useOwnLayer: true,
          quality: GlassQuality.premium,
          icon: GlassIcon.chevronLeft(size: 18, color: labelPrimary),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.6,
              color: labelPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

class _BoxGeneralCard extends StatelessWidget {
  const _BoxGeneralCard({
    required this.box,
    required this.sizeBytes,
    required this.localLabel,
    required this.syncStorageLabel,
    this.onRename,
    this.onToggleStorage,
  });

  final BoxSummary box;
  final int? sizeBytes;
  final String localLabel;
  final String syncStorageLabel;
  final VoidCallback? onRename;
  final VoidCallback? onToggleStorage;

  @override
  Widget build(BuildContext context) {
    final colors = AdaptiveGlassColors.of(context);
    final labelSecondary = colors.labelSecondary;
    final labelTertiary = colors.labelTertiary;
    final valueStyle = TextStyle(fontSize: 14.5, color: labelSecondary);
    final locationLabel = box.storageMode.isSynced
        ? syncStorageLabel
        : localLabel;

    return GlassGroupedSection(
      surfaceStyle: GlassSurfaceStyle.solid,
      margin: EdgeInsets.zero,
      header: const Text('GENERAL'),
      children: [
        GlassListTile(
          title: const Text('Name'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(box.name, style: valueStyle),
              if (onRename != null) ...[
                const SizedBox(width: 6),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: labelTertiary,
                ),
              ],
            ],
          ),
          onTap: onRename,
        ),
        GlassListTile(
          title: const Text('Location'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(locationLabel, style: valueStyle),
              if (onToggleStorage != null) ...[
                const SizedBox(width: 6),
                Icon(Icons.swap_horiz_rounded, size: 18, color: labelTertiary),
              ],
            ],
          ),
          onTap: onToggleStorage,
        ),
        GlassListTile(
          title: const Text('Size'),
          trailing: Text(
            sizeBytes != null ? formatByteSize(sizeBytes!) : '—',
            style: valueStyle,
          ),
        ),
      ],
    );
  }
}

class _BoxSecurityCard extends StatelessWidget {
  const _BoxSecurityCard({
    required this.box,
    required this.biometry,
    this.onChangePassword,
    this.onBiometricChanged,
  });

  final BoxSummary box;
  final BiometryKind biometry;
  final VoidCallback? onChangePassword;
  final ValueChanged<bool>? onBiometricChanged;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelSecondary = isDark
        ? AppTheme.labelSecondary
        : const Color(0xFF6E6E73);
    final labelTertiary = isDark
        ? AppTheme.labelTertiary
        : const Color(0xFF8E8E93);

    return GlassGroupedSection(
      surfaceStyle: GlassSurfaceStyle.solid,
      margin: EdgeInsets.zero,
      header: const Text('SECURITY'),
      children: [
        GlassListTile(
          title: const Text('Change Password'),
          trailing: Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: labelTertiary,
          ),
          onTap: onChangePassword,
        ),
        if (biometry.isAvailable)
          GlassListTile(
            title: Text(biometry.displayName),
            trailing: GlassSwitch(
              value: box.unlockPolicy.usesBiometric,
              onChanged: onBiometricChanged,
            ),
            onTap: onBiometricChanged != null
                ? () => onBiometricChanged!(!box.unlockPolicy.usesBiometric)
                : null,
          ),
        GlassListTile(
          title: const Text('Encryption'),
          trailing: Text(
            'Post-Quantum',
            style: TextStyle(fontSize: 14.5, color: labelSecondary),
          ),
        ),
      ],
    );
  }
}

class _BoxActionsCard extends StatelessWidget {
  const _BoxActionsCard({required this.onExport, required this.onDelete});

  final VoidCallback onExport;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelTertiary = isDark
        ? AppTheme.labelTertiary
        : const Color(0xFF8E8E93);

    return GlassGroupedSection(
      surfaceStyle: GlassSurfaceStyle.solid,
      margin: EdgeInsets.zero,
      children: [
        GlassListTile(
          title: const Text('Export Box'),
          trailing: Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: labelTertiary,
          ),
          onTap: onExport,
        ),
        GlassListTile(
          title: const Text(
            'Delete Box',
            style: TextStyle(
              color: AppTheme.destructive,
              fontWeight: FontWeight.w500,
            ),
          ),
          onTap: onDelete,
        ),
      ],
    );
  }
}
