import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/models/box_labels.dart';
import 'vault_platform_client.dart';

/// Persistence boundary for unlocked box display labels keyed by lowercase
/// `boxId`.
abstract interface class BoxLabelStore {
  Future<BoxLabels> load();
  Future<void> setLabel(String boxId, String name);
  Future<void> deleteLabel(String boxId);
}

/// In-memory [BoxLabelStore] implementation for unit and widget tests.
class InMemoryBoxLabelStore implements BoxLabelStore {
  InMemoryBoxLabelStore([BoxLabels initial = const BoxLabels()])
    : _labels = initial;

  BoxLabels _labels;

  BoxLabels get current => _labels;

  @override
  Future<BoxLabels> load() async => _labels;

  @override
  Future<void> setLabel(String boxId, String name) async {
    _labels = _labels.withLabel(boxId, name);
  }

  @override
  Future<void> deleteLabel(String boxId) async {
    _labels = _labels.withoutLabel(boxId);
  }
}

/// Persists [BoxLabels] in `FlutterSecureStorage` on Windows (Credential
/// Manager / DPAPI) and Linux (`libsecret`) with one-time migration from legacy
/// host storage, while delegating to [SystemIntegrationClient] on Apple and
/// Android so native FileProvider / DocumentsProvider extensions stay in sync.
class SecureBoxLabelStore implements BoxLabelStore {
  SecureBoxLabelStore({
    this.systemClient,
    FlutterSecureStorage? storage,
    bool? useLocalSecureStorage,
  }) : _storage = storage ?? const FlutterSecureStorage(),
       useLocalSecureStorage =
           useLocalSecureStorage ??
           (!kIsWeb && (Platform.isWindows || Platform.isLinux));

  static const String storageKey = 'tamalock.box_labels.v1';

  final SystemIntegrationClient? systemClient;
  final FlutterSecureStorage _storage;
  Future<void> _writeQueue = Future<void>.value();

  Future<void> _enqueueWrite(Future<void> Function() op) {
    final next = _writeQueue.then((_) => op()).catchError((_) {});
    _writeQueue = next;
    return next;
  }

  final bool useLocalSecureStorage;

  @override
  Future<BoxLabels> load() async {
    if (!useLocalSecureStorage) {
      final raw = await systemClient?.getBoxLabels() ?? const {};
      return BoxLabels(labels: raw);
    }

    try {
      final rawJson = await _storage.read(key: storageKey);
      if (rawJson != null && rawJson.isNotEmpty) {
        return BoxLabelsMapper.fromJson(rawJson);
      }
      final legacyJson = await systemClient?.readLegacyBoxLabelsJson();
      if (legacyJson != null && legacyJson.isNotEmpty) {
        try {
          final decoded = jsonDecode(legacyJson);
          if (decoded is Map) {
            final normalized = <String, String>{};
            for (final entry in decoded.entries) {
              final k = entry.key;
              final v = entry.value;
              if (k is String && k.isNotEmpty && v is String && v.isNotEmpty) {
                normalized[k.toLowerCase()] = v;
              }
            }
            if (normalized.isNotEmpty) {
              final migrated = BoxLabels(labels: normalized);
              await _storage.write(key: storageKey, value: migrated.toJson());
              return migrated;
            }
          }
        } catch (_) {
          // Ignore malformed legacy JSON payload and fall back to getBoxLabels.
        }
      }
      final legacy = await systemClient?.getBoxLabels() ?? const {};
      if (legacy.isNotEmpty) {
        final migrated = BoxLabels(labels: legacy);
        await _storage.write(key: storageKey, value: migrated.toJson());
        return migrated;
      }
      return const BoxLabels();
    } on PlatformException {
      return const BoxLabels();
    } catch (_) {
      return const BoxLabels();
    }
  }

  @override
  Future<void> setLabel(String boxId, String name) async {
    if (!useLocalSecureStorage) {
      await systemClient?.setBoxLabel(boxId: boxId, name: name);
      return;
    }
    await _enqueueWrite(() async {
      try {
        final current = await load();
        final next = current.withLabel(boxId, name);
        await _storage.write(key: storageKey, value: next.toJson());
      } on PlatformException {
        // Non-fatal if OS credential store is temporarily unavailable.
      }
    });
  }

  @override
  Future<void> deleteLabel(String boxId) async {
    if (!useLocalSecureStorage) {
      await systemClient?.deleteBoxLabel(boxId);
      return;
    }
    await _enqueueWrite(() async {
      try {
        final current = await load();
        final next = current.withoutLabel(boxId);
        await _storage.write(key: storageKey, value: next.toJson());
      } on PlatformException {
        // Non-fatal if OS credential store is temporarily unavailable.
      }
    });
  }
}
