import 'package:flutter/services.dart';

import '../core/models/vault_models.dart';
import '../core/storage/biometric_seed_store.dart';
import 'vault_platform_client.dart';

export 'vault_platform_client.dart'
    show
        AppleMediaClient,
        BiometricKeystoreClient,
        MediaImportClient,
        NativeHostEventsClient,
        NativePageContextMenuAction,
        NativePageContextMenuRegion,
        PlatformVaultEnvironment,
        RemoteCommandHandler,
        SystemIntegrationClient,
        VaultEnvironmentClient;

/// Lean composer aggregating typed Pigeon clients for native OS integrations.
class TamalockPlatformBridge implements BiometricPqSeedStore {
  TamalockPlatformBridge({
    VaultEnvironmentClient? environment,
    BiometricKeystoreClient? biometrics,
    MediaImportClient? mediaImport,
    SystemIntegrationClient? system,
    AppleMediaClient? appleMedia,
    NativeHostEventsClient? events,
  }) : environment = environment ?? VaultEnvironmentClient(),
       biometrics = biometrics ?? BiometricKeystoreClient(),
       mediaImport = mediaImport ?? MediaImportClient(),
       system = system ?? SystemIntegrationClient(),
       appleMedia = appleMedia ?? AppleMediaClient(),
       events = events ?? NativeHostEventsClient();

  final VaultEnvironmentClient environment;
  final BiometricKeystoreClient biometrics;
  final MediaImportClient mediaImport;
  final SystemIntegrationClient system;
  final AppleMediaClient appleMedia;
  final NativeHostEventsClient events;

  Future<PlatformVaultEnvironment> getEnvironment() =>
      environment.getEnvironment();

  @override
  Future<Uint8List> createSeed96(String account) =>
      biometrics.createSeed96(account);

  @override
  Future<Uint8List> fetchSeed96(String account, {required String reason}) =>
      biometrics.fetchSeed96(account, reason: reason);

  @override
  Future<void> deleteSeed96(String account) => biometrics.deleteSeed96(account);

  Future<void> syncDomains(List<({String id, String name})> boxes) =>
      system.syncDomains(boxes);

  Future<Set<String>?> listUnlockedSessionBoxIds() =>
      system.listUnlockedSessionBoxIds();

  Future<void> syncSessionUnlock({
    required String boxId,
    required String boxName,
    required Uint8List masterKeyBytes,
  }) => system.syncSessionUnlock(
    boxId: boxId,
    boxName: boxName,
    masterKeyBytes: masterKeyBytes,
  );

  Future<void> syncSessionLock({
    required String boxId,
    required String boxName,
  }) => system.syncSessionLock(boxId: boxId, boxName: boxName);

  Future<void> syncSessionLockAll(List<({String id, String name})> boxes) =>
      system.syncSessionLockAll(boxes);

  Future<Map<String, String>> getBoxLabels() => system.getBoxLabels();

  Future<void> setBoxLabel({required String boxId, required String name}) =>
      system.setBoxLabel(boxId: boxId, name: name);

  Future<void> deleteBoxLabel(String boxId) => system.deleteBoxLabel(boxId);

  Future<void> syncHostPreferences({
    String? themeMode,
    bool? blockScreenCapture,
    String? syncedFolderPath,
  }) => system.syncHostPreferences(
    themeMode: themeMode,
    blockScreenCapture: blockScreenCapture,
    syncedFolderPath: syncedFolderPath,
  );

  Future<void> setBlockScreenCapture(bool enabled) =>
      system.setBlockScreenCapture(enabled);

  Future<String?> pickSyncedFolder() => mediaImport.pickSyncedFolder();

  Future<List<StagedImportFile>> pickPhotos({required bool deleteOriginals}) =>
      mediaImport.pickPhotos(deleteOriginals: deleteOriginals);

  Future<List<StagedImportFile>> captureFromCamera() =>
      mediaImport.captureFromCamera();

  Future<bool> deletePhotoAssets(List<String> assetIds) =>
      mediaImport.deletePhotoAssets(assetIds);

  Future<List<StagedImportFile>> pickFiles({bool allowMultiple = true}) =>
      mediaImport.pickFiles(allowMultiple: allowMultiple);

