import 'package:flutter/painting.dart';

import '../../data/repositories/vault_repository.dart';
import 'batch_import_use_case.dart';

/// Coordinates secure locking across subsystems:
/// 1. Immediately aborts any active background import for the locked box(es).
/// 2. Evicts Flutter's global decoded bitmap `imageCache` so decrypted photos/
///    manga pages/album art do not linger in GPU/RAM memory.
/// 3. Wipes RAM master keys, thumbnails, and metadata indexes in [VaultRepository].
/// 4. Clears `SharedSessionKeyStore` & notifies `FileProviderDomainSync`.
class LockVaultUseCase {
  const LockVaultUseCase({
    required this.vaultRepository,
    required this.batchImport,
  });

  final VaultRepository vaultRepository;
  final BatchImportUseCase batchImport;

  VaultRepository get _vaultRepository => vaultRepository;
  BatchImportUseCase get _batchImport => batchImport;

  static void _evictGlobalImageCache() {
    try {
      final cache = PaintingBinding.instance.imageCache;
      cache.clear();
      cache.clearLiveImages();
    } catch (_) {
      // Pure Dart unit tests without a Flutter binding initialized.
    }
  }

  Future<void> lockBox(String boxId) async {
    _batchImport.abortForBox(boxId);
    _evictGlobalImageCache();
    await _vaultRepository.lockBox(boxId);
  }

  Future<void> lockAll() async {
    _batchImport.abortAll();
    _evictGlobalImageCache();
    await _vaultRepository.lockAllBoxes();
  }
}
