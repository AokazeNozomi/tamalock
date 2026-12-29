import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../../../../core/crypto/pq_crypto.dart';
import '../../../../core/media/cross_platform_image_decoder.dart';
import '../../../../domain/repositories/vault_repository.dart';
import '../../../../core/models/vault_models.dart';

@immutable
class PhotoViewerState {
  const PhotoViewerState({
    required this.photos,
    required this.currentIndex,
    this.currentCollectionNames = const [],
    this.showChrome = true,
    this.isSharing = false,
    this.rotationQuarterTurns = 0,
    this.isSlideshowPlaying = false,
  });

  final List<VaultItem> photos;
  final int currentIndex;
  final List<String> currentCollectionNames;
  final bool showChrome;
  final bool isSharing;
  final int rotationQuarterTurns;
  final bool isSlideshowPlaying;

  VaultItem? get currentPhoto =>
      (currentIndex >= 0 && currentIndex < photos.length)
      ? photos[currentIndex]
      : null;

  bool get hasPrevious => currentIndex > 0;
  bool get hasNext => currentIndex < photos.length - 1;

  PhotoViewerState copyWith({
    List<VaultItem>? photos,
    int? currentIndex,
    List<String>? currentCollectionNames,
    bool? showChrome,
    bool? isSharing,
    int? rotationQuarterTurns,
    bool? isSlideshowPlaying,
  }) {
    return PhotoViewerState(
      photos: photos ?? this.photos,
      currentIndex: currentIndex ?? this.currentIndex,
      currentCollectionNames:
          currentCollectionNames ?? this.currentCollectionNames,
      showChrome: showChrome ?? this.showChrome,
      isSharing: isSharing ?? this.isSharing,
      rotationQuarterTurns: rotationQuarterTurns ?? this.rotationQuarterTurns,
      isSlideshowPlaying: isSlideshowPlaying ?? this.isSlideshowPlaying,
    );
  }
}

/// ViewModel for Tamalock's encrypted Photo Viewer with bounded RAM LRU photo
/// decoding, EXIF + CRDT collection lookup, share/delete commands, and box-lock
/// eviction.
class PhotoViewerViewModel extends ChangeNotifier {
  PhotoViewerViewModel({
    required this.vaultRepository,
    required this.boxId,
    required List<VaultItem> photos,
    required int initialIndex,
  }) : _state = PhotoViewerState(
         photos: List.unmodifiable(photos),
         currentIndex: photos.isEmpty
             ? 0
             : initialIndex.clamp(0, photos.length - 1),
       ) {
    _lastMetadataRevision = vaultRepository.metadataRevision(boxId);
    final current = _state.currentPhoto;
    if (current != null) {
      _state = _state.copyWith(
        currentCollectionNames: collectionNamesFor(current),
      );
      _prefetchNeighbors(_state.currentIndex);
    }
    vaultRepository.addListener(_onVaultChanged);
  }

  final VaultRepository vaultRepository;
  final String boxId;

  PhotoViewerState _state;
  PhotoViewerState get state => _state;

  static const int _maxCachedPhotos = 8;
  final LinkedHashMap<String, Future<Uint8List>> _cache = LinkedHashMap();
  final Map<String, Uint8List> _resolvedBuffers = {};
  final LinkedHashMap<String, Future<Uint8List?>> _thumbCache = LinkedHashMap();
  final Map<String, Uint8List> _resolvedThumbs = {};
  int _lastMetadataRevision = -1;
  bool _disposed = false;
  bool _boxLockedOut = false;

  bool get isBoxLockedOut => _boxLockedOut;

  /// Returns already-decrypted photo bytes synchronously if present in RAM
  /// cache so Hero shuttles and rebuilds never drop to a waiting frame.
  Uint8List? cachedPhotoBytes(String itemId) =>
      _boxLockedOut || _disposed ? null : _resolvedBuffers[itemId];

  void _zeroizeAndClearCache() {
    for (final buffer in _resolvedBuffers.values) {
      PqCrypto.zeroize(buffer);
    }
    _resolvedBuffers.clear();
    _cache.clear();
    for (final thumb in _resolvedThumbs.values) {
      PqCrypto.zeroize(thumb);
    }
    _resolvedThumbs.clear();
    _thumbCache.clear();
  }

