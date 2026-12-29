import 'package:dart_mappable/dart_mappable.dart';

import '../../app/i18n/strings.g.dart';

part 'settings_model.mapper.dart';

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

@MappableClass(
  generateMethods:
      GenerateMethods.copy | GenerateMethods.equals | GenerateMethods.stringify,
)
class SettingsState with SettingsStateMappable {
  const SettingsState({this.selectedCategory = SettingsCategory.general});

  final SettingsCategory selectedCategory;
}
