// dart format width=80
// GENERATED CODE - DO NOT MODIFY BY HAND

// **************************************************************************
// AutoRouterGenerator
// **************************************************************************

// ignore_for_file: type=lint
// coverage:ignore-file

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart' as _i13;
import 'package:auto_route/auto_route.dart' as _i10;
import 'package:collection/collection.dart' as _i14;
import 'package:flutter/foundation.dart' as _i15;
import 'package:flutter/services.dart' as _i16;
import 'package:material_ui/material_ui.dart' as _i11;
import 'package:tamalock/core/models/vault_models.dart' as _i12;
import 'package:tamalock/features/box_settings/box_settings_view.dart' as _i2;
import 'package:tamalock/features/file_viewer/file_viewer_view.dart' as _i3;
import 'package:tamalock/features/manga_reader/manga_reader_view.dart' as _i4;
import 'package:tamalock/features/media_gallery/media_gallery_view.dart' as _i5;
import 'package:tamalock/features/media_playback/audio_player/audio_player_view.dart'
    as _i1;
import 'package:tamalock/features/media_playback/video_player/video_player_view.dart'
    as _i8;
import 'package:tamalock/features/photo_viewer/photo_viewer_view.dart' as _i6;
import 'package:tamalock/features/settings/settings_view.dart' as _i7;
import 'package:tamalock/features/workspace/workspace_view.dart' as _i9;

/// generated route for
/// [_i1.AudioPlayerView]
class AudioPlayerRoute extends _i10.PageRouteInfo<AudioPlayerRouteArgs> {
  AudioPlayerRoute({
    _i11.Key? key,
    required String boxId,
    required _i12.VaultItem item,
    List<_i12.VaultItem> siblingAudioItems = const [],
    _i13.FoldPostureGeometry? postureOverride,
    List<_i10.PageRouteInfo>? children,
  }) : super(
         AudioPlayerRoute.name,
         args: AudioPlayerRouteArgs(
           key: key,
           boxId: boxId,
           item: item,
           siblingAudioItems: siblingAudioItems,
           postureOverride: postureOverride,
         ),
         initialChildren: children,
       );

  static const String name = 'AudioPlayerRoute';

  static _i10.PageInfo page = _i10.PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<AudioPlayerRouteArgs>();
      return _i1.AudioPlayerView(
        key: args.key,
        boxId: args.boxId,
        item: args.item,
        siblingAudioItems: args.siblingAudioItems,
        postureOverride: args.postureOverride,
      );
    },
  );
}

class AudioPlayerRouteArgs {
  const AudioPlayerRouteArgs({
    this.key,
    required this.boxId,
    required this.item,
    this.siblingAudioItems = const [],
    this.postureOverride,
  });

  final _i11.Key? key;

  final String boxId;

  final _i12.VaultItem item;

  final List<_i12.VaultItem> siblingAudioItems;

  final _i13.FoldPostureGeometry? postureOverride;

  @override
  String toString() {
    return 'AudioPlayerRouteArgs{key: $key, boxId: $boxId, item: $item, siblingAudioItems: $siblingAudioItems, postureOverride: $postureOverride}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! AudioPlayerRouteArgs) return false;
    return key == other.key &&
        boxId == other.boxId &&
        item == other.item &&
        const _i14.ListEquality<_i12.VaultItem>().equals(
          siblingAudioItems,
          other.siblingAudioItems,
        ) &&
        postureOverride == other.postureOverride;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      boxId.hashCode ^
      item.hashCode ^
      const _i14.ListEquality<_i12.VaultItem>().hash(siblingAudioItems) ^
      postureOverride.hashCode;
}

/// generated route for
/// [_i2.BoxSettingsView]
class BoxSettingsRoute extends _i10.PageRouteInfo<BoxSettingsRouteArgs> {
  BoxSettingsRoute({
    _i11.Key? key,
    required _i12.BoxSummary box,
    _i13.FoldPostureGeometry? postureOverride,
    List<_i10.PageRouteInfo>? children,
  }) : super(
         BoxSettingsRoute.name,
         args: BoxSettingsRouteArgs(
           key: key,
           box: box,
           postureOverride: postureOverride,
         ),
         initialChildren: children,
       );

