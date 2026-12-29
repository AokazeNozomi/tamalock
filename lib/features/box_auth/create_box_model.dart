import 'package:dart_mappable/dart_mappable.dart';

import '../../core/models/vault_models.dart';

part 'create_box_model.mapper.dart';

/// Reactive form state for creating a new Post-Quantum v2 `.tamalock` box.
@MappableClass(
  generateMethods:
      GenerateMethods.copy | GenerateMethods.equals | GenerateMethods.stringify,
)
class CreateBoxState with CreateBoxStateMappable {
  const CreateBoxState({
    this.storageMode = StorageMode.local,
    this.enableBiometric = false,
    this.isSubmitting = false,
    this.errorMessage,
  });

  final StorageMode storageMode;
  final bool enableBiometric;
  final bool isSubmitting;
  final String? errorMessage;
}
