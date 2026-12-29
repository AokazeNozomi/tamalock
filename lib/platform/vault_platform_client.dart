import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/crypto/pq_crypto.dart';
import '../core/models/vault_models.dart';
import '../core/storage/biometric_seed_store.dart';
import 'generated/apple_media_api.g.dart';
import 'generated/platform_apis.g.dart';

bool _isChannelUnavailable(Object error) =>
    error is MissingPluginException ||
    (error is PlatformException && error.code == 'channel-error');

/// Callback invoked for OS Now Playing / media remote control commands.
typedef RemoteCommandHandler = Future<void> Function(
  String command, {
  double? positionSeconds,
});

/// Immutable action descriptor for native iOS/iPadOS page context menus.
@immutable
final class NativePageContextMenuAction {
  const NativePageContextMenuAction({
    required this.title,
    this.sfSymbol = 'ellipsis.circle',
    this.destructive = false,
  });

  final String title;
  final String sfSymbol;
  final bool destructive;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NativePageContextMenuAction &&
          other.title == title &&
          other.sfSymbol == sfSymbol &&
          other.destructive == destructive;

  @override
  int get hashCode => Object.hash(title, sfSymbol, destructive);
}

/// Immutable screen-space region descriptor for native iOS/iPadOS page context
/// menus.
@immutable
final class NativePageContextMenuRegion {
  const NativePageContextMenuRegion({
    required this.pageIndex,
    required this.bounds,
    required this.actions,
  });

  final int pageIndex;
  final Rect bounds;
  final List<NativePageContextMenuAction> actions;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NativePageContextMenuRegion &&
          other.pageIndex == pageIndex &&
          other.bounds == bounds &&
          listEquals(other.actions, actions);

  @override
  int get hashCode => Object.hash(pageIndex, bounds, Object.hashAll(actions));
}

/// Environment paths and capabilities returned by native OS platform bridges
/// across iOS, iPadOS, macOS, Android, Windows, and Linux.
class PlatformVaultEnvironment {
  const PlatformVaultEnvironment({
    required this.biometryKind,
    required this.isICloudAvailable,
    required this.localBoxesDir,
    this.iCloudBoxesDir,
    this.syncedBoxesDir,
    required this.deviceId,
    this.cloudSyncKind,
    this.supportsSyncedFolderConfig,
    this.supportsPhotoLibrary,
    this.supportsCamera,
    this.supportsDeletePhotoOriginals,
    this.supportsFoldPostures,
    this.supportsScreenCaptureBlock,
    this.supportsVisionOverlay,
    this.supportsNativePageLift,
  });

  factory PlatformVaultEnvironment.fromPigeon(HostVaultEnvironment dto) {
    return PlatformVaultEnvironment(
      biometryKind: BiometryKind.fromWire(dto.biometryKind),
      isICloudAvailable: dto.isICloudAvailable,
      localBoxesDir: Directory(dto.localBoxesPath),
      iCloudBoxesDir: dto.icloudBoxesPath != null
          ? Directory(dto.icloudBoxesPath!)
          : null,
      syncedBoxesDir: dto.syncedBoxesPath != null
          ? Directory(dto.syncedBoxesPath!)
          : null,
      deviceId: dto.deviceId,
      cloudSyncKind: dto.cloudSyncKind != null
          ? CloudSyncKind.fromWire(dto.cloudSyncKind!)
          : null,
      supportsSyncedFolderConfig: dto.supportsSyncedFolderConfig,
      supportsPhotoLibrary: dto.supportsPhotoLibrary,
      supportsCamera: dto.supportsCamera,
      supportsDeletePhotoOriginals: dto.supportsDeletePhotoOriginals,
      supportsFoldPostures: dto.supportsFoldPostures,
      supportsScreenCaptureBlock: dto.supportsScreenCaptureBlock,
      supportsVisionOverlay: dto.supportsVisionOverlay,
      supportsNativePageLift: dto.supportsNativePageLift,
    );
  }

  final BiometryKind biometryKind;
  final bool isICloudAvailable;
  final Directory localBoxesDir;
  final Directory? iCloudBoxesDir;
  final Directory? syncedBoxesDir;
  final String deviceId;
  final CloudSyncKind? cloudSyncKind;
  final bool? supportsSyncedFolderConfig;
  final bool? supportsPhotoLibrary;
  final bool? supportsCamera;
  final bool? supportsDeletePhotoOriginals;
  final bool? supportsFoldPostures;
  final bool? supportsScreenCaptureBlock;
  final bool? supportsVisionOverlay;
  final bool? supportsNativePageLift;

