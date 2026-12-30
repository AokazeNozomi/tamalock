import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/app_preferences.dart';
import '../../core/models/vault_models.dart';
import '../../i18n/strings.g.dart';
import '../../shared/localized_labels.dart';
import '../../shared/theme.dart';
import 'settings_model.dart';

/// Renders the `.insetGrouped` [GlassGroupedSection] cards for a single
/// [SettingsCategory] (used in both single-column compact view and 2-pane
/// Tabletop / Book-Pose split).
class SettingsCategoryCards extends StatelessWidget {
  const SettingsCategoryCards({
    super.key,
    required this.category,
    required this.preferences,
    required this.capabilities,
    required this.onThemeModeChanged,
    required this.onGlassOpticalProfileChanged,
    required this.onDeleteOriginalsChanged,
    required this.onAutoLockBackgroundChanged,
    required this.onLockOnFoldChanged,
    required this.onBlockScreenCaptureChanged,
    required this.onShowMediaInfoChanged,
    this.onPickSyncedFolder,
    this.onClearSyncedFolder,
  });

  final SettingsCategory category;
  final AppPreferences preferences;
  final VaultCapabilities capabilities;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final ValueChanged<GlassOpticalProfile> onGlassOpticalProfileChanged;
  final ValueChanged<bool> onDeleteOriginalsChanged;
  final ValueChanged<bool> onAutoLockBackgroundChanged;
  final ValueChanged<bool> onLockOnFoldChanged;
  final ValueChanged<bool> onBlockScreenCaptureChanged;
  final ValueChanged<bool> onShowMediaInfoChanged;
  final VoidCallback? onPickSyncedFolder;
  final VoidCallback? onClearSyncedFolder;

  @override
  Widget build(BuildContext context) {
    return switch (category) {
      SettingsCategory.general => _GeneralSettingsCard(
        preferences: preferences,
        capabilities: capabilities,
        onThemeModeChanged: onThemeModeChanged,
        onGlassOpticalProfileChanged: onGlassOpticalProfileChanged,
        onDeleteOriginalsChanged: onDeleteOriginalsChanged,
        onPickSyncedFolder: onPickSyncedFolder,
        onClearSyncedFolder: onClearSyncedFolder,
      ),
      SettingsCategory.security => _SecuritySettingsCard(
        preferences: preferences,
        capabilities: capabilities,
        onAutoLockBackgroundChanged: onAutoLockBackgroundChanged,
        onLockOnFoldChanged: onLockOnFoldChanged,
        onBlockScreenCaptureChanged: onBlockScreenCaptureChanged,
        onShowMediaInfoChanged: onShowMediaInfoChanged,
      ),
      SettingsCategory.about => const _AboutSettingsCard(),
    };
  }
}

class _GeneralSettingsCard extends StatelessWidget {
  const _GeneralSettingsCard({
    required this.preferences,
    required this.capabilities,
    required this.onThemeModeChanged,
    required this.onGlassOpticalProfileChanged,
    required this.onDeleteOriginalsChanged,
    this.onPickSyncedFolder,
    this.onClearSyncedFolder,
  });

  final AppPreferences preferences;
  final VaultCapabilities capabilities;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final ValueChanged<GlassOpticalProfile> onGlassOpticalProfileChanged;
  final ValueChanged<bool> onDeleteOriginalsChanged;
  final VoidCallback? onPickSyncedFolder;
  final VoidCallback? onClearSyncedFolder;

  static const _modes = [ThemeMode.system, ThemeMode.dark, ThemeMode.light];
  static const _glassProfiles = [
    GlassOpticalProfile.clear,
    GlassOpticalProfile.regular,
  ];

