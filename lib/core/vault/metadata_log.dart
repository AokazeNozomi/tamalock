import 'dart:convert';
import 'dart:typed_data';

import '../crypto/crypto_worker.dart';
import '../crypto/pq_crypto.dart';
import '../crypto/vault_uuid.dart';

/// Deterministic Hybrid Logical Clock (HLC) timestamp for conflict-free
/// multi-device CRDT/LWW metadata log merging.
final class HlcTimestamp implements Comparable<HlcTimestamp> {
  const HlcTimestamp({
    required this.wallMs,
    required this.counter,
    required this.deviceId,
  });

  final int wallMs;
  final int counter;
  final String deviceId;

  @override
  int compareTo(HlcTimestamp other) {
    final w = wallMs.compareTo(other.wallMs);
    if (w != 0) return w;
    final c = counter.compareTo(other.counter);
    if (c != 0) return c;
    return deviceId.compareTo(other.deviceId);
  }

  bool operator >(HlcTimestamp other) => compareTo(other) > 0;
  bool operator >=(HlcTimestamp other) => compareTo(other) >= 0;
  bool operator <(HlcTimestamp other) => compareTo(other) < 0;
  bool operator <=(HlcTimestamp other) => compareTo(other) <= 0;

  Map<String, dynamic> toJson() => {
    'wallMs': wallMs,
    'counter': counter,
    'deviceId': deviceId,
  };

  factory HlcTimestamp.fromJson(Map<String, dynamic> json) => HlcTimestamp(
    wallMs: (json['wallMs'] as num).toInt(),
    counter: (json['counter'] as num).toInt(),
    deviceId: (json['deviceId'] as String).toLowerCase(),
  );

  @override
  bool operator ==(Object other) =>
      other is HlcTimestamp &&
      other.wallMs == wallMs &&
      other.counter == counter &&
      other.deviceId == deviceId;

  @override
  int get hashCode => Object.hash(wallMs, counter, deviceId);
}

/// Stateful per-device HLC generator.
final class HlcClock {
  HlcClock({required String deviceId, int Function()? nowMs})
    : deviceId = VaultUuid.requireSafeId(deviceId, fieldName: 'deviceId'),
      _nowMs = nowMs ?? (() => DateTime.now().toUtc().millisecondsSinceEpoch);

  final String deviceId;
  final int Function() _nowMs;
  int _lastWallMs = 0;
  int _counter = 0;

  HlcTimestamp tick() {
    final now = _nowMs();
    if (now > _lastWallMs) {
      _lastWallMs = now;
      _counter = 0;
    } else {
      _counter += 1;
    }
    return HlcTimestamp(
      wallMs: _lastWallMs,
      counter: _counter,
      deviceId: deviceId,
    );
  }

  void observe(HlcTimestamp remote) {
    final now = _nowMs();
    if (now > _lastWallMs && now > remote.wallMs) {
      _lastWallMs = now;
      _counter = 0;
    } else if (_lastWallMs == remote.wallMs) {
      _counter = (_counter > remote.counter ? _counter : remote.counter) + 1;
    } else if (remote.wallMs > _lastWallMs) {
      _lastWallMs = remote.wallMs;
      _counter = remote.counter + 1;
    } else {
      _counter += 1;
    }
  }
}

/// Canonical wire-format operation kind strings for `.tmm` metadata logs.
enum VaultMetaOpKind {
  upsertFolder('upsert_folder'),
  deleteFolder('delete_folder'),
  upsertItem('upsert_item'),
  deleteItem('delete_item'),
  upsertCollection('upsert_collection'),
  deleteCollection('delete_collection'),
  setItemCollections('set_item_collections'),
  upsertReadingProgress('upsert_reading_progress'),
  upsertPageBookmark('upsert_page_bookmark'),
  setWideSpreadOverride('set_wide_spread_override'),
  upsertClipBookmark('upsert_clip_bookmark'),
  attachSubtitleTrack('attach_subtitle_track'),
  setManualOrder('set_manual_order'),
  upsertMediaProgress('upsert_media_progress'),
  unknown('unknown');

  const VaultMetaOpKind(this.wireValue);
  final String wireValue;

  static VaultMetaOpKind fromWire(String value) => values.firstWhere(
    (k) => k.wireValue == value,
    orElse: () => VaultMetaOpKind.unknown,
  );
}

/// Strongly-typed sealed CRDT/LWW metadata operation hierarchy.
///
/// Serializes to the exact canonical wire JSON schema
/// `{ opId, ts, kind, targetId, payload }` shared with Swift `TamalockCore`.
sealed class VaultMetaOp {
  const VaultMetaOp({
    required this.opId,
    required this.timestamp,
    required this.targetId,
  });