  Directory? get effectiveSyncedRootDir => syncedBoxesDir ?? iCloudBoxesDir;

  VaultCapabilities toCapabilities({String? configuredSyncedFolderPath}) {
    final isApple =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS);
    final isIos = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    final isAndroid =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final isWindows =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

    final bool explicitClear =
        !isICloudAvailable && configuredSyncedFolderPath == '';
    final String? resolvedSyncedPath;
    if (explicitClear) {
      resolvedSyncedPath = null;
    } else if (configuredSyncedFolderPath != null) {
      resolvedSyncedPath = configuredSyncedFolderPath;
    } else {
      resolvedSyncedPath = effectiveSyncedRootDir?.path;
    }

    final bool canUseSyncedFolder = supportsSyncedFolderConfig ?? !isApple;
    final CloudSyncKind resolvedCloudKind;
    if (explicitClear) {
      resolvedCloudKind = CloudSyncKind.none;
    } else if (cloudSyncKind == CloudSyncKind.icloud && !isICloudAvailable) {
      resolvedCloudKind = CloudSyncKind.none;
    } else if (cloudSyncKind == CloudSyncKind.none &&
        !isICloudAvailable &&
        canUseSyncedFolder &&
        resolvedSyncedPath != null &&
        resolvedSyncedPath.isNotEmpty) {
      resolvedCloudKind = CloudSyncKind.syncedFolder;
    } else if (cloudSyncKind != null) {
      resolvedCloudKind = cloudSyncKind!;
    } else if (isICloudAvailable) {
      resolvedCloudKind = CloudSyncKind.icloud;
    } else if (canUseSyncedFolder &&
        resolvedSyncedPath != null &&
        resolvedSyncedPath.isNotEmpty) {
      resolvedCloudKind = CloudSyncKind.syncedFolder;
    } else {
      resolvedCloudKind = CloudSyncKind.none;
    }

    return VaultCapabilities(
      biometryKind: biometryKind,
      isICloudAvailable: isICloudAvailable,
      cloudSyncKind: resolvedCloudKind,
      syncedFolderPath: resolvedSyncedPath,
      supportsSyncedFolderConfig: supportsSyncedFolderConfig ?? !isApple,
      supportsPhotoLibrary: supportsPhotoLibrary ?? (isIos || isAndroid),
      supportsCamera: supportsCamera ?? (isIos || isAndroid),
      supportsDeletePhotoOriginals:
          supportsDeletePhotoOriginals ?? (isIos || isAndroid),
      supportsFoldPostures: supportsFoldPostures ?? (isIos || isAndroid),
      supportsScreenCaptureBlock:
          supportsScreenCaptureBlock ?? (isAndroid || isWindows),
      supportsVisionOverlay: supportsVisionOverlay ?? isApple,
      supportsNativePageLift: supportsNativePageLift ?? isIos,
    );
  }
}

/// Typed Pigeon client for querying host environment paths and capabilities.
class VaultEnvironmentClient {
  VaultEnvironmentClient({VaultEnvironmentApi? api})
    : _api = api ?? VaultEnvironmentApi();

  final VaultEnvironmentApi _api;

  Future<PlatformVaultEnvironment> getEnvironment() async {
    final dto = await _api.getEnvironment();
    return PlatformVaultEnvironment.fromPigeon(dto);
  }
}

/// Typed Pigeon client bridging [BiometricPqSeedStore] to native hardware
/// keystores (Apple Secure Enclave, Android StrongBox/TEE, Windows Hello,
/// Linux fprintd) while returning mutable copies so callers can zeroize in place.
class BiometricKeystoreClient implements BiometricPqSeedStore {
  BiometricKeystoreClient({BiometricKeystoreApi? api})
    : _api = api ?? BiometricKeystoreApi();

  final BiometricKeystoreApi _api;

  @override
  Future<Uint8List> createSeed96(String account) async {
    try {
      final bytes = await _api.createSeed96(account);
      if (bytes.length != 96) {
        throw const VaultCryptoException(
          'biometric_key_error',
          'Failed to create 96-byte PQ biometric seed.',
        );
      }
      // Copy out of BinaryMessenger buffer so callers can zeroize in place.
      return Uint8List.fromList(bytes);
    } on PlatformException catch (e) {
      throw _mapBiometricError(e);
    }
  }

