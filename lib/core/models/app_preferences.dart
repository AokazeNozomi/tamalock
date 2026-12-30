import 'package:dart_mappable/dart_mappable.dart';

part 'app_preferences.mapper.dart';

/// Ensures non-empty trimmed strings decode to `null` when blank/whitespace.
final class TrimNullableStringHook extends MappingHook {
  const TrimNullableStringHook();

  @override
  Object? beforeDecode(Object? value) {
    if (value is! String) return value;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

/// Clamps `mangaPagesGridColumns` to the valid `[4, 8]` layout range on decode.
final class ClampGridColumnsHook extends MappingHook {
  const ClampGridColumnsHook();

  @override
  Object? beforeDecode(Object? value) {
    if (value is num) return value.toInt().clamp(4, 8);
    return 6;
  }
}

/// Pure-Dart theme selection persisted in `AppPreferences` without importing
/// Flutter/Material UI kits into `lib/core/`.
@MappableEnum(defaultValue: AppThemeMode.dark)
enum AppThemeMode {
  @MappableValue('system')
  system('system'),
  @MappableValue('light')
  light('light'),
  @MappableValue('dark')
  dark('dark');

  const AppThemeMode(this.wireValue);
  final String wireValue;

  static AppThemeMode fromWire(String? raw) => switch (raw) {
    'system' => AppThemeMode.system,
    'light' => AppThemeMode.light,
    'dark' => AppThemeMode.dark,
    _ => AppThemeMode.dark,
  };
}

/// Pure-Dart optical glass profile selection persisted in `AppPreferences`
/// without importing `liquid_glass_suite` into `lib/core/`.
@MappableEnum(defaultValue: AppGlassProfile.regular)
enum AppGlassProfile {
  @MappableValue('clear')
  clear('clear'),
  @MappableValue('regular')
  regular('regular');

  const AppGlassProfile(this.wireValue);
  final String wireValue;

  static AppGlassProfile fromWire(String? raw) => switch (raw) {
    'clear' => AppGlassProfile.clear,
    _ => AppGlassProfile.regular,
  };
}

/// Immutable non-sensitive application preferences persisted in App Group
/// `UserDefaults` on Apple platforms and `shared_preferences` elsewhere.
@MappableClass()
class AppPreferences with AppPreferencesMappable {
  const AppPreferences({
    this.themeMode = AppThemeMode.dark,
    this.glassOpticalProfile = AppGlassProfile.regular,
    this.autoLockOnBackground = true,
    this.lockOnFold = true,
    this.blockScreenCapture = true,
    this.deleteOriginalsByDefault = true,
    this.mangaPagesGridColumns = 6,
    this.showMediaInfoOnLockScreen = false,
    this.readerDefaultsJson,
    this.syncedFolderPath,
    this.syncedFolderDisabled = false,
  });

  @MappableField(key: keyThemeMode)
  final AppThemeMode themeMode;

  @MappableField(key: keyGlassOpticalProfile)
  final AppGlassProfile glassOpticalProfile;

  @MappableField(key: keyAutoLockOnBackground)
  final bool autoLockOnBackground;

  @MappableField(key: keyLockOnFold)
  final bool lockOnFold;

  @MappableField(key: keyBlockScreenCapture)
  final bool blockScreenCapture;

  @MappableField(key: keyDeleteOriginals)
  final bool deleteOriginalsByDefault;

  @MappableField(key: keyMangaGridColumns, hook: ClampGridColumnsHook())
  final int mangaPagesGridColumns;

  @MappableField(key: keyShowMediaInfoOnLockScreen)
  final bool showMediaInfoOnLockScreen;

  @MappableField(key: keyReaderDefaultsJson)
  final String? readerDefaultsJson;

  @MappableField(key: keySyncedFolderPath, hook: TrimNullableStringHook())
  final String? syncedFolderPath;

  @MappableField(key: keySyncedFolderDisabled)
  final bool syncedFolderDisabled;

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
  static const String keySyncedFolderDisabled = 'pref.syncedFolderDisabled';

  static AppPreferences fromMap(Map<dynamic, dynamic> map) =>
      AppPreferencesMapper.fromMap(Map<String, dynamic>.from(map));
}
