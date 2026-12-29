import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../data/repositories/local_vault_repository.dart';
import '../../data/repositories/preferences_repository.dart';
import '../../platform/desktop_drop_service.dart';
import '../../platform/preferences_store.dart';
import '../../platform/share_target_service.dart';
import '../../platform/tamalock_platform_bridge.dart';
import '../../platform/vault_external_drag_exporter.dart';
import '../../domain/repositories/vault_repository.dart';
import '../../domain/use_cases/batch_import_use_case.dart';
import '../../domain/use_cases/cross_box_transfer_use_case.dart';
import '../../domain/use_cases/lock_vault_use_case.dart';
import '../../domain/use_cases/move_and_organize_items_use_case.dart';
import 'vault_audio_playback_controller.dart';

/// Root dependency injection composition container wiring stateless Data
/// Services -> Repositories -> Domain Use Cases cleanly for MVVM ViewModels.
class AppDependencies {
  AppDependencies({
    required this.vaultRepository,
    required this.preferencesRepository,
    this.platformBridge,
    DesktopDropService? desktopDropService,
    ShareTargetService? shareTargetService,
    VaultExternalDragExporter? externalDragExporter,
    BatchImportUseCase? batchImportUseCase,
    CrossBoxTransferUseCase? crossBoxTransferUseCase,
    LockVaultUseCase? lockVaultUseCase,
    MoveAndOrganizeItemsUseCase? moveAndOrganizeItemsUseCase,
    VaultAudioPlaybackController? audioPlaybackController,
  }) : desktopDropService =
           desktopDropService ?? DesktopDropService(bindChannel: false),
       shareTargetService =
           shareTargetService ?? ShareTargetService(bindChannel: false) {
    _dragAdapter = VaultRepositoryPlatformAdapter(vaultRepository);
    this.externalDragExporter =
        externalDragExporter ??
        VaultExternalDragExporter(source: _dragAdapter!);
    this.desktopDropService.setExternalDragHandlers(
      onBegin: ({required boxId, required itemIds}) {
        try {
          return this.externalDragExporter.registerSession(
            boxId: boxId,
            itemIds: itemIds,
          );
        } catch (_) {
          return null;
        }
      },
      onFulfill: this.externalDragExporter.fulfillItem,
      onCommit: this.externalDragExporter.commitItem,
      onCancel: (dragId, {rollback = false, itemId, destinationPath}) =>
          this.externalDragExporter.cancelSession(
            dragId,
            rollback: rollback,
            itemId: itemId,
            destinationPath: destinationPath,
          ),
    );
    this.batchImportUseCase =
        batchImportUseCase ??
        BatchImportUseCase(vaultRepository: vaultRepository);
    this.crossBoxTransferUseCase =
        crossBoxTransferUseCase ??
        CrossBoxTransferUseCase(vaultRepository: vaultRepository);
    this.audioPlaybackController =
        audioPlaybackController ??
        VaultAudioPlaybackController(
          vaultRepository: vaultRepository,
          preferencesRepository: preferencesRepository,
          platformBridge: platformBridge,
        );
    this.lockVaultUseCase =
        lockVaultUseCase ??
        LockVaultUseCase(
          vaultRepository: vaultRepository,
          batchImport: this.batchImportUseCase,
          crossBoxTransfer: this.crossBoxTransferUseCase,
          onAbortBoxExternalDrag: this.externalDragExporter.abortForBox,
          onAbortAllExternalDrag: this.externalDragExporter.abortAll,
          onEvictRenderCaches: evictGlobalRenderCaches,
          onStopBoxAudio: this.audioPlaybackController.stopForBox,
          onStopAllAudio: this.audioPlaybackController.stopAll,
        );
    this.moveAndOrganizeItemsUseCase =
        moveAndOrganizeItemsUseCase ??
        MoveAndOrganizeItemsUseCase(vaultRepository: vaultRepository);
    preferencesRepository.addListener(_onPreferencesChanged);
  }

  /// Evicts Flutter's global decoded bitmap and SVG caches so decrypted media
  /// never lingers in RAM or GPU textures after a box locks.
  static void evictGlobalRenderCaches() {
    try {
      final cache = PaintingBinding.instance.imageCache;
      cache.clear();
      cache.clearLiveImages();
    } catch (_) {
      // Pure Dart unit tests without a Flutter binding initialized.
    }
    try {
      svg.cache.clear();
    } catch (_) {
      // Pure Dart unit tests without a Flutter binding initialized.
    }
  }

  factory AppDependencies.production() {
    final bridge = TamalockPlatformBridge();
    final prefsRepo = PreferencesRepository(
      store: SharedPreferencesStore(systemClient: bridge.system),
    );
    final vaultRepo = LocalVaultRepository(
      platformBridge: bridge,
      onBoxLocked: evictGlobalRenderCaches,
    );
    final bindDrop =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux ||
            defaultTargetPlatform == TargetPlatform.android);
    final bindShareTarget =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux);
    return AppDependencies(
      vaultRepository: vaultRepo,
      preferencesRepository: prefsRepo,
      platformBridge: bridge,
      desktopDropService: DesktopDropService(bindChannel: bindDrop),
      shareTargetService: ShareTargetService(bindChannel: bindShareTarget),
    );
  }

  final VaultRepository vaultRepository;
  final PreferencesRepository preferencesRepository;
  final TamalockPlatformBridge? platformBridge;
  final DesktopDropService desktopDropService;
  final ShareTargetService shareTargetService;
  late final VaultExternalDragExporter externalDragExporter;
  VaultRepositoryPlatformAdapter? _dragAdapter;
  late final VaultAudioPlaybackController audioPlaybackController;
  late final BatchImportUseCase batchImportUseCase;
  late final CrossBoxTransferUseCase crossBoxTransferUseCase;
  late final LockVaultUseCase lockVaultUseCase;
  late final MoveAndOrganizeItemsUseCase moveAndOrganizeItemsUseCase;
  bool? _lastBlockScreenCapture;

  void _onPreferencesChanged() {
    final block = preferencesRepository.preferences.blockScreenCapture;
    if (_lastBlockScreenCapture != block) {
      _lastBlockScreenCapture = block;
      platformBridge?.setBlockScreenCapture(block);
    }
  }

  Future<void> initialize() async {
    await preferencesRepository.load();
    final prefs = preferencesRepository.preferences;
    if (_lastBlockScreenCapture != prefs.blockScreenCapture) {
      _lastBlockScreenCapture = prefs.blockScreenCapture;
      await platformBridge?.setBlockScreenCapture(prefs.blockScreenCapture);
    }
    await vaultRepository.initialize(
      initialSyncedFolderPath: prefs.syncedFolderPath,
    );
    await shareTargetService.drainPendingOnStartup();
  }

  void dispose() {
    preferencesRepository.removeListener(_onPreferencesChanged);
    shareTargetService.dispose();
    desktopDropService.dispose();
    externalDragExporter.dispose();
    _dragAdapter?.dispose();
    audioPlaybackController.dispose();
    crossBoxTransferUseCase.dispose();
    batchImportUseCase.dispose();
    vaultRepository.dispose();
    preferencesRepository.dispose();
  }
}