  static const String name = 'BoxSettingsRoute';

  static _i10.PageInfo page = _i10.PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<BoxSettingsRouteArgs>();
      return _i2.BoxSettingsView(
        key: args.key,
        box: args.box,
        postureOverride: args.postureOverride,
      );
    },
  );
}

class BoxSettingsRouteArgs {
  const BoxSettingsRouteArgs({
    this.key,
    required this.box,
    this.postureOverride,
  });

  final _i11.Key? key;

  final _i12.BoxSummary box;

  final _i13.FoldPostureGeometry? postureOverride;

  @override
  String toString() {
    return 'BoxSettingsRouteArgs{key: $key, box: $box, postureOverride: $postureOverride}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! BoxSettingsRouteArgs) return false;
    return key == other.key &&
        box == other.box &&
        postureOverride == other.postureOverride;
  }

  @override
  int get hashCode => key.hashCode ^ box.hashCode ^ postureOverride.hashCode;
}

/// generated route for
/// [_i3.FileViewerView]
class FileViewerRoute extends _i10.PageRouteInfo<FileViewerRouteArgs> {
  FileViewerRoute({
    _i15.Key? key,
    required String boxId,
    required _i12.VaultItem item,
    _i15.ValueChanged<String>? onBlockedExternalMedia,
    List<_i10.PageRouteInfo>? children,
  }) : super(
         FileViewerRoute.name,
         args: FileViewerRouteArgs(
           key: key,
           boxId: boxId,
           item: item,
           onBlockedExternalMedia: onBlockedExternalMedia,
         ),
         initialChildren: children,
       );

  static const String name = 'FileViewerRoute';

  static _i10.PageInfo page = _i10.PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<FileViewerRouteArgs>();
      return _i3.FileViewerView(
        key: args.key,
        boxId: args.boxId,
        item: args.item,
        onBlockedExternalMedia: args.onBlockedExternalMedia,
      );
    },
  );
}

class FileViewerRouteArgs {
  const FileViewerRouteArgs({
    this.key,
    required this.boxId,
    required this.item,
    this.onBlockedExternalMedia,
  });

  final _i15.Key? key;

  final String boxId;

  final _i12.VaultItem item;

  final _i15.ValueChanged<String>? onBlockedExternalMedia;

  @override
  String toString() {
    return 'FileViewerRouteArgs{key: $key, boxId: $boxId, item: $item, onBlockedExternalMedia: $onBlockedExternalMedia}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! FileViewerRouteArgs) return false;
    return key == other.key &&
        boxId == other.boxId &&
        item == other.item &&
        onBlockedExternalMedia == other.onBlockedExternalMedia;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      boxId.hashCode ^
      item.hashCode ^
      onBlockedExternalMedia.hashCode;
}

/// generated route for
/// [_i4.MangaReaderView]
class MangaReaderRoute extends _i10.PageRouteInfo<MangaReaderRouteArgs> {
  MangaReaderRoute({
    _i11.Key? key,
    required String boxId,
    required _i12.VaultItem item,
    _i13.FoldPostureGeometry? postureOverride,
    List<_i10.PageRouteInfo>? children,
  }) : super(
         MangaReaderRoute.name,
         args: MangaReaderRouteArgs(
           key: key,
           boxId: boxId,
           item: item,
           postureOverride: postureOverride,
         ),
         initialChildren: children,
       );

  static const String name = 'MangaReaderRoute';

  static _i10.PageInfo page = _i10.PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<MangaReaderRouteArgs>();
      return _i4.MangaReaderView(
        key: args.key,
        boxId: args.boxId,
        item: args.item,
        postureOverride: args.postureOverride,
      );
    },
  );
}

