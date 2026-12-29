import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/crypto/pq_crypto.dart';
import '../../core/storage/export_filename_sanitizer.dart';
import '../../core/storage/native_file_handles.dart';
import '../../domain/repositories/vault_repository.dart';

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

class _UncommittedExport {
  _UncommittedExport({
    required this.dragId,
    required List<String> writtenFiles,
    required List<String> createdDirs,
  }) : writtenFiles = List.unmodifiable(writtenFiles),
       createdDirs = List.unmodifiable(createdDirs);

  final String dragId;
  final List<String> writtenFiles;
  final List<String> createdDirs;
}

/// Manages active lazy external drag-out export sessions across macOS
/// (`NSFilePromiseProvider`), iOS/iPadOS (`NSItemProvider`), Windows (virtual
/// file / OLE drag-drop), and Linux (portal/URI drag-drop).
///
/// Decryption occurs strictly on demand when the destination OS app accepts
/// the drop, recursively materializing folders while aborting immediately if
/// the source box locks or the drag session is cancelled.
class VaultExternalDragExporter {
  VaultExternalDragExporter({required this.vaultRepository}) {
    vaultRepository.addListener(_onVaultChanged);
  }

  static const int maxFolderDepth = 64;
  static const int maxUncommittedExports = 256;

  final VaultRepository vaultRepository;
  final Map<String, _ActiveDragSession> _sessions = {};
  final Map<String, _UncommittedExport> _uncommittedExports = {};
  int _inFlightFulfillments = 0;

  static String _uncommittedKey(
    String dragId,
    String itemId,
    String destinationPath,
  ) => '$dragId\u0000$itemId\u0000$destinationPath';

  void _recordUncommittedExport({
    required String dragId,
    required String itemId,
    required String destinationPath,
    required List<String> writtenFiles,
    required List<String> createdDirs,
  }) {
    final key = _uncommittedKey(dragId, itemId, destinationPath);
    _uncommittedExports.remove(key);
    _uncommittedExports[key] = _UncommittedExport(
      dragId: dragId,
      writtenFiles: writtenFiles,
      createdDirs: createdDirs,
    );
  }

  void _rollbackExport(_UncommittedExport entry) {
    for (final filePath in entry.writtenFiles) {
      _deleteEntityNoFollow(filePath);
    }
    for (final dirPath in entry.createdDirs.reversed) {
      _deleteEntityNoFollow(dirPath);
    }
  }

  /// Drops rollback metadata once the OS destination confirms delivery of an
  /// exported item without deleting the committed files.
  void commitItem({
    required String dragId,
    required String itemId,
    required String destinationPath,
  }) {
    _uncommittedExports.remove(
      _uncommittedKey(dragId, itemId, destinationPath),
    );
  }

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