  final String opId;
  final HlcTimestamp timestamp;
  final String targetId;

  VaultMetaOpKind get kind;
  String get wireKind => kind.wireValue;
  String get compactionKey;
  Map<String, dynamic> encodePayload();

  Map<String, dynamic> toJson() => {
    'opId': opId,
    'ts': timestamp.toJson(),
    'kind': wireKind,
    'targetId': targetId,
    'payload': encodePayload(),
  };

  factory VaultMetaOp.fromJson(Map<String, dynamic> json) {
    final opId = json['opId'] as String;
    final ts = HlcTimestamp.fromJson(
      Map<String, dynamic>.from(json['ts'] as Map),
    );
    final targetId = json['targetId'] as String;
    final rawKind = json['kind'] as String;
    final kind = VaultMetaOpKind.fromWire(rawKind);
    final p = Map<String, dynamic>.from((json['payload'] as Map?) ?? const {});

    return switch (kind) {
      VaultMetaOpKind.upsertFolder => UpsertFolderOp(
        opId: opId,
        timestamp: ts,
        targetId: targetId,
        name: (p['name'] as String?) ?? '',
        parentFolderId: p['parentFolderId'] as String?,
        createdAtMs: (p['createdAtMs'] as num?)?.toInt() ?? ts.wallMs,
      ),
      VaultMetaOpKind.deleteFolder => DeleteFolderOp(
        opId: opId,
        timestamp: ts,
        targetId: targetId,
      ),
      VaultMetaOpKind.upsertItem => UpsertItemOp(
        opId: opId,
        timestamp: ts,
        targetId: targetId,
        itemKind: (p['kind'] as String?) ?? 'file',
        name: (p['name'] as String?) ?? '',
        mimeType: (p['mimeType'] as String?) ?? 'application/octet-stream',
        sizeBytes: (p['sizeBytes'] as num?)?.toInt() ?? 0,
        createdAtMs: (p['createdAtMs'] as num?)?.toInt() ?? ts.wallMs,
        parentFolderId: p['parentFolderId'] as String?,
        width: (p['width'] as num?)?.toInt(),
        height: (p['height'] as num?)?.toInt(),
        durationSeconds: (p['durationSeconds'] as num?)?.toDouble(),
        hasThumbnail: (p['hasThumbnail'] as bool?) ?? false,
        hasTrickplay: (p['hasTrickplay'] as bool?) ?? false,
        attachedToItemId: p['attachedToItemId'] as String?,
        exif: Map<String, dynamic>.from((p['exif'] as Map?) ?? const {}),
        contentSha256: p['contentSha256'] as String?,
      ),
      VaultMetaOpKind.deleteItem => DeleteItemOp(
        opId: opId,
        timestamp: ts,
        targetId: targetId,
      ),
      VaultMetaOpKind.upsertCollection => UpsertCollectionOp(
        opId: opId,
        timestamp: ts,
        targetId: targetId,
        name: (p['name'] as String?) ?? '',
      ),
      VaultMetaOpKind.deleteCollection => DeleteCollectionOp(
        opId: opId,
        timestamp: ts,
        targetId: targetId,
      ),
      VaultMetaOpKind.setItemCollections => SetItemCollectionsOp(
        opId: opId,
        timestamp: ts,
        targetId: targetId,
        collectionIds: ((p['collectionIds'] as List?) ?? const [])
            .map((e) => e.toString())
            .toSet(),
      ),
      VaultMetaOpKind.upsertReadingProgress => UpsertReadingProgressOp(
        opId: opId,
        timestamp: ts,
        targetId: targetId,
        pageIndex: (p['pageIndex'] as num?)?.toInt() ?? 0,
        totalPages: (p['totalPages'] as num?)?.toInt() ?? 0,
        readingDirection: (p['readingDirection'] as String?) ?? 'rtl',
        layoutMode: (p['layoutMode'] as String?) ?? 'auto',
        offsetFirstPage: (p['offsetFirstPage'] as bool?) ?? true,
      ),
      VaultMetaOpKind.upsertPageBookmark => UpsertPageBookmarkOp(
        opId: opId,
        timestamp: ts,
        targetId: targetId,
        itemId: (p['itemId'] as String?) ?? '',
        pageIndex: (p['pageIndex'] as num?)?.toInt() ?? 0,
        chapterLabel: p['chapterLabel'] as String?,
        note: p['note'] as String?,
        deleted: (p['deleted'] as bool?) ?? false,
      ),
      VaultMetaOpKind.setWideSpreadOverride => SetWideSpreadOverrideOp(
        opId: opId,
        timestamp: ts,
        targetId: targetId,
        pageIndex: (p['pageIndex'] as num?)?.toInt() ?? 0,
        isWideSpread: (p['isWideSpread'] as bool?) ?? false,
      ),
      VaultMetaOpKind.upsertClipBookmark => UpsertClipBookmarkOp(
        opId: opId,
        timestamp: ts,
        targetId: targetId,
        itemId: (p['itemId'] as String?) ?? '',
        startMs: (p['startMs'] as num?)?.toInt() ?? 0,
        endMs: (p['endMs'] as num?)?.toInt(),
        label: (p['label'] as String?) ?? '',
        isLooping: (p['isLooping'] as bool?) ?? false,
        deleted: (p['deleted'] as bool?) ?? false,
      ),
      VaultMetaOpKind.attachSubtitleTrack => AttachSubtitleTrackOp(
        opId: opId,
        timestamp: ts,
        targetId: targetId,
        itemId: (p['itemId'] as String?) ?? '',
        label: (p['label'] as String?) ?? '',
        languageCode: (p['languageCode'] as String?) ?? 'und',
        format: (p['format'] as String?) ?? 'vtt',
        source: (p['source'] as String?) ?? 'imported',
        deleted: (p['deleted'] as bool?) ?? false,
      ),
      VaultMetaOpKind.setManualOrder => SetManualOrderOp(
        opId: opId,
        timestamp: ts,
        targetId: targetId,
        orderedIds: ((p['orderedIds'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
      ),
      VaultMetaOpKind.upsertMediaProgress => UpsertMediaProgressOp(
        opId: opId,
        timestamp: ts,
        targetId: targetId,
        positionMilliseconds:
            (p['positionMilliseconds'] as num?)?.toInt() ?? 0,
        durationMilliseconds:
            (p['durationMilliseconds'] as num?)?.toInt() ?? 0,
        playbackRate: (p['playbackRate'] as num?)?.toDouble() ?? 1.0,
        audioTrackId: p['audioTrackId'] as String?,
        primarySubtitleId: p['primarySubtitleId'] as String?,
        secondarySubtitleId: p['secondarySubtitleId'] as String?,
        lastOpenedAtMilliseconds:
            (p['lastOpenedAtMilliseconds'] as num?)?.toInt() ?? ts.wallMs,
      ),
      VaultMetaOpKind.unknown => UnknownMetaOp(
        opId: opId,
        timestamp: ts,
        targetId: targetId,
        rawKind: rawKind,
        rawPayload: p,
      ),
    };
  }
}

final class UpsertFolderOp extends VaultMetaOp {
  const UpsertFolderOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    required this.name,
    this.parentFolderId,
    required this.createdAtMs,
  });

  final String name;
  final String? parentFolderId;
  final int createdAtMs;

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.upsertFolder;
  @override
  String get compactionKey => 'folder:$targetId';
  @override
  Map<String, dynamic> encodePayload() => {
    'name': name,
    'parentFolderId': parentFolderId,
    'createdAtMs': createdAtMs,
  };
}

final class DeleteFolderOp extends VaultMetaOp {
  const DeleteFolderOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
  });

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.deleteFolder;
  @override
  String get compactionKey => 'folder:$targetId';
  @override
  Map<String, dynamic> encodePayload() => const {};
}