  @override
  Future<Uint8List> fetchSeed96(
    String account, {
    required String reason,
  }) async {
    try {
      final bytes = await _api.fetchSeed96(account, reason);
      if (bytes.length != 96) {
        throw const VaultCryptoException(
          'biometric_key_missing',
          'Biometric PQ seed not found in secure storage.',
        );
      }
      return Uint8List.fromList(bytes);
    } on PlatformException catch (e) {
      throw _mapBiometricError(e);
    }
  }

  @override
  Future<void> deleteSeed96(String account) async {
    try {
      await _api.deleteSeed96(account);
    } on Object catch (e) {
      if (!_isChannelUnavailable(e)) rethrow;
    }
  }

  static VaultCryptoException _mapBiometricError(PlatformException e) {
    final code = e.code.toLowerCase();
    if (code == 'biometric_key_missing') {
      return VaultCryptoException(
        'biometric_key_missing',
        e.message ?? 'Biometric PQ seed not found on this device.',
      );
    }
    return VaultCryptoException('biometric_auth_failed', e.message ?? e.code);
  }
}

/// Typed Pigeon client for native pickers, clipboard import, bundle export,
/// and OS share sheets.
class MediaImportClient {
  MediaImportClient({MediaImportApi? api}) : _api = api ?? MediaImportApi();

  final MediaImportApi _api;

  Future<List<StagedImportFile>> pickPhotos({
    required bool deleteOriginals,
  }) async {
    final list = await _api.pickPhotos(deleteOriginals);
    return list.map(_mapStagedFile).toList(growable: false);
  }

  Future<List<StagedImportFile>> captureFromCamera() async {
    try {
      final list = await _api.captureFromCamera();
      return list.map(_mapStagedFile).toList(growable: false);
    } on Object catch (e) {
      if (_isChannelUnavailable(e)) return const [];
      rethrow;
    }
  }

  Future<bool> deletePhotoAssets(List<String> assetIds) async {
    if (assetIds.isEmpty) return false;
    return _api.deletePhotoAssets(assetIds);
  }

  Future<List<StagedImportFile>> pickFiles({bool allowMultiple = true}) async {
    final list = await _api.pickFiles(allowMultiple);
    return list.map(_mapStagedFile).toList(growable: false);
  }

  Future<List<StagedImportFile>> readClipboardForImport() async {
    try {
      final list = await _api.readClipboardForImport();
      return list.map(_mapStagedFile).toList(growable: false);
    } on Object catch (e) {
      if (_isChannelUnavailable(e)) return const [];
      rethrow;
    }
  }

  Future<String?> pickBundle() => _api.pickBundle();

  Future<String?> pickSyncedFolder() async {
    try {
      return await _api.pickSyncedFolder();
    } on Object catch (e) {
      if (_isChannelUnavailable(e)) return null;
      rethrow;
    }
  }

  Future<bool> exportBundle({
    required String sourcePath,
    required String suggestedName,
    String? authorizedSyncedRoot,
  }) => _api.exportBundle(
    sourcePath,
    suggestedName,
    authorizedSyncedRoot ?? (!kIsWeb && Platform.isLinux ? '' : null),
  );

  Future<bool> shareDecryptedFiles(
    List<({String name, Uint8List bytes})> files,
  ) => _api.shareDecryptedFiles([
    for (final f in files) HostDecryptedFile(name: f.name, bytes: f.bytes),
  ]);

  Future<bool> shareStagedFiles({
    required List<String> paths,
    required String cleanupDirPath,
  }) => _api.shareStagedFiles(paths, cleanupDirPath);

  static StagedImportFile _mapStagedFile(HostStagedImportFile dto) {
    return StagedImportFile(
      path: dto.path,
      name: dto.name,
      kind: VaultItemKind.fromWire(dto.kind),
      mimeType: dto.mimeType,
      assetId: dto.assetId,
      width: dto.width,
      height: dto.height,
      durationSeconds: dto.durationSeconds,
      thumbnailBytes: dto.thumbnailBytes,
      deleteStagingFileAfterImport: dto.deleteAfterImport,
    );
  }
}

