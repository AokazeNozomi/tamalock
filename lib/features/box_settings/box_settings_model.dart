import 'package:dart_mappable/dart_mappable.dart';

import '../../core/models/vault_models.dart';

part 'box_settings_model.mapper.dart';

/// Reactive state for per-box General & Security settings.
@MappableClass(
  generateMethods:
      GenerateMethods.copy | GenerateMethods.equals | GenerateMethods.stringify,
)
class BoxSettingsState with BoxSettingsStateMappable {
  const BoxSettingsState({
    this.box,
    this.sizeBytes,
    this.isBusy = false,
    this.boxDeleted = false,
    this.errorMessage,
  });

  final BoxSummary? box;
  final int? sizeBytes;
  final bool isBusy;
  final bool boxDeleted;
  final String? errorMessage;
}
