import 'package:dart_mappable/dart_mappable.dart';

part 'unlock_box_model.mapper.dart';

/// Reactive form state for unlocking an encrypted `.tamalock` v2 box.
@MappableClass(
  generateMethods:
      GenerateMethods.copy | GenerateMethods.equals | GenerateMethods.stringify,
)
class UnlockBoxState with UnlockBoxStateMappable {
  const UnlockBoxState({
    this.isUnlocking = false,
    this.enableBiometricOnUnlock = false,
    this.errorMessage,
  });

  final bool isUnlocking;
  final bool enableBiometricOnUnlock;
  final String? errorMessage;
}