/// Typed Pigeon client for OS domain sync, session keys, host-synced box labels
/// and preferences, screen-capture protection, and Now Playing controls.
class SystemIntegrationClient {
  SystemIntegrationClient({SystemIntegrationApi? api})
    : _api = api ?? SystemIntegrationApi();

  final SystemIntegrationApi _api;

  Future<void> syncDomains(List<({String id, String name})> boxes) async {
    try {
      await _api.syncDomains([
        for (final b in boxes) HostBoxDomain(id: b.id, name: b.name),
      ]);
    } on Object catch (e) {
      if (!_isChannelUnavailable(e)) rethrow;
    }
  }

  Future<Set<String>?> listUnlockedSessionBoxIds() async {
    try {
      final raw = await _api.listUnlockedSessionBoxIds();
      if (raw == null) return null;
      return raw.map((id) => id.toLowerCase()).toSet();
    } on Object catch (e) {
      if (_isChannelUnavailable(e)) return null;
      rethrow;
    }
  }

  Future<void> syncSessionUnlock({
    required String boxId,
    required String boxName,
    required Uint8List masterKeyBytes,
  }) async {
    try {
      await _api.syncSessionUnlock(boxId, boxName, masterKeyBytes);
    } on Object catch (e) {
      if (!_isChannelUnavailable(e)) rethrow;
    }
  }

  Future<void> syncSessionLock({
    required String boxId,
    required String boxName,
  }) async {
    try {
      await _api.syncSessionLock(boxId, boxName);
    } on Object catch (e) {
      if (!_isChannelUnavailable(e)) rethrow;
    }
  }

  Future<void> syncSessionLockAll(
    List<({String id, String name})> boxes,
  ) async {
    try {
      await _api.syncSessionLockAll([
        for (final b in boxes) HostBoxDomain(id: b.id, name: b.name),
      ]);
    } on Object catch (e) {
      if (!_isChannelUnavailable(e)) rethrow;
    }
  }

  Future<Map<String, String>> getBoxLabels() async {
    try {
      final map = await _api.getBoxLabels();
      return {
        for (final entry in map.entries)
          if (entry.value.isNotEmpty) entry.key.toLowerCase(): entry.value,
      };
    } on Object catch (e) {
      if (_isChannelUnavailable(e) || e is PlatformException) return const {};
      rethrow;
    }
  }

  Future<String?> readLegacyBoxLabelsJson() async {
    try {
      final raw = await _api.readLegacyBoxLabelsJson();
      if (raw == null || raw.trim().isEmpty) return null;
      return raw;
    } on Object catch (e) {
      if (_isChannelUnavailable(e) || e is PlatformException) return null;
      rethrow;
    }
  }

  Future<void> setBoxLabel({
    required String boxId,
    required String name,
  }) async {
    try {
      await _api.setBoxLabel(boxId, name);
    } on Object catch (e) {
      if (!_isChannelUnavailable(e)) rethrow;
    }
  }

  Future<void> deleteBoxLabel(String boxId) async {
    try {
      await _api.deleteBoxLabel(boxId);
    } on Object catch (e) {
      if (!_isChannelUnavailable(e)) rethrow;
    }
  }

  Future<void> syncHostPreferences({
    String? themeMode,
    bool? blockScreenCapture,
    String? syncedFolderPath,
  }) async {
    try {
      await _api.syncHostPreferences(
        HostSyncedPreferences(
          themeMode: themeMode,
          blockScreenCapture: blockScreenCapture,
          syncedFolderPath: syncedFolderPath,
        ),
      );
    } on Object catch (e) {
      if (!_isChannelUnavailable(e) && e is! PlatformException) rethrow;
    }
  }

  Future<void> setBlockScreenCapture(bool enabled) async {
    try {
      await _api.setBlockScreenCapture(enabled);
    } on Object catch (e) {
      if (!_isChannelUnavailable(e) && e is! PlatformException) rethrow;
    }
  }

  Future<void> updateNowPlaying({
    required String title,
    String? artist,
    required double durationSeconds,
    required double positionSeconds,
    required bool isPlaying,
    double playbackRate = 1.0,
    Uint8List? artworkBytes,
  }) async {
    try {
      await _api.updateNowPlaying(
        HostNowPlayingMetadata(
          title: title,
          artist: artist,
          durationSeconds: durationSeconds,
          positionSeconds: positionSeconds,
          isPlaying: isPlaying,
          playbackRate: playbackRate,
          artworkBytes: (!kIsWeb && Platform.isLinux) ? null : artworkBytes,
        ),
      );
    } on Object catch (e) {
      if (!_isChannelUnavailable(e)) rethrow;
    }
  }

