import 'dart:typed_data';

import '../crypto/pq_crypto.dart';
import '../crypto/vault_uuid.dart';
import '../vault/metadata_log.dart';
import '../vault/vault_index.dart';
import 'box_lock_coordinator.dart';
import 'bundle_paths.dart';
import 'vault_blob_repository.dart';

/// Handles encrypted sidecar blobs (thumbnails, `.tpt` trickplay packs, and
/// `.tms` subtitle tracks) with strict lock serialization and rollback cleanup.
final class BoxSidecarStore {
  BoxSidecarStore({required this.coordinator});

  final BoxLockCoordinator coordinator;

  BundlePaths get _paths => coordinator.paths;
  VaultBlobRepository get _blobs => coordinator.blobs;

  Future<void> Function()? debugBeforeWriteTrickplayCommit;

  Future<Uint8List?> readThumbnail({
    required String boxId,
    required String itemId,
  }) => coordinator.withSharedBundleDir(boxId, () async {
    final session = coordinator.requireUnlocked(boxId);
    coordinator.requireActiveSession(session);
    final keyCopy = Uint8List.fromList(session.masterKey);
    try {
      final thumb = await _blobs.readThumbnail(
        bundleDir: session.bundleDir,
        masterKey: keyCopy,
        cache: session.thumbCache,
        itemId: itemId,
        assertActive: () => coordinator.requireActiveSession(session),
      );
      if (thumb != null && !coordinator.isSessionCurrent(session)) {
        PqCrypto.zeroize(thumb);
        coordinator.requireActiveSession(session);
      }
      return thumb;
    } finally {
      PqCrypto.zeroize(keyCopy);
    }
  });

  Future<void> writeTrickplay({
    required String boxId,
    required String itemId,
    required Uint8List trickplayBytes,
  }) => coordinator.withSharedBundleDir(boxId, () async {
    final safeBoxId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    final safeItemId = VaultUuid.requireSafeId(itemId, fieldName: 'itemId');
    final session = coordinator.requireUnlocked(safeBoxId);
    coordinator.requireActiveSession(session);
    final existing = session.index.itemById(safeItemId);
    if (existing == null) return;
    final capturedBundleDir = session.bundleDir;
    final keyCopy = Uint8List.fromList(session.masterKey);
    var committed = false;
    var itemDeleted = false;
    final previouslyHadTrickplay = existing.hasTrickplay;
    try {
      try {
        await _blobs.writeTrickplay(
          bundleDir: capturedBundleDir,
          masterKey: keyCopy,
          cache: session.thumbCache,
          itemId: safeItemId,
          trickplayBytes: trickplayBytes,
          assertActive: () => coordinator.requireActiveSession(session),
        );
      } finally {
        PqCrypto.zeroize(keyCopy);
      }
      await debugBeforeWriteTrickplayCommit?.call();
      coordinator.requireActiveSession(session);
      await coordinator.commitLocked(
        safeBoxId,
        (active) {
          final current = active.index.itemById(safeItemId);
          if (current == null) {
            itemDeleted = true;
            throw VaultCryptoException(
              'item_not_found',
              'Item $safeItemId was deleted while saving trickplay.',
            );
          }
          if (current.hasTrickplay) {
            return (const <VaultMetaOp>[], () {});
          }
          return (
            [
              current.toUpsertOp(
                opId: VaultUuid.generateV4(),
                timestamp: active.clock.tick(),
                hasTrickplay: true,
              ),
            ],
            () {},
          );
        },
        expectedSession: session,
        expectedBundleDir: capturedBundleDir,
      );
      committed = true;
    } catch (_) {
      if (!committed && (!previouslyHadTrickplay || itemDeleted)) {
        session.thumbCache.remove('trickplay:$safeItemId');
        try {
          final orphan = _paths.trickplayFile(capturedBundleDir, safeItemId);
          if (await orphan.exists()) await orphan.delete();
        } catch (_) {}
      }
      rethrow;
    }
  });

  Future<Uint8List?> readTrickplay({
    required String boxId,
    required String itemId,
  }) => coordinator.withSharedBundleDir(boxId, () async {
    final session = coordinator.requireUnlocked(boxId);
    coordinator.requireActiveSession(session);
    final keyCopy = Uint8List.fromList(session.masterKey);
    try {
      final pack = await _blobs.readTrickplay(
        bundleDir: session.bundleDir,
        masterKey: keyCopy,
        cache: session.thumbCache,
        itemId: itemId,
        assertActive: () => coordinator.requireActiveSession(session),
      );
      if (pack != null && !coordinator.isSessionCurrent(session)) {
        PqCrypto.zeroize(pack);
        coordinator.requireActiveSession(session);
      }
      return pack;
    } finally {
      PqCrypto.zeroize(keyCopy);
    }
  });

  Future<SubtitleTrackRecord> attachSubtitle({
    required String boxId,
    required String itemId,
    required Uint8List subtitleBytes,
    required String label,
    required String languageCode,
    required String format,
    String source = 'imported',
  }) => coordinator.withSharedBundleDir(boxId, () async {
    final session = coordinator.requireUnlocked(boxId);
    coordinator.requireActiveSession(session);
    final capturedBundleDir = session.bundleDir;
    final subId = VaultUuid.generateV4();
    final keyCopy = Uint8List.fromList(session.masterKey);
    var committed = false;
    try {
      try {
        await _blobs.writeSubtitle(
          bundleDir: capturedBundleDir,
          masterKey: keyCopy,
          subId: subId,
          subtitleBytes: subtitleBytes,
          assertActive: () => coordinator.requireActiveSession(session),
        );
      } finally {
        PqCrypto.zeroize(keyCopy);
      }
      coordinator.requireActiveSession(session);
      final record = await coordinator.commitLocked(
        session.boxId,
        (active) {
          if (active.index.itemById(itemId) == null) {
            throw VaultCryptoException(
              'item_not_found',
              'Item $itemId was deleted while attaching subtitle.',
            );
          }
          return (
            [
              AttachSubtitleTrackOp(
                opId: VaultUuid.generateV4(),
                timestamp: active.clock.tick(),
                targetId: subId,
                itemId: itemId,
                label: label,
                languageCode: languageCode,
                format: format,
                source: source,
              ),
            ],
            () => active.index
                .subtitlesForItem(itemId)
                .firstWhere((s) => s.subId == subId),
          );
        },
        expectedSession: session,
        expectedBundleDir: capturedBundleDir,
      );
      committed = true;
      return record;
    } catch (_) {
      if (!committed) {
        await coordinator.safeDeleteSubtitleBlob(capturedBundleDir, subId);
      }
      rethrow;
    }
  });

  Future<Uint8List> readSubtitleBytes({
    required String boxId,
    required String subId,
  }) => coordinator.withSharedBundleDir(boxId, () async {
    final session = coordinator.requireUnlocked(boxId);
    coordinator.requireActiveSession(session);
    final keyCopy = Uint8List.fromList(session.masterKey);
    try {
      final bytes = await _blobs.readSubtitle(
        bundleDir: session.bundleDir,
        masterKey: keyCopy,
        subId: subId,
      );
      if (!coordinator.isSessionCurrent(session)) {
        PqCrypto.zeroize(bytes);
        coordinator.requireActiveSession(session);
      }
      return bytes;
    } finally {
      PqCrypto.zeroize(keyCopy);
    }
  });
}
