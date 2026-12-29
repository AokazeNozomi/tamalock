import 'package:dart_mappable/dart_mappable.dart';

part 'settings_model.mapper.dart';

/// App Settings categories shown in the adaptive Settings view.
enum SettingsCategory {
  general('General'),
  security('Security'),
  about('About');

  const SettingsCategory(this.label);
  final String label;
}

@MappableClass(
  generateMethods:
      GenerateMethods.copy | GenerateMethods.equals | GenerateMethods.stringify,
)
class SettingsState with SettingsStateMappable {
  const SettingsState({this.selectedCategory = SettingsCategory.general});

  final SettingsCategory selectedCategory;
}
