import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/models/app_preferences.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'package:tamalock/features/media_playback/media_playback_providers.dart';
import 'package:tamalock/features/settings/preferences_controller.dart';
import 'package:tamalock/features/vault/box_catalog_controller.dart';
import 'package:tamalock/features/vault/box_modal_lockout.dart';
import 'package:tamalock/features/vault/vault_comic_service.dart';
import 'package:tamalock/features/vault/vault_items_service.dart';
import 'package:tamalock/features/vault/vault_media_data_service.dart';
import 'package:tamalock/features/vault/vault_providers.dart';
import 'package:tamalock/platform/desktop_drop_service.dart';
import 'package:tamalock/platform/share_target_service.dart';
import 'package:tamalock/platform/tamalock_platform_bridge.dart';
import 'package:tamalock/i18n/strings.g.dart';
import 'package:tamalock/shared/theme.dart';

import 'in_memory_preferences_service.dart';
import 'test_media_fixtures.dart';

/// Synchronous temp-dir + fast [TamalockBundleStore] helper safe inside both
/// `test()` and `testWidgets()` (`FakeAsync`).
({Directory root, TamalockBundleStore store}) createSyncTestStore({
  String prefix = 'tamalock_test_',
  String deviceId = 'test-device-01',
  bool withICloud = false,
  Directory? syncedRootDir,
}) {
  final root = Directory.systemTemp.createTempSync(prefix);
  addTearDown(() {
    if (root.existsSync()) {
      root.deleteSync(recursive: true);
    }
  });
  final store = TamalockBundleStore(
    localRootDir: Directory('${root.path}/local'),
    iCloudRootDir: withICloud ? Directory('${root.path}/icloud') : null,
    syncedRootDir: syncedRootDir,
    deviceId: deviceId,
    defaultArgon2Params: Argon2idParams.testing,
  );
  return (root: root, store: store);
}

/// Recorded Now Playing update emitted via [TestVaultPlatformBridge].
class RecordedNowPlaying {
  const RecordedNowPlaying({
    required this.title,
    this.artist,
    required this.durationSeconds,
    required this.positionSeconds,
    required this.isPlaying,
    required this.playbackRate,
    this.artworkBytes,
  });

  final String title;
  final String? artist;
  final double durationSeconds;
  final double positionSeconds;
  final bool isPlaying;
  final double playbackRate;
  final Uint8List? artworkBytes;
}

/// Full in-memory [TamalockPlatformBridge] for real-store Riverpod unit and
/// widget tests (zero native MethodChannel/Pigeon calls).
class TestVaultPlatformBridge extends TamalockPlatformBridge {
  TestVaultPlatformBridge(
    this.rootDir, {
    this.deviceId = 'test-device-01',
    this.biometryKind = BiometryKind.faceID,
    this.isICloudAvailable = false,
    this.pickedBundlePath,
    this.pickedSyncedFolderPath,
  });

  final Directory rootDir;
  final String deviceId;
  BiometryKind biometryKind;
  bool isICloudAvailable;
  String? pickedBundlePath;
  String? pickedSyncedFolderPath;

  Future<List<StagedImportFile>> Function(bool deleteOriginals)? onPickPhotos;
  Future<List<StagedImportFile>> Function()? onCaptureFromCamera;
  Future<List<StagedImportFile>> Function(bool allowMultiple)? onPickFiles;
  Future<List<StagedImportFile>> Function()? onReadClipboard;
  Future<bool> Function(List<String> assetIds)? onDeletePhotoAssets;
  Future<bool> Function({
    required String sourcePath,
    required String suggestedName,
    String? authorizedSyncedRoot,
  })?
  onExportBundle;
  Future<bool> Function(List<({String name, Uint8List bytes})> files)?
  onShareDecryptedFiles;
  Future<bool> Function({
    required List<String> paths,
    required String cleanupDirPath,
  })?
  onShareStagedFiles;
  Future<Uint8List> Function(String account)? onCreateBiometricSeed96;
  Future<Uint8List> Function(String account, String reason)?
  onFetchBiometricSeed96;
  Future<void> Function(String account)? onDeleteBiometricSeed96;
  Future<String> Function({
    required Uint8List imageBytes,
    required Rect bounds,
    required String mode,
  })?
  onPresentVisionKitOverlay;
  Future<({bool hasSubject, bool hasText})> Function(Uint8List imageBytes)?
  onDetectVisionKitCapabilities;
  Future<void> Function()? onDismissVisionKitOverlay;

