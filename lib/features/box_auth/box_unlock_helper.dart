import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../vault/box_catalog_controller.dart';
import 'unlock_box_sheet.dart';

/// Attempts biometric unlock first when enabled on [box] and supported by the
/// device, falling back to [showUnlockBoxSheet] on cancel or error.
Future<BoxSummary?> tryUnlockBoxInteractively({
  required BuildContext context,
  required WidgetRef ref,
  required BoxSummary box,
  String? contextSubtitle,
}) async {
  final canAutoBiometric =
      box.unlockPolicy.usesBiometric &&
      ref.read(vaultCapabilitiesProvider).biometryKind.isAvailable;
  if (canAutoBiometric) {
    try {
      return await ref
          .read(boxCatalogControllerProvider.notifier)
          .unlockBox(boxId: box.id, useBiometric: true);
    } catch (_) {
      // Fall through to password/biometric unlock sheet on cancel or error.
    }
  }
  if (!context.mounted) return null;
  return showUnlockBoxSheet(
    context: context,
    box: box,
    contextSubtitle: contextSubtitle,
  );
}