class MangaReaderRouteArgs {
  const MangaReaderRouteArgs({
    this.key,
    required this.boxId,
    required this.item,
    this.postureOverride,
  });

  final _i11.Key? key;

  final String boxId;

  final _i12.VaultItem item;

  final _i13.FoldPostureGeometry? postureOverride;

  @override
  String toString() {
    return 'MangaReaderRouteArgs{key: $key, boxId: $boxId, item: $item, postureOverride: $postureOverride}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! MangaReaderRouteArgs) return false;
    return key == other.key &&
        boxId == other.boxId &&
        item == other.item &&
        postureOverride == other.postureOverride;
  }

  @override
  int get hashCode =>
      key.hashCode ^ boxId.hashCode ^ item.hashCode ^ postureOverride.hashCode;
}

/// generated route for
/// [_i5.MediaGalleryView]
class MediaGalleryRoute extends _i10.PageRouteInfo<MediaGalleryRouteArgs> {
  MediaGalleryRoute({
    _i11.Key? key,
    required String boxId,
    required List<_i12.VaultItem> items,
    required int initialIndex,
    List<_i10.PageRouteInfo>? children,
  }) : super(
         MediaGalleryRoute.name,
         args: MediaGalleryRouteArgs(
           key: key,
           boxId: boxId,
           items: items,
           initialIndex: initialIndex,
         ),
         initialChildren: children,
       );

  static const String name = 'MediaGalleryRoute';

  static _i10.PageInfo page = _i10.PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<MediaGalleryRouteArgs>();
      return _i5.MediaGalleryView(
        key: args.key,
        boxId: args.boxId,
        items: args.items,
        initialIndex: args.initialIndex,
      );
    },
  );
}

class MediaGalleryRouteArgs {
  const MediaGalleryRouteArgs({
    this.key,
    required this.boxId,
    required this.items,
    required this.initialIndex,
  });

  final _i11.Key? key;

  final String boxId;

  final List<_i12.VaultItem> items;

  final int initialIndex;

  @override
  String toString() {
    return 'MediaGalleryRouteArgs{key: $key, boxId: $boxId, items: $items, initialIndex: $initialIndex}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! MediaGalleryRouteArgs) return false;
    return key == other.key &&
        boxId == other.boxId &&
        const _i14.ListEquality<_i12.VaultItem>().equals(items, other.items) &&
        initialIndex == other.initialIndex;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      boxId.hashCode ^
      const _i14.ListEquality<_i12.VaultItem>().hash(items) ^
      initialIndex.hashCode;
}

/// generated route for
/// [_i6.PhotoViewerView]
class PhotoViewerRoute extends _i10.PageRouteInfo<PhotoViewerRouteArgs> {
  PhotoViewerRoute({
    _i15.Key? key,
    required String boxId,
    required List<_i12.VaultItem> photos,
    required int initialIndex,
    int? galleryIndexOverride,
    int? galleryTotalOverride,
    bool? isSlideshowPlayingOverride,
    _i15.VoidCallback? onToggleSlideshowOverride,
    _i15.VoidCallback? onNavigatePrevious,
    _i15.VoidCallback? onNavigateNext,
    _i15.VoidCallback? onItemDeleted,
    _i15.ValueChanged<bool>? onZoomChanged,
    List<_i10.PageRouteInfo>? children,
  }) : super(
         PhotoViewerRoute.name,
         args: PhotoViewerRouteArgs(
           key: key,
           boxId: boxId,
           photos: photos,
           initialIndex: initialIndex,
           galleryIndexOverride: galleryIndexOverride,
           galleryTotalOverride: galleryTotalOverride,
           isSlideshowPlayingOverride: isSlideshowPlayingOverride,
           onToggleSlideshowOverride: onToggleSlideshowOverride,
           onNavigatePrevious: onNavigatePrevious,
           onNavigateNext: onNavigateNext,
           onItemDeleted: onItemDeleted,
           onZoomChanged: onZoomChanged,
         ),
         initialChildren: children,
       );