  int pickPhotosCalls = 0;
  int captureCameraCalls = 0;
  int pickFilesCalls = 0;
  int readClipboardCalls = 0;
  int exportBundleCalls = 0;
  int clearNowPlayingCalls = 0;
  int dismissVisionOverlayCalls = 0;
  bool? lastBlockScreenCapture;
  final List<String> deletedPhotoAssetIds = [];
  final List<RecordedNowPlaying> nowPlayingCalls = [];
  final List<List<NativePageContextMenuRegion>> pageContextMenuCalls = [];
  final List<bool> screenCaptureCalls = [];
  final List<({String boxId, String name})> syncedBoxes = [];
  final Map<String, Uint8List> _biometricSeeds = {};

  VoidCallback? _hingeFoldedHandler;
  VoidCallback? _osSessionLockedHandler;
  VoidCallback? _vaultStateChangedHandler;
  void Function(String boxId)? _unlockBoxRequestedHandler;
  RemoteCommandHandler? _remoteCommandHandler;
  void Function(int pageIndex, int actionIndex)? _pageContextMenuHandler;

  void triggerHingeFolded() => _hingeFoldedHandler?.call();
  void triggerOsSessionLocked() => _osSessionLockedHandler?.call();
  void triggerVaultStateChanged() => _vaultStateChangedHandler?.call();
  void triggerUnlockBoxRequested(String boxId) =>
      _unlockBoxRequestedHandler?.call(boxId);
  Future<void> triggerRemoteCommand(
    String command, {
    double? positionSeconds,
  }) async => await _remoteCommandHandler?.call(
    command,
    positionSeconds: positionSeconds,
  );
  void triggerPageContextMenu(int pageIndex, int actionIndex) =>
      _pageContextMenuHandler?.call(pageIndex, actionIndex);

  @override
  Future<PlatformVaultEnvironment> getEnvironment() async {
    return PlatformVaultEnvironment(
      biometryKind: biometryKind,
      isICloudAvailable: isICloudAvailable,
      localBoxesDir: Directory('${rootDir.path}/local'),
      iCloudBoxesDir: isICloudAvailable
          ? Directory('${rootDir.path}/icloud')
          : null,
      deviceId: deviceId,
    );
  }

  @override
  Future<Uint8List> createSeed96(String account) async {
    if (onCreateBiometricSeed96 != null) {
      return onCreateBiometricSeed96!(account);
    }
    final seed = Uint8List.fromList(List<int>.generate(96, (i) => i ^ 0x5A));
    _biometricSeeds[account] = Uint8List.fromList(seed);
    return seed;
  }

  @override
  Future<Uint8List> fetchSeed96(
    String account, {
    required String reason,
  }) async {
    if (onFetchBiometricSeed96 != null) {
      return onFetchBiometricSeed96!(account, reason);
    }
    final seed = _biometricSeeds[account];
    if (seed == null) {
      throw const VaultCryptoException('biometric_missing', 'No seed stored.');
    }
    return Uint8List.fromList(seed);
  }

  @override
  Future<void> deleteSeed96(String account) async {
    if (onDeleteBiometricSeed96 != null) {
      await onDeleteBiometricSeed96!(account);
      return;
    }
    _biometricSeeds.remove(account);
  }

  @override
  Future<void> syncDomains(List<({String id, String name})> boxes) async {
    syncedBoxes
      ..clear()
      ..addAll(boxes.map((b) => (boxId: b.id, name: b.name)));
  }

  @override
  Future<void> syncSessionUnlock({
    required String boxId,
    required String boxName,
    required Uint8List masterKeyBytes,
  }) async {}

  @override
  Future<void> syncSessionLock({
    required String boxId,
    required String boxName,
  }) async {}

  @override
  Future<void> syncSessionLockAll(
    List<({String id, String name})> boxes,
  ) async {}

  @override
  Future<Set<String>?> listUnlockedSessionBoxIds() async => const {};