final class UpsertItemOp extends VaultMetaOp {
  const UpsertItemOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    required this.itemKind,
    required this.name,
    required this.mimeType,
    required this.sizeBytes,
    required this.createdAtMs,
    this.parentFolderId,
    this.width,
    this.height,
    this.durationSeconds,
    this.hasThumbnail = false,
    this.hasTrickplay = false,
    this.attachedToItemId,
    this.exif = const {},
    this.contentSha256,
  });

  final String itemKind;
  final String name;
  final String mimeType;
  final int sizeBytes;
  final int createdAtMs;
  final String? parentFolderId;
  final int? width;
  final int? height;
  final double? durationSeconds;
  final bool hasThumbnail;
  final bool hasTrickplay;
  final String? attachedToItemId;
  final Map<String, dynamic> exif;
  final String? contentSha256;

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.upsertItem;
  @override
  String get compactionKey => 'item:$targetId';
  @override
  Map<String, dynamic> encodePayload() => {
    'kind': itemKind,
    'name': name,
    'mimeType': mimeType,
    'sizeBytes': sizeBytes,
    'createdAtMs': createdAtMs,
    'parentFolderId': parentFolderId,
    'width': width,
    'height': height,
    'durationSeconds': durationSeconds,
    'hasThumbnail': hasThumbnail,
    'hasTrickplay': hasTrickplay,
    'attachedToItemId': attachedToItemId,
    'exif': exif,
    if (contentSha256 != null) 'contentSha256': contentSha256,
  };
}