  static const String name = 'PhotoViewerRoute';

  static _i10.PageInfo page = _i10.PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<PhotoViewerRouteArgs>();
      return _i6.PhotoViewerView(
        key: args.key,
        boxId: args.boxId,
        photos: args.photos,
        initialIndex: args.initialIndex,
        galleryIndexOverride: args.galleryIndexOverride,
        galleryTotalOverride: args.galleryTotalOverride,
        isSlideshowPlayingOverride: args.isSlideshowPlayingOverride,
        onToggleSlideshowOverride: args.onToggleSlideshowOverride,
        onNavigatePrevious: args.onNavigatePrevious,
        onNavigateNext: args.onNavigateNext,
        onItemDeleted: args.onItemDeleted,
        onZoomChanged: args.onZoomChanged,
      );
    },
  );
}

class PhotoViewerRouteArgs {
  const PhotoViewerRouteArgs({
    this.key,
    required this.boxId,
    required this.photos,
    required this.initialIndex,
    this.galleryIndexOverride,
    this.galleryTotalOverride,
    this.isSlideshowPlayingOverride,
    this.onToggleSlideshowOverride,
    this.onNavigatePrevious,
    this.onNavigateNext,
    this.onItemDeleted,
    this.onZoomChanged,
  });

  final _i15.Key? key;

  final String boxId;

  final List<_i12.VaultItem> photos;

  final int initialIndex;

  final int? galleryIndexOverride;

  final int? galleryTotalOverride;

  final bool? isSlideshowPlayingOverride;

  final _i15.VoidCallback? onToggleSlideshowOverride;

  final _i15.VoidCallback? onNavigatePrevious;

  final _i15.VoidCallback? onNavigateNext;

  final _i15.VoidCallback? onItemDeleted;

  final _i15.ValueChanged<bool>? onZoomChanged;

  @override
  String toString() {
    return 'PhotoViewerRouteArgs{key: $key, boxId: $boxId, photos: $photos, initialIndex: $initialIndex, galleryIndexOverride: $galleryIndexOverride, galleryTotalOverride: $galleryTotalOverride, isSlideshowPlayingOverride: $isSlideshowPlayingOverride, onToggleSlideshowOverride: $onToggleSlideshowOverride, onNavigatePrevious: $onNavigatePrevious, onNavigateNext: $onNavigateNext, onItemDeleted: $onItemDeleted, onZoomChanged: $onZoomChanged}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PhotoViewerRouteArgs) return false;
    return key == other.key &&
        boxId == other.boxId &&
        const _i14.ListEquality<_i12.VaultItem>().equals(
          photos,
          other.photos,
        ) &&
        initialIndex == other.initialIndex &&
        galleryIndexOverride == other.galleryIndexOverride &&
        galleryTotalOverride == other.galleryTotalOverride &&
        isSlideshowPlayingOverride == other.isSlideshowPlayingOverride &&
        onToggleSlideshowOverride == other.onToggleSlideshowOverride &&
        onNavigatePrevious == other.onNavigatePrevious &&
        onNavigateNext == other.onNavigateNext &&
        onItemDeleted == other.onItemDeleted &&
        onZoomChanged == other.onZoomChanged;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      boxId.hashCode ^
      const _i14.ListEquality<_i12.VaultItem>().hash(photos) ^
      initialIndex.hashCode ^
      galleryIndexOverride.hashCode ^
      galleryTotalOverride.hashCode ^
      isSlideshowPlayingOverride.hashCode ^
      onToggleSlideshowOverride.hashCode ^
      onNavigatePrevious.hashCode ^
      onNavigateNext.hashCode ^
      onItemDeleted.hashCode ^
      onZoomChanged.hashCode;
}

/// generated route for
/// [_i7.SettingsView]
class SettingsRoute extends _i10.PageRouteInfo<SettingsRouteArgs> {
  SettingsRoute({
    _i15.Key? key,
    bool embedded = false,
    _i15.VoidCallback? onToggleSidebar,
    _i15.VoidCallback? onBack,
    _i15.VoidCallback? onPromoteToEmbedded,
    double leadingChromeClearance = 0.0,
    _i13.FoldPostureGeometry? postureOverride,
    List<_i10.PageRouteInfo>? children,
  }) : super(
         SettingsRoute.name,
         args: SettingsRouteArgs(
           key: key,
           embedded: embedded,
           onToggleSidebar: onToggleSidebar,
           onBack: onBack,
           onPromoteToEmbedded: onPromoteToEmbedded,
           leadingChromeClearance: leadingChromeClearance,
           postureOverride: postureOverride,
         ),
         initialChildren: children,
       );