  @override
  Future<Map<String, String>> getBoxLabels() async => const {};

  @override
  Future<void> setBoxLabel({
    required String boxId,
    required String name,
  }) async {}

  @override
  Future<void> deleteBoxLabel(String boxId) async {}

  @override
  Future<void> syncHostPreferences({
    String? themeMode,
    bool? blockScreenCapture,
    String? syncedFolderPath,
  }) async {}

  @override
  Future<void> setBlockScreenCapture(bool enabled) async {
    lastBlockScreenCapture = enabled;
    screenCaptureCalls.add(enabled);
  }

  @override
  Future<String?> pickSyncedFolder() async => pickedSyncedFolderPath;

  @override
  Future<List<StagedImportFile>> pickPhotos({
    required bool deleteOriginals,
  }) async {
    pickPhotosCalls++;
    if (onPickPhotos != null) return onPickPhotos!(deleteOriginals);
    return const [];
  }

  @override
  Future<List<StagedImportFile>> captureFromCamera() async {
    captureCameraCalls++;
    if (onCaptureFromCamera != null) return onCaptureFromCamera!();
    return const [];
  }

  @override
  Future<bool> deletePhotoAssets(List<String> assetIds) async {
    deletedPhotoAssetIds.addAll(assetIds);
    if (onDeletePhotoAssets != null) return onDeletePhotoAssets!(assetIds);
    return true;
  }

  @override
  Future<List<StagedImportFile>> pickFiles({bool allowMultiple = true}) async {
    pickFilesCalls++;
    if (onPickFiles != null) return onPickFiles!(allowMultiple);
    return const [];
  }

  @override
  Future<List<StagedImportFile>> readClipboardForImport() async {
    readClipboardCalls++;
    if (onReadClipboard != null) return onReadClipboard!();
    return const [];
  }

  @override
  Future<String?> pickBundle() async => pickedBundlePath;

  @override
  Future<bool> exportBundle({
    required String sourcePath,
    required String suggestedName,
    String? authorizedSyncedRoot,
  }) async {
    exportBundleCalls++;
    if (onExportBundle != null) {
      return onExportBundle!(
        sourcePath: sourcePath,
        suggestedName: suggestedName,
        authorizedSyncedRoot: authorizedSyncedRoot,
      );
    }
    return true;
  }

  @override
  Future<bool> shareDecryptedFiles(
    List<({String name, Uint8List bytes})> files,
  ) async {
    if (onShareDecryptedFiles != null) return onShareDecryptedFiles!(files);
    return true;
  }

  @override
  Future<bool> shareStagedFiles({
    required List<String> paths,
    required String cleanupDirPath,
  }) async {
    if (onShareStagedFiles != null) {
      return onShareStagedFiles!(paths: paths, cleanupDirPath: cleanupDirPath);
    }
    return true;
  }

  @override
  Future<void> updateNowPlaying({
    required String title,
    String? artist,
    required double durationSeconds,
    required double positionSeconds,
    required bool isPlaying,
    double playbackRate = 1.0,
    Uint8List? artworkBytes,
  }) async {
    nowPlayingCalls.add(
      RecordedNowPlaying(
        title: title,
        artist: artist,
        durationSeconds: durationSeconds,
        positionSeconds: positionSeconds,
        isPlaying: isPlaying,
        playbackRate: playbackRate,
        artworkBytes: artworkBytes != null
            ? Uint8List.fromList(artworkBytes)
            : null,
      ),
    );
  }

  @override
  Future<void> clearNowPlaying() async {
    clearNowPlayingCalls++;
  }

  @override
  Future<void> setPageContextMenus(
    List<NativePageContextMenuRegion> regions,
  ) async {
    pageContextMenuCalls.add(regions);
  }

  @override
  Future<String> presentVisionKitOverlay({
    required Uint8List imageBytes,
    required Rect bounds,
    required String mode,
  }) async {
    if (onPresentVisionKitOverlay != null) {
      return onPresentVisionKitOverlay!(
        imageBytes: imageBytes,
        bounds: bounds,
        mode: mode,
      );
    }
    return 'none';
  }