  static String _shortFolderName(String fullPath) {
    final normalized = fullPath.replaceAll('\\', '/');
    final parts = normalized.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return fullPath;
    if (parts.length == 1) return parts.first;
    return '${parts[parts.length - 2]}/${parts.last}';
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.t;
    final colors = GlassTheme.colorsOf(context);
    final labelPrimary = colors.labelPrimary;
    final labelSecondary = colors.labelSecondary;
    final labelTertiary = colors.labelTertiary;
    final segments = [
      GlassSegment(label: tr.settings.appearance.system),
      GlassSegment(label: tr.settings.appearance.dark),
      GlassSegment(label: tr.settings.appearance.light),
    ];
    final glassSegments = [
      GlassSegment(label: tr.settings.glassStyle.clear),
      GlassSegment(label: tr.settings.glassStyle.regular),
    ];
    final selectedIdx = _modes
        .indexOf(preferences.themeMode.toFlutterThemeMode())
        .clamp(0, 2);
    final glassIdx = _glassProfiles
        .indexOf(preferences.glassOpticalProfile.toGlassOpticalProfile())
        .clamp(0, 1);
    final syncedPath =
        capabilities.syncedFolderPath ?? preferences.syncedFolderPath;

    return GlassGroupedSection(
      margin: EdgeInsets.zero,
      header: Text(tr.settings.sections.general),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr.settings.appearance.title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  letterSpacing: -0.15,
                  color: labelPrimary,
                ),
              ),
              const SizedBox(height: 10),
              GlassSegmentedControl(
                segments: segments,
                selectedIndex: selectedIdx,
                height: 36,
                onSegmentSelected: (i) => onThemeModeChanged(_modes[i]),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr.settings.glassStyle.title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  letterSpacing: -0.15,
                  color: labelPrimary,
                ),
              ),
              const SizedBox(height: 10),
              GlassSegmentedControl(
                segments: glassSegments,
                selectedIndex: glassIdx,
                height: 36,
                onSegmentSelected: (i) =>
                    onGlassOpticalProfileChanged(_glassProfiles[i]),
              ),
            ],
          ),
        ),
        if (capabilities.supportsDeletePhotoOriginals)
          GlassListTile(
            title: Text(tr.settings.deleteOriginals.title),
            subtitle: Text(tr.settings.deleteOriginals.subtitle),
            trailing: GlassSwitch(
              value: preferences.deleteOriginalsByDefault,
              onChanged: onDeleteOriginalsChanged,
            ),
            onTap: () =>
                onDeleteOriginalsChanged(!preferences.deleteOriginalsByDefault),
          ),
        if (capabilities.supportsSyncedFolderConfig) ...[
          GlassListTile(
            title: Text(tr.settings.syncedFolder.title),
            subtitle: Text(
              syncedPath != null
                  ? _shortFolderName(syncedPath)
                  : tr.settings.syncedFolder.subtitleUnset,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  syncedPath != null
                      ? tr.settings.syncedFolder.change
                      : tr.settings.syncedFolder.choose,
                  style: TextStyle(fontSize: 14.5, color: labelSecondary),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: labelTertiary,
                ),
              ],
            ),
            onTap: onPickSyncedFolder,
          ),
          if (syncedPath != null && onClearSyncedFolder != null)
            GlassListTile(
              title: Text(
                tr.settings.syncedFolder.disconnect,
                style: const TextStyle(
                  color: AppTheme.destructive,
                  fontWeight: FontWeight.w500,
                ),
              ),
              onTap: onClearSyncedFolder,
            ),
        ] else
          GlassListTile(
            title: Text(tr.settings.iCloud.title),
            trailing: Text(
              capabilities.isICloudAvailable
                  ? tr.app.common.available
                  : tr.app.common.unavailable,
              style: TextStyle(fontSize: 14.5, color: labelSecondary),
            ),
          ),
      ],
    );
  }
}

class _SecuritySettingsCard extends StatelessWidget {
  const _SecuritySettingsCard({
    required this.preferences,
    required this.capabilities,
    required this.onAutoLockBackgroundChanged,
    required this.onLockOnFoldChanged,
    required this.onBlockScreenCaptureChanged,
    required this.onShowMediaInfoChanged,
  });

