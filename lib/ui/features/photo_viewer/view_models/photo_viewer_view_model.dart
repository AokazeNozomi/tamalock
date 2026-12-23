import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../../../../core/media/cross_platform_image_decoder.dart';
import '../../../../data/repositories/vault_repository.dart';
import '../../../../domain/models/vault_models.dart';

@immutable
class PhotoViewerState {
  const PhotoViewerState({
    required this.photos,
    required this.currentIndex,
    this.currentCollectionNames = const [],
    this.showChrome = true,
    this.isSharing = false,
  });

  final List<VaultItem> photos;
  final int currentIndex;
  final List<String> currentCollectionNames;
  final bool showChrome;
  final bool isSharing;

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
  }) {
    return PhotoViewerState(
      photos: photos ?? this.photos,
      currentIndex: currentIndex ?? this.currentIndex,
      currentCollectionNames:
          currentCollectionNames ?? this.currentCollectionNames,
      showChrome: showChrome ?? this.showChrome,
      isSharing: isSharing ?? this.isSharing,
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
    }
    vaultRepository.addListener(_onVaultChanged);
  }

  final VaultRepository vaultRepository;
  final String boxId;

  PhotoViewerState _state;
  PhotoViewerState get state => _state;

  static const int _maxCachedPhotos = 8;
  final LinkedHashMap<String, Future<Uint8List>> _cache = LinkedHashMap();
  int _lastMetadataRevision = -1;
  bool _disposed = false;
  bool _boxLockedOut = false;

  bool get isBoxLockedOut => _boxLockedOut;

  Future<Uint8List> loadPhotoBytes(VaultItem item) {
    if (_boxLockedOut || _disposed) {
      return Future<Uint8List>.error(StateError('Box is locked.'));
    }
    final existing = _cache.remove(item.id);
    if (existing != null) {
      _cache[item.id] = existing;
      return existing;
    }
    final future = vaultRepository
        .readItemBytes(boxId: boxId, itemId: item.id)
        .then(CrossPlatformImageDecoder.normalizeForFlutter);
    late final Future<Uint8List> tracked;
    tracked = future.catchError((Object e, StackTrace st) {
      if (identical(_cache[item.id], tracked)) {
        _cache.remove(item.id);
      }
      Error.throwWithStackTrace(e, st);
    });
    if (_cache.length >= _maxCachedPhotos) {
      _cache.remove(_cache.keys.first);
    }
    _cache[item.id] = tracked;
    return tracked;
  }

  List<String> collectionNamesFor(VaultItem item) {
    final ids = vaultRepository.collectionIdsForItem(boxId, item.id);
    if (ids.isEmpty) return const [];
    final all = vaultRepository.collectionsForBox(boxId);
    return [for (final c in all) if (ids.contains(c.id)) c.name];
  }

  void setIndex(int index) {
    if (_state.photos.isEmpty) return;
    final clamped = index.clamp(0, _state.photos.length - 1);
    if (clamped == _state.currentIndex) return;
    final nextPhoto = _state.photos[clamped];
    _state = _state.copyWith(
      currentIndex: clamped,
      currentCollectionNames: collectionNamesFor(nextPhoto),
    );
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
    if (item == null || _disposed) return false;
    await vaultRepository.deleteItem(boxId: boxId, itemId: item.id);
    if (_disposed) return false;
    _cache.remove(item.id);
    final remaining = List<VaultItem>.from(_state.photos)
      ..removeAt(_state.currentIndex);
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
      _cache.clear();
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
    _cache.clear();
    super.dispose();
  }
}
