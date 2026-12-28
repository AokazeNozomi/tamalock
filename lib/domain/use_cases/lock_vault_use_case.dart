import 'package:flutter/painting.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../data/repositories/vault_repository.dart';
import '../../data/services/vault_external_drag_exporter.dart';
import 'batch_import_use_case.dart';
import 'cross_box_transfer_use_case.dart';

/// Coordinates secure locking across subsystems:
/// 1. Immediately aborts any active background import, cross-box transfer,
///    external drag-out export, and background audio playback for the locked box(es).
/// 2. Evicts Flutter's global decoded bitmap `imageCache` so decrypted photos/
///    manga pages/album art do not linger in GPU/RAM memory.
/// 3. Wipes RAM master keys, thumbnails, and metadata indexes in [VaultRepository].
/// 4. Clears `SharedSessionKeyStore` & notifies `FileProviderDomainSync`.
class LockVaultUseCase {
  const LockVaultUseCase({
    required this.vaultRepository,
    required this.batchImport,
    this.crossBoxTransfer,
    this.externalDragExporter,
    this.onStopBoxAudio,
    this.onStopAllAudio,
  });

  final VaultRepository vaultRepository;
  final BatchImportUseCase batchImport;
  final CrossBoxTransferUseCase? crossBoxTransfer;
  final VaultExternalDragExporter? externalDragExporter;
  final void Function(String boxId)? onStopBoxAudio;
  final void Function()? onStopAllAudio;

  static void evictGlobalRenderCaches() {
    try {
      final cache = PaintingBinding.instance.imageCache;
      cache.clear();
      cache.clearLiveImages();
    } catch (_) {
      // Pure Dart unit tests without a Flutter binding initialized.
    }
    try {
      svg.cache.clear();
    } catch (_) {
      // Pure Dart unit tests without a Flutter binding initialized.
    }
  }

  Future<void> lockBox(String boxId) async {
    batchImport.abortForBox(boxId);
    crossBoxTransfer?.abortForBox(boxId);
    externalDragExporter?.abortForBox(boxId);
    onStopBoxAudio?.call(boxId);
    evictGlobalRenderCaches();
    await vaultRepository.lockBox(boxId);
  }

  Future<void> lockAll() async {
    batchImport.abortAll();
    crossBoxTransfer?.abortAll();
    externalDragExporter?.abortAll();
    onStopAllAudio?.call();
    evictGlobalRenderCaches();
    await vaultRepository.lockAllBoxes();
  }
}
