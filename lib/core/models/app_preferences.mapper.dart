// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'app_preferences.dart';

class AppThemeModeMapper extends EnumMapper<AppThemeMode> {
  AppThemeModeMapper._();

  static AppThemeModeMapper? _instance;
  static AppThemeModeMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AppThemeModeMapper._());
    }
    return _instance!;
  }

  static AppThemeMode fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  AppThemeMode decode(dynamic value) {
    switch (value) {
      case 'system':
        return AppThemeMode.system;
      case 'light':
        return AppThemeMode.light;
      case 'dark':
        return AppThemeMode.dark;
      default:
        return AppThemeMode.values[2];
    }
  }

  @override
  dynamic encode(AppThemeMode self) {
    switch (self) {
      case AppThemeMode.system:
        return 'system';
      case AppThemeMode.light:
        return 'light';
      case AppThemeMode.dark:
        return 'dark';
    }
  }
}

extension AppThemeModeMapperExtension on AppThemeMode {
  dynamic toValue() {
    AppThemeModeMapper.ensureInitialized();
    return MapperContainer.globals.toValue<AppThemeMode>(this);
  }
}

class AppGlassProfileMapper extends EnumMapper<AppGlassProfile> {
  AppGlassProfileMapper._();

  static AppGlassProfileMapper? _instance;
  static AppGlassProfileMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AppGlassProfileMapper._());
    }
    return _instance!;
  }

  static AppGlassProfile fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  AppGlassProfile decode(dynamic value) {
    switch (value) {
      case 'clear':
        return AppGlassProfile.clear;
      case 'regular':
        return AppGlassProfile.regular;
      default:
        return AppGlassProfile.values[1];
    }
  }

  @override
  dynamic encode(AppGlassProfile self) {
    switch (self) {
      case AppGlassProfile.clear:
        return 'clear';
      case AppGlassProfile.regular:
        return 'regular';
    }
  }
}

extension AppGlassProfileMapperExtension on AppGlassProfile {
  dynamic toValue() {
    AppGlassProfileMapper.ensureInitialized();
    return MapperContainer.globals.toValue<AppGlassProfile>(this);
  }
}

class AppPreferencesMapper extends ClassMapperBase<AppPreferences> {
  AppPreferencesMapper._();