  Future<List<StagedImportFile>> readClipboardForImport() =>
      mediaImport.readClipboardForImport();

  Future<String?> pickBundle() => mediaImport.pickBundle();

  Future<bool> exportBundle({
    required String sourcePath,
    required String suggestedName,
    String? authorizedSyncedRoot,
  }) => mediaImport.exportBundle(
    sourcePath: sourcePath,
    suggestedName: suggestedName,
    authorizedSyncedRoot: authorizedSyncedRoot,
  );

  Future<bool> shareDecryptedFiles(
    List<({String name, Uint8List bytes})> files,
  ) => mediaImport.shareDecryptedFiles(files);

  Future<bool> shareStagedFiles({
    required List<String> paths,
    required String cleanupDirPath,
  }) => mediaImport.shareStagedFiles(
    paths: paths,
    cleanupDirPath: cleanupDirPath,
  );

  Future<ComicSessionManifest> openComicArchive({
    required Uint8List bytes,
    required String fileExtension,
    required String title,
  }) => appleMedia.openComicArchive(
    bytes: bytes,
    fileExtension: fileExtension,
    title: title,
  );

  Future<Uint8List> readComicPage({
    required String sessionId,
    required int pageIndex,
  }) => appleMedia.readComicPage(sessionId: sessionId, pageIndex: pageIndex);

  Future<void> closeComicSession(String sessionId) =>
      appleMedia.closeComicSession(sessionId);

  Future<({String sessionId, int pageCount, List<ComicPageEntry> pages})?>
  pdfOpenFromBytes(Uint8List pdfBytes) => appleMedia.pdfOpenFromBytes(pdfBytes);

  Future<Uint8List?> pdfRenderPage({
    required String sessionId,
    required int pageIndex,
    int maxPixelDimension = 2048,
  }) => appleMedia.pdfRenderPage(
    sessionId: sessionId,
    pageIndex: pageIndex,
    maxPixelDimension: maxPixelDimension,
  );

  Future<void> pdfClose(String sessionId) => appleMedia.pdfClose(sessionId);

  Future<void> updateNowPlaying({
    required String title,
    String? artist,
    required double durationSeconds,
    required double positionSeconds,
    required bool isPlaying,
    double playbackRate = 1.0,
    Uint8List? artworkBytes,
  }) => system.updateNowPlaying(
    title: title,
    artist: artist,
    durationSeconds: durationSeconds,
    positionSeconds: positionSeconds,
    isPlaying: isPlaying,
    playbackRate: playbackRate,
    artworkBytes: artworkBytes,
  );

  Future<void> clearNowPlaying() => system.clearNowPlaying();

  Future<void> setPageContextMenus(List<NativePageContextMenuRegion> regions) =>
      appleMedia.setPageContextMenus(regions);

  Future<String> presentVisionKitOverlay({
    required Uint8List imageBytes,
    required Rect bounds,
    required String mode,
  }) => appleMedia.presentVisionKitOverlay(
    imageBytes: imageBytes,
    bounds: bounds,
    mode: mode,
  );

  Future<({bool hasSubject, bool hasText})> detectVisionKitCapabilities(
    Uint8List imageBytes,
  ) => appleMedia.detectVisionKitCapabilities(imageBytes);

  Future<void> dismissVisionKitOverlay() =>
      appleMedia.dismissVisionKitOverlay();

  void setRemoteCommandHandler(RemoteCommandHandler? handler) =>
      events.setRemoteCommandHandler(handler);

  void setPageContextMenuHandler(
    void Function(int pageIndex, int actionIndex)? handler,
  ) => events.setPageContextMenuHandler(handler);

  void setVaultStateChangedHandler(VoidCallback? handler) =>
      events.setVaultStateChangedHandler(handler);

  void setHingeFoldedHandler(VoidCallback? handler) =>
      events.setHingeFoldedHandler(handler);

  void setOsSessionLockedHandler(VoidCallback? handler) =>
      events.setOsSessionLockedHandler(handler);

  void setUnlockBoxRequestedHandler(void Function(String boxId)? handler) =>
      events.setUnlockBoxRequestedHandler(handler);

  void dispose() => events.dispose();
}