  static const String name = 'SettingsRoute';

  static _i10.PageInfo page = _i10.PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<SettingsRouteArgs>(
        orElse: () => const SettingsRouteArgs(),
      );
      return _i7.SettingsView(
        key: args.key,
        embedded: args.embedded,
        onToggleSidebar: args.onToggleSidebar,
        onBack: args.onBack,
        onPromoteToEmbedded: args.onPromoteToEmbedded,
        leadingChromeClearance: args.leadingChromeClearance,
        postureOverride: args.postureOverride,
      );
    },
  );
}

class SettingsRouteArgs {
  const SettingsRouteArgs({
    this.key,
    this.embedded = false,
    this.onToggleSidebar,
    this.onBack,
    this.onPromoteToEmbedded,
    this.leadingChromeClearance = 0.0,
    this.postureOverride,
  });

  final _i15.Key? key;

  final bool embedded;

  final _i15.VoidCallback? onToggleSidebar;

  final _i15.VoidCallback? onBack;

  final _i15.VoidCallback? onPromoteToEmbedded;

  final double leadingChromeClearance;

  final _i13.FoldPostureGeometry? postureOverride;

  @override
  String toString() {
    return 'SettingsRouteArgs{key: $key, embedded: $embedded, onToggleSidebar: $onToggleSidebar, onBack: $onBack, onPromoteToEmbedded: $onPromoteToEmbedded, leadingChromeClearance: $leadingChromeClearance, postureOverride: $postureOverride}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! SettingsRouteArgs) return false;
    return key == other.key &&
        embedded == other.embedded &&
        onToggleSidebar == other.onToggleSidebar &&
        onBack == other.onBack &&
        onPromoteToEmbedded == other.onPromoteToEmbedded &&
        leadingChromeClearance == other.leadingChromeClearance &&
        postureOverride == other.postureOverride;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      embedded.hashCode ^
      onToggleSidebar.hashCode ^
      onBack.hashCode ^
      onPromoteToEmbedded.hashCode ^
      leadingChromeClearance.hashCode ^
      postureOverride.hashCode;
}

/// generated route for
/// [_i8.VideoPlayerView]
class VideoPlayerRoute extends _i10.PageRouteInfo<VideoPlayerRouteArgs> {
  VideoPlayerRoute({
    _i11.Key? key,
    required String boxId,
    required _i12.VaultItem item,
    List<_i12.VaultItem> siblingVideos = const [],
    _i13.FoldPostureGeometry? postureOverride,
    _i16.VoidCallback? onNavigatePrevious,
    _i16.VoidCallback? onNavigateNext,
    _i16.VoidCallback? onItemDeleted,
    List<_i10.PageRouteInfo>? children,
  }) : super(
         VideoPlayerRoute.name,
         args: VideoPlayerRouteArgs(
           key: key,
           boxId: boxId,
           item: item,
           siblingVideos: siblingVideos,
           postureOverride: postureOverride,
           onNavigatePrevious: onNavigatePrevious,
           onNavigateNext: onNavigateNext,
           onItemDeleted: onItemDeleted,
         ),
         initialChildren: children,
       );