  @override
  Future<({bool hasSubject, bool hasText})> detectVisionKitCapabilities(
    Uint8List imageBytes,
  ) async {
    if (onDetectVisionKitCapabilities != null) {
      return onDetectVisionKitCapabilities!(imageBytes);
    }
    return (hasSubject: false, hasText: false);
  }

  @override
  Future<void> dismissVisionKitOverlay() async {
    dismissVisionOverlayCalls++;
    await onDismissVisionKitOverlay?.call();
  }

  @override
  void setRemoteCommandHandler(RemoteCommandHandler? handler) {
    _remoteCommandHandler = handler;
  }

  @override
  void setPageContextMenuHandler(
    void Function(int pageIndex, int actionIndex)? handler,
  ) {
    _pageContextMenuHandler = handler;
  }

  @override
  void setVaultStateChangedHandler(VoidCallback? handler) {
    _vaultStateChangedHandler = handler;
  }

  @override
  void setHingeFoldedHandler(VoidCallback? handler) {
    _hingeFoldedHandler = handler;
  }

  @override
  void setOsSessionLockedHandler(VoidCallback? handler) {
    _osSessionLockedHandler = handler;
  }

  @override
  void setUnlockBoxRequestedHandler(void Function(String boxId)? handler) {
    _unlockBoxRequestedHandler = handler;
  }
}

/// Real-store Riverpod test harness backed by [TamalockBundleStore] with fast
/// [Argon2idParams.testing] and synchronous temp-dir cleanup.
class TestVaultEnv {
  TestVaultEnv({
    required this.root,
    required this.store,
    required this.bridge,
    required this.prefsStore,
    required this.dropService,
    required this.shareService,
    required this.capabilities,
    required this.evictedCount,
    required this.extraOverrides,
  });

  final Directory root;
  final TamalockBundleStore store;
  final TestVaultPlatformBridge bridge;
  final InMemoryPreferencesService prefsStore;
  final DesktopDropService dropService;
  final ShareTargetService shareService;
  final VaultCapabilities capabilities;
  final ValueNotifier<int> evictedCount;
  final List<Override> extraOverrides;

  ProviderContainer? _container;

  ProviderContainer get container => _container ??= createContainer();

  List<Override> get overrides => [
    vaultStoreOverrideProvider.overrideWithValue(store),
    platformBridgeProvider.overrideWithValue(bridge),
    preferencesStoreProvider.overrideWithValue(prefsStore),
    initialCapabilitiesOverrideProvider.overrideWithValue(capabilities),
    bindNativeDropChannelProvider.overrideWithValue(false),
    bindNativeShareTargetChannelProvider.overrideWithValue(false),
    desktopDropServiceProvider.overrideWithValue(dropService),
    shareTargetServiceProvider.overrideWithValue(shareService),
    renderCacheEvictorProvider.overrideWithValue(() => evictedCount.value++),
    nativeMediaPlaybackEnabledProvider.overrideWithValue(false),
    ...extraOverrides,
  ];

  ProviderContainer createContainer({List<Override> moreOverrides = const []}) {
    final c = ProviderContainer(overrides: [...overrides, ...moreOverrides]);
    addTearDown(c.dispose);
    return c;
  }

  BoxCatalogController get catalog =>
      container.read(boxCatalogControllerProvider.notifier);
  VaultItemsService get items => container.read(vaultItemsServiceProvider);
  VaultMediaDataService get media =>
      container.read(vaultMediaDataServiceProvider);
  VaultComicService get comics => container.read(vaultComicServiceProvider);
  PreferencesController get prefs =>
      container.read(preferencesControllerProvider.notifier);

  Future<void> initialize() async {
    await prefs.load();
    await catalog.initialize();
  }

  int _fileSeq = 0;

  File writeTempFile(String name, List<int> bytes) {
    final dir = Directory('${root.path}/stage_${_fileSeq++}')
      ..createSync(recursive: true);
    final file = File('${dir.path}/$name')..writeAsBytesSync(bytes);
    return file;
  }