  final AppPreferences preferences;
  final VaultCapabilities capabilities;
  final ValueChanged<bool> onAutoLockBackgroundChanged;
  final ValueChanged<bool> onLockOnFoldChanged;
  final ValueChanged<bool> onBlockScreenCaptureChanged;
  final ValueChanged<bool> onShowMediaInfoChanged;

  @override
  Widget build(BuildContext context) {
    final tr = context.t;
    final labelSecondary = GlassTheme.colorsOf(context).labelSecondary;
    final valueStyle = TextStyle(fontSize: 14.5, color: labelSecondary);

    return GlassGroupedSection(
      margin: EdgeInsets.zero,
      header: Text(tr.settings.sections.security),
      children: [
        GlassListTile(
          title: Text(tr.settings.lockOnBackground.title),
          trailing: GlassSwitch(
            value: preferences.autoLockOnBackground,
            onChanged: onAutoLockBackgroundChanged,
          ),
          onTap: () =>
              onAutoLockBackgroundChanged(!preferences.autoLockOnBackground),
        ),
        if (capabilities.supportsFoldPostures)
          GlassListTile(
            title: Text(tr.settings.lockOnFold.title),
            subtitle: Text(tr.settings.lockOnFold.subtitle),
            trailing: GlassSwitch(
              value: preferences.lockOnFold,
              onChanged: onLockOnFoldChanged,
            ),
            onTap: () => onLockOnFoldChanged(!preferences.lockOnFold),
          ),
        if (capabilities.supportsScreenCaptureBlock)
          GlassListTile(
            title: Text(tr.settings.blockScreenshots.title),
            subtitle: Text(tr.settings.blockScreenshots.subtitle),
            trailing: GlassSwitch(
              value: preferences.blockScreenCapture,
              onChanged: onBlockScreenCaptureChanged,
            ),
            onTap: () =>
                onBlockScreenCaptureChanged(!preferences.blockScreenCapture),
          ),
        GlassListTile(
          title: Text(tr.settings.lockScreenMedia.title),
          subtitle: Text(tr.settings.lockScreenMedia.subtitle),
          trailing: GlassSwitch(
            value: preferences.showMediaInfoOnLockScreen,
            onChanged: onShowMediaInfoChanged,
          ),
          onTap: () =>
              onShowMediaInfoChanged(!preferences.showMediaInfoOnLockScreen),
        ),
        GlassListTile(
          title: Text(tr.app.common.encryption),
          trailing: Text(tr.settings.encryptionValue, style: valueStyle),
        ),
        GlassListTile(
          title: Text(tr.settings.keyDerivation.title),
          trailing: Text(tr.settings.keyDerivation.value, style: valueStyle),
        ),
        GlassListTile(
          title: Text(tr.settings.biometrics.title),
          trailing: Text(
            capabilities.biometryKind.isAvailable
                ? tr.settings.biometrics.hybridValue(
                    biometry: capabilities.biometryKind.localizedName(tr),
                  )
                : tr.app.common.unavailable,
            style: valueStyle,
          ),
        ),
      ],
    );
  }
}

class _AboutSettingsCard extends StatelessWidget {
  const _AboutSettingsCard();

  @override
  Widget build(BuildContext context) {
    final tr = context.t;
    final valueStyle = TextStyle(
      fontSize: 14.5,
      color: GlassTheme.colorsOf(context).labelSecondary,
    );
    return GlassGroupedSection(
      margin: EdgeInsets.zero,
      header: Text(tr.settings.sections.about),
      children: [
        GlassListTile(
          title: Text(tr.settings.acknowledgements.title),
          trailing: Text(tr.settings.acknowledgements.value, style: valueStyle),
        ),
        GlassListTile(
          title: Text(tr.settings.version.title),
          trailing: Text(tr.settings.version.value, style: valueStyle),
        ),
      ],
    );
  }
}
