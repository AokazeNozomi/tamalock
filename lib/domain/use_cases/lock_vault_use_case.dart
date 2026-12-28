import '../repositories/vault_repository.dart';
import 'batch_import_use_case.dart';
import 'cross_box_transfer_use_case.dart';

/// Coordinates secure locking across subsystems:
/// 1. Immediately aborts any active background import, cross-box transfer,
///    external drag-out export, and background audio playback for the locked box(es).
/// 2. Invokes [onEvictRenderCaches] so decrypted photos/manga pages/album art
///    do not linger in GPU/RAM memory.
/// 3. Wipes RAM master keys, thumbnails, and metadata indexes in [VaultRepository].
/// 4. Clears `SharedSessionKeyStore` & notifies `FileProviderDomainSync`.
class LockVaultUseCase {
  const LockVaultUseCase({
    required this.vaultRepository,
    required this.batchImport,
    this.crossBoxTransfer,
    this.onAbortBoxExternalDrag,
    this.onAbortAllExternalDrag,
    this.onEvictRenderCaches,
    this.onStopBoxAudio,
    this.onStopAllAudio,
  });

  final VaultRepository vaultRepository;
  final BatchImportUseCase batchImport;
  final CrossBoxTransferUseCase? crossBoxTransfer;
  final void Function(String boxId)? onAbortBoxExternalDrag;
  final void Function()? onAbortAllExternalDrag;
  final void Function()? onEvictRenderCaches;
  final void Function(String boxId)? onStopBoxAudio;
  final void Function()? onStopAllAudio;

  Future<void> lockBox(String boxId) async {
    batchImport.abortForBox(boxId);
    crossBoxTransfer?.abortForBox(boxId);
    onAbortBoxExternalDrag?.call(boxId);
    onStopBoxAudio?.call(boxId);
    onEvictRenderCaches?.call();
    await vaultRepository.lockBox(boxId);
  }

  Future<void> lockAll() async {
    batchImport.abortAll();
    crossBoxTransfer?.abortAll();
    onAbortAllExternalDrag?.call();
    onStopAllAudio?.call();
    onEvictRenderCaches?.call();
    await vaultRepository.lockAllBoxes();
  }
}
