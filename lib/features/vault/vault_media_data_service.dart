import 'dart:io';
import 'dart:typed_data';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../app/i18n/strings.g.dart';
import '../../core/crypto/pq_crypto.dart';
import '../../core/media/subtitle_parser.dart';
import '../../core/models/vault_models.dart';
import '../../core/storage/native_file_handles.dart';
import '../../core/storage/tamalock_bundle_store.dart';
import '../../platform/encrypted_media_server.dart' show EncryptedMediaSource;
import '../../platform/import_staging_cleaner.dart';
import '../../platform/tamalock_platform_bridge.dart';
import 'box_catalog_controller.dart';
import 'vault_providers.dart';
import 'vault_record_mapper.dart';

part 'vault_media_data_service.g.dart';

/// Narrow vault service for encrypted media byte reads, random-access range
/// streaming, thumbnails, trickplay packs, clip bookmarks, subtitles, and
/// playback resume progress.
class VaultMediaDataService implements EncryptedMediaSource {
  const VaultMediaDataService({required this._catalog, required this._bridge});

  static const int maxSubtitleBytes = 10 * 1024 * 1024; // 10 MiB

  final BoxCatalogController _catalog;
  final TamalockPlatformBridge _bridge;

  @override
  bool isBoxUnlocked(String boxId) =>
      _catalog.storeOrNull?.isUnlocked(boxId) == true;

  @override
  Stream<String?> get onBoxLocked => _catalog.onBoxLocking;

  @override
  Future<Uint8List> readItemBytes({
    required String boxId,
    required String itemId,
    int? maxPlaintextBytes,
  }) => _catalog.requireStore.readItemBytes(
    boxId: boxId,
    itemId: itemId,
    maxPlaintextBytes: maxPlaintextBytes,
  );

  Future<Uint8List> readItemRange({
    required String boxId,
    required String itemId,
    required int offset,
    required int length,
  }) => _catalog.requireStore.readItemRange(
    boxId: boxId,
    itemId: itemId,
    offset: offset,
    length: length,
  );

  @override
  Future<int> readItemPlaintextSize({
    required String boxId,
    required String itemId,
  }) =>
      _catalog.requireStore.readItemPlaintextSize(boxId: boxId, itemId: itemId);

  @override
  Future<VaultItemRangeReader> openItemRangeReader({
    required String boxId,
    required String itemId,
  }) => _catalog.requireStore.openItemRangeReader(boxId: boxId, itemId: itemId);

  Future<void> decryptItemToFile({
    required String boxId,
    required String itemId,
    required File destFile,
    bool Function()? isCancelled,
  }) => _catalog.requireStore.decryptItemToFile(
    boxId: boxId,
    itemId: itemId,
    destFile: destFile,
    isCancelled: isCancelled,
  );

  Future<Uint8List?> loadThumbnail(String boxId, String itemId) =>
      _catalog.requireStore.readThumbnail(boxId: boxId, itemId: itemId);

  Future<Uint8List?> loadTrickplay(String boxId, String itemId) =>
      _catalog.requireStore.readTrickplay(boxId: boxId, itemId: itemId);

  Future<void> saveTrickplay({
    required String boxId,
    required String itemId,
    required Uint8List trickplayBytes,
  }) async {
    await _catalog.requireStore.writeTrickplay(
      boxId: boxId,
      itemId: itemId,
      trickplayBytes: trickplayBytes,
    );
    _catalog.bumpMetadataRevision(boxId);
  }

  List<VaultClipBookmark> clipBookmarksForItem(String boxId, String itemId) {
    final store = _catalog.storeOrNull;
    if (store == null || !store.isUnlocked(boxId)) return const [];
    final recs = store
        .requireUnlocked(boxId)
        .index
        .clipBookmarksForItem(itemId);
    return [for (final r in recs) VaultRecordMapper.clipBookmarkFromRecord(r)];
  }

  Future<VaultClipBookmark> upsertClipBookmark({
    required String boxId,
    required String itemId,
    required int startMs,
    int? endMs,
    required String label,
    String? clipId,
    bool isLooping = false,
  }) async {
    final rec = await _catalog.requireStore.upsertClipBookmark(
      boxId: boxId,
      itemId: itemId,
      startMs: startMs,
      endMs: endMs,
      label: label,
      clipId: clipId,
      isLooping: isLooping,
    );
    _catalog.bumpMetadataRevision(boxId);
    return VaultRecordMapper.clipBookmarkFromRecord(rec);
  }

  Future<void> deleteClipBookmark({
    required String boxId,
    required String itemId,
    required String clipId,
  }) async {
    await _catalog.requireStore.deleteClipBookmark(
      boxId: boxId,
      itemId: itemId,
      clipId: clipId,
    );
    _catalog.bumpMetadataRevision(boxId);
  }

