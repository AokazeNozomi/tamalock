import 'dart:convert';
import 'dart:typed_data';

import 'package:dart_mappable/dart_mappable.dart';

import '../crypto/crypto_worker.dart';
import '../crypto/pq_crypto.dart';
import '../crypto/vault_uuid.dart';

part 'metadata_log.mapper.dart';

/// Flattens and restores the `.tmm` CRDT envelope
/// `{ opId, ts, kind, targetId, payload }` around polymorphic `VaultMetaOp`
/// subtypes while preserving unknown future operation kinds losslessly.
final class VaultMetaOpEnvelopeHook extends MappingHook {
  const VaultMetaOpEnvelopeHook();

  static const Set<String> _knownKinds = {
    'upsert_folder',
    'delete_folder',
    'upsert_item',
    'delete_item',
    'upsert_collection',
    'delete_collection',
    'set_item_collections',
    'upsert_reading_progress',
    'upsert_page_bookmark',
    'set_wide_spread_override',
    'upsert_clip_bookmark',
    'attach_subtitle_track',
    'set_manual_order',
    'upsert_media_progress',
  };

  @override
  Object? beforeDecode(Object? value) {
    if (value is! Map) return value;
    final raw = Map<String, dynamic>.from(value);
    final rawKind = raw['kind'] as String? ?? 'unknown';
    final payload = Map<String, dynamic>.from(
      (raw['payload'] as Map?) ?? const {},
    );
    if (!_knownKinds.contains(rawKind)) {
      return <String, dynamic>{
        'opId': raw['opId'],
        'ts': raw['ts'],
        'targetId': raw['targetId'],
        'kind': 'unknown',
        'rawKind': rawKind,
        'rawPayload': payload,
      };
    }
    final flattened = <String, dynamic>{
      ...payload,
      'opId': raw['opId'],
      'ts': raw['ts'],
      'targetId': raw['targetId'],
      'kind': rawKind,
    };
    final tsMap = raw['ts'];
    final fallbackWallMs = tsMap is Map && tsMap['wallMs'] is num
        ? (tsMap['wallMs'] as num).toInt()
        : 0;
    if (rawKind == 'upsert_folder' || rawKind == 'upsert_item') {
      flattened.putIfAbsent('createdAtMs', () => fallbackWallMs);
    }
    if (rawKind == 'upsert_media_progress') {
      flattened.putIfAbsent('lastOpenedAtMilliseconds', () => fallbackWallMs);
    }
    if (rawKind == 'upsert_item' && payload.containsKey('kind')) {
      flattened['itemKind'] = payload['kind'];
    }
    return flattened;
  }

  @override
  Object? afterEncode(Object? value) {
    if (value is! Map) return value;
    final flat = Map<String, dynamic>.from(value);
    final kind = flat.remove('kind') as String? ?? 'unknown';
    final opId = flat.remove('opId');
    final ts = flat.remove('ts');
    final targetId = flat.remove('targetId');

    if (kind == 'unknown') {
      return <String, dynamic>{
        'opId': opId,
        'ts': ts,
        'kind': flat['rawKind'] ?? 'unknown',
        'targetId': targetId,
        'payload': Map<String, dynamic>.from(
          (flat['rawPayload'] as Map?) ?? const {},
        ),
      };
    }

    if (kind == 'upsert_item') {
      if (flat.containsKey('itemKind')) {
        flat['kind'] = flat.remove('itemKind');
      }
      if (flat['contentSha256'] == null) {
        flat.remove('contentSha256');
      }
    }

    return <String, dynamic>{
      'opId': opId,
      'ts': ts,
      'kind': kind,
      'targetId': targetId,
      'payload': flat,
    };
  }
}

final class _LowercaseStringHook extends MappingHook {
  const _LowercaseStringHook();

  @override
  Object? beforeDecode(Object? value) =>
      value is String ? value.toLowerCase() : value;

  @override
  Object? afterEncode(Object? value) =>
      value is String ? value.toLowerCase() : value;
}

