import 'dart:io';

import '../core/storage/export_filename_sanitizer.dart';
import '../core/models/vault_models.dart';

/// Safely deletes leftover plaintext import staging files (and empty staging
/// directories) strictly inside verified OS temp / Android no_backup staging
/// roots, refusing symlinks or escaped paths.
abstract final class ImportStagingCleaner {
  static List<String> _pathSegments(String path) =>
      path.replaceAll('\\', '/').split('/').where((s) => s.isNotEmpty).toList();

  static bool _isStagingDirName(String name) =>
      name == 'import_staging' ||
      name.startsWith('tamalock_share_') ||
      name.startsWith('tamalock_stage_');

  static Future<bool> _isVerifiedStagingDir(
    Directory dir, {
    required String canonicalTemp,
    String? canonicalAndroidNoBackupStaging,
  }) async {
    if (await FileSystemEntity.isLink(dir.path) || !await dir.exists()) {
      return false;
    }
    final canonicalDir = await dir.resolveSymbolicLinks();
    final normDir = ExportFilenameSanitizer.normalizeForCompare(canonicalDir);

    if (canonicalAndroidNoBackupStaging != null) {
      final normAndroidRoot = ExportFilenameSanitizer.normalizeForCompare(
        canonicalAndroidNoBackupStaging,
      );
      if (ExportFilenameSanitizer.isPathInsideRoot(
            canonicalDir,
            canonicalAndroidNoBackupStaging,
          ) &&
          normDir != normAndroidRoot) {
        return true;
      }
    }

    final normTemp = ExportFilenameSanitizer.normalizeForCompare(canonicalTemp);
    if (!ExportFilenameSanitizer.isPathInsideRoot(
          canonicalDir,
          canonicalTemp,
        ) ||
        normDir == normTemp) {
      return false;
    }
    final parts = _pathSegments(canonicalDir);
    if (parts.isEmpty) return false;
    final leaf = parts.last;
    if (_isStagingDirName(leaf)) return true;
    // Allow per-batch child directory strictly inside `<temp>/import_staging/`.
    if (parts.length >= 2 && parts[parts.length - 2] == 'import_staging') {
      return true;
    }
    return false;
  }

  /// Removes staging files flagged with `deleteStagingFileAfterImport` and
  /// prunes their staging parent directory when empty.
  static Future<void> cleanupRemainingStagedFiles(
    List<StagedImportFile> files,
  ) async {
    final String canonicalTemp;
    try {
      canonicalTemp = await Directory.systemTemp.resolveSymbolicLinks();
    } catch (_) {
      return;
    }
    String? canonicalAndroidNoBackupStaging;
    if (Platform.isAndroid) {
      try {
        final noBackupStaging = Directory(
          '${Directory(canonicalTemp).parent.path}/no_backup/import_staging',
        );
        if (!await FileSystemEntity.isLink(noBackupStaging.path) &&
            await noBackupStaging.exists()) {
          canonicalAndroidNoBackupStaging = await noBackupStaging
              .resolveSymbolicLinks();
        }
      } catch (_) {}
    }

    final parentDirs = <String>{};
    for (final f in files) {
      if (!f.deleteStagingFileAfterImport) continue;
      final file = File(f.path);
      final parent = file.parent;
      try {
        if (!await _isVerifiedStagingDir(
          parent,
          canonicalTemp: canonicalTemp,
          canonicalAndroidNoBackupStaging: canonicalAndroidNoBackupStaging,
        )) {
          continue;
        }
        if (await FileSystemEntity.isLink(file.path) || !await file.exists()) {
          // Still prune empty staging parent directories left after import.
          parentDirs.add(parent.path);
          continue;
        }
        final canonicalFile = await file.resolveSymbolicLinks();
        final canonicalParent = await parent.resolveSymbolicLinks();
        if (!ExportFilenameSanitizer.isPathInsideRoot(
          canonicalFile,
          canonicalParent,
        )) {
          continue;
        }
        await file.delete();
        parentDirs.add(parent.path);
      } catch (_) {}
    }
    for (final dirPath in parentDirs) {
      final dir = Directory(dirPath);
      try {
        if (await _isVerifiedStagingDir(
              dir,
              canonicalTemp: canonicalTemp,
              canonicalAndroidNoBackupStaging: canonicalAndroidNoBackupStaging,
            ) &&
            await dir.list().isEmpty) {
          await dir.delete();
        }
      } catch (_) {}
    }
  }

  /// Removes a temporary `tamalock_bundle_*` extraction directory strictly
  /// inside the canonical OS temp directory.
  static Future<void> cleanupTempBundleDir(Directory bundleDir) async {
    final parent = bundleDir.parent;
    try {
      if (await FileSystemEntity.isLink(parent.path) ||
          !await parent.exists()) {
        return;
      }
      final canonicalTemp = await Directory.systemTemp.resolveSymbolicLinks();
      final canonicalParent = await parent.resolveSymbolicLinks();
      final normalizedTemp = ExportFilenameSanitizer.normalizeForCompare(
        canonicalTemp,
      );
      final normalizedParent = ExportFilenameSanitizer.normalizeForCompare(
        canonicalParent,
      );
      final segments = _pathSegments(canonicalParent);
      final leafName = segments.isEmpty ? '' : segments.last;
      final isStrictChildOfTemp =
          ExportFilenameSanitizer.isPathInsideRoot(
            canonicalParent,
            canonicalTemp,
          ) &&
          normalizedParent != normalizedTemp;
      if (isStrictChildOfTemp && leafName.startsWith('tamalock_bundle_')) {
        await parent.delete(recursive: true);
      }
    } catch (_) {}
  }
}
