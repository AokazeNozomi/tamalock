import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/crypto/pq_crypto.dart';
import '../../core/storage/atomic_file_io.dart';
import '../repositories/vault_repository.dart';

class _ActiveDragSession {
  _ActiveDragSession({
    required this.dragId,
    required this.boxId,
    required this.itemIds,
  });

  final String dragId;
  final String boxId;
  final Set<String> itemIds;
  bool cancelled = false;
}

/// Manages active lazy external drag-out export sessions (macOS
/// `NSFilePromiseProvider` and iOS/iPadOS `NSItemProvider`).
///
/// Decryption occurs strictly on demand when the destination OS app accepts
/// the drop, recursively materializing folders while aborting immediately if
/// the source box locks or the drag session is cancelled.
class VaultExternalDragExporter {
  VaultExternalDragExporter({
    required this.vaultRepository,
  }) {
    vaultRepository.addListener(_onVaultChanged);
  }

  final VaultRepository vaultRepository;
  final Map<String, _ActiveDragSession> _sessions = {};
  final Set<String> _ephemeralCleanupPaths = {};

  String registerSession({
    required String boxId,
    required List<String> itemIds,
  }) {
    if (vaultRepository.findBox(boxId)?.isUnlocked != true) {
      throw StateError('Cannot start external drag from a locked box.');
    }
    final dragId = PqCrypto.generateUuidV4();
    _sessions[dragId] = _ActiveDragSession(
      dragId: dragId,
      boxId: boxId,
      itemIds: itemIds.toSet(),
    );
    return dragId;
  }

  void cancelSession(String dragId) {
    final session = _sessions.remove(dragId);
    if (session != null) {
      session.cancelled = true;
    }
  }

  void abortForBox(String boxId) {
    final toRemove = <String>[];
    for (final entry in _sessions.entries) {
      if (entry.value.boxId == boxId) {
        entry.value.cancelled = true;
        toRemove.add(entry.key);
      }
    }
    for (final id in toRemove) {
      _sessions.remove(id);
    }
    _purgeEphemeralFiles();
  }

  void abortAll() {
    for (final session in _sessions.values) {
      session.cancelled = true;
    }
    _sessions.clear();
    _purgeEphemeralFiles();
  }

  /// Lazily decrypts [itemId] (or a folder tree rooted at [itemId]) directly
  /// to [destinationPath]. Returns `false` if the session was cancelled, the
  /// item does not belong to the session, or the box locked before/during export.
  Future<bool> fulfillItem({
    required String dragId,
    required String itemId,
    required String destinationPath,
  }) async {
    final session = _sessions[dragId];
    if (session == null ||
        session.cancelled ||
        !session.itemIds.contains(itemId)) {
      return false;
    }
    if (vaultRepository.findBox(session.boxId)?.isUnlocked != true) {
      abortForBox(session.boxId);
      return false;
    }

    try {
      final record = await _findItemById(session.boxId, itemId);
      if (record == null || session.cancelled) return false;

      if (record.isFolder) {
        final targetDir = Directory(destinationPath);
        await targetDir.create(recursive: true);
        AtomicFileIo.setPrivatePermissions(targetDir.path, isDirectory: true);
        final ok = await _exportFolderRecursive(
          session: session,
          folderId: record.id,
          destinationDir: targetDir,
        );
        return ok && !session.cancelled;
      }

      final destFile = File(destinationPath);
      await vaultRepository.decryptItemToFile(
        boxId: session.boxId,
        itemId: record.id,
        destFile: destFile,
      );
      if (session.cancelled ||
          vaultRepository.findBox(session.boxId)?.isUnlocked != true) {
        await _safeDeleteFile(destFile);
        return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  void trackEphemeralFile(String path) {
    _ephemeralCleanupPaths.add(path);
  }

  Future<bool> _exportFolderRecursive({
    required _ActiveDragSession session,
    required String folderId,
    required Directory destinationDir,
  }) async {
    if (session.cancelled ||
        vaultRepository.findBox(session.boxId)?.isUnlocked != true) {
      return false;
    }
    final children = await vaultRepository.listItems(
      boxId: session.boxId,
      parentFolderId: folderId,
    );
    final usedNames = <String>{};
    for (final child in children) {
      if (session.cancelled ||
          vaultRepository.findBox(session.boxId)?.isUnlocked != true) {
        return false;
      }
      final safeName = _uniqueSanitizedName(child.name, usedNames);
      if (child.isFolder) {
        final subDir = Directory('${destinationDir.path}/$safeName');
        await subDir.create(recursive: true);
        AtomicFileIo.setPrivatePermissions(subDir.path, isDirectory: true);
        final ok = await _exportFolderRecursive(
          session: session,
          folderId: child.id,
          destinationDir: subDir,
        );
        if (!ok) return false;
      } else {
        final destFile = File('${destinationDir.path}/$safeName');
        await vaultRepository.decryptItemToFile(
          boxId: session.boxId,
          itemId: child.id,
          destFile: destFile,
        );
        if (session.cancelled ||
            vaultRepository.findBox(session.boxId)?.isUnlocked != true) {
          await _safeDeleteFile(destFile);
          return false;
        }
      }
    }
    return true;
  }

  Future<dynamic> _findItemById(String boxId, String itemId) async {
    Future<dynamic> walk(String? parentFolderId) async {
      final items = await vaultRepository.listItems(
        boxId: boxId,
        parentFolderId: parentFolderId,
      );
      for (final item in items) {
        if (item.id == itemId) return item;
        if (item.isFolder) {
          final nested = await walk(item.id);
          if (nested != null) return nested;
        }
      }
      return null;
    }

    return walk(null);
  }

  static String _uniqueSanitizedName(String raw, Set<String> usedNames) {
    var clean = raw.replaceAll(RegExp(r'[/\\\x00-\x1F\x7F]'), '_').trim();
    while (clean.startsWith('.')) {
      clean = clean.substring(1);
    }
    if (clean.isEmpty || clean == '.' || clean == '..') {
      clean = 'item';
    }
    if (clean.length > 200) {
      clean = clean.substring(0, 200);
    }
    var candidate = clean;
    var suffix = 2;
    while (!usedNames.add(candidate.toLowerCase())) {
      final dot = clean.lastIndexOf('.');
      candidate = dot > 0
          ? '${clean.substring(0, dot)} ($suffix)${clean.substring(dot)}'
          : '$clean ($suffix)';
      suffix++;
    }
    return candidate;
  }

  Future<void> _safeDeleteFile(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  void _purgeEphemeralFiles() {
    for (final path in _ephemeralCleanupPaths.toList(growable: false)) {
      _ephemeralCleanupPaths.remove(path);
      try {
        final entity = File(path);
        if (entity.existsSync()) entity.deleteSync();
      } catch (_) {}
    }
  }

  void _onVaultChanged() {
    final lockedBoxIds = <String>{};
    for (final session in _sessions.values) {
      if (vaultRepository.findBox(session.boxId)?.isUnlocked != true) {
        lockedBoxIds.add(session.boxId);
      }
    }
    for (final boxId in lockedBoxIds) {
      abortForBox(boxId);
    }
  }

  @visibleForTesting
  int get activeSessionCount => _sessions.length;

  void dispose() {
    vaultRepository.removeListener(_onVaultChanged);
    abortAll();
  }
}