  Future<void> clearNowPlaying() async {
    try {
      await _api.clearNowPlaying();
    } on Object catch (e) {
      if (!_isChannelUnavailable(e)) rethrow;
    }
  }
}

/// Typed Pigeon client for Apple-only media, PDFKit, native page context menu,
/// and VisionKit APIs (Swift runners only).
class AppleMediaClient {
  AppleMediaClient({AppleMediaApi? api}) : _api = api ?? AppleMediaApi();

  final AppleMediaApi _api;

  Future<ComicSessionManifest> openComicSession({
    required String boxId,
    required String itemId,
  }) async {
    final dto = await _api.openComicSession(boxId, itemId);
    return ComicSessionManifest(
      sessionId: dto.sessionId,
      title: dto.title,
      format: dto.format,
      pageCount: dto.pageCount,
      pages: [
        for (final p in dto.pages)
          ComicPageEntry(
            index: p.index,
            name: p.name,
            width: p.width,
            height: p.height,
          ),
      ],
      chapters: [
        for (final c in dto.chapters)
          ComicChapterEntry(title: c.title, startPageIndex: c.startPageIndex),
      ],
    );
  }

  Future<Uint8List> readComicPage({
    required String sessionId,
    required int pageIndex,
  }) => _api.readComicPage(sessionId, pageIndex);

  Future<void> closeComicSession(String sessionId) async {
    try {
      await _api.closeComicSession(sessionId);
    } on Object catch (e) {
      if (!_isChannelUnavailable(e)) rethrow;
    }
  }

  Future<({String sessionId, int pageCount, List<ComicPageEntry> pages})?>
  pdfOpenFromBytes(Uint8List pdfBytes) async {
    try {
      final dto = await _api.pdfOpenFromBytes(pdfBytes);
      if (dto == null) return null;
      return (
        sessionId: dto.sessionId,
        pageCount: dto.pageCount,
        pages: [
          for (var i = 0; i < dto.pages.length; i++)
            ComicPageEntry(
              index: i,
              name: 'Page ${i + 1}',
              width: dto.pages[i].width,
              height: dto.pages[i].height,
            ),
        ],
      );
    } on Object catch (e) {
      if (_isChannelUnavailable(e)) return null;
      rethrow;
    }
  }

  Future<Uint8List?> pdfRenderPage({
    required String sessionId,
    required int pageIndex,
    int maxPixelDimension = 2048,
  }) async {
    try {
      return await _api.pdfRenderPage(sessionId, pageIndex, maxPixelDimension);
    } on Object catch (e) {
      if (_isChannelUnavailable(e)) return null;
      rethrow;
    }
  }

  Future<void> pdfClose(String sessionId) async {
    try {
      await _api.pdfClose(sessionId);
    } on Object catch (e) {
      if (!_isChannelUnavailable(e)) rethrow;
    }
  }

  Future<void> setPageContextMenus(
    List<NativePageContextMenuRegion> regions,
  ) async {
    try {
      final typed = <HostPageContextMenuRegion>[
        for (final r in regions)
          HostPageContextMenuRegion(
            pageIndex: r.pageIndex,
            x: r.bounds.left,
            y: r.bounds.top,
            width: r.bounds.width,
            height: r.bounds.height,
            actions: [
              for (final a in r.actions)
                HostPageContextMenuAction(
                  title: a.title,
                  sfSymbol: a.sfSymbol,
                  destructive: a.destructive,
                ),
            ],
          ),
      ];
      await _api.setPageContextMenus(typed);
    } on Object catch (e) {
      if (!_isChannelUnavailable(e)) rethrow;
    }
  }

  Future<String> presentVisionKitOverlay({
    required Uint8List imageBytes,
    required Rect bounds,
    required String mode,
  }) async {
    try {
      return await _api.visionPresentOverlay(
        imageBytes,
        bounds.left,
        bounds.top,
        bounds.width,
        bounds.height,
        mode,
      );
    } on Object catch (e) {
      if (_isChannelUnavailable(e)) return 'unsupported';
      rethrow;
    }
  }

