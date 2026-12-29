import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/platform/generated/platform_apis.g.dart',
    swiftOut: [
      'ios/Runner/PlatformApis.g.swift',
      'macos/Runner/PlatformApis.g.swift',
    ],
    swiftOptions: SwiftOptions(
      errorClassName: 'TamalockPigeonError',
      fileSpecificClassNameComponent: 'PlatformApis',
    ),
    kotlinOut:
        'android/app/src/main/kotlin/com/aokazenozomi/tamalock/PlatformApis.g.kt',
    kotlinOptions: KotlinOptions(
      package: 'com.aokazenozomi.tamalock',
      errorClassName: 'TamalockPigeonError',
      fileSpecificClassNameComponent: 'PlatformApis',
    ),
    cppHeaderOut: 'windows/runner/platform_bridge/platform_apis.g.h',
    cppSourceOut: 'windows/runner/platform_bridge/platform_apis.g.cc',
    cppOptions: CppOptions(
      namespace: 'tamalock_pigeon',
      headerIncludePath: 'platform_apis.g.h',
    ),
    gobjectHeaderOut: 'linux/runner/platform_bridge/platform_apis.g.h',
    gobjectSourceOut: 'linux/runner/platform_bridge/platform_apis.g.cc',
    gobjectOptions: GObjectOptions(
      headerIncludePath: 'platform_apis.g.h',
      module: 'TamalockPigeon',
    ),
  ),
)
class HostVaultEnvironment {
  const HostVaultEnvironment({
    required this.biometryKind,
    required this.isICloudAvailable,
    required this.localBoxesPath,
    this.icloudBoxesPath,
    this.syncedBoxesPath,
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

  final String biometryKind;
  final bool isICloudAvailable;
  final String localBoxesPath;
  final String? icloudBoxesPath;
  final String? syncedBoxesPath;
  final String deviceId;
  final String? cloudSyncKind;
  final bool? supportsSyncedFolderConfig;
  final bool? supportsPhotoLibrary;
  final bool? supportsCamera;
  final bool? supportsDeletePhotoOriginals;
  final bool? supportsFoldPostures;
  final bool? supportsScreenCaptureBlock;
  final bool? supportsVisionOverlay;
  final bool? supportsNativePageLift;
}

class HostStagedImportFile {
  const HostStagedImportFile({
    required this.path,
    required this.name,
    required this.kind,
    required this.mimeType,
    this.assetId,
    this.width,
    this.height,
    this.durationSeconds,
    this.thumbnailBytes,
    this.deleteAfterImport = false,
  });

  final String path;
  final String name;
  final String kind;
  final String mimeType;
  final String? assetId;
  final int? width;
  final int? height;
  final double? durationSeconds;
  final Uint8List? thumbnailBytes;
  final bool deleteAfterImport;
}

class HostBoxDomain {
  const HostBoxDomain({required this.id, required this.name});

  final String id;
  final String name;
}

class HostDecryptedFile {
  const HostDecryptedFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

class HostSyncedPreferences {
  const HostSyncedPreferences({
    this.themeMode,
    this.blockScreenCapture,
    this.syncedFolderPath,
  });

  final String? themeMode;
  final bool? blockScreenCapture;
  final String? syncedFolderPath;
}

class HostNowPlayingMetadata {
  const HostNowPlayingMetadata({
    required this.title,
    this.artist,
    required this.durationSeconds,
    required this.positionSeconds,
    required this.isPlaying,
    this.playbackRate = 1.0,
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

@HostApi()
abstract class VaultEnvironmentApi {
  @async
  HostVaultEnvironment getEnvironment();
}

@HostApi()
abstract class BiometricKeystoreApi {
  @async
  Uint8List createSeed96(String account);

  @async
  Uint8List fetchSeed96(String account, String reason);

  @async
  void deleteSeed96(String account);
}

@HostApi()
abstract class MediaImportApi {
  @async
  List<HostStagedImportFile> pickPhotos(bool deleteOriginals);

  @async
  List<HostStagedImportFile> captureFromCamera();

  @async
  bool deletePhotoAssets(List<String> assetIds);

  @async
  List<HostStagedImportFile> pickFiles(bool allowMultiple);

  @async
  List<HostStagedImportFile> readClipboardForImport();

  @async
  String? pickBundle();

  @async
  String? pickSyncedFolder();

  @async
  bool exportBundle(
    String sourcePath,
    String suggestedName,
    String? authorizedSyncedRoot,
  );

  @async
  bool shareDecryptedFiles(List<HostDecryptedFile> files);

  @async
  bool shareStagedFiles(List<String> paths, String cleanupDirPath);
}

@HostApi()
abstract class SystemIntegrationApi {
  @async
  void syncDomains(List<HostBoxDomain> boxes);

  @async
  List<String>? listUnlockedSessionBoxIds();

  @async
  void syncSessionUnlock(
    String boxId,
    String boxName,
    Uint8List masterKeyBytes,
  );

  @async
  void syncSessionLock(String boxId, String boxName);

  @async
  void syncSessionLockAll(List<HostBoxDomain> boxes);

  @async
  Map<String, String> getBoxLabels();

  @async
  String? readLegacyBoxLabelsJson();

  @async
  void setBoxLabel(String boxId, String name);

  @async
  void deleteBoxLabel(String boxId);

  @async
  void syncHostPreferences(HostSyncedPreferences prefs);

  @async
  void setBlockScreenCapture(bool enabled);

  @async
  void updateNowPlaying(HostNowPlayingMetadata metadata);

  @async
  void clearNowPlaying();
}

@FlutterApi()
abstract class NativeHostEventsApi {
  void onRemoteCommand(String command, double? positionSeconds);

  void onPageContextMenuAction(int pageIndex, int actionIndex);

  void onVaultStateChanged();

  void onHingeFolded();

  void onOsSessionLocked();

  void onUnlockBoxRequested(String boxId);
}
