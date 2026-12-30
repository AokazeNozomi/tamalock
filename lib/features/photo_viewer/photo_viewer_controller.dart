import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/cache/zeroizing_lru_cache.dart';
import '../../core/crypto/pq_crypto.dart';
import '../../core/models/vault_models.dart';
import '../../platform/cross_platform_image_decoder.dart';
import '../vault/box_catalog_controller.dart';
import '../vault/vault_items_service.dart';
import '../vault/vault_media_data_service.dart';
import 'photo_viewer_model.dart';

part 'photo_viewer_controller.g.dart';

/// Riverpod controller for Tamalock's encrypted Photo Viewer with bounded
/// zeroizing RAM LRU caches for decoded photos and thumbnails, EXIF + CRDT
/// collection lookup, share/delete commands, and synchronous box-lock eviction.
@riverpod
class PhotoViewerController extends _$PhotoViewerController {
  static const int _maxCachedPhotos = 8;

  late ZeroizingLruByteCache<String> _photoCache;
  late ZeroizingLruByteCache<String> _thumbCache;
  late VaultItemsService _itemsService;
  late VaultMediaDataService _mediaService;
  int _lastMetadataRevision = -1;
  bool _boxLockedOut = false;

  bool get isBoxLockedOut => _boxLockedOut;

  @override
  PhotoViewerState build(PhotoViewerArgs args) {
    final catalog = ref.read(boxCatalogControllerProvider.notifier);
    _itemsService = ref.read(vaultItemsServiceProvider);
    _mediaService = ref.read(vaultMediaDataServiceProvider);
    final photoCache = ZeroizingLruByteCache<String>(
      maxEntries: _maxCachedPhotos,
    );
    final thumbCache = ZeroizingLruByteCache<String>(
      maxEntries: _maxCachedPhotos,
    );
    _photoCache = photoCache;
    _thumbCache = thumbCache;
    _boxLockedOut = false;

    final lockSub = catalog.onBoxLocking.listen((lockedBoxId) {
      if (lockedBoxId == null || lockedBoxId == args.boxId) {
        _lockOut();
      }
    });

    ref.listen<bool>(
      boxCatalogControllerProvider.select((s) => s.isUnlocked(args.boxId)),
      (_, unlocked) {
        if (!unlocked) _lockOut();
      },
    );

    _lastMetadataRevision = ref
        .read(boxCatalogControllerProvider)
        .metadataRevision(args.boxId);
    ref.listen<int>(
      boxCatalogControllerProvider.select(
        (s) => s.metadataRevision(args.boxId),
      ),
      (_, rev) {
        if (rev == _lastMetadataRevision || _boxLockedOut) return;
        _lastMetadataRevision = rev;
        var photosChanged = false;
        final refreshed = <VaultItem>[];
        for (final p in state.photos) {
          final latest = _itemsService.findItem(args.boxId, p.id) ?? p;
          if (latest != p) photosChanged = true;
          refreshed.add(latest);
        }
        final nextPhotos = photosChanged
            ? List<VaultItem>.unmodifiable(refreshed)
            : state.photos;
        final current =
            (state.currentIndex >= 0 && state.currentIndex < nextPhotos.length)
            ? nextPhotos[state.currentIndex]
            : null;
        final nextNames = current != null
            ? collectionNamesFor(current)
            : const <String>[];
        final namesChanged = !listEquals(
          nextNames,
          state.currentCollectionNames,
        );
        if (photosChanged || namesChanged) {
          state = state.copyWith(
            photos: nextPhotos,
            currentCollectionNames: nextNames,
          );
        }
      },
    );

    ref.onDispose(() {
      unawaited(lockSub.cancel());
      photoCache.closeAndZeroize();
      thumbCache.closeAndZeroize();
    });

    final resolvedPhotos = <VaultItem>[];
    for (final id in args.photoIds) {
      final item = _itemsService.findItem(args.boxId, id);
      if (item != null) {
        resolvedPhotos.add(item);
      }
    }
    final initialIndex = resolvedPhotos.isEmpty
        ? 0
        : args.initialIndex.clamp(0, resolvedPhotos.length - 1);
    final current = resolvedPhotos.isEmpty
        ? null
        : resolvedPhotos[initialIndex];
    final initialCollectionNames = current == null
        ? const <String>[]
        : collectionNamesFor(current);

    if (current != null) {
      Future.microtask(() {
        if (ref.mounted && !_boxLockedOut) {
          _prefetchNeighbors(state.currentIndex);
        }
      });
    }

    return PhotoViewerState(
      photos: List<VaultItem>.unmodifiable(resolvedPhotos),
      currentIndex: initialIndex,
      currentCollectionNames: initialCollectionNames,
    );
  }