  static const String name = 'VideoPlayerRoute';

  static _i10.PageInfo page = _i10.PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<VideoPlayerRouteArgs>();
      return _i8.VideoPlayerView(
        key: args.key,
        boxId: args.boxId,
        item: args.item,
        siblingVideos: args.siblingVideos,
        postureOverride: args.postureOverride,
        onNavigatePrevious: args.onNavigatePrevious,
        onNavigateNext: args.onNavigateNext,
        onItemDeleted: args.onItemDeleted,
      );
    },
  );
}

class VideoPlayerRouteArgs {
  const VideoPlayerRouteArgs({
    this.key,
    required this.boxId,
    required this.item,
    this.siblingVideos = const [],
    this.postureOverride,
    this.onNavigatePrevious,
    this.onNavigateNext,
    this.onItemDeleted,
  });

  final _i11.Key? key;

  final String boxId;

  final _i12.VaultItem item;

  final List<_i12.VaultItem> siblingVideos;

  final _i13.FoldPostureGeometry? postureOverride;

  final _i16.VoidCallback? onNavigatePrevious;

  final _i16.VoidCallback? onNavigateNext;

  final _i16.VoidCallback? onItemDeleted;

  @override
  String toString() {
    return 'VideoPlayerRouteArgs{key: $key, boxId: $boxId, item: $item, siblingVideos: $siblingVideos, postureOverride: $postureOverride, onNavigatePrevious: $onNavigatePrevious, onNavigateNext: $onNavigateNext, onItemDeleted: $onItemDeleted}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! VideoPlayerRouteArgs) return false;
    return key == other.key &&
        boxId == other.boxId &&
        item == other.item &&
        const _i14.ListEquality<_i12.VaultItem>().equals(
          siblingVideos,
          other.siblingVideos,
        ) &&
        postureOverride == other.postureOverride &&
        onNavigatePrevious == other.onNavigatePrevious &&
        onNavigateNext == other.onNavigateNext &&
        onItemDeleted == other.onItemDeleted;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      boxId.hashCode ^
      item.hashCode ^
      const _i14.ListEquality<_i12.VaultItem>().hash(siblingVideos) ^
      postureOverride.hashCode ^
      onNavigatePrevious.hashCode ^
      onNavigateNext.hashCode ^
      onItemDeleted.hashCode;
}

/// generated route for
/// [_i9.WorkspaceView]
class WorkspaceRoute extends _i10.PageRouteInfo<WorkspaceRouteArgs> {
  WorkspaceRoute({
    _i15.Key? key,
    _i13.FoldPostureGeometry? postureOverride,
    List<_i10.PageRouteInfo>? children,
  }) : super(
         WorkspaceRoute.name,
         args: WorkspaceRouteArgs(key: key, postureOverride: postureOverride),
         initialChildren: children,
       );

  static const String name = 'WorkspaceRoute';

  static _i10.PageInfo page = _i10.PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<WorkspaceRouteArgs>(
        orElse: () => const WorkspaceRouteArgs(),
      );
      return _i9.WorkspaceView(
        key: args.key,
        postureOverride: args.postureOverride,
      );
    },
  );
}

class WorkspaceRouteArgs {
  const WorkspaceRouteArgs({this.key, this.postureOverride});

  final _i15.Key? key;

  final _i13.FoldPostureGeometry? postureOverride;

  @override
  String toString() {
    return 'WorkspaceRouteArgs{key: $key, postureOverride: $postureOverride}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! WorkspaceRouteArgs) return false;
    return key == other.key && postureOverride == other.postureOverride;
  }

  @override
  int get hashCode => key.hashCode ^ postureOverride.hashCode;
}
