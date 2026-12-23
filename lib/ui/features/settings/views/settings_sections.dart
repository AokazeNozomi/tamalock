import 'package:liquid_glass_kit/liquid_glass_kit.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/app_preferences.dart';
import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import '../view_models/settings_view_model.dart';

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
  static const _segments = [
    GlassSegment(label: 'System'),
    GlassSegment(label: 'Dark'),
    GlassSegment(label: 'Light'),
  ];
  static const _glassProfiles = [
    GlassOpticalProfile.clear,
    GlassOpticalProfile.regular,
  ];
  static const _glassSegments = [
    GlassSegment(label: 'Clear'),
    GlassSegment(label: 'Regular'),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);
    final labelSecondary = isDark
        ? AppTheme.labelSecondary
        : const Color(0xFF6E6E73);
    final labelTertiary = isDark
        ? AppTheme.labelTertiary
        : const Color(0xFF8E8E93);
    final selectedIdx = _modes.indexOf(preferences.themeMode).clamp(0, 2);
    final glassIdx = _glassProfiles
        .indexOf(preferences.glassOpticalProfile)
        .clamp(0, 1);
    final syncedPath = capabilities.syncedFolderPath ?? preferences.syncedFolderPath;

    return GlassGroupedSection(
      surfaceStyle: GlassSurfaceStyle.solid,
      margin: EdgeInsets.zero,
      header: const Text('GENERAL'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Appearance',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  letterSpacing: -0.15,
                  color: labelPrimary,
                ),
              ),
              const SizedBox(height: 10),
              GlassSegmentedControl(
                segments: _segments,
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
                'Glass Style',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  letterSpacing: -0.15,
                  color: labelPrimary,
                ),
              ),
              const SizedBox(height: 10),
              GlassSegmentedControl(
                segments: _glassSegments,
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
            title: const Text('Delete Originals After Import'),
            subtitle: const Text('Moves Photos to Recently Deleted'),
            trailing: GlassSwitch(
              value: preferences.deleteOriginalsByDefault,
              onChanged: onDeleteOriginalsChanged,
            ),
            onTap: () =>
                onDeleteOriginalsChanged(!preferences.deleteOriginalsByDefault),
          ),
        if (capabilities.supportsSyncedFolderConfig) ...[
          GlassListTile(
            title: const Text('Synced Folder'),
            subtitle: Text(
              syncedPath != null
                  ? _shortFolderName(syncedPath)
                  : 'Syncthing, OneDrive, Nextcloud, or iCloud Drive',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  syncedPath != null ? 'Change' : 'Choose…',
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
              title: const Text(
                'Disconnect Synced Folder',
                style: TextStyle(
                  color: AppTheme.destructive,
                  fontWeight: FontWeight.w500,
                ),
              ),
              onTap: onClearSyncedFolder,
            ),
        ] else
          GlassListTile(
            title: const Text('iCloud'),
            trailing: Text(
              capabilities.isICloudAvailable ? 'Available' : 'Unavailable',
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelSecondary = isDark
        ? AppTheme.labelSecondary
        : const Color(0xFF6E6E73);
    final valueStyle = TextStyle(fontSize: 14.5, color: labelSecondary);

    return GlassGroupedSection(
      surfaceStyle: GlassSurfaceStyle.solid,
      margin: EdgeInsets.zero,
      header: const Text('SECURITY'),
      children: [
        GlassListTile(
          title: const Text('Lock on Background'),
          trailing: GlassSwitch(
            value: preferences.autoLockOnBackground,
            onChanged: onAutoLockBackgroundChanged,
          ),
          onTap: () =>
              onAutoLockBackgroundChanged(!preferences.autoLockOnBackground),
        ),
        if (capabilities.supportsFoldPostures)
          GlassListTile(
            title: const Text('Lock on Fold'),
            subtitle: const Text(
              'Locks boxes when folding shut to cover display',
            ),
            trailing: GlassSwitch(
              value: preferences.lockOnFold,
              onChanged: onLockOnFoldChanged,
            ),
            onTap: () => onLockOnFoldChanged(!preferences.lockOnFold),
          ),
        if (capabilities.supportsScreenCaptureBlock)
          GlassListTile(
            title: const Text('Block Screenshots & Capture'),
            subtitle: const Text(
              'Hides window from screenshots, screen sharing, and task switcher',
            ),
            trailing: GlassSwitch(
              value: preferences.blockScreenCapture,
              onChanged: onBlockScreenCaptureChanged,
            ),
            onTap: () =>
                onBlockScreenCaptureChanged(!preferences.blockScreenCapture),
          ),
        GlassListTile(
          title: const Text('Show Media Info on Lock Screen'),
          subtitle: const Text('Redacts audio titles & artwork when off'),
          trailing: GlassSwitch(
            value: preferences.showMediaInfoOnLockScreen,
            onChanged: onShowMediaInfoChanged,
          ),
          onTap: () =>
              onShowMediaInfoChanged(!preferences.showMediaInfoOnLockScreen),
        ),
        GlassListTile(
          title: const Text('Encryption'),
          trailing: Text('Post-Quantum v2', style: valueStyle),
        ),
        GlassListTile(
          title: const Text('Key Derivation'),
          trailing: Text('Argon2id + ML-KEM-1024', style: valueStyle),
        ),
        GlassListTile(
          title: const Text('Biometrics'),
          trailing: Text(
            capabilities.biometryKind.isAvailable
                ? '${capabilities.biometryKind.displayName} · Hybrid PQ'
                : 'Unavailable',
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final valueStyle = TextStyle(
      fontSize: 14.5,
      color: isDark ? AppTheme.labelSecondary : const Color(0xFF6E6E73),
    );
    return GlassGroupedSection(
      surfaceStyle: GlassSurfaceStyle.solid,
      margin: EdgeInsets.zero,
      header: const Text('ABOUT'),
      children: [
        GlassListTile(
          title: const Text('Acknowledgements'),
          trailing: Text('Aidoku', style: valueStyle),
        ),
        GlassListTile(
          title: const Text('Version'),
          trailing: Text('Tamalock 2.0', style: valueStyle),
        ),
      ],
    );
  }
}
