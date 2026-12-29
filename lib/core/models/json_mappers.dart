import 'dart:convert';
import 'dart:typed_data';

import 'package:dart_mappable/dart_mappable.dart';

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