  /// Returns already-decrypted photo bytes synchronously without mutating LRU
  /// order (safe to call from widget `build()` methods).
  Uint8List? cachedPhotoBytes(String itemId) =>
      _boxLockedOut ? null : _photoCache.peek(itemId);

  Future<Uint8List?> loadThumbnail(VaultItem item) {
    if (!item.hasThumbnail || _boxLockedOut || !ref.mounted) {
      return Future<Uint8List?>.value(null);
    }
    return _thumbCache
        .getOrLoad(
          item.id,
          () => _mediaService.loadThumbnail(args.boxId, item.id),
        )
        .catchError((Object _, StackTrace _) => null);
  }

  Future<Uint8List> loadPhotoBytes(VaultItem item) async {
    if (_boxLockedOut || !ref.mounted) {
      throw StateError('Box is locked.');
    }
    final bytes = await _photoCache.getOrLoad(item.id, () async {
      final raw = await _mediaService.readItemBytes(
        boxId: args.boxId,
        itemId: item.id,
      );
      final normalized = await CrossPlatformImageDecoder.normalizeForFlutter(
        raw,
      );
      if (!identical(normalized, raw)) {
        PqCrypto.zeroize(raw);
      }
      return normalized;
    });
    if (bytes == null || bytes.isEmpty) {
      throw StateError(
        _boxLockedOut || !ref.mounted
            ? 'Box is locked.'
            : 'Photo cache entry evicted.',
      );
    }
    return bytes;
  }

  void _prefetchNeighbors(int centerIndex) {
    if (_boxLockedOut || !ref.mounted) return;
    for (final delta in const [1, -1]) {
      final target = centerIndex + delta;
      if (target >= 0 && target < state.photos.length) {
        loadPhotoBytes(state.photos[target]).catchError((Object _) {
          return Uint8List(0);
        }).ignore();
      }
    }
  }

  List<String> collectionNamesFor(VaultItem item) {
    final ids = _itemsService.collectionIdsForItem(args.boxId, item.id);
    if (ids.isEmpty) return const [];
    final all = _itemsService.collectionsForBox(args.boxId);
    return [
      for (final c in all)
        if (ids.contains(c.id)) c.name,
    ];
  }

  void setIndex(int index) {
    if (!ref.mounted || _boxLockedOut || state.photos.isEmpty) return;
    final clamped = index.clamp(0, state.photos.length - 1);
    if (clamped == state.currentIndex) return;
    final nextPhoto = state.photos[clamped];
    state = state.copyWith(
      currentIndex: clamped,
      currentCollectionNames: collectionNamesFor(nextPhoto),
      rotationQuarterTurns: 0,
    );
    _prefetchNeighbors(clamped);
  }

  void rotateClockwise() {
    if (!ref.mounted || _boxLockedOut) return;
    state = state.copyWith(
      rotationQuarterTurns: (state.rotationQuarterTurns + 1) % 4,
    );
  }

  void setSlideshowPlaying(bool playing) {
    if (!ref.mounted || _boxLockedOut || state.isSlideshowPlaying == playing) {
      return;
    }
    state = state.copyWith(isSlideshowPlaying: playing);
  }

  /// Updates photo metadata (e.g., external CRDT renames or EXIF updates)
  /// without resetting [PhotoViewerState.currentIndex], decoded image cache,
  /// or zoom state.
  void syncPhotoMetadata(List<VaultItem> updatedPhotos) {
    if (!ref.mounted || _boxLockedOut) return;
    if (updatedPhotos.length != state.photos.length) return;
    var changed = false;
    for (var i = 0; i < updatedPhotos.length; i++) {
      final prev = state.photos[i];
      final next = updatedPhotos[i];
      if (prev.id != next.id) return;
      if (prev.name != next.name ||
          prev.parentFolderId != next.parentFolderId ||
          prev.sizeBytes != next.sizeBytes ||
          prev.width != next.width ||
          prev.height != next.height ||
          prev.mimeType != next.mimeType ||
          prev.hasThumbnail != next.hasThumbnail ||
          !mapEquals(prev.exif, next.exif)) {
        changed = true;
      }
    }
    final current = state.currentPhoto;
    final nextNames = current != null
        ? collectionNamesFor(updatedPhotos[state.currentIndex])
        : const <String>[];
    final namesChanged = !listEquals(nextNames, state.currentCollectionNames);
    if (!changed && !namesChanged) return;
    state = state.copyWith(
      photos: List<VaultItem>.unmodifiable(updatedPhotos),
      currentCollectionNames: nextNames,
    );
  }