  Future<Uint8List?> loadThumbnail(VaultItem item) {
    if (!item.hasThumbnail || _boxLockedOut || _disposed) {
      return Future<Uint8List?>.value(null);
    }
    final existing = _thumbCache.remove(item.id);
    if (existing != null) {
      _thumbCache[item.id] = existing;
      return existing;
    }
    late final Future<Uint8List?> tracked;
    final future = vaultRepository.loadThumbnail(boxId, item.id).then((bytes) {
      if (bytes == null || bytes.isEmpty) return null;
      if (_disposed ||
          _boxLockedOut ||
          !identical(_thumbCache[item.id], tracked)) {
        PqCrypto.zeroize(bytes);
        return null;
      }
      final prev = _resolvedThumbs[item.id];
      if (prev != null && !identical(prev, bytes)) {
        PqCrypto.zeroize(prev);
      }
      _resolvedThumbs[item.id] = bytes;
      return bytes;
    });
    tracked = future.catchError((Object _, StackTrace _) {
      if (identical(_thumbCache[item.id], tracked)) {
        unawaited(_thumbCache.remove(item.id));
        final stale = _resolvedThumbs.remove(item.id);
        if (stale != null) PqCrypto.zeroize(stale);
      }
      return null;
    });
    if (_thumbCache.length >= _maxCachedPhotos) {
      final evictedId = _thumbCache.keys.first;
      _thumbCache.remove(evictedId);
      final evictedBuf = _resolvedThumbs.remove(evictedId);
      if (evictedBuf != null) PqCrypto.zeroize(evictedBuf);
    }
    _thumbCache[item.id] = tracked;
    return tracked;
  }

  Future<Uint8List> loadPhotoBytes(VaultItem item) {
    if (_boxLockedOut || _disposed) {
      return Future<Uint8List>.error(StateError('Box is locked.'));
    }
    final existing = _cache.remove(item.id);
    if (existing != null) {
      _cache[item.id] = existing;
      return existing;
    }
    late final Future<Uint8List> tracked;
    final future = vaultRepository
        .readItemBytes(boxId: boxId, itemId: item.id)
        .then(CrossPlatformImageDecoder.normalizeForFlutter)
        .then((bytes) {
          if (_disposed ||
              _boxLockedOut ||
              !identical(_cache[item.id], tracked)) {
            PqCrypto.zeroize(bytes);
            throw StateError(
              _disposed || _boxLockedOut
                  ? 'Box is locked.'
                  : 'Photo cache entry evicted.',
            );
          }
          final prev = _resolvedBuffers[item.id];
          if (prev != null && !identical(prev, bytes)) {
            PqCrypto.zeroize(prev);
          }
          _resolvedBuffers[item.id] = bytes;
          return bytes;
        });
    tracked = future.catchError((Object e, StackTrace st) {
      if (identical(_cache[item.id], tracked)) {
        unawaited(_cache.remove(item.id));
        final stale = _resolvedBuffers.remove(item.id);
        if (stale != null) PqCrypto.zeroize(stale);
      }
      Error.throwWithStackTrace(e, st);
    });
    if (_cache.length >= _maxCachedPhotos) {
      final evictedId = _cache.keys.first;
      _cache.remove(evictedId);
      final evictedBuf = _resolvedBuffers.remove(evictedId);
      if (evictedBuf != null) PqCrypto.zeroize(evictedBuf);
    }
    _cache[item.id] = tracked;
    return tracked;
  }

  void _prefetchNeighbors(int centerIndex) {
    if (_boxLockedOut || _disposed) return;
    for (final delta in const [1, -1]) {
      final target = centerIndex + delta;
      if (target >= 0 && target < _state.photos.length) {
        loadPhotoBytes(_state.photos[target]).ignore();
      }
    }
  }

  List<String> collectionNamesFor(VaultItem item) {
    final ids = vaultRepository.collectionIdsForItem(boxId, item.id);
    if (ids.isEmpty) return const [];
    final all = vaultRepository.collectionsForBox(boxId);
    return [
      for (final c in all)
        if (ids.contains(c.id)) c.name,
    ];
  }

  void setIndex(int index) {
    if (_state.photos.isEmpty) return;
    final clamped = index.clamp(0, _state.photos.length - 1);
    if (clamped == _state.currentIndex) return;
    final nextPhoto = _state.photos[clamped];
    _state = _state.copyWith(
      currentIndex: clamped,
      currentCollectionNames: collectionNamesFor(nextPhoto),
      rotationQuarterTurns: 0,
    );
    _prefetchNeighbors(clamped);
    _safeNotify();
  }

  void rotateClockwise() {
    _state = _state.copyWith(
      rotationQuarterTurns: (_state.rotationQuarterTurns + 1) % 4,
    );
    _safeNotify();
  }

  void setSlideshowPlaying(bool playing) {
    if (_state.isSlideshowPlaying == playing) return;
    _state = _state.copyWith(isSlideshowPlaying: playing);
    _safeNotify();
  }