  static AppPreferencesMapper? _instance;
  static AppPreferencesMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AppPreferencesMapper._());
      AppThemeModeMapper.ensureInitialized();
      AppGlassProfileMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'AppPreferences';

  static AppThemeMode _$themeMode(AppPreferences v) => v.themeMode;
  static const Field<AppPreferences, AppThemeMode> _f$themeMode = Field(
    'themeMode',
    _$themeMode,
    key: r'pref.themeMode',
    opt: true,
    def: AppThemeMode.dark,
  );
  static AppGlassProfile _$glassOpticalProfile(AppPreferences v) =>
      v.glassOpticalProfile;
  static const Field<AppPreferences, AppGlassProfile> _f$glassOpticalProfile =
      Field(
        'glassOpticalProfile',
        _$glassOpticalProfile,
        key: r'pref.glassOpticalProfile',
        opt: true,
        def: AppGlassProfile.regular,
      );
  static bool _$autoLockOnBackground(AppPreferences v) =>
      v.autoLockOnBackground;
  static const Field<AppPreferences, bool> _f$autoLockOnBackground = Field(
    'autoLockOnBackground',
    _$autoLockOnBackground,
    key: r'pref.autoLockOnBackground',
    opt: true,
    def: true,
  );
  static bool _$lockOnFold(AppPreferences v) => v.lockOnFold;
  static const Field<AppPreferences, bool> _f$lockOnFold = Field(
    'lockOnFold',
    _$lockOnFold,
    key: r'pref.lockOnFold',
    opt: true,
    def: true,
  );
  static bool _$blockScreenCapture(AppPreferences v) => v.blockScreenCapture;
  static const Field<AppPreferences, bool> _f$blockScreenCapture = Field(
    'blockScreenCapture',
    _$blockScreenCapture,
    key: r'pref.blockScreenCapture',
    opt: true,
    def: true,
  );
  static bool _$deleteOriginalsByDefault(AppPreferences v) =>
      v.deleteOriginalsByDefault;
  static const Field<AppPreferences, bool> _f$deleteOriginalsByDefault = Field(
    'deleteOriginalsByDefault',
    _$deleteOriginalsByDefault,
    key: r'pref.deleteOriginalsByDefault',
    opt: true,
    def: true,
  );
  static int _$mangaPagesGridColumns(AppPreferences v) =>
      v.mangaPagesGridColumns;
  static const Field<AppPreferences, int> _f$mangaPagesGridColumns = Field(
    'mangaPagesGridColumns',
    _$mangaPagesGridColumns,
    key: r'pref.mangaPagesGridColumns',
    opt: true,
    def: 6,
    hook: ClampGridColumnsHook(),
  );
  static bool _$showMediaInfoOnLockScreen(AppPreferences v) =>
      v.showMediaInfoOnLockScreen;
  static const Field<AppPreferences, bool> _f$showMediaInfoOnLockScreen = Field(
    'showMediaInfoOnLockScreen',
    _$showMediaInfoOnLockScreen,
    key: r'pref.showMediaInfoOnLockScreen',
    opt: true,
    def: false,
  );
  static String? _$readerDefaultsJson(AppPreferences v) => v.readerDefaultsJson;
  static const Field<AppPreferences, String> _f$readerDefaultsJson = Field(
    'readerDefaultsJson',
    _$readerDefaultsJson,
    key: r'pref.readerDefaultsJson',
    opt: true,
  );
  static String? _$syncedFolderPath(AppPreferences v) => v.syncedFolderPath;
  static const Field<AppPreferences, String> _f$syncedFolderPath = Field(
    'syncedFolderPath',
    _$syncedFolderPath,
    key: r'pref.syncedFolderPath',
    opt: true,
    hook: TrimNullableStringHook(),
  );
  static bool _$syncedFolderDisabled(AppPreferences v) =>
      v.syncedFolderDisabled;
  static const Field<AppPreferences, bool> _f$syncedFolderDisabled = Field(
    'syncedFolderDisabled',
    _$syncedFolderDisabled,
    key: r'pref.syncedFolderDisabled',
    opt: true,
    def: false,
  );

  @override
  final MappableFields<AppPreferences> fields = const {
    #themeMode: _f$themeMode,
    #glassOpticalProfile: _f$glassOpticalProfile,
    #autoLockOnBackground: _f$autoLockOnBackground,
    #lockOnFold: _f$lockOnFold,
    #blockScreenCapture: _f$blockScreenCapture,
    #deleteOriginalsByDefault: _f$deleteOriginalsByDefault,
    #mangaPagesGridColumns: _f$mangaPagesGridColumns,
    #showMediaInfoOnLockScreen: _f$showMediaInfoOnLockScreen,
    #readerDefaultsJson: _f$readerDefaultsJson,
    #syncedFolderPath: _f$syncedFolderPath,
    #syncedFolderDisabled: _f$syncedFolderDisabled,
  };

  static AppPreferences _instantiate(DecodingData data) {
    return AppPreferences(
      themeMode: data.dec(_f$themeMode),
      glassOpticalProfile: data.dec(_f$glassOpticalProfile),
      autoLockOnBackground: data.dec(_f$autoLockOnBackground),
      lockOnFold: data.dec(_f$lockOnFold),
      blockScreenCapture: data.dec(_f$blockScreenCapture),
      deleteOriginalsByDefault: data.dec(_f$deleteOriginalsByDefault),
      mangaPagesGridColumns: data.dec(_f$mangaPagesGridColumns),
      showMediaInfoOnLockScreen: data.dec(_f$showMediaInfoOnLockScreen),
      readerDefaultsJson: data.dec(_f$readerDefaultsJson),
      syncedFolderPath: data.dec(_f$syncedFolderPath),
      syncedFolderDisabled: data.dec(_f$syncedFolderDisabled),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static AppPreferences fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<AppPreferences>(map);
  }

  static AppPreferences fromJson(String json) {
    return ensureInitialized().decodeJson<AppPreferences>(json);
  }
}

mixin AppPreferencesMappable {
  String toJson() {
    return AppPreferencesMapper.ensureInitialized().encodeJson<AppPreferences>(
      this as AppPreferences,
    );
  }

  Map<String, dynamic> toMap() {
    return AppPreferencesMapper.ensureInitialized().encodeMap<AppPreferences>(
      this as AppPreferences,
    );
  }

  AppPreferencesCopyWith<AppPreferences, AppPreferences, AppPreferences>
  get copyWith => _AppPreferencesCopyWithImpl<AppPreferences, AppPreferences>(
    this as AppPreferences,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return AppPreferencesMapper.ensureInitialized().stringifyValue(
      this as AppPreferences,
    );
  }

  @override
  bool operator ==(Object other) {
    return AppPreferencesMapper.ensureInitialized().equalsValue(
      this as AppPreferences,
      other,
    );
  }

  @override
  int get hashCode {
    return AppPreferencesMapper.ensureInitialized().hashValue(
      this as AppPreferences,
    );
  }
}