  Future<VaultItem> importBytes({
    required String boxId,
    required String name,
    required List<int> bytes,
    required VaultItemKind kind,
    String mimeType = 'application/octet-stream',
    String? parentFolderId,
    int? width,
    int? height,
    double? durationSeconds,
    int? pageCount,
    bool deleteOriginal = false,
  }) async {
    final file = writeTempFile(name, bytes);
    return items.importStagedFile(
      boxId: boxId,
      parentFolderId: parentFolderId,
      file: StagedImportFile(
        path: file.path,
        name: name,
        kind: kind,
        mimeType: mimeType,
        width: width,
        height: height,
        durationSeconds: durationSeconds,
        deleteStagingFileAfterImport: deleteOriginal,
      ),
    );
  }

  Future<VaultItem> importUtf8({
    required String boxId,
    required String name,
    required String text,
    VaultItemKind kind = VaultItemKind.file,
    String mimeType = 'text/plain',
    String? parentFolderId,
  }) => importBytes(
    boxId: boxId,
    name: name,
    bytes: utf8.encode(text),
    kind: kind,
    mimeType: mimeType,
    parentFolderId: parentFolderId,
  );
}

TestVaultEnv createTestVaultEnv({
  String prefix = 'tamalock_env_',
  String deviceId = 'test-device-01',
  bool withICloud = false,
  Directory? syncedRootDir,
  AppPreferences? initialPreferences,
  VaultCapabilities? capabilities,
  List<Override> extraOverrides = const [],
}) {
  final ctx = createSyncTestStore(
    prefix: prefix,
    deviceId: deviceId,
    withICloud: withICloud,
    syncedRootDir: syncedRootDir,
  );
  final bridge = TestVaultPlatformBridge(
    ctx.root,
    deviceId: deviceId,
    isICloudAvailable: withICloud,
  );
  final prefsStore = InMemoryPreferencesService(initialPreferences?.toMap());
  final dropService = DesktopDropService(bindChannel: false);
  final shareService = ShareTargetService(bindChannel: false);
  addTearDown(dropService.dispose);
  addTearDown(shareService.dispose);
  final caps =
      capabilities ??
      VaultCapabilities(
        biometryKind: BiometryKind.faceID,
        isICloudAvailable: withICloud,
        supportsPhotoLibrary: true,
        supportsCamera: true,
      );
  final evictedCount = ValueNotifier<int>(0);
  addTearDown(evictedCount.dispose);
  return TestVaultEnv(
    root: ctx.root,
    store: ctx.store,
    bridge: bridge,
    prefsStore: prefsStore,
    dropService: dropService,
    shareService: shareService,
    capabilities: caps,
    evictedCount: evictedCount,
    extraOverrides: extraOverrides,
  );
}

/// Seeded handle returned by [seedTestVault].
class SeededTestVault {
  const SeededTestVault({
    required this.env,
    required this.primaryBox,
    required this.secondaryBox,
    required this.lockedBox,
    required this.folder,
    required this.photo,
    required this.manga,
    required this.video,
    required this.audio,
    required this.markdown,
  });

  final TestVaultEnv env;
  final BoxSummary primaryBox;
  final BoxSummary secondaryBox;
  final BoxSummary lockedBox;
  final VaultItem folder;
  final VaultItem photo;
  final VaultItem manga;
  final VaultItem video;
  final VaultItem audio;
  final VaultItem markdown;
}