/// Deterministic Hybrid Logical Clock (HLC) timestamp for conflict-free
/// multi-device CRDT/LWW metadata log merging.
@MappableClass()
final class HlcTimestamp
    with HlcTimestampMappable
    implements Comparable<HlcTimestamp> {
  const HlcTimestamp({
    required this.wallMs,
    required this.counter,
    required this.deviceId,
  });

  final int wallMs;
  final int counter;

  @MappableField(hook: _LowercaseStringHook())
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

  factory HlcTimestamp.fromJson(Map<String, dynamic> json) =>
      HlcTimestampMapper.fromMap(json);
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
@MappableEnum(defaultValue: VaultMetaOpKind.unknown)
enum VaultMetaOpKind {
  @MappableValue('upsert_folder')
  upsertFolder('upsert_folder'),
  @MappableValue('delete_folder')
  deleteFolder('delete_folder'),
  @MappableValue('upsert_item')
  upsertItem('upsert_item'),
  @MappableValue('delete_item')
  deleteItem('delete_item'),
  @MappableValue('upsert_collection')
  upsertCollection('upsert_collection'),
  @MappableValue('delete_collection')
  deleteCollection('delete_collection'),
  @MappableValue('set_item_collections')
  setItemCollections('set_item_collections'),
  @MappableValue('upsert_reading_progress')
  upsertReadingProgress('upsert_reading_progress'),
  @MappableValue('upsert_page_bookmark')
  upsertPageBookmark('upsert_page_bookmark'),
  @MappableValue('set_wide_spread_override')
  setWideSpreadOverride('set_wide_spread_override'),
  @MappableValue('upsert_clip_bookmark')
  upsertClipBookmark('upsert_clip_bookmark'),
  @MappableValue('attach_subtitle_track')
  attachSubtitleTrack('attach_subtitle_track'),
  @MappableValue('set_manual_order')
  setManualOrder('set_manual_order'),
  @MappableValue('upsert_media_progress')
  upsertMediaProgress('upsert_media_progress'),
  @MappableValue('unknown')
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
@MappableClass(discriminatorKey: 'kind', hook: VaultMetaOpEnvelopeHook())
sealed class VaultMetaOp with VaultMetaOpMappable {
  const VaultMetaOp({
    required this.opId,
    required this.timestamp,
    required this.targetId,
  });

  final String opId;

  @MappableField(key: 'ts')
  final HlcTimestamp timestamp;

  final String targetId;

  VaultMetaOpKind get kind;
  String get wireKind => kind.wireValue;
  String get compactionKey;

  factory VaultMetaOp.fromJson(Map<String, dynamic> json) =>
      VaultMetaOpMapper.fromMap(json);
}

@MappableClass(discriminatorValue: 'upsert_folder')
final class UpsertFolderOp extends VaultMetaOp with UpsertFolderOpMappable {
  const UpsertFolderOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    this.name = '',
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
}

@MappableClass(discriminatorValue: 'delete_folder')
final class DeleteFolderOp extends VaultMetaOp with DeleteFolderOpMappable {
  const DeleteFolderOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
  });

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.deleteFolder;
  @override
  String get compactionKey => 'folder:$targetId';
}

@MappableClass(discriminatorValue: 'upsert_item')
final class UpsertItemOp extends VaultMetaOp with UpsertItemOpMappable {
  const UpsertItemOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    this.itemKind = 'file',
    this.name = '',
    this.mimeType = 'application/octet-stream',
    this.sizeBytes = 0,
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
}

@MappableClass(discriminatorValue: 'delete_item')
final class DeleteItemOp extends VaultMetaOp with DeleteItemOpMappable {
  const DeleteItemOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
  });

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.deleteItem;
  @override
  String get compactionKey => 'item:$targetId';
}

@MappableClass(discriminatorValue: 'upsert_collection')
final class UpsertCollectionOp extends VaultMetaOp
    with UpsertCollectionOpMappable {
  const UpsertCollectionOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    this.name = '',
  });

  final String name;

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.upsertCollection;
  @override
  String get compactionKey => 'collection:$targetId';
}

@MappableClass(discriminatorValue: 'delete_collection')
final class DeleteCollectionOp extends VaultMetaOp
    with DeleteCollectionOpMappable {
  const DeleteCollectionOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
  });

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.deleteCollection;
  @override
  String get compactionKey => 'collection:$targetId';
}

