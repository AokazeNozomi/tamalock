import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/crypto/pq_crypto.dart';

enum UnlockPolicy {
  passwordOnly('password_only'),
  biometricOnly('biometric_only'),
  biometricOrPassword('biometric_or_password');

  const UnlockPolicy(this.wireValue);
  final String wireValue;

  static UnlockPolicy fromWire(String value) {
    return UnlockPolicy.values.firstWhere(
      (e) => e.wireValue == value,
      orElse: () => UnlockPolicy.passwordOnly,
    );
  }

  String label(BiometryKind biometry) {
    final bio = biometry.displayName;
    return switch (this) {
      UnlockPolicy.passwordOnly => 'Password',
      UnlockPolicy.biometricOnly => bio,
      UnlockPolicy.biometricOrPassword => '$bio · Password',
    };
  }

  bool get usesPassword =>
      this == UnlockPolicy.passwordOnly ||
      this == UnlockPolicy.biometricOrPassword;

  bool get usesBiometric =>
      this == UnlockPolicy.biometricOnly ||
      this == UnlockPolicy.biometricOrPassword;
}

enum StorageMode {
  local('local'),
  icloud('icloud'),
  syncedFolder('synced_folder');

  const StorageMode(this.wireValue);
  final String wireValue;

  static StorageMode fromWire(String value) {
    return StorageMode.values.firstWhere(
      (e) => e.wireValue == value,
      orElse: () => StorageMode.local,
    );
  }

  bool get isSynced =>
      this == StorageMode.icloud || this == StorageMode.syncedFolder;
}

enum CloudSyncKind {
  icloud('icloud'),
  syncedFolder('synced_folder'),
  none('none');

  const CloudSyncKind(this.wireValue);
  final String wireValue;

  static CloudSyncKind fromWire(String value) {
    return CloudSyncKind.values.firstWhere(
      (e) => e.wireValue == value,
      orElse: () => CloudSyncKind.none,
    );
  }
}

enum BiometryKind {
  faceID('face_id'),
  touchID('touch_id'),
  opticID('optic_id'),
  fingerprint('fingerprint'),
  faceUnlock('face_unlock'),
  biometric('biometric'),
  windowsHello('windows_hello'),
  none('none');

  const BiometryKind(this.wireValue);
  final String wireValue;

  static BiometryKind fromWire(String value) {
    return BiometryKind.values.firstWhere(
      (e) => e.wireValue == value,
      orElse: () => BiometryKind.none,
    );
  }

  bool get isAvailable => this != BiometryKind.none;

  String get displayName => switch (this) {
    BiometryKind.faceID => 'Face ID',
    BiometryKind.touchID => 'Touch ID',
    BiometryKind.opticID => 'Optic ID',
    BiometryKind.fingerprint => 'Fingerprint',
    BiometryKind.faceUnlock => 'Face Unlock',
    BiometryKind.biometric => 'Biometrics',
    BiometryKind.windowsHello => 'Windows Hello',
    BiometryKind.none => 'Biometrics',
  };
}

enum VaultItemKind {
  photo('photo'),
  video('video'),
  audio('audio'),
  comic('comic'),
  file('file'),
  folder('folder');

  const VaultItemKind(this.wireValue);
  final String wireValue;

  static VaultItemKind fromWire(String value) {
    return VaultItemKind.values.firstWhere(
      (e) => e.wireValue == value,
      orElse: () => VaultItemKind.file,
    );
  }
}

@immutable
class VaultCapabilities {
  const VaultCapabilities({
    required this.biometryKind,
    required this.isICloudAvailable,
    CloudSyncKind? cloudSyncKind,
    this.syncedFolderPath,
    this.supportsSyncedFolderConfig = false,
    this.supportsPhotoLibrary = true,
    this.supportsCamera = false,
    this.supportsDeletePhotoOriginals = true,
    this.supportsFoldPostures = true,
    this.supportsScreenCaptureBlock = false,
    this.supportsVisionOverlay = false,
    this.supportsNativePageLift = false,
  }) : cloudSyncKind =
           cloudSyncKind ??
           (isICloudAvailable ? CloudSyncKind.icloud : CloudSyncKind.none);

  final BiometryKind biometryKind;
  final bool isICloudAvailable;
  final CloudSyncKind cloudSyncKind;
  final String? syncedFolderPath;
  final bool supportsSyncedFolderConfig;
  final bool supportsPhotoLibrary;
  final bool supportsCamera;
  final bool supportsDeletePhotoOriginals;
  final bool supportsFoldPostures;
  final bool supportsScreenCaptureBlock;
  final bool supportsVisionOverlay;
  final bool supportsNativePageLift;