/// Seeds a real `.tamalock` v2 multi-box vault (two unlocked boxes + one
/// locked box, a folder, photo, CBZ manga, video, audio, and markdown note).
Future<SeededTestVault> seedTestVault(
  TestVaultEnv env, {
  String password = 'pw',
}) async {
  await env.initialize();
  final primary = await env.catalog.createBox(
    name: 'Personal',
    unlockPolicy: UnlockPolicy.passwordOnly,
    password: password,
  );
  final secondary = await env.catalog.createBox(
    name: 'Archive',
    unlockPolicy: UnlockPolicy.passwordOnly,
    password: password,
  );
  final locked = await env.catalog.createBox(
    name: 'Private',
    unlockPolicy: UnlockPolicy.passwordOnly,
    password: password,
  );
  await env.catalog.lockBox(locked.id);
  final lockedSummary = env.container.read(boxSummaryProvider(locked.id))!;

  final folder = await env.items.createFolder(boxId: primary.id, name: 'Trips');
  final photo = await env.importBytes(
    boxId: primary.id,
    name: 'cover.png',
    bytes: kTestPng1x1,
    kind: VaultItemKind.photo,
    mimeType: 'image/png',
    width: 1,
    height: 1,
  );
  final manga = await env.importBytes(
    boxId: primary.id,
    name: 'chapter_01.cbz',
    bytes: buildMinimalTestZip({
      '01.png': kTestPng1x1,
      '02.png': kTestPng1x1,
      '03.png': kTestPng1x1,
    }),
    kind: VaultItemKind.comic,
    mimeType: 'application/vnd.comicbook+zip',
  );
  final video = await env.importBytes(
    boxId: primary.id,
    name: 'clip.mp4',
    bytes: List<int>.filled(128, 7),
    kind: VaultItemKind.video,
    mimeType: 'video/mp4',
    durationSeconds: 120,
  );
  final audio = await env.importBytes(
    boxId: primary.id,
    name: 'track.mp3',
    bytes: List<int>.filled(128, 5),
    kind: VaultItemKind.audio,
    mimeType: 'audio/mpeg',
    durationSeconds: 180,
  );
  final markdown = await env.importUtf8(
    boxId: primary.id,
    name: 'notes.md',
    text: '# Notes\n\nEncrypted content.\n',
    mimeType: 'text/markdown',
  );

  return SeededTestVault(
    env: env,
    primaryBox: env.container.read(boxSummaryProvider(primary.id))!,
    secondaryBox: secondary,
    lockedBox: lockedSummary,
    folder: folder,
    photo: photo,
    manga: manga,
    video: video,
    audio: audio,
    markdown: markdown,
  );
}

/// Wraps a widget under test in [ProviderScope], [GlassTheme], and
/// [MaterialApp] with Tamalock's light/dark themes.
Widget wrapRiverpodGlass(
  Widget child, {
  required List<Override> overrides,
  ThemeMode themeMode = ThemeMode.dark,
  Size? mediaSize,
  GlassOpticalProfile profile = GlassOpticalProfile.regular,
  WidgetBuilder? homeBuilder,
}) {
  Widget app = GlassTheme(
    data: GlassThemeData(
      profile: profile,
      respectSystemAccessibility: true,
      accentColor: AppTheme.accentBlue,
    ),
    child: Consumer(
      builder: (_, ref, _) => MaterialApp(
        themeMode: themeMode,
        theme: AppTheme.lightTheme(),
        darkTheme: AppTheme.darkTheme(),
        navigatorObservers: [ref.watch(boxModalLockoutObserverProvider)],
        home: homeBuilder != null ? Builder(builder: homeBuilder) : child,
      ),
    ),
  );
  if (mediaSize != null) {
    app = MediaQuery(
      data: MediaQueryData(size: mediaSize),
      child: app,
    );
  }
  return ProviderScope(
    overrides: overrides,
    child: TranslationProvider(child: app),
  );
}

/// Wraps a widget under test in [UncontrolledProviderScope], [GlassTheme],
/// [TranslationProvider], and [MaterialApp] bound to an existing [container].
Widget wrapContainerGlass(
  ProviderContainer container,
  Widget child, {
  ThemeMode themeMode = ThemeMode.dark,
  GlassOpticalProfile profile = GlassOpticalProfile.regular,
}) => UncontrolledProviderScope(
  container: container,
  child: GlassTheme(
    data: GlassThemeData(
      profile: profile,
      respectSystemAccessibility: true,
      accentColor: AppTheme.accentBlue,
    ),
    child: TranslationProvider(
      child: MaterialApp(
        themeMode: themeMode,
        theme: AppTheme.lightTheme(),
        darkTheme: AppTheme.darkTheme(),
        home: child,
      ),
    ),
  ),
);

/// Pumps frames in [step] increments until [predicate] returns `true` or
/// [timeout] elapses, throwing [TimeoutException] instead of silently passing.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 5),
  Duration step = const Duration(milliseconds: 20),
  String? reason,
}) async {
  assert(step > Duration.zero, 'pumpUntil step must be positive.');
  var elapsed = Duration.zero;
  while (!predicate()) {
    if (elapsed >= timeout) {
      throw TimeoutException(
        reason ?? 'Condition not satisfied within $timeout.',
        timeout,
      );
    }
    await tester.pump(step);
    elapsed += step;
  }
}
