import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/crypto/pq_crypto.dart';
import '../../core/storage/biometric_seed_store.dart';
import '../../domain/models/vault_models.dart';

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

    final String? resolvedSyncedPath;
    if (configuredSyncedFolderPath == '') {
      resolvedSyncedPath = null;
    } else if (configuredSyncedFolderPath != null) {
      resolvedSyncedPath = configuredSyncedFolderPath;
    } else {
      resolvedSyncedPath = effectiveSyncedRootDir?.path;
    }

    final bool canUseSyncedFolder = supportsSyncedFolderConfig ?? !isApple;
    final CloudSyncKind resolvedCloudKind;
    if (cloudSyncKind == CloudSyncKind.none &&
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

/// Stateless client for the unified native OS platform bridge
/// (`com.aokazenozomi.tamalock/platform`) shared across iOS, iPadOS, macOS,
/// Android, Windows, and Linux.
class TamalockPlatformBridge {
  TamalockPlatformBridge({
    this.channel = const MethodChannel('com.aokazenozomi.tamalock/platform'),
  });

  final MethodChannel channel;

  Future<PlatformVaultEnvironment> getEnvironment() async {
    final map = await channel.invokeMapMethod<dynamic, dynamic>(
      'getEnvironment',
    );
    if (map == null) {
      throw StateError('TamalockPlatformBridge.getEnvironment returned null.');
    }
    final icloudPath = map['icloudBoxesPath'] as String?;
    final syncedPath = map['syncedBoxesPath'] as String?;
    final cloudKindRaw = map['cloudSyncKind'] as String?;
    return PlatformVaultEnvironment(
      biometryKind: BiometryKind.fromWire(
        (map['biometryKind'] as String?) ?? 'none',
      ),
      isICloudAvailable: (map['isICloudAvailable'] as bool?) ?? false,
      localBoxesDir: Directory(map['localBoxesPath'] as String),
      iCloudBoxesDir: icloudPath != null ? Directory(icloudPath) : null,
      syncedBoxesDir: syncedPath != null ? Directory(syncedPath) : null,
      deviceId: map['deviceId'] as String,
      cloudSyncKind: cloudKindRaw != null
          ? CloudSyncKind.fromWire(cloudKindRaw)
          : null,
      supportsSyncedFolderConfig: map['supportsSyncedFolderConfig'] as bool?,
      supportsPhotoLibrary: map['supportsPhotoLibrary'] as bool?,
      supportsCamera: map['supportsCamera'] as bool?,
      supportsDeletePhotoOriginals: map['supportsDeletePhotoOriginals'] as bool?,
      supportsFoldPostures: map['supportsFoldPostures'] as bool?,
      supportsScreenCaptureBlock: map['supportsScreenCaptureBlock'] as bool?,
      supportsVisionOverlay: map['supportsVisionOverlay'] as bool?,
      supportsNativePageLift: map['supportsNativePageLift'] as bool?,
    );
  }

  Future<Uint8List> createBiometricSeed96(String account) async {
    try {
      final bytes = await channel.invokeMethod<Uint8List>(
        'biometricSeedCreate',
        {'account': account},
      );
      if (bytes == null || bytes.length != 96) {
        throw const VaultCryptoException(
          'biometric_key_error',
          'Failed to create 96-byte PQ biometric seed.',
        );
      }
      // Copy out of the BinaryMessenger buffer (unmodifiable on iOS/Android)
      // so callers can zeroize the Dart-owned seed in place.
      return Uint8List.fromList(bytes);
    } on PlatformException catch (e) {
      final code = e.code.toLowerCase();
      if (code == 'biometric_key_missing') {
        throw VaultCryptoException(
          'biometric_key_missing',
          e.message ?? 'Biometric PQ seed not found on this device.',
        );
      }
      throw VaultCryptoException(
        'biometric_auth_failed',
        e.message ?? e.code,
      );
    }
  }

  Future<Uint8List> fetchBiometricSeed96(
    String account, {
    required String reason,
  }) async {
    try {
      final bytes = await channel.invokeMethod<Uint8List>(
        'biometricSeedFetch',
        {'account': account, 'reason': reason},
      );
      if (bytes == null || bytes.length != 96) {
        throw const VaultCryptoException(
          'biometric_key_missing',
          'Biometric PQ seed not found in secure storage.',
        );
      }
      // Copy out of the BinaryMessenger buffer (unmodifiable on iOS/Android)
      // so callers can zeroize the Dart-owned seed in place.
      return Uint8List.fromList(bytes);
    } on PlatformException catch (e) {
      final code = e.code.toLowerCase();
      if (code == 'biometric_key_missing') {
        throw VaultCryptoException(
          'biometric_key_missing',
          e.message ?? 'Biometric PQ seed not found on this device.',
        );
      }
      throw VaultCryptoException(
        'biometric_auth_failed',
        e.message ?? e.code,
      );
    }
  }

  Future<void> deleteBiometricSeed96(String account) async {
    try {
      await channel.invokeMethod<void>('biometricSeedDelete', {
        'account': account,
      });
    } on MissingPluginException {
      // Headless / test environment.
    }
  }

  Future<void> syncDomains(List<({String id, String name})> boxes) async {
    try {
      await channel.invokeMethod<void>('syncDomains', {
        'boxes': [
          for (final b in boxes) {'id': b.id, 'name': b.name},
        ],
      });
    } on MissingPluginException {
      // No-op where OS file-provider domains are not registered.
    }
  }

  Future<Set<String>?> listUnlockedSessionBoxIds() async {
    try {
      final raw = await channel.invokeListMethod<String>(
        'listUnlockedSessionBoxIds',
      );
      if (raw == null) return null;
      return raw.map((id) => id.toLowerCase()).toSet();
    } on MissingPluginException {
      return null;
    }
  }

  Future<void> syncSessionUnlock({
    required String boxId,
    required String boxName,
    required Uint8List masterKeyBytes,
  }) async {
    try {
      await channel.invokeMethod<void>('syncSessionUnlock', {
        'boxId': boxId,
        'boxName': boxName,
        'masterKeyBytes': masterKeyBytes,
      });
    } on MissingPluginException {
      // No-op outside supported hosts.
    }
  }

  Future<void> syncSessionLock({
    required String boxId,
    required String boxName,
  }) async {
    try {
      await channel.invokeMethod<void>('syncSessionLock', {
        'boxId': boxId,
        'boxName': boxName,
      });
    } on MissingPluginException {
      // No-op outside supported hosts.
    }
  }

  Future<void> syncSessionLockAll(
    List<({String id, String name})> boxes,
  ) async {
    try {
      await channel.invokeMethod<void>('syncSessionLockAll', {
        'boxes': [
          for (final b in boxes) {'id': b.id, 'name': b.name},
        ],
      });
    } on MissingPluginException {
      // No-op outside supported hosts.
    }
  }

  Future<Map<String, String>> getBoxLabels() async {
    try {
      final map = await channel.invokeMapMethod<dynamic, dynamic>(
        'getBoxLabels',
      );
      if (map == null) return const {};
      return {
        for (final entry in map.entries)
          if (entry.value is String && (entry.value as String).isNotEmpty)
            entry.key.toString().toLowerCase(): entry.value as String,
      };
    } on MissingPluginException {
      return const {};
    } on PlatformException {
      return const {};
    }
  }

  Future<void> setBoxLabel({
    required String boxId,
    required String name,
  }) async {
    try {
      await channel.invokeMethod<void>('setBoxLabel', {
        'boxId': boxId,
        'name': name,
      });
    } on MissingPluginException {
      // No-op outside supported hosts.
    }
  }

  Future<void> deleteBoxLabel(String boxId) async {
    try {
      await channel.invokeMethod<void>('deleteBoxLabel', {'boxId': boxId});
    } on MissingPluginException {
      // No-op outside supported hosts.
    }
  }

  Future<Map<String, dynamic>> getPrefs() async {
    try {
      final map = await channel.invokeMapMethod<dynamic, dynamic>('getPrefs');
      if (map == null) return const {};
      return {
        for (final entry in map.entries) entry.key.toString(): entry.value,
      };
    } on MissingPluginException {
      return const {};
    } on PlatformException {
      return const {};
    }
  }

  Future<void> setPref(String key, Object? value) async {
    try {
      await channel.invokeMethod<void>('setPref', {
        'key': key,
        'value': value,
      });
    } on MissingPluginException {
      // No-op outside supported hosts.
    }
  }

  /// Toggles OS-level screen-capture & screenshot blocking (`FLAG_SECURE` on
  /// Android, `WDA_EXCLUDEFROMCAPTURE` on Windows). No-op on platforms that
  /// don't expose capture blocking.
  Future<void> setBlockScreenCapture(bool enabled) async {
    try {
      await channel.invokeMethod<void>('setBlockScreenCapture', {
        'enabled': enabled,
      });
    } on MissingPluginException {
      // No-op on platforms without capture blocking.
    } on PlatformException {
      // Non-fatal if OS rejects flag change.
    }
  }

  /// Opens the native OS folder picker to choose a cross-platform Synced Folder
  /// (Syncthing, OneDrive, Nextcloud, or iCloud Drive for Windows).
  Future<String?> pickSyncedFolder() async {
    try {
      return await channel.invokeMethod<String>('pickSyncedFolder');
    } on MissingPluginException {
      return null;
    }
  }

  Future<List<StagedImportFile>> pickPhotos({
    required bool deleteOriginals,
  }) async {
    final list = await channel.invokeListMethod<dynamic>('pickPhotos', {
      'deleteOriginals': deleteOriginals,
    });
    return (list ?? const [])
        .cast<Map<dynamic, dynamic>>()
        .map(StagedImportFile.fromMap)
        .toList();
  }

  Future<List<StagedImportFile>> captureFromCamera() async {
    try {
      final list = await channel.invokeListMethod<dynamic>('captureFromCamera');
      return (list ?? const [])
          .cast<Map<dynamic, dynamic>>()
          .map(StagedImportFile.fromMap)
          .toList();
    } on MissingPluginException {
      return const [];
    }
  }

  Future<bool> deletePhotoAssets(List<String> assetIds) async {
    if (assetIds.isEmpty) return false;
    final ok = await channel.invokeMethod<bool>('deletePhotoAssets', {
      'assetIds': assetIds,
    });
    return ok ?? false;
  }

  Future<List<StagedImportFile>> pickFiles({bool allowMultiple = true}) async {
    final list = await channel.invokeListMethod<dynamic>('pickFiles', {
      'allowMultiple': allowMultiple,
    });
    return (list ?? const [])
        .cast<Map<dynamic, dynamic>>()
        .map(StagedImportFile.fromMap)
        .toList();
  }

  Future<List<StagedImportFile>> readClipboardForImport() async {
    try {
      final list = await channel.invokeListMethod<dynamic>(
        'readClipboardForImport',
      );
      return (list ?? const [])
          .whereType<Map<dynamic, dynamic>>()
          .map(StagedImportFile.fromMap)
          .toList();
    } on MissingPluginException {
      return const [];
    }
  }

  Future<String?> pickBundle() async {
    return channel.invokeMethod<String>('pickBundle');
  }

  Future<bool> exportBundle({
    required String sourcePath,
    required String suggestedName,
  }) async {
    final ok = await channel.invokeMethod<bool>('exportBundle', {
      'sourcePath': sourcePath,
      'suggestedName': suggestedName,
    });
    return ok ?? false;
  }

  Future<bool> shareDecryptedFiles(
    List<({String name, Uint8List bytes})> files,
  ) async {
    final ok = await channel.invokeMethod<bool>('shareDecryptedFiles', {
      'files': [
        for (final f in files) {'name': f.name, 'bytes': f.bytes},
      ],
    });
    return ok ?? false;
  }

  /// Presents the native OS share / export sheet for pre-decrypted ephemeral
  /// files on disk (streaming large media without copying full videos across
  /// MethodChannel). The native side deletes [cleanupDirPath] once done.
  Future<bool> shareStagedFiles({
    required List<String> paths,
    required String cleanupDirPath,
  }) async {
    final ok = await channel.invokeMethod<bool>('shareStagedFiles', {
      'paths': paths,
      'cleanupDirPath': cleanupDirPath,
    });
    return ok ?? false;
  }

  // ---------------------------------------------------------------------------
  // Native CBR / CB7 Comic Session Bridge (Apple Swift; FFI used elsewhere)
  // ---------------------------------------------------------------------------

  Future<ComicSessionManifest> openComicSession({
    required String boxId,
    required String itemId,
  }) async {
    final map = await channel.invokeMapMethod<dynamic, dynamic>(
      'openComicSession',
      {'boxId': boxId, 'itemId': itemId},
    );
    if (map == null) {
      throw StateError('openComicSession returned null.');
    }
    return ComicSessionManifest.fromMap(map);
  }

  Future<Uint8List> readComicPage({
    required String sessionId,
    required int pageIndex,
  }) async {
    final bytes = await channel.invokeMethod<Uint8List>('readComicPage', {
      'sessionId': sessionId,
      'pageIndex': pageIndex,
    });
    if (bytes == null) {
      throw StateError('readComicPage returned null for page $pageIndex.');
    }
    return bytes;
  }

  Future<void> closeComicSession(String sessionId) async {
    try {
      await channel.invokeMethod<void>('closeComicSession', {
        'sessionId': sessionId,
      });
    } on MissingPluginException {
      // No-op in headless/test environments.
    }
  }

  // ---------------------------------------------------------------------------
  // Native Apple PDFKit In-Memory Renderer (iOS/iPadOS & macOS)
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>?> pdfOpenFromBytes(Uint8List pdfBytes) async {
    try {
      final map = await channel.invokeMapMethod<dynamic, dynamic>(
        'pdfOpenFromBytes',
        {'bytes': pdfBytes},
      );
      if (map == null) return null;
      return {
        for (final e in map.entries) e.key.toString(): e.value,
      };
    } on MissingPluginException {
      return null;
    }
  }

  Future<Uint8List?> pdfRenderPage({
    required String sessionId,
    required int pageIndex,
    int maxPixelDimension = 2048,
  }) async {
    try {
      return await channel.invokeMethod<Uint8List>('pdfRenderPage', {
        'sessionId': sessionId,
        'pageIndex': pageIndex,
        'maxPixelDimension': maxPixelDimension,
      });
    } on MissingPluginException {
      return null;
    }
  }

  Future<void> pdfClose(String sessionId) async {
    try {
      await channel.invokeMethod<void>('pdfClose', {'sessionId': sessionId});
    } on MissingPluginException {
      // No-op in tests / non-Apple environments.
    }
  }

  // ---------------------------------------------------------------------------
  // Native Background Audio Now Playing & Remote Commands
  // (Apple MPNowPlayingInfoCenter, Android MediaSession, Windows SMTC, Linux MPRIS2)
  // ---------------------------------------------------------------------------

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
      await channel.invokeMethod<void>('updateNowPlaying', {
        'title': title,
        'artist': artist,
        'durationSeconds': durationSeconds,
        'positionSeconds': positionSeconds,
        'isPlaying': isPlaying,
        'playbackRate': playbackRate,
        'artworkBytes': ?artworkBytes,
      });
    } on MissingPluginException {
      // No-op outside supported hosts.
    }
  }

  Future<void> clearNowPlaying() async {
    try {
      await channel.invokeMethod<void>('clearNowPlaying');
    } on MissingPluginException {
      // No-op outside supported hosts.
    }
  }

  /// Registers live single-page screen regions for native iOS/iPadOS
  /// `UIContextMenuInteraction` single-page spring lift animations.
  Future<void> setPageContextMenus(List<Map<String, dynamic>> regions) async {
    try {
      await channel.invokeMethod<void>('setPageContextMenus', {
        'regions': regions,
      });
    } on MissingPluginException {
      // No-op outside iOS/iPadOS.
    }
  }

  // ---------------------------------------------------------------------------
  // Native Apple VisionKit (Subject Lift / Live Text)
  // ---------------------------------------------------------------------------

  Future<String> presentVisionKitOverlay({
    required Uint8List imageBytes,
    required Rect bounds,
    required String mode, // 'subjectLift' | 'liveText'
  }) async {
    try {
      final status = await channel.invokeMethod<String>(
        'visionPresentOverlay',
        {
          'bytes': imageBytes,
          'x': bounds.left,
          'y': bounds.top,
          'width': bounds.width,
          'height': bounds.height,
          'mode': mode,
        },
      );
      return status ?? 'unsupported';
    } on MissingPluginException {
      return 'unsupported';
    }
  }

  Future<({bool hasSubject, bool hasText})> detectVisionKitCapabilities(
    Uint8List imageBytes,
  ) async {
    if (imageBytes.isEmpty) return (hasSubject: false, hasText: false);
    try {
      final map = await channel.invokeMapMethod<dynamic, dynamic>(
        'visionDetectCapabilities',
        {'bytes': imageBytes},
      );
      if (map == null) return (hasSubject: false, hasText: false);
      return (
        hasSubject: map['hasSubject'] == true,
        hasText: map['hasText'] == true,
      );
    } on MissingPluginException {
      return (hasSubject: false, hasText: false);
    } on PlatformException {
      return (hasSubject: false, hasText: false);
    }
  }

  Future<void> dismissVisionKitOverlay() async {
    try {
      await channel.invokeMethod<void>('visionDismissOverlay');
    } on MissingPluginException {
      // No-op outside Apple OS.
    }
  }

  // ---------------------------------------------------------------------------
  // Incoming Native Events
  // (Remote Commands, Context Menu, Cross-Process Vault Sync, Session Lock,
  //  Hardware Hinge Fold)
  // ---------------------------------------------------------------------------

  static final Map<String, _ChannelEventHandlers> _handlersByChannelName = {};

  _ChannelEventHandlers get _handlers => _handlersByChannelName.putIfAbsent(
    channel.name,
    _ChannelEventHandlers.new,
  );

  void _ensureIncomingHandler() {
    final handlers = _handlersByChannelName[channel.name];
    if (handlers == null || handlers.isEmpty) {
      _handlersByChannelName.remove(channel.name);
      channel.setMethodCallHandler(null);
      return;
    }
    channel.setMethodCallHandler((call) async {
      final raw = call.arguments is Map<dynamic, dynamic>
          ? call.arguments as Map<dynamic, dynamic>
          : const <dynamic, dynamic>{};
      if (call.method == 'remoteCommand') {
        final cmd = (raw['command'] as String?) ?? '';
        final args = {for (final e in raw.entries) e.key.toString(): e.value};
        await handlers.remoteCommand?.call(cmd, args);
      } else if (call.method == 'pageContextMenuAction') {
        final pageIndex = (raw['pageIndex'] as num?)?.toInt();
        final actionIndex = (raw['actionIndex'] as num?)?.toInt();
        if (pageIndex != null && actionIndex != null) {
          handlers.pageContextMenu?.call(pageIndex, actionIndex);
        }
      } else if (call.method == 'vaultStateChanged') {
        handlers.vaultStateChanged?.call();
      } else if (call.method == 'hingeFolded') {
        handlers.hingeFolded?.call();
      } else if (call.method == 'osSessionLocked') {
        handlers.osSessionLocked?.call();
      } else if (call.method == 'unlockBoxRequested') {
        final boxId =
            ((call.arguments is String
                        ? call.arguments as String
                        : raw['boxId'] as String?) ??
                    '')
                .trim();
        if (boxId.isNotEmpty) {
          handlers.unlockBoxRequested?.call(boxId);
        }
      }
      return null;
    });
  }

  void setRemoteCommandHandler(
    Future<void> Function(String command, Map<String, dynamic> args)? handler,
  ) {
    _handlers.remoteCommand = handler;
    _ensureIncomingHandler();
  }

  void setPageContextMenuHandler(
    void Function(int pageIndex, int actionIndex)? handler,
  ) {
    _handlers.pageContextMenu = handler;
    _ensureIncomingHandler();
  }

  void setVaultStateChangedHandler(VoidCallback? handler) {
    _handlers.vaultStateChanged = handler;
    _ensureIncomingHandler();
  }

  void setHingeFoldedHandler(VoidCallback? handler) {
    _handlers.hingeFolded = handler;
    _ensureIncomingHandler();
  }

  void setOsSessionLockedHandler(VoidCallback? handler) {
    _handlers.osSessionLocked = handler;
    _ensureIncomingHandler();
  }

  void setUnlockBoxRequestedHandler(void Function(String boxId)? handler) {
    _handlers.unlockBoxRequested = handler;
    _ensureIncomingHandler();
  }
}