  /// Updates photo metadata (e.g., external CRDT renames or EXIF updates)
  /// without resetting [currentIndex], decoded image cache, or zoom state.
  void syncPhotoMetadata(List<VaultItem> updatedPhotos) {
    if (_disposed || _boxLockedOut) return;
    if (updatedPhotos.length != _state.photos.length) return;
    var changed = false;
    for (var i = 0; i < updatedPhotos.length; i++) {
      final prev = _state.photos[i];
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
    final current = _state.currentPhoto;
    final nextNames = current != null
        ? collectionNamesFor(updatedPhotos[_state.currentIndex])
        : const <String>[];
    final namesChanged = !listEquals(nextNames, _state.currentCollectionNames);
    if (!changed && !namesChanged) return;
    _state = _state.copyWith(
      photos: List<VaultItem>.unmodifiable(updatedPhotos),
      currentCollectionNames: nextNames,
    );
    _safeNotify();
  }

  Future<void> renameCurrent(String newName) async {
    final item = _state.currentPhoto;
    final trimmed = newName.trim();
    if (item == null || trimmed.isEmpty || _disposed || _boxLockedOut) return;
    final updated = await vaultRepository.renameItem(
      boxId: boxId,
      itemId: item.id,
      name: trimmed,
    );
    if (_disposed || _boxLockedOut) return;
    final idx = _state.photos.indexWhere((p) => p.id == item.id);
    if (idx < 0) return;
    final nextPhotos = List<VaultItem>.from(_state.photos);
    nextPhotos[idx] = updated;
    _state = _state.copyWith(photos: List.unmodifiable(nextPhotos));
    _safeNotify();
  }

  Future<void> moveCurrentToFolder(String? targetFolderId) async {
    final item = _state.currentPhoto;
    if (item == null || _disposed || _boxLockedOut) return;
    await vaultRepository.moveItems(
      boxId: boxId,
      itemIds: [item.id],
      targetFolderId: targetFolderId,
    );
  }

  Future<void> toggleCollectionForCurrent(String collectionId) async {
    final item = _state.currentPhoto;
    if (item == null || _disposed || _boxLockedOut) return;
    final existing = vaultRepository.collectionIdsForItem(boxId, item.id);
    await vaultRepository.setItemsInCollection(
      boxId: boxId,
      itemIds: [item.id],
      collectionId: collectionId,
      member: !existing.contains(collectionId),
    );
    if (_disposed || _boxLockedOut) return;
    _state = _state.copyWith(currentCollectionNames: collectionNamesFor(item));
    _safeNotify();
  }

  void toggleChrome() {
    _state = _state.copyWith(showChrome: !_state.showChrome);
    _safeNotify();
  }

  Future<bool> shareCurrent() async {
    final item = _state.currentPhoto;
    if (item == null || _state.isSharing || _disposed) return false;
    _state = _state.copyWith(isSharing: true);
    _safeNotify();
    try {
      return await vaultRepository.shareItems(boxId: boxId, itemIds: [item.id]);
    } finally {
      if (!_disposed) {
        _state = _state.copyWith(isSharing: false);
        _safeNotify();
      }
    }
  }

  Future<bool> deleteCurrent() async {
    final item = _state.currentPhoto;
    if (item == null || _disposed || _boxLockedOut) return false;
    await vaultRepository.deleteItem(boxId: boxId, itemId: item.id);
    if (_disposed || _boxLockedOut) return false;
    unawaited(_cache.remove(item.id));
    final removedBuf = _resolvedBuffers.remove(item.id);
    if (removedBuf != null) PqCrypto.zeroize(removedBuf);
    unawaited(_thumbCache.remove(item.id));
    final removedThumb = _resolvedThumbs.remove(item.id);
    if (removedThumb != null) PqCrypto.zeroize(removedThumb);
    final remaining = List<VaultItem>.from(_state.photos);
    final idx = remaining.indexWhere((p) => p.id == item.id);
    if (idx < 0) return remaining.isEmpty;
    remaining.removeAt(idx);
    if (remaining.isEmpty) {
      _state = _state.copyWith(
        photos: const [],
        currentIndex: 0,
        currentCollectionNames: const [],
      );
      _safeNotify();
      return true;
    }
    final nextIdx = _state.currentIndex.clamp(0, remaining.length - 1);
    _state = _state.copyWith(
      photos: List.unmodifiable(remaining),
      currentIndex: nextIdx,
      currentCollectionNames: collectionNamesFor(remaining[nextIdx]),
    );
    _safeNotify();
    return false;
  }

  void _onVaultChanged() {
    if (_disposed) return;
    final box = vaultRepository.findBox(boxId);
    if (box == null || !box.isUnlocked) {
      _boxLockedOut = true;
      _zeroizeAndClearCache();
      _state = const PhotoViewerState(
        photos: [],
        currentIndex: 0,
        currentCollectionNames: [],
        showChrome: false,
      );
      _safeNotify();
      return;
    }
    final rev = vaultRepository.metadataRevision(boxId);
    if (rev != _lastMetadataRevision) {
      _lastMetadataRevision = rev;
      final current = _state.currentPhoto;
      if (current != null) {
        final nextNames = collectionNamesFor(current);
        if (!listEquals(nextNames, _state.currentCollectionNames)) {
          _state = _state.copyWith(currentCollectionNames: nextNames);
          _safeNotify();
        }
      }
    }
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    vaultRepository.removeListener(_onVaultChanged);
    _zeroizeAndClearCache();
    super.dispose();
  }
}
