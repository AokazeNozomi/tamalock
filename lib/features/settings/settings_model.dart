import '../../i18n/strings.g.dart';

/// App Settings categories shown in the adaptive Settings view.
enum SettingsCategory {
  general,
  security,
  about;

  String localizedLabel(Translations t) => switch (this) {
    SettingsCategory.general => t.settings.categories.general,
    SettingsCategory.security => t.settings.categories.security,
    SettingsCategory.about => t.settings.categories.about,
  };
}