final class DeleteItemOp extends VaultMetaOp {
  const DeleteItemOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
  });

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.deleteItem;
  @override
  String get compactionKey => 'item:$targetId';
  @override
  Map<String, dynamic> encodePayload() => const {};
}

final class UpsertCollectionOp extends VaultMetaOp {
  const UpsertCollectionOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    required this.name,
  });

  final String name;

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.upsertCollection;
  @override
  String get compactionKey => 'collection:$targetId';
  @override
  Map<String, dynamic> encodePayload() => {'name': name};
}

final class DeleteCollectionOp extends VaultMetaOp {
  const DeleteCollectionOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
  });

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.deleteCollection;
  @override
  String get compactionKey => 'collection:$targetId';
  @override
  Map<String, dynamic> encodePayload() => const {};
}

final class SetItemCollectionsOp extends VaultMetaOp {
  const SetItemCollectionsOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    required this.collectionIds,
  });

  final Set<String> collectionIds;

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.setItemCollections;
  @override
  String get compactionKey => 'item_cols:$targetId';
  @override
  Map<String, dynamic> encodePayload() => {
    'collectionIds': collectionIds.toList(),
  };
}

final class UpsertReadingProgressOp extends VaultMetaOp {
  const UpsertReadingProgressOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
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

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.upsertReadingProgress;
  @override
  String get compactionKey => 'progress:$targetId';
  @override
  Map<String, dynamic> encodePayload() => {
    'pageIndex': pageIndex,
    'totalPages': totalPages,
    'readingDirection': readingDirection,
    'layoutMode': layoutMode,
    'offsetFirstPage': offsetFirstPage,
  };
}

final class UpsertPageBookmarkOp extends VaultMetaOp {
  const UpsertPageBookmarkOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    required this.itemId,
    required this.pageIndex,
    this.chapterLabel,
    this.note,
    this.deleted = false,
  });

  final String itemId;
  final int pageIndex;
  final String? chapterLabel;
  final String? note;
  final bool deleted;

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.upsertPageBookmark;
  @override
  String get compactionKey => 'page_bm:$targetId';
  @override
  Map<String, dynamic> encodePayload() => {
    'itemId': itemId,
    'pageIndex': pageIndex,
    'chapterLabel': chapterLabel,
    'note': note,
    'deleted': deleted,
  };
}

final class SetWideSpreadOverrideOp extends VaultMetaOp {
  const SetWideSpreadOverrideOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    required this.pageIndex,
    required this.isWideSpread,
  });

  final int pageIndex;
  final bool isWideSpread;

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.setWideSpreadOverride;
  @override
  String get compactionKey => 'wide_spread:$targetId:$pageIndex';
  @override
  Map<String, dynamic> encodePayload() => {
    'pageIndex': pageIndex,
    'isWideSpread': isWideSpread,
  };
}

final class UpsertClipBookmarkOp extends VaultMetaOp {
  const UpsertClipBookmarkOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    required this.itemId,
    required this.startMs,
    this.endMs,
    required this.label,
    this.isLooping = false,
    this.deleted = false,
  });

  final String itemId;
  final int startMs;
  final int? endMs;
  final String label;
  final bool isLooping;
  final bool deleted;

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.upsertClipBookmark;
  @override
  String get compactionKey => 'clip_bm:$targetId';
  @override
  Map<String, dynamic> encodePayload() => {
    'itemId': itemId,
    'startMs': startMs,
    'endMs': endMs,
    'label': label,
    'isLooping': isLooping,
    'deleted': deleted,
  };
}

final class AttachSubtitleTrackOp extends VaultMetaOp {
  const AttachSubtitleTrackOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    required this.itemId,
    required this.label,
    required this.languageCode,
    required this.format,
    this.source = 'imported',
    this.deleted = false,
  });

  final String itemId;
  final String label;
  final String languageCode;
  final String format;
  final String source;
  final bool deleted;

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.attachSubtitleTrack;
  @override
  String get compactionKey => 'sub:$targetId';
  @override
  Map<String, dynamic> encodePayload() => {
    'itemId': itemId,
    'label': label,
    'languageCode': languageCode,
    'format': format,
    'source': source,
    'deleted': deleted,
  };
}

