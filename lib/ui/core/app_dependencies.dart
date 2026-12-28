import 'package:flutter/foundation.dart';

import '../../data/repositories/local_vault_repository.dart';
import '../../data/repositories/mock_vault_repository.dart';
import '../../data/repositories/preferences_repository.dart';
import '../../data/repositories/vault_repository.dart';
import '../../data/services/desktop_drop_service.dart';
import '../../data/services/tamalock_platform_bridge.dart';
import '../../data/services/preferences_service.dart';
import '../../data/services/share_target_service.dart';
import '../../data/services/vault_external_drag_exporter.dart';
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
    this.externalDragExporter =
        externalDragExporter ??
        VaultExternalDragExporter(vaultRepository: vaultRepository);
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
          externalDragExporter: this.externalDragExporter,
          onStopBoxAudio: this.audioPlaybackController.stopForBox,
          onStopAllAudio: this.audioPlaybackController.stopAll,
        );
    this.moveAndOrganizeItemsUseCase =
        moveAndOrganizeItemsUseCase ??
        MoveAndOrganizeItemsUseCase(vaultRepository: vaultRepository);
    preferencesRepository.addListener(_onPreferencesChanged);
  }

  factory AppDependencies.production() {
    final bridge = TamalockPlatformBridge();
    final prefsRepo = PreferencesRepository(
      service: AppleGroupPreferencesService(bridge),
    );
    final vaultRepo = LocalVaultRepository(
      platformBridge: bridge,
      onBoxLocked: LockVaultUseCase.evictGlobalRenderCaches,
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

  factory AppDependencies.mock({
    bool seeded = true,
    VaultRepository? vaultRepository,
    PreferencesRepository? preferencesRepository,
    DesktopDropService? desktopDropService,
  }) {
    return AppDependencies(
      vaultRepository: vaultRepository ?? MockVaultRepository(seeded: seeded),
      preferencesRepository:
          preferencesRepository ??
          PreferencesRepository(service: InMemoryPreferencesService()),
      desktopDropService: desktopDropService,
    );
  }

  final VaultRepository vaultRepository;
  final PreferencesRepository preferencesRepository;
  final TamalockPlatformBridge? platformBridge;
  final DesktopDropService desktopDropService;
  final ShareTargetService shareTargetService;
  late final VaultExternalDragExporter externalDragExporter;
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
    _lastBlockScreenCapture = prefs.blockScreenCapture;
    await platformBridge?.setBlockScreenCapture(prefs.blockScreenCapture);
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
    audioPlaybackController.dispose();
    crossBoxTransferUseCase.dispose();
    batchImportUseCase.dispose();
    vaultRepository.dispose();
    preferencesRepository.dispose();
  }
}