  Future<({bool hasSubject, bool hasText})> detectVisionKitCapabilities(
    Uint8List imageBytes,
  ) async {
    if (imageBytes.isEmpty) return (hasSubject: false, hasText: false);
    try {
      final caps = await _api.visionDetectCapabilities(imageBytes);
      return (hasSubject: caps.hasSubject, hasText: caps.hasText);
    } on Object catch (e) {
      if (_isChannelUnavailable(e) || e is PlatformException) {
        return (hasSubject: false, hasText: false);
      }
      rethrow;
    }
  }

  Future<void> dismissVisionKitOverlay() async {
    try {
      await _api.visionDismissOverlay();
    } on Object catch (e) {
      if (!_isChannelUnavailable(e)) rethrow;
    }
  }
}

/// Instance-scoped incoming host event handler implementing Pigeon's
/// [NativeHostEventsApi] with zero global static registries.
class NativeHostEventsClient implements NativeHostEventsApi {
  NativeHostEventsClient({
    this.binaryMessenger,
    this.messageChannelSuffix = '',
    this.bindMessenger = true,
  });

  final BinaryMessenger? binaryMessenger;
  final String messageChannelSuffix;
  final bool bindMessenger;
  bool _bound = false;

  RemoteCommandHandler? _remoteCommand;
  void Function(int pageIndex, int actionIndex)? _pageContextMenu;
  VoidCallback? _vaultStateChanged;
  VoidCallback? _hingeFolded;
  VoidCallback? _osSessionLocked;
  void Function(String boxId)? _unlockBoxRequested;

  bool get _hasAnyHandler =>
      _remoteCommand != null ||
      _pageContextMenu != null ||
      _vaultStateChanged != null ||
      _hingeFolded != null ||
      _osSessionLocked != null ||
      _unlockBoxRequested != null;

  void _syncBinding() {
    if (!bindMessenger) return;
    if (_hasAnyHandler && !_bound) {
      NativeHostEventsApi.setUp(
        this,
        binaryMessenger: binaryMessenger,
        messageChannelSuffix: messageChannelSuffix,
      );
      _bound = true;
    } else if (!_hasAnyHandler && _bound) {
      NativeHostEventsApi.setUp(
        null,
        binaryMessenger: binaryMessenger,
        messageChannelSuffix: messageChannelSuffix,
      );
      _bound = false;
    }
  }

  void setRemoteCommandHandler(RemoteCommandHandler? handler) {
    _remoteCommand = handler;
    _syncBinding();
  }

  void setPageContextMenuHandler(
    void Function(int pageIndex, int actionIndex)? handler,
  ) {
    _pageContextMenu = handler;
    _syncBinding();
  }

  void setVaultStateChangedHandler(VoidCallback? handler) {
    _vaultStateChanged = handler;
    _syncBinding();
  }

  void setHingeFoldedHandler(VoidCallback? handler) {
    _hingeFolded = handler;
    _syncBinding();
  }

  void setOsSessionLockedHandler(VoidCallback? handler) {
    _osSessionLocked = handler;
    _syncBinding();
  }

  void setUnlockBoxRequestedHandler(void Function(String boxId)? handler) {
    _unlockBoxRequested = handler;
    _syncBinding();
  }

  @override
  void onRemoteCommand(String command, double? positionSeconds) {
    _remoteCommand?.call(command, positionSeconds: positionSeconds);
  }

  @override
  void onPageContextMenuAction(int pageIndex, int actionIndex) {
    _pageContextMenu?.call(pageIndex, actionIndex);
  }

  @override
  void onVaultStateChanged() {
    _vaultStateChanged?.call();
  }

  @override
  void onHingeFolded() {
    _hingeFolded?.call();
  }

  @override
  void onOsSessionLocked() {
    _osSessionLocked?.call();
  }

  @override
  void onUnlockBoxRequested(String boxId) {
    final trimmed = boxId.trim();
    if (trimmed.isNotEmpty) {
      _unlockBoxRequested?.call(trimmed);
    }
  }

  void dispose() {
    _remoteCommand = null;
    _pageContextMenu = null;
    _vaultStateChanged = null;
    _hingeFolded = null;
    _osSessionLocked = null;
    _unlockBoxRequested = null;
    _syncBinding();
  }
}