  List<VaultSubtitleTrack> subtitleTracksForItem(String boxId, String itemId) {
    final store = _catalog.storeOrNull;
    if (store == null || !store.isUnlocked(boxId)) return const [];
    final recs = store.requireUnlocked(boxId).index.subtitlesForItem(itemId);
    return [for (final r in recs) VaultRecordMapper.subtitleTrackFromRecord(r)];
  }

  @override
  Future<Uint8List> readSubtitleBytes({
    required String boxId,
    required String subId,
  }) => _catalog.requireStore.readSubtitleBytes(boxId: boxId, subId: subId);

  Future<VaultSubtitleTrack?> importSubtitleForItem({
    required String boxId,
    required String itemId,
  }) async {
    final files = await _bridge.pickFiles(allowMultiple: false);
    if (files.isEmpty) return null;
    final picked = files.first;
    final source = File(picked.path);
    try {
      final Uint8List bytes;
      try {
        bytes = await NativeFileHandles.readBoundedRegularFile(
          source,
          maxBytes: maxSubtitleBytes,
        );
      } on BoundedFileReadException catch (e) {
        if (e.kind == BoundedReadErrorKind.tooLarge) {
          throw VaultCryptoException(
            'invalid_argument',
            t.vault.errors.subtitleTooLarge,
          );
        }
        throw VaultCryptoException(
          'corrupted_container',
          t.vault.errors.subtitleUnreadable(message: e.message),
        );
      }
      try {
        final dot = picked.name.lastIndexOf('.');
        final ext = dot > 0
            ? picked.name.substring(dot + 1).toLowerCase()
            : 'srt';
        final store = _catalog.requireStore;
        final itemRec = store.requireUnlocked(boxId).index.itemById(itemId);
        final label = SubtitleParser.inferTrackLabel(
          picked.name,
          videoName: itemRec?.name,
        );
        final sub = await store.attachSubtitle(
          boxId: boxId,
          itemId: itemId,
          subtitleBytes: bytes,
          label: label,
          languageCode: 'und',
          format: ext,
        );
        _catalog.bumpMetadataRevision(boxId);
        return VaultRecordMapper.subtitleTrackFromRecord(sub);
      } finally {
        PqCrypto.zeroize(bytes);
      }
    } finally {
      if (picked.deleteStagingFileAfterImport) {
        await ImportStagingCleaner.cleanupRemainingStagedFiles([picked]);
      }
    }
  }

  Future<VaultSubtitleTrack?> attachSubtitleBytes({
    required String boxId,
    required String itemId,
    required Uint8List subtitleBytes,
    required String label,
    required String languageCode,
    required String format,
    String source = 'imported',
  }) async {
    final sub = await _catalog.requireStore.attachSubtitle(
      boxId: boxId,
      itemId: itemId,
      subtitleBytes: subtitleBytes,
      label: label,
      languageCode: languageCode,
      format: format,
      source: source,
    );
    _catalog.bumpMetadataRevision(boxId);
    return VaultRecordMapper.subtitleTrackFromRecord(sub);
  }

  MediaPlaybackProgress? mediaProgressForItem(String boxId, String itemId) {
    final store = _catalog.storeOrNull;
    if (store == null || !store.isUnlocked(boxId)) return null;
    final rec = store.requireUnlocked(boxId).index.mediaProgress(itemId);
    return VaultRecordMapper.mediaProgressFromRecord(rec);
  }

  Future<void> updateMediaProgress({
    required String boxId,
    required String itemId,
    required int positionMilliseconds,
    required int durationMilliseconds,
    double playbackRate = 1.0,
    String? audioTrackId,
    String? primarySubtitleId,
    String? secondarySubtitleId,
    int? lastOpenedAtMilliseconds,
  }) async {
    await _catalog.requireStore.upsertMediaProgress(
      boxId: boxId,
      itemId: itemId,
      positionMilliseconds: positionMilliseconds,
      durationMilliseconds: durationMilliseconds,
      playbackRate: playbackRate,
      audioTrackId: audioTrackId,
      primarySubtitleId: primarySubtitleId,
      secondarySubtitleId: secondarySubtitleId,
      lastOpenedAtMilliseconds: lastOpenedAtMilliseconds,
    );
    _catalog.bumpMetadataRevision(boxId);
  }
}

@Riverpod(keepAlive: true)
VaultMediaDataService vaultMediaDataService(Ref ref) => VaultMediaDataService(
  catalog: ref.watch(boxCatalogControllerProvider.notifier),
  bridge: ref.watch(platformBridgeProvider),
);
