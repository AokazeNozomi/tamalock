import 'package:dart_mappable/dart_mappable.dart';
import 'package:flutter/foundation.dart';

import '../../core/models/vault_models.dart';

part 'photo_viewer_model.mapper.dart';

/// Value-equality family argument for [PhotoViewerController].
@immutable
final class PhotoViewerArgs {
  PhotoViewerArgs({
    required this.boxId,
    required this.initialIndex,
    required List<String> photoIds,
    this.sessionToken = 0,
  }) : photoIds = List<String>.unmodifiable(photoIds);

  final String boxId;
  final int initialIndex;
  final List<String> photoIds;
  final int sessionToken;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PhotoViewerArgs &&
          other.boxId == boxId &&
          other.initialIndex == initialIndex &&
          other.sessionToken == sessionToken &&
          listEquals(other.photoIds, photoIds);

  @override
  int get hashCode =>
      Object.hash(boxId, initialIndex, sessionToken, Object.hashAll(photoIds));
}

@MappableClass(
  generateMethods:
      GenerateMethods.copy | GenerateMethods.equals | GenerateMethods.stringify,
)
class PhotoViewerState with PhotoViewerStateMappable {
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
}