extension AppPreferencesValueCopy<$R, $Out>
    on ObjectCopyWith<$R, AppPreferences, $Out> {
  AppPreferencesCopyWith<$R, AppPreferences, $Out> get $asAppPreferences =>
      $base.as((v, t, t2) => _AppPreferencesCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class AppPreferencesCopyWith<$R, $In extends AppPreferences, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    AppThemeMode? themeMode,
    AppGlassProfile? glassOpticalProfile,
    bool? autoLockOnBackground,
    bool? lockOnFold,
    bool? blockScreenCapture,
    bool? deleteOriginalsByDefault,
    int? mangaPagesGridColumns,
    bool? showMediaInfoOnLockScreen,
    String? readerDefaultsJson,
    String? syncedFolderPath,
    bool? syncedFolderDisabled,
  });
  AppPreferencesCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _AppPreferencesCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, AppPreferences, $Out>
    implements AppPreferencesCopyWith<$R, AppPreferences, $Out> {
  _AppPreferencesCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<AppPreferences> $mapper =
      AppPreferencesMapper.ensureInitialized();
  @override
  $R call({
    AppThemeMode? themeMode,
    AppGlassProfile? glassOpticalProfile,
    bool? autoLockOnBackground,
    bool? lockOnFold,
    bool? blockScreenCapture,
    bool? deleteOriginalsByDefault,
    int? mangaPagesGridColumns,
    bool? showMediaInfoOnLockScreen,
    Object? readerDefaultsJson = $none,
    Object? syncedFolderPath = $none,
    bool? syncedFolderDisabled,
  }) => $apply(
    FieldCopyWithData({
      if (themeMode != null) #themeMode: themeMode,
      if (glassOpticalProfile != null)
        #glassOpticalProfile: glassOpticalProfile,
      if (autoLockOnBackground != null)
        #autoLockOnBackground: autoLockOnBackground,
      if (lockOnFold != null) #lockOnFold: lockOnFold,
      if (blockScreenCapture != null) #blockScreenCapture: blockScreenCapture,
      if (deleteOriginalsByDefault != null)
        #deleteOriginalsByDefault: deleteOriginalsByDefault,
      if (mangaPagesGridColumns != null)
        #mangaPagesGridColumns: mangaPagesGridColumns,
      if (showMediaInfoOnLockScreen != null)
        #showMediaInfoOnLockScreen: showMediaInfoOnLockScreen,
      if (readerDefaultsJson != $none) #readerDefaultsJson: readerDefaultsJson,
      if (syncedFolderPath != $none) #syncedFolderPath: syncedFolderPath,
      if (syncedFolderDisabled != null)
        #syncedFolderDisabled: syncedFolderDisabled,
    }),
  );
  @override
  AppPreferences $make(CopyWithData data) => AppPreferences(
    themeMode: data.get(#themeMode, or: $value.themeMode),
    glassOpticalProfile: data.get(
      #glassOpticalProfile,
      or: $value.glassOpticalProfile,
    ),
    autoLockOnBackground: data.get(
      #autoLockOnBackground,
      or: $value.autoLockOnBackground,
    ),
    lockOnFold: data.get(#lockOnFold, or: $value.lockOnFold),
    blockScreenCapture: data.get(
      #blockScreenCapture,
      or: $value.blockScreenCapture,
    ),
    deleteOriginalsByDefault: data.get(
      #deleteOriginalsByDefault,
      or: $value.deleteOriginalsByDefault,
    ),
    mangaPagesGridColumns: data.get(
      #mangaPagesGridColumns,
      or: $value.mangaPagesGridColumns,
    ),
    showMediaInfoOnLockScreen: data.get(
      #showMediaInfoOnLockScreen,
      or: $value.showMediaInfoOnLockScreen,
    ),
    readerDefaultsJson: data.get(
      #readerDefaultsJson,
      or: $value.readerDefaultsJson,
    ),
    syncedFolderPath: data.get(#syncedFolderPath, or: $value.syncedFolderPath),
    syncedFolderDisabled: data.get(
      #syncedFolderDisabled,
      or: $value.syncedFolderDisabled,
    ),
  );

  @override
  AppPreferencesCopyWith<$R2, AppPreferences, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _AppPreferencesCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