@MappableClass(discriminatorValue: 'set_item_collections')
final class SetItemCollectionsOp extends VaultMetaOp
    with SetItemCollectionsOpMappable {
  const SetItemCollectionsOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    this.collectionIds = const {},
  });

  final Set<String> collectionIds;

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.setItemCollections;
  @override
  String get compactionKey => 'item_cols:$targetId';
}

@MappableClass(discriminatorValue: 'upsert_reading_progress')
final class UpsertReadingProgressOp extends VaultMetaOp
    with UpsertReadingProgressOpMappable {
  const UpsertReadingProgressOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    this.pageIndex = 0,
    this.totalPages = 0,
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
}

@MappableClass(discriminatorValue: 'upsert_page_bookmark')
final class UpsertPageBookmarkOp extends VaultMetaOp
    with UpsertPageBookmarkOpMappable {
  const UpsertPageBookmarkOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    this.itemId = '',
    this.pageIndex = 0,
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
}

@MappableClass(discriminatorValue: 'set_wide_spread_override')
final class SetWideSpreadOverrideOp extends VaultMetaOp
    with SetWideSpreadOverrideOpMappable {
  const SetWideSpreadOverrideOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    this.pageIndex = 0,
    this.isWideSpread = false,
  });

  final int pageIndex;
  final bool isWideSpread;

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.setWideSpreadOverride;
  @override
  String get compactionKey => 'wide_spread:$targetId:$pageIndex';
}

@MappableClass(discriminatorValue: 'upsert_clip_bookmark')
final class UpsertClipBookmarkOp extends VaultMetaOp
    with UpsertClipBookmarkOpMappable {
  const UpsertClipBookmarkOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    this.itemId = '',
    this.startMs = 0,
    this.endMs,
    this.label = '',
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
}

@MappableClass(discriminatorValue: 'attach_subtitle_track')
final class AttachSubtitleTrackOp extends VaultMetaOp
    with AttachSubtitleTrackOpMappable {
  const AttachSubtitleTrackOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    this.itemId = '',
    this.label = '',
    this.languageCode = 'und',
    this.format = 'vtt',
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
}

@MappableClass(discriminatorValue: 'set_manual_order')
final class SetManualOrderOp extends VaultMetaOp with SetManualOrderOpMappable {
  const SetManualOrderOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    this.orderedIds = const [],
  });

  final List<String> orderedIds;

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.setManualOrder;
  @override
  String get compactionKey => 'manual_order:$targetId';
}

@MappableClass(discriminatorValue: 'upsert_media_progress')
final class UpsertMediaProgressOp extends VaultMetaOp
    with UpsertMediaProgressOpMappable {
  const UpsertMediaProgressOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    this.positionMilliseconds = 0,
    this.durationMilliseconds = 0,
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
}

/// Forward-compatible preservation wrapper for unrecognized future CRDT ops.
/// Preserves the original wire `kind` and `payload` losslessly across log
/// compaction and re-encoding.
@MappableClass(discriminatorValue: MappableClass.useAsDefault)
final class UnknownMetaOp extends VaultMetaOp with UnknownMetaOpMappable {
  const UnknownMetaOp({
    required super.opId,
    required super.timestamp,
    required super.targetId,
    required this.rawKind,
    this.rawPayload = const {},
  });

  final String rawKind;
  final Map<String, dynamic> rawPayload;

  @override
  VaultMetaOpKind get kind => VaultMetaOpKind.unknown;
  @override
  String get wireKind => rawKind;
  @override
  String get compactionKey => 'unknown:$rawKind:$targetId:$opId';
}

/// Append-friendly encrypted per-device metadata log (`meta/<device-uuid>.tmm`).
@MappableClass()
final class EncryptedMetadataLog with EncryptedMetadataLogMappable {
  const EncryptedMetadataLog({
    required this.deviceId,
    required this.ops,
    this.version = currentVersion,
  });

  static const int currentVersion = 2;
  static const int compactionThreshold = 1000;

  final int version;

  @MappableField(hook: _LowercaseStringHook())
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
      logJson: toMap(),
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

  factory EncryptedMetadataLog.fromJson(Map<String, dynamic> json) {
    final version = (json['version'] as num).toInt();
    if (version != currentVersion) {
      throw VaultCryptoException(
        'unsupported_version',
        'Unsupported metadata log version: $version.',
      );
    }
    return EncryptedMetadataLogMapper.fromMap(json);
  }
}