  /// True when either Apple iCloud Drive or a user-configured Synced Folder is active.
  bool get hasSyncedStorage =>
      cloudSyncKind == CloudSyncKind.icloud ||
      (cloudSyncKind == CloudSyncKind.syncedFolder &&
          syncedFolderPath != null &&
          syncedFolderPath!.isNotEmpty);

  StorageMode get syncStorageMode => cloudSyncKind == CloudSyncKind.icloud
      ? StorageMode.icloud
      : StorageMode.syncedFolder;

  String get syncStorageLabel =>
      cloudSyncKind == CloudSyncKind.icloud ? 'iCloud' : 'Synced Folder';
}

@immutable
class BoxSummary {
  const BoxSummary({
    required this.id,
    required this.name,
    required this.unlockPolicy,
    required this.storageMode,
    required this.isUnlocked,
    required this.itemCount,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final UnlockPolicy unlockPolicy;
  final StorageMode storageMode;
  final bool isUnlocked;
  final int? itemCount;
  final DateTime createdAt;
  final DateTime updatedAt;

  BoxSummary copyWith({
    String? name,
    UnlockPolicy? unlockPolicy,
    StorageMode? storageMode,
    bool? isUnlocked,
    int? itemCount,
    bool clearItemCount = false,
    DateTime? updatedAt,
  }) {
    return BoxSummary(
      id: id,
      name: name ?? this.name,
      unlockPolicy: unlockPolicy ?? this.unlockPolicy,
      storageMode: storageMode ?? this.storageMode,
      isUnlocked: isUnlocked ?? this.isUnlocked,
      itemCount: clearItemCount ? null : (itemCount ?? this.itemCount),
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

@immutable
class ComicReadingProgress {
  const ComicReadingProgress({
    required this.pageIndex,
    required this.totalPages,
    this.readingDirection = 'rtl',
    this.layoutMode = 'auto',
    this.offsetFirstPage = true,
  });

  final int pageIndex;
  final int totalPages;
  final String readingDirection;
  final String layoutMode;
  final bool offsetFirstPage;
}

@immutable
class MediaPlaybackProgress {
  const MediaPlaybackProgress({
    required this.positionMilliseconds,
    required this.durationMilliseconds,
    this.playbackRate = 1.0,
    this.audioTrackId,
    this.primarySubtitleId,
    this.secondarySubtitleId,
    required this.lastOpenedAtMilliseconds,
  });

  final int positionMilliseconds;
  final int durationMilliseconds;
  final double playbackRate;
  final String? audioTrackId;
  final String? primarySubtitleId;
  final String? secondarySubtitleId;
  final int lastOpenedAtMilliseconds;

  double get positionSeconds => positionMilliseconds / 1000.0;
  double get durationSeconds => durationMilliseconds / 1000.0;
  double get fraction => durationMilliseconds <= 0
      ? 0.0
      : (positionMilliseconds / durationMilliseconds).clamp(0.0, 1.0);
}

enum VaultSearchMatchReason {
  itemName,
  folderName,
  collection,
  bookmark,
}

@immutable
class VaultSearchHit {
  const VaultSearchHit({
    required this.item,
    this.folderPathNames = const [],
    this.matchReason = VaultSearchMatchReason.itemName,
  });

  final VaultItem item;
  final List<String> folderPathNames;
  final VaultSearchMatchReason matchReason;

  String get formattedFolderPath => folderPathNames.join(' › ');
}

@immutable
class VaultDragPayload {
  const VaultDragPayload({
    required this.boxId,
    required this.itemIds,
    this.includesFolders = false,
  });

  final String boxId;
  final List<String> itemIds;
  final bool includesFolders;
}

@immutable
class VaultItem {
  const VaultItem({
    required this.id,
    required this.parentFolderId,
    required this.kind,
    required this.name,
    required this.mimeType,
    required this.sizeBytes,
    required this.createdAt,
    this.width,
    this.height,
    this.durationSeconds,
    required this.hasThumbnail,
    this.hasTrickplay = false,
    this.comicProgress,
    this.mediaProgress,
    this.lastOpenedAtMilliseconds,
    this.attachedToItemId,
    this.contentSha256,
    this.exif = const {},
  });

  final String id;
  final String? parentFolderId;
  final VaultItemKind kind;
  final String name;
  final String mimeType;
  final int sizeBytes;
  final DateTime createdAt;
  final int? width;
  final int? height;
  final double? durationSeconds;
  final bool hasThumbnail;
  final bool hasTrickplay;
  final ComicReadingProgress? comicProgress;
  final MediaPlaybackProgress? mediaProgress;
  final int? lastOpenedAtMilliseconds;
  final String? attachedToItemId;
  final String? contentSha256;
  final Map<String, dynamic> exif;

  bool get isFolder => kind == VaultItemKind.folder;
  bool get isPhoto => kind == VaultItemKind.photo;
  bool get isVideo => kind == VaultItemKind.video;
  bool get isAudio => kind == VaultItemKind.audio;
  bool get isComic => kind == VaultItemKind.comic;

  String get extension {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toUpperCase();
  }

  /// Human-friendly display title with file extension stripped and underscores spaced.
  String get displayTitle =>
      name.replaceAll(RegExp(r'\.[^.]+$'), '').replaceAll('_', ' ');

  double get aspectRatio {
    if (width != null && height != null && width! > 0 && height! > 0) {
      return (width! / height!).clamp(0.45, 2.2);
    }
    if (isComic) return 0.68;
    if (isVideo) return 16 / 9;
    if (isAudio) return 1.0;
    return 1.0;
  }

  String get formattedSize => formatByteSize(sizeBytes);

  String? get formattedDuration {
    if (durationSeconds == null) return null;
    final total = durationSeconds!.round();
    final hours = total ~/ 3600;
    final mins = (total % 3600) ~/ 60;
    final secs = total % 60;
    if (hours > 0) {
      return '$hours:${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
    }
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  VaultItem copyWith({
    String? parentFolderId,
    bool clearParentFolderId = false,
    String? name,
    bool? hasThumbnail,
    bool? hasTrickplay,
    ComicReadingProgress? comicProgress,
    MediaPlaybackProgress? mediaProgress,
    bool clearMediaProgress = false,
    int? lastOpenedAtMilliseconds,
  }) {
    return VaultItem(
      id: id,
      parentFolderId: clearParentFolderId
          ? null
          : (parentFolderId ?? this.parentFolderId),
      kind: kind,
      name: name ?? this.name,
      mimeType: mimeType,
      sizeBytes: sizeBytes,
      createdAt: createdAt,
      width: width,
      height: height,
      durationSeconds: durationSeconds,
      hasThumbnail: hasThumbnail ?? this.hasThumbnail,
      hasTrickplay: hasTrickplay ?? this.hasTrickplay,
      comicProgress: comicProgress ?? this.comicProgress,
      mediaProgress: clearMediaProgress
          ? null
          : (mediaProgress ?? this.mediaProgress),
      lastOpenedAtMilliseconds:
          lastOpenedAtMilliseconds ?? this.lastOpenedAtMilliseconds,
      attachedToItemId: attachedToItemId,
      contentSha256: contentSha256,
      exif: exif,
    );
  }
}

/// Hierarchical folder descriptor for deeply nested move/save pickers.
@immutable
class VaultFolderNode {
  const VaultFolderNode({
    required this.id,
    required this.name,
    this.parentFolderId,
    this.itemCount = 0,
    this.previewItemIds = const [],
    this.children = const [],
  });

  final String id;
  final String name;
  final String? parentFolderId;
  final int itemCount;
  final List<String> previewItemIds;
  final List<VaultFolderNode> children;
}

/// Encrypted per-box user-defined collection persisted in CRDT `.tmm` logs.
@immutable
class VaultCollection {
  const VaultCollection({
    required this.id,
    required this.name,
    this.itemCount = 0,
  });

  final String id;
  final String name;
  final int itemCount;
}

/// Non-blocking background import batch snapshot driving `FloatingProgressPill`.
@immutable
class ImportBatchProgress {
  const ImportBatchProgress({
    required this.boxId,
    required this.completed,
    required this.total,
    this.isCancelling = false,
  });

  final String boxId;
  final int completed;
  final int total;
  final bool isCancelling;

  double get fraction => total <= 0 ? 0.0 : (completed / total).clamp(0.0, 1.0);

  String get label => isCancelling
      ? 'Stopping ($completed of $total saved)…'
      : 'Encrypting ${completed < total ? completed + 1 : total} of $total…';
}

@immutable
class ImportResult {
  const ImportResult({
    required this.importedItems,
    required this.originalsDeleted,
    required this.skippedCount,
    this.duplicateCount = 0,
  });

  final List<VaultItem> importedItems;
  final bool originalsDeleted;
  final int skippedCount;
  final int duplicateCount;
}

@immutable
class ComicPageEntry {
  const ComicPageEntry({
    required this.index,
    required this.name,
    this.width,
    this.height,
  });

  final int index;
  final String name;
  final double? width;
  final double? height;

  factory ComicPageEntry.fromMap(Map<dynamic, dynamic> map) {
    return ComicPageEntry(
      index: (map['index'] as num).toInt(),
      name: (map['name'] as String?) ?? '',
      width: (map['width'] as num?)?.toDouble(),
      height: (map['height'] as num?)?.toDouble(),
    );
  }
}

@immutable
class ComicChapterEntry {
  const ComicChapterEntry({
    required this.title,
    required this.startPageIndex,
  });

  final String title;
  final int startPageIndex;
}

@immutable
class ComicSessionManifest {
  const ComicSessionManifest({
    required this.sessionId,
    this.title = 'Comic',
    required this.format,
    this.pageCount = 0,
    required this.pages,
    this.chapters = const [],
  });

  final String sessionId;
  final String title;
  final String format;
  final int pageCount;
  final List<ComicPageEntry> pages;
  final List<ComicChapterEntry> chapters;

  factory ComicSessionManifest.fromMap(Map<dynamic, dynamic> map) {
    final rawPages = (map['pages'] as List<dynamic>?) ?? const [];
    return ComicSessionManifest(
      sessionId: map['sessionId'] as String,
      title: (map['title'] as String?) ?? 'Comic',
      format: (map['format'] as String?) ?? 'CBZ',
      pageCount: (map['pageCount'] as num?)?.toInt() ?? rawPages.length,
      pages: rawPages
          .cast<Map<dynamic, dynamic>>()
          .map(ComicPageEntry.fromMap)
          .toList(),
    );
  }
}

/// Encrypted manga/comic page bookmark persisted in CRDT `.tmm` logs.
@immutable
class VaultPageBookmark {
  const VaultPageBookmark({
    required this.id,
    required this.itemId,
    required this.pageIndex,
    this.chapterLabel,
    this.note,
    required this.updatedAt,
  });

  final String id;
  final String itemId;
  final int pageIndex;
  final String? chapterLabel;
  final String? note;
  final DateTime updatedAt;
}

/// Encrypted audio/video timestamp or A–B clip bookmark persisted in `.tmm`.
@immutable
class VaultClipBookmark {
  const VaultClipBookmark({
    required this.id,
    required this.itemId,
    required this.startMs,
    this.endMs,
    required this.label,
    this.isLooping = false,
    required this.updatedAt,
  });

  final String id;
  final String itemId;
  final int startMs;
  final int? endMs;
  final String label;
  final bool isLooping;
  final DateTime updatedAt;

  double get startSeconds => startMs / 1000.0;
  double? get endSeconds => endMs == null ? null : endMs! / 1000.0;
  bool get isRange => endMs != null && endMs! > startMs;
}

/// Encrypted sidecar / imported / transcribed subtitle track descriptor.
@immutable
class VaultSubtitleTrack {
  const VaultSubtitleTrack({
    required this.subId,
    required this.itemId,
    required this.label,
    required this.languageCode,
    required this.format,
    required this.source,
  });

  final String subId;
  final String itemId;
  final String label;
  final String languageCode;
  final String format;
  final String source;
}

enum BrowserSortMode {
  newest('Newest'),
  oldest('Oldest'),
  recentlyViewed('Recently Viewed'),
  nameAsc('Name A–Z'),
  nameDesc('Name Z–A'),
  largest('Size'),
  manual('Manual');

  const BrowserSortMode(this.label);
  final String label;
}

/// Deterministic sorting shared across repositories, folder preview builders,
/// and [BoxBrowserViewModel].
List<VaultItem> sortVaultItems(
  List<VaultItem> items, {
  required BrowserSortMode sortMode,
  List<String> manualOrder = const [],
  bool foldersFirst = true,
}) {
  final sorted = List<VaultItem>.from(items);
  if (sorted.length <= 1) return sorted;

  final manualRank = sortMode == BrowserSortMode.manual && manualOrder.isNotEmpty
      ? <String, int>{
          for (var i = 0; i < manualOrder.length; i++) manualOrder[i]: i,
        }
      : null;
  final lowerById = sortMode != BrowserSortMode.largest
      ? <String, String>{
          for (final item in sorted) item.id: item.name.toLowerCase(),
        }
      : null;

  int compareNewest(VaultItem a, VaultItem b) {
    final c = b.createdAt.compareTo(a.createdAt);
    if (c != 0) return c;
    final n = lowerById![a.id]!.compareTo(lowerById[b.id]!);
    if (n != 0) return n;
    return a.id.compareTo(b.id);
  }

  sorted.sort((a, b) {
    if (foldersFirst) {
      if (a.isFolder && !b.isFolder) return -1;
      if (!a.isFolder && b.isFolder) return 1;
    }
    return switch (sortMode) {
      BrowserSortMode.newest => compareNewest(a, b),
      BrowserSortMode.oldest => () {
        final c = a.createdAt.compareTo(b.createdAt);
        if (c != 0) return c;
        final n = lowerById![a.id]!.compareTo(lowerById[b.id]!);
        if (n != 0) return n;
        return a.id.compareTo(b.id);
      }(),
      BrowserSortMode.recentlyViewed => () {
        final ra = a.lastOpenedAtMilliseconds ?? 0;
        final rb = b.lastOpenedAtMilliseconds ?? 0;
        final c = rb.compareTo(ra);
        if (c != 0) return c;
        return compareNewest(a, b);
      }(),
      BrowserSortMode.nameAsc => () {
        final c = lowerById![a.id]!.compareTo(lowerById[b.id]!);
        return c != 0 ? c : a.id.compareTo(b.id);
      }(),
      BrowserSortMode.nameDesc => () {
        final c = lowerById![b.id]!.compareTo(lowerById[a.id]!);
        return c != 0 ? c : a.id.compareTo(b.id);
      }(),
      BrowserSortMode.largest => () {
        final c = b.sizeBytes.compareTo(a.sizeBytes);
        if (c != 0) return c;
        final d = b.createdAt.compareTo(a.createdAt);
        return d != 0 ? d : a.id.compareTo(b.id);
      }(),
      BrowserSortMode.manual => () {
        final ra = manualRank?[a.id];
        final rb = manualRank?[b.id];
        if (ra != null && rb != null) return ra.compareTo(rb);
        if (ra != null) return -1;
        if (rb != null) return 1;
        return compareNewest(a, b);
      }(),
    };
  });
  return sorted;
}

String formatByteSize(int sizeBytes) {
  if (sizeBytes < 1024) return '$sizeBytes B';
  if (sizeBytes < 1024 * 1024) {
    return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
  }
  if (sizeBytes < 1024 * 1024 * 1024) {
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(sizeBytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

/// Maps cryptographic, platform, and generic exceptions into concise user copy.
abstract final class VaultErrorFormatter {
  static String format(Object error) {
    if (error is VaultCryptoException) {
      return switch (error.code) {
        'invalid_credentials' => 'Incorrect password.',
        'box_locked' => 'Unlock this box first.',
        'box_not_found' => 'Box could not be found.',
        'biometric_auth_failed' => 'Biometric authentication failed.',
        _ => error.message,
      };
    }
    if (error is PlatformException) {
      return error.message ?? error.code;
    }
    return error.toString().replaceFirst('Exception: ', '');
  }
}

/// Staged file descriptor returned by native OS pickers and desktop
/// drag-and-drop bridges for Dart PQ encryption.
class StagedImportFile {
  const StagedImportFile({
    required this.path,
    required this.name,
    required this.kind,
    required this.mimeType,
    this.assetId,
    this.width,
    this.height,
    this.durationSeconds,
    this.thumbnailBytes,
    this.deleteStagingFileAfterImport = false,
  });

  final String path;
  final String name;
  final VaultItemKind kind;
  final String mimeType;
  final String? assetId;
  final int? width;
  final int? height;
  final double? durationSeconds;
  final Uint8List? thumbnailBytes;
  final bool deleteStagingFileAfterImport;

  factory StagedImportFile.fromMap(Map<dynamic, dynamic> map) {
    return StagedImportFile(
      path: map['path'] as String,
      name: map['name'] as String,
      kind: VaultItemKind.fromWire((map['kind'] as String?) ?? 'file'),
      mimeType: (map['mimeType'] as String?) ?? 'application/octet-stream',
      assetId: map['assetId'] as String?,
      width: (map['width'] as num?)?.toInt(),
      height: (map['height'] as num?)?.toInt(),
      durationSeconds: (map['durationSeconds'] as num?)?.toDouble(),
      thumbnailBytes: map['thumbnailBytes'] as Uint8List?,
      deleteStagingFileAfterImport:
          (map['deleteAfterImport'] as bool?) ?? false,
    );
  }
}