class _ChannelEventHandlers {
  Future<void> Function(String command, Map<String, dynamic> args)?
  remoteCommand;
  void Function(int pageIndex, int actionIndex)? pageContextMenu;
  VoidCallback? vaultStateChanged;
  VoidCallback? hingeFolded;
  VoidCallback? osSessionLocked;
  void Function(String boxId)? unlockBoxRequested;

  bool get isEmpty =>
      remoteCommand == null &&
      pageContextMenu == null &&
      vaultStateChanged == null &&
      hingeFolded == null &&
      osSessionLocked == null &&
      unlockBoxRequested == null;
}

/// Bridges [BiometricPqSeedStore] to native hardware keystores (Apple Secure
/// Enclave Keychain, Android StrongBox/TEE BiometricPrompt, Windows Hello
/// UserConsentVerifier/DPAPI, Linux fprintd) via [TamalockPlatformBridge].
class PlatformBiometricPqSeedStore implements BiometricPqSeedStore {
  const PlatformBiometricPqSeedStore(this._bridge);

  final TamalockPlatformBridge _bridge;

  @override
  Future<Uint8List> createSeed96(String account) =>
      _bridge.createBiometricSeed96(account);

  @override
  Future<Uint8List> fetchSeed96(String account, {required String reason}) =>
      _bridge.fetchBiometricSeed96(account, reason: reason);

  @override
  Future<void> deleteSeed96(String account) =>
      _bridge.deleteBiometricSeed96(account);
}