final class SetManualOrderOp extends VaultMetaOp {
  const SetManualOrderOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    required this.orderedIds,
  });

  final List<String> orderedIds;

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.setManualOrder;
  @override
  String get compactionKey => 'manual_order:$targetId';
  @override
  Map<String, dynamic> encodePayload() => {'orderedIds': orderedIds};
}

final class UpsertMediaProgressOp extends VaultMetaOp {
  const UpsertMediaProgressOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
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

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.upsertMediaProgress;
  @override
  String get compactionKey => 'media_progress:$targetId';
  @override
  Map<String, dynamic> encodePayload() => {
    'positionMilliseconds': positionMilliseconds,
    'durationMilliseconds': durationMilliseconds,
    'playbackRate': playbackRate,
    'audioTrackId': audioTrackId,
    'primarySubtitleId': primarySubtitleId,
    'secondarySubtitleId': secondarySubtitleId,
    'lastOpenedAtMilliseconds': lastOpenedAtMilliseconds,
  };
}

/// Forward-compatible preservation wrapper for unrecognized future CRDT ops.
/// Preserves the original wire `kind` and `payload` losslessly across log
/// compaction and re-encoding.
final class UnknownMetaOp extends VaultMetaOp {
  const UnknownMetaOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    required this.rawKind,
    required this.rawPayload,
  });

  final String rawKind;
  final Map<String, dynamic> rawPayload;

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.unknown;
  @override
  String get wireKind => rawKind;
  @override
  String get compactionKey => 'unknown:$rawKind:$targetId:$opId';
  @override
  Map<String, dynamic> encodePayload() => rawPayload;
}

/// Append-friendly encrypted per-device metadata log (`meta/<device-uuid>.tmm`).
final class EncryptedMetadataLog {
  const EncryptedMetadataLog({
    required this.deviceId,
    required this.ops,
    this.version = currentVersion,
  });

  static const int currentVersion = 2;
  static const int compactionThreshold = 1000;

  final int version;
  final String deviceId;
  final List<VaultMetaOp> ops;

  static Uint8List metaAad(String boxId, String deviceId) => Uint8List.fromList(
    utf8.encode(
      'tamalock.v2.meta:${boxId.toLowerCase()}:${deviceId.toLowerCase()}',
    ),
  );

  /// Compacts superseded operations within this single device log while
  /// preserving tombstones for offline sync convergence.
  EncryptedMetadataLog compact() {
    if (ops.length <= 1) return this;
    final latestByKey = <String, VaultMetaOp>{};
    for (final op in ops) {
      final key = op.compactionKey;
      final existing = latestByKey[key];
      if (existing == null || op.timestamp > existing.timestamp) {
        latestByKey[key] = op;
      }
    }
    final compacted = latestByKey.values.toList()
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return EncryptedMetadataLog(
      version: version,
      deviceId: deviceId,
      ops: compacted,
    );
  }

  Future<Uint8List> seal({
    required Uint8List masterKey,
    required String boxId,
    Uint8List? nonceOverride,
  }) async {
    final canonicalDevice = deviceId.toLowerCase();
    return CryptoWorker.instance.sealMetadataLog(
      masterKey: masterKey,
      canonicalDeviceId: canonicalDevice,
      aad: metaAad(boxId, canonicalDevice),
      logJson: toJson(),
      nonceOverride: nonceOverride,
    );
  }

  static Future<EncryptedMetadataLog> open({
    required Uint8List sealedBytes,
    required Uint8List masterKey,
    required String boxId,
    required String deviceId,
  }) async {
    final canonicalDevice = deviceId.toLowerCase();
    final map = await CryptoWorker.instance.openMetadataLog(
      sealedBytes: sealedBytes,
      masterKey: masterKey,
      canonicalDeviceId: canonicalDevice,
      aad: metaAad(boxId, canonicalDevice),
    );
    return EncryptedMetadataLog.fromJson(map);
  }

  Map<String, dynamic> toJson() => {
    'version': version,
    'deviceId': deviceId.toLowerCase(),
    'ops': ops.map((o) => o.toJson()).toList(),
  };

  factory EncryptedMetadataLog.fromJson(Map<String, dynamic> json) {
    final version = (json['version'] as num).toInt();
    if (version != currentVersion) {
      throw VaultCryptoException(
        'unsupported_version',
        'Unsupported metadata log version: $version.',
      );
    }
    final rawOps = (json['ops'] as List).cast<Map<dynamic, dynamic>>();
    return EncryptedMetadataLog(
      version: version,
      deviceId: (json['deviceId'] as String).toLowerCase(),
      ops: rawOps
          .map((m) => VaultMetaOp.fromJson(Map<String, dynamic>.from(m)))
          .toList(),
    );
  }
}
