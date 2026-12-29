import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../../i18n/strings.g.dart';
import '../../shared/localized_labels.dart';
import '../../shared/theme.dart';
import '../vault/box_catalog_controller.dart';
import '../vault/vault_item_action_dialogs.dart';
import 'box_settings_controller.dart';
import 'change_password_sheet.dart';

/// Per-box General, Security, Export & Delete settings screen with Light/Dark
/// parity, HIG top-left Back (`<`), and Tabletop / Book-Pose 2-pane splits.
@RoutePage()
class BoxSettingsView extends ConsumerStatefulWidget {
  const BoxSettingsView({super.key, required this.box, this.postureOverride});

  final BoxSummary box;
  final FoldPostureGeometry? postureOverride;

  @override
  ConsumerState<BoxSettingsView> createState() => _BoxSettingsViewState();
}

class _BoxSettingsViewState extends ConsumerState<BoxSettingsView> {
  final ScrollController _scrollController = ScrollController();
  bool _poppingForDelete = false;

  @override
  void didUpdateWidget(covariant BoxSettingsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.box.id != widget.box.id) {
      _poppingForDelete = false;
    }
  }

  void _handleBoxDeleted() {
    if (_poppingForDelete) return;
    _poppingForDelete = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop(true);
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _promptRename(BoxSummary activeBox) async {
    final tr = context.t;
    final next = await showBoxTextPromptDialog(
      context: context,
      boxId: activeBox.id,
      title: tr.boxSettings.renameBox,
      placeholder: tr.boxSettings.boxName,
      initialValue: activeBox.name,
      confirmLabel: tr.app.common.save,
    );
    if (next != null && next.trim().isNotEmpty && mounted) {
      await ref
          .read(boxSettingsControllerProvider(widget.box.id).notifier)
          .renameBox(next);
    }
  }

  Future<void> _openChangePassword() async {
    final tr = context.t;
    final controller = ref.read(
      boxSettingsControllerProvider(widget.box.id).notifier,
    );
    final changed = await showChangePasswordSheet(
      context: context,
      boxId: widget.box.id,
      onSubmit: controller.changePassword,
    );
    if (changed == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(tr.boxSettings.passwordUpdated)));
    }
  }

  Future<void> _confirmDelete(BoxSummary activeBox) async {
    final tr = context.t;
    final confirmed = await showBoxAlertConfirmation(
      context: context,
      boxId: activeBox.id,
      title: tr.boxSettings.deleteBoxConfirm.title(boxName: activeBox.name),
      message: tr.boxSettings.deleteBoxConfirm.message,
      confirmLabel: tr.boxSettings.deleteBox,
      destructive: true,
    );
    if (confirmed == true && mounted) {
      final deleted = await ref
          .read(boxSettingsControllerProvider(widget.box.id).notifier)
          .deleteBox();
      if (deleted && mounted) Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final boxId = widget.box.id;
    ref.listen<bool>(
      boxSettingsControllerProvider(boxId).select((s) => s.boxDeleted),
      (prev, next) {
        if (next) _handleBoxDeleted();
      },
    );

    final s = ref.watch(boxSettingsControllerProvider(boxId));
    final caps = ref.watch(vaultCapabilitiesProvider);
    final controller = ref.read(boxSettingsControllerProvider(boxId).notifier);
    final activeBox = s.box ?? widget.box;
    final fold = widget.postureOverride ?? FoldPostureGeometry.of(context);
    final localLabel = AppTheme.localDeviceLabel(context);

    final generalCard = _BoxGeneralCard(
      box: activeBox,
      sizeBytes: s.sizeBytes,
      localLabel: localLabel,
      syncStorageLabel: caps.localizedSyncStorageLabel(context.t),
      onRename: activeBox.isUnlocked ? () => _promptRename(activeBox) : null,
      onToggleStorage: activeBox.isUnlocked && caps.hasSyncedStorage
          ? () => controller.setStorageMode(
              activeBox.storageMode.isSynced
                  ? StorageMode.local
                  : caps.syncStorageMode,
            )
          : null,
    );

    final securityAndDanger = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BoxSecurityCard(
          box: activeBox,
          biometry: caps.biometryKind,
          onChangePassword: activeBox.isUnlocked ? _openChangePassword : null,
          onBiometricChanged:
              activeBox.isUnlocked && caps.biometryKind.isAvailable
              ? controller.setBiometricEnabled
              : null,
        ),
        const SizedBox(height: 22),
        _BoxActionsCard(
          isBusy: s.isBusy,
          onExport: controller.exportBox,
          onDelete: () => _confirmDelete(activeBox),
        ),
        if (s.errorMessage != null) ...[
          const SizedBox(height: 12),
          Text(
            s.errorMessage!,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: AppTheme.destructive),
          ),
        ],
      ],
    );

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const StudioAdaptiveBackdrop(),
          if (fold.isHalfOpened)
            _buildFoldSplitBody(
              context: context,
              fold: fold,
              title: activeBox.name,
              generalCard: generalCard,
              securityAndDanger: securityAndDanger,
            )
          else
            _buildSinglePaneBody(
              context: context,
              title: activeBox.name,
              generalCard: generalCard,
              securityAndDanger: securityAndDanger,
            ),
        ],
      ),
    );
  }

  Widget _buildFoldSplitBody({
    required BuildContext context,
    required FoldPostureGeometry fold,
    required String title,
    required Widget generalCard,
    required Widget securityAndDanger,
  }) {
    final pad = MediaQuery.paddingOf(context);
    final topSafe = AppTheme.topChromeSafeInset(context);
    return HingeSplitDeckLayout(
      postureOverride: fold,
      primaryPane: Padding(
        padding: EdgeInsets.fromLTRB(20, topSafe + 12, 20, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _BoxSettingsHeader(title: title),
            const SizedBox(height: 16),
            Expanded(child: SingleChildScrollView(child: generalCard)),
          ],
        ),
      ),
      secondaryDeck: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          fold.isBookHalfOpened ? topSafe + 16 : 16,
          20,
          pad.bottom + 20,
        ),
        child: securityAndDanger,
      ),
    );
  }

  Widget _buildSinglePaneBody({
    required BuildContext context,
    required String title,
    required Widget generalCard,
    required Widget securityAndDanger,
  }) {
    final topSafe = AppTheme.topChromeSafeInset(context);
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
                  padding: EdgeInsets.fromLTRB(20, topChromeH + 14, 20, 36),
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
              child: _BoxSettingsHeader(title: title),
            ),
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
    final labelPrimary = GlassTheme.colorsOf(context).labelPrimary;

    return Row(
      children: [
        GlassIconButton(
          semanticLabel: context.t.app.common.back,
          useOwnLayer: true,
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
    final colors = GlassTheme.colorsOf(context);
    final labelSecondary = colors.labelSecondary;
    final labelTertiary = colors.labelTertiary;
    final valueStyle = TextStyle(fontSize: 14.5, color: labelSecondary);
    final locationLabel = box.storageMode.isSynced
        ? syncStorageLabel
        : localLabel;

    final tr = context.t;
    return GlassGroupedSection(
      margin: EdgeInsets.zero,
      header: Text(tr.boxSettings.sections.general),
      children: [
        GlassListTile(
          title: Text(tr.app.common.name),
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
          title: Text(tr.boxSettings.location),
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
          title: Text(tr.app.common.size),
          trailing: Text(
            sizeBytes != null
                ? formatByteSize(sizeBytes!)
                : tr.app.common.unknownDash,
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
    final colors = GlassTheme.colorsOf(context);
    final labelSecondary = colors.labelSecondary;
    final labelTertiary = colors.labelTertiary;

    final tr = context.t;
    return GlassGroupedSection(
      margin: EdgeInsets.zero,
      header: Text(tr.boxSettings.sections.security),
      children: [
        GlassListTile(
          title: Text(tr.boxSettings.changePassword),
          trailing: Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: labelTertiary,
          ),
          onTap: onChangePassword,
        ),
        if (biometry.isAvailable)
          GlassListTile(
            title: Text(biometry.localizedName(tr)),
            trailing: GlassSwitch(
              value: box.unlockPolicy.usesBiometric,
              onChanged: onBiometricChanged,
            ),
            onTap: onBiometricChanged != null
                ? () => onBiometricChanged!(!box.unlockPolicy.usesBiometric)
                : null,
          ),
        GlassListTile(
          title: Text(tr.app.common.encryption),
          trailing: Text(
            tr.boxSettings.encryptionValue,
            style: TextStyle(fontSize: 14.5, color: labelSecondary),
          ),
        ),
      ],
    );
  }
}

class _BoxActionsCard extends StatelessWidget {
  const _BoxActionsCard({
    required this.isBusy,
    required this.onExport,
    required this.onDelete,
  });

  final bool isBusy;
  final VoidCallback onExport;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final labelTertiary = GlassTheme.colorsOf(context).labelTertiary;

    final tr = context.t;
    return GlassGroupedSection(
      margin: EdgeInsets.zero,
      children: [
        GlassListTile(
          title: Text(tr.boxSettings.exportBox),
          enabled: !isBusy,
          trailing: isBusy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: labelTertiary,
                ),
          onTap: isBusy ? null : onExport,
        ),
        GlassListTile(
          title: Text(
            tr.boxSettings.deleteBox,
            style: const TextStyle(
              color: AppTheme.destructive,
              fontWeight: FontWeight.w500,
            ),
          ),
          enabled: !isBusy,
          onTap: isBusy ? null : onDelete,
        ),
      ],
    );
  }
}