  void cancelSession(
    String dragId, {
    bool rollback = false,
    String? itemId,
    String? destinationPath,
  }) {
    final session = _sessions.remove(dragId);
    if (session != null) {
      session.cancelled = true;
    }
    if (!rollback) {
      return;
    }
    if (itemId != null && destinationPath != null) {
      final entry = _uncommittedExports.remove(
        _uncommittedKey(dragId, itemId, destinationPath),
      );
      if (entry != null) {
        _rollbackExport(entry);
      }
      return;
    }
    final matchingKeys = _uncommittedExports.entries
        .where((e) => e.value.dragId == dragId)
        .map((e) => e.key)
        .toList(growable: false);
    for (final key in matchingKeys) {
      final entry = _uncommittedExports.remove(key);
      if (entry != null) {
        _rollbackExport(entry);
      }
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
  }

  void abortAll() {
    for (final session in _sessions.values) {
      session.cancelled = true;
    }
    _sessions.clear();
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
    final exportKey = _uncommittedKey(dragId, itemId, destinationPath);
    if (!_uncommittedExports.containsKey(exportKey) &&
        (_uncommittedExports.length + _inFlightFulfillments) >=
            maxUncommittedExports) {
      return false;
    }
    _inFlightFulfillments++;

    try {
      if (await FileSystemEntity.isLink(destinationPath)) {
        return false;
      }
      final record = vaultRepository.findItem(session.boxId, itemId);
      if (record == null ||
          session.cancelled ||
          vaultRepository.findBox(session.boxId)?.isUnlocked != true) {
        return false;
      }

      if (record.isFolder) {
        final targetDir = Directory(destinationPath);
        if (await FileSystemEntity.isLink(targetDir.path)) {
          return false;
        }
        final existedBefore = await targetDir.exists();
        final writtenFiles = <String>[];
        final createdDirs = <String>[];
        if (!existedBefore) {
          await targetDir.create(recursive: true);
          if (await FileSystemEntity.isLink(targetDir.path)) {
            return false;
          }
          createdDirs.add(targetDir.path);
          NativeFileHandles.setPrivatePermissions(
            targetDir.path,
            isDirectory: true,
          );
        }
        final canonicalRoot = await targetDir.resolveSymbolicLinks();
        final visitedFolders = <String>{record.id};
        var ok = false;
        try {
          ok = await _exportFolderRecursive(
            session: session,
            folderId: record.id,
            destinationDir: targetDir,
            canonicalRoot: canonicalRoot,
            visitedFolders: visitedFolders,
            depth: 0,
            writtenFiles: writtenFiles,
            createdDirs: createdDirs,
          );
        } catch (_) {
          ok = false;
        }
        final valid =
            ok &&
            !session.cancelled &&
            vaultRepository.findBox(session.boxId)?.isUnlocked == true;
        if (!valid) {
          for (final filePath in writtenFiles) {
            await _deleteEntityNoFollowAsync(filePath);
          }
          for (final dirPath in createdDirs.reversed) {
            await _deleteEntityNoFollowAsync(dirPath);
          }
          return false;
        }
        _recordUncommittedExport(
          dragId: dragId,
          itemId: itemId,
          destinationPath: destinationPath,
          writtenFiles: writtenFiles,
          createdDirs: createdDirs,
        );
        return true;
      }

      final destFile = File(destinationPath);
      final existedBefore = await destFile.exists();
      try {
        await vaultRepository.decryptItemToFile(
          boxId: session.boxId,
          itemId: record.id,
          destFile: destFile,
          isCancelled: () =>
              session.cancelled ||
              vaultRepository.findBox(session.boxId)?.isUnlocked != true,
        );
      } catch (_) {
        if (!existedBefore) {
          await _safeDeleteFile(destFile);
        }
        return false;
      }
      if (session.cancelled ||
          vaultRepository.findBox(session.boxId)?.isUnlocked != true) {
        await _safeDeleteFile(destFile);
        return false;
      }
      _recordUncommittedExport(
        dragId: dragId,
        itemId: itemId,
        destinationPath: destinationPath,
        writtenFiles: [destFile.path],
        createdDirs: const [],
      );
      return true;
    } catch (_) {
      return false;
    } finally {
      _inFlightFulfillments--;
    }
  }

  Future<bool> _exportFolderRecursive({
    required _ActiveDragSession session,
    required String folderId,
    required Directory destinationDir,
    required String canonicalRoot,
    required Set<String> visitedFolders,
    required int depth,
    required List<String> writtenFiles,
    required List<String> createdDirs,
  }) async {
    if (depth >= maxFolderDepth ||
        session.cancelled ||
        vaultRepository.findBox(session.boxId)?.isUnlocked != true) {
      return false;
    }
    final children = await vaultRepository.listItems(
      boxId: session.boxId,
      parentFolderId: folderId,
    );
    final usedNames = <String>{};
    final nextSuffixByStem = <String, int>{};
    for (final child in children) {
      if (session.cancelled ||
          vaultRepository.findBox(session.boxId)?.isUnlocked != true) {
        return false;
      }
      final safeName = _uniqueSanitizedName(
        child.name,
        usedNames,
        nextSuffixByStem: nextSuffixByStem,
      );
      final childPath = '${destinationDir.path}/$safeName';
      if (await FileSystemEntity.isLink(childPath)) {
        return false;
      }
      if (child.isFolder) {
        if (!visitedFolders.add(child.id)) {
          return false;
        }
        final subDir = Directory(childPath);
        final subExisted = await subDir.exists();
        if (!subExisted) {
          await subDir.create(recursive: true);
          if (await FileSystemEntity.isLink(subDir.path)) {
            return false;
          }
          createdDirs.add(subDir.path);
          NativeFileHandles.setPrivatePermissions(
            subDir.path,
            isDirectory: true,
          );
        }
        final canonicalChild = await subDir.resolveSymbolicLinks();
        if (!ExportFilenameSanitizer.isPathInsideRoot(
          canonicalChild,
          canonicalRoot,
        )) {
          return false;
        }
        final ok = await _exportFolderRecursive(
          session: session,
          folderId: child.id,
          destinationDir: subDir,
          canonicalRoot: canonicalRoot,
          visitedFolders: visitedFolders,
          depth: depth + 1,
          writtenFiles: writtenFiles,
          createdDirs: createdDirs,
        );
        if (!ok) return false;
      } else {
        final destFile = File(childPath);
        final existedBefore = await destFile.exists();
        try {
          await vaultRepository.decryptItemToFile(
            boxId: session.boxId,
            itemId: child.id,
            destFile: destFile,
            isCancelled: () =>
                session.cancelled ||
                vaultRepository.findBox(session.boxId)?.isUnlocked != true,
          );
        } catch (_) {
          if (!existedBefore) {
            await _safeDeleteFile(destFile);
          }
          return false;
        }
        writtenFiles.add(destFile.path);
        if (session.cancelled ||
            vaultRepository.findBox(session.boxId)?.isUnlocked != true) {
          await _safeDeleteFile(destFile);
          return false;
        }
      }
    }
    return true;
  }

  static String _uniqueSanitizedName(
    String raw,
    Set<String> usedNames, {
    Map<String, int>? nextSuffixByStem,
  }) => ExportFilenameSanitizer.uniqueSanitizedExportFilename(
    raw,
    usedNames,
    fallback: 'item',
    maxUtf8Bytes: 180,
    nextSuffixByStem: nextSuffixByStem,
  );

  Future<void> _safeDeleteFile(File file) async {
    try {
      if (await FileSystemEntity.isLink(file.path) || await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  Future<void> _deleteEntityNoFollowAsync(String path, {int depth = 0}) async {
    if (depth > maxFolderDepth) return;
    try {
      if (await FileSystemEntity.isLink(path)) {
        await Link(path).delete();
        return;
      }
      final type = await FileSystemEntity.type(path, followLinks: false);
      if (type == FileSystemEntityType.notFound) return;
      if (type == FileSystemEntityType.directory) {
        final dir = Directory(path);
        await for (final entry in dir.list(followLinks: false)) {
          await _deleteEntityNoFollowAsync(entry.path, depth: depth + 1);
        }
        await dir.delete();
      } else {
        await File(path).delete();
      }
    } catch (_) {}
  }

  void _deleteEntityNoFollow(String path, {int depth = 0}) {
    if (depth > maxFolderDepth) return;
    try {
      if (FileSystemEntity.isLinkSync(path)) {
        Link(path).deleteSync();
        return;
      }
      final type = FileSystemEntity.typeSync(path, followLinks: false);
      if (type == FileSystemEntityType.notFound) return;
      if (type == FileSystemEntityType.directory) {
        final dir = Directory(path);
        for (final entry in dir.listSync(followLinks: false)) {
          _deleteEntityNoFollow(entry.path, depth: depth + 1);
        }
        dir.deleteSync();
      } else {
        File(path).deleteSync();
      }
    } catch (_) {}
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

  @visibleForTesting
  int get uncommittedExportCount => _uncommittedExports.length;

  void dispose() {
    vaultRepository.removeListener(_onVaultChanged);
    abortAll();
    _uncommittedExports.clear();
  }
}
