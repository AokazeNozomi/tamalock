import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

/// Immutable non-sensitive application preferences persisted in App Group
/// `UserDefaults` on Apple platforms (shared with `PrivacyOverlay.swift`,
/// `TamalockShareExtension`, and `TamalockFileProviderUI`) and local storage
/// elsewhere.
@immutable
class AppPreferences {
  const AppPreferences({
    this.themeMode = ThemeMode.dark,
    this.glassOpticalProfile = GlassOpticalProfile.regular,
    this.autoLockOnBackground = true,
    this.lockOnFold = true,
    this.blockScreenCapture = true,
    this.deleteOriginalsByDefault = true,
    this.mangaPagesGridColumns = 6,
    this.showMediaInfoOnLockScreen = false,
    this.readerDefaultsJson,
    this.syncedFolderPath,
  });

  final ThemeMode themeMode;
  final GlassOpticalProfile glassOpticalProfile;
  final bool autoLockOnBackground;
  final bool lockOnFold;
  final bool blockScreenCapture;
  final bool deleteOriginalsByDefault;
  final int mangaPagesGridColumns;
  final bool showMediaInfoOnLockScreen;
  final String? readerDefaultsJson;
  final String? syncedFolderPath;

  static const String keyThemeMode = 'pref.themeMode';
  static const String keyGlassOpticalProfile = 'pref.glassOpticalProfile';
  static const String keyAutoLockOnBackground = 'pref.autoLockOnBackground';
  static const String keyLockOnFold = 'pref.lockOnFold';
  static const String keyBlockScreenCapture = 'pref.blockScreenCapture';
  static const String keyDeleteOriginals = 'pref.deleteOriginalsByDefault';
  static const String keyMangaGridColumns = 'pref.mangaPagesGridColumns';
  static const String keyShowMediaInfoOnLockScreen =
      'pref.showMediaInfoOnLockScreen';
  static const String keyReaderDefaultsJson = 'pref.readerDefaultsJson';
  static const String keySyncedFolderPath = 'pref.syncedFolderPath';

  AppPreferences copyWith({
    ThemeMode? themeMode,
    GlassOpticalProfile? glassOpticalProfile,
    bool? autoLockOnBackground,
    bool? lockOnFold,
    bool? blockScreenCapture,
    bool? deleteOriginalsByDefault,
    int? mangaPagesGridColumns,
    bool? showMediaInfoOnLockScreen,
    String? readerDefaultsJson,
    bool clearReaderDefaultsJson = false,
    String? syncedFolderPath,
    bool clearSyncedFolderPath = false,
  }) {
    return AppPreferences(
      themeMode: themeMode ?? this.themeMode,
      glassOpticalProfile: glassOpticalProfile ?? this.glassOpticalProfile,
      autoLockOnBackground: autoLockOnBackground ?? this.autoLockOnBackground,
      lockOnFold: lockOnFold ?? this.lockOnFold,
      blockScreenCapture: blockScreenCapture ?? this.blockScreenCapture,
      deleteOriginalsByDefault:
          deleteOriginalsByDefault ?? this.deleteOriginalsByDefault,
      mangaPagesGridColumns:
          (mangaPagesGridColumns ?? this.mangaPagesGridColumns).clamp(4, 8),
      showMediaInfoOnLockScreen:
          showMediaInfoOnLockScreen ?? this.showMediaInfoOnLockScreen,
      readerDefaultsJson: clearReaderDefaultsJson
          ? null
          : (readerDefaultsJson ?? this.readerDefaultsJson),
      syncedFolderPath: clearSyncedFolderPath
          ? null
          : (syncedFolderPath ?? this.syncedFolderPath),
    );
  }

  static ThemeMode themeModeFromWire(String? raw) => switch (raw) {
    'system' => ThemeMode.system,
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.dark,
  };

  static String themeModeToWire(ThemeMode mode) => switch (mode) {
    ThemeMode.system => 'system',
    ThemeMode.light => 'light',
    ThemeMode.dark => 'dark',
  };

  static GlassOpticalProfile glassOpticalProfileFromWire(String? raw) =>
      switch (raw) {
        'clear' => GlassOpticalProfile.clear,
        _ => GlassOpticalProfile.regular,
      };

  static String glassOpticalProfileToWire(GlassOpticalProfile profile) =>
      switch (profile) {
        GlassOpticalProfile.clear => 'clear',
        GlassOpticalProfile.regular => 'regular',
      };

  factory AppPreferences.fromMap(Map<dynamic, dynamic> map) {
    final rawSynced = map[keySyncedFolderPath] as String?;
    return AppPreferences(
      themeMode: themeModeFromWire(map[keyThemeMode] as String?),
      glassOpticalProfile: glassOpticalProfileFromWire(
        map[keyGlassOpticalProfile] as String?,
      ),
      autoLockOnBackground:
          (map[keyAutoLockOnBackground] as bool?) ?? true,
      lockOnFold: (map[keyLockOnFold] as bool?) ?? true,
      blockScreenCapture: (map[keyBlockScreenCapture] as bool?) ?? true,
      deleteOriginalsByDefault:
          (map[keyDeleteOriginals] as bool?) ?? true,
      mangaPagesGridColumns:
          ((map[keyMangaGridColumns] as num?)?.toInt() ?? 6).clamp(4, 8),
      showMediaInfoOnLockScreen:
          (map[keyShowMediaInfoOnLockScreen] as bool?) ?? false,
      readerDefaultsJson: map[keyReaderDefaultsJson] as String?,
      syncedFolderPath:
          rawSynced != null && rawSynced.trim().isNotEmpty ? rawSynced : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AppPreferences &&
      other.themeMode == themeMode &&
      other.glassOpticalProfile == glassOpticalProfile &&
      other.autoLockOnBackground == autoLockOnBackground &&
      other.lockOnFold == lockOnFold &&
      other.blockScreenCapture == blockScreenCapture &&
      other.deleteOriginalsByDefault == deleteOriginalsByDefault &&
      other.mangaPagesGridColumns == mangaPagesGridColumns &&
      other.showMediaInfoOnLockScreen == showMediaInfoOnLockScreen &&
      other.readerDefaultsJson == readerDefaultsJson &&
      other.syncedFolderPath == syncedFolderPath;

  @override
  int get hashCode => Object.hash(
    themeMode,
    glassOpticalProfile,
    autoLockOnBackground,
    lockOnFold,
    blockScreenCapture,
    deleteOriginalsByDefault,
    mangaPagesGridColumns,
    showMediaInfoOnLockScreen,
    readerDefaultsJson,
    syncedFolderPath,
  );
}