  Future<void> renameCurrent(String newName) async {
    final item = state.currentPhoto;
    final trimmed = newName.trim();
    if (item == null || trimmed.isEmpty || !ref.mounted || _boxLockedOut) {
      return;
    }
    final updated = await _itemsService.renameItem(
      boxId: args.boxId,
      itemId: item.id,
      name: trimmed,
    );
    if (!ref.mounted || _boxLockedOut) return;
    final idx = state.photos.indexWhere((p) => p.id == item.id);
    if (idx < 0) return;
    final nextPhotos = List<VaultItem>.from(state.photos);
    nextPhotos[idx] = updated;
    state = state.copyWith(photos: List<VaultItem>.unmodifiable(nextPhotos));
  }

  Future<void> moveCurrentToFolder(String? targetFolderId) async {
    final item = state.currentPhoto;
    if (item == null || !ref.mounted || _boxLockedOut) return;
    await _itemsService.moveItems(
      boxId: args.boxId,
      itemIds: [item.id],
      targetFolderId: targetFolderId,
    );
  }

  Future<void> toggleCollectionForCurrent(String collectionId) async {
    final item = state.currentPhoto;
    if (item == null || !ref.mounted || _boxLockedOut) return;
    final existing = _itemsService.collectionIdsForItem(args.boxId, item.id);
    await _itemsService.setItemsInCollection(
      boxId: args.boxId,
      itemIds: [item.id],
      collectionId: collectionId,
      member: !existing.contains(collectionId),
    );
    if (!ref.mounted || _boxLockedOut) return;
    state = state.copyWith(currentCollectionNames: collectionNamesFor(item));
  }

  void toggleChrome() {
    if (!ref.mounted || _boxLockedOut) return;
    state = state.copyWith(showChrome: !state.showChrome);
  }

  Future<bool> shareCurrent() async {
    final item = state.currentPhoto;
    if (item == null || state.isSharing || !ref.mounted || _boxLockedOut) {
      return false;
    }
    state = state.copyWith(isSharing: true);
    try {
      return await _itemsService.shareItems(
        boxId: args.boxId,
        itemIds: [item.id],
      );
    } finally {
      if (ref.mounted && !_boxLockedOut) {
        state = state.copyWith(isSharing: false);
      }
    }
  }

  Future<bool> deleteCurrent() async {
    final item = state.currentPhoto;
    if (item == null || !ref.mounted || _boxLockedOut) return false;
    await _itemsService.deleteItem(boxId: args.boxId, itemId: item.id);
    if (!ref.mounted || _boxLockedOut) return false;
    _photoCache.evict(item.id);
    _thumbCache.evict(item.id);
    final remaining = List<VaultItem>.from(state.photos);
    final idx = remaining.indexWhere((p) => p.id == item.id);
    if (idx < 0) return remaining.isEmpty;
    remaining.removeAt(idx);
    if (remaining.isEmpty) {
      state = state.copyWith(
        photos: const [],
        currentIndex: 0,
        currentCollectionNames: const [],
      );
      return true;
    }
    final nextIdx = state.currentIndex.clamp(0, remaining.length - 1);
    state = state.copyWith(
      photos: List<VaultItem>.unmodifiable(remaining),
      currentIndex: nextIdx,
      currentCollectionNames: collectionNamesFor(remaining[nextIdx]),
      rotationQuarterTurns: 0,
    );
    _prefetchNeighbors(nextIdx);
    return false;
  }

  void _lockOut() {
    if (_boxLockedOut) return;
    _boxLockedOut = true;
    _photoCache.closeAndZeroize();
    _thumbCache.closeAndZeroize();
    if (ref.mounted) {
      state = const PhotoViewerState(
        photos: [],
        currentIndex: 0,
        currentCollectionNames: [],
        showChrome: false,
      );
    }
  }
}
