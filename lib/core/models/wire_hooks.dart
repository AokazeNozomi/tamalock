import 'dart:convert';
import 'dart:typed_data';

import 'package:dart_mappable/dart_mappable.dart';

import '../crypto/pq_crypto.dart';

/// Encodes and decodes raw [Uint8List] fields as RFC 4648 base64 JSON strings.
final class Base64Uint8ListMapper extends SimpleMapper<Uint8List> {
  const Base64Uint8ListMapper();

  @override
  Uint8List decode(dynamic value) {
    if (value is Uint8List) return value;
    if (value is String) return base64Decode(value);
    throw FormatException('Expected base64 string for Uint8List, got $value');
  }

  @override
  dynamic encode(Uint8List self) => base64Encode(self);
}

/// Encodes and decodes UTC [DateTime] fields as integer epoch milliseconds.
final class EpochMillisDateTimeMapper extends SimpleMapper<DateTime> {
  const EpochMillisDateTimeMapper();

  @override
  DateTime decode(dynamic value) {
    if (value is DateTime) return value.toUtc();
    if (value is num) {
      return DateTime.fromMillisecondsSinceEpoch(value.toInt(), isUtc: true);
    }
    throw FormatException('Expected epoch ms integer for DateTime, got $value');
  }

  @override
  dynamic encode(DateTime self) => self.toUtc().millisecondsSinceEpoch;
}

/// Bridges immutable [Argon2idParams] (kept untouched inside `pq_crypto.dart`)
/// into `dart_mappable` serialization with its existing bounds checks intact.
final class Argon2idParamsMapper extends SimpleMapper<Argon2idParams> {
  const Argon2idParamsMapper();

  @override
  Argon2idParams decode(dynamic value) {
    if (value is Argon2idParams) return value;
    if (value is Map) {
      return Argon2idParams.fromJson(Map<String, dynamic>.from(value));
    }
    throw FormatException('Expected map for Argon2idParams, got $value');
  }

  @override
  dynamic encode(Argon2idParams self) => self.toJson();
}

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

/// Ensures non-empty trimmed strings decode to `null` when blank/whitespace.
final class TrimNullableStringHook extends MappingHook {
  const TrimNullableStringHook();

  @override
  Object? beforeDecode(Object? value) {
    if (value is! String) return value;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

/// Clamps `mangaPagesGridColumns` to the valid `[4, 8]` layout range on decode.
final class ClampGridColumnsHook extends MappingHook {
  const ClampGridColumnsHook();

  @override
  Object? beforeDecode(Object? value) {
    if (value is num) return value.toInt().clamp(4, 8);
    return 6;
  }
}
