import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/models/vault_models.dart';
import '../../core/storage/tamalock_bundle_store.dart';
import '../../platform/box_label_store.dart';
import '../../platform/desktop_drop_service.dart';
import '../../platform/preferences_store.dart';
import '../../platform/share_target_service.dart';
import '../../platform/tamalock_platform_bridge.dart';
import '../../platform/vault_external_drag_exporter.dart';
import 'vault_items_service.dart';

part 'vault_providers.g.dart';

/// Evicts Flutter's global decoded bitmap and SVG caches so decrypted media
/// never lingers in RAM or GPU textures after a box locks.
void evictGlobalRenderCaches() {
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

@Riverpod(keepAlive: true)
TamalockPlatformBridge platformBridge(Ref ref) {
  final bridge = TamalockPlatformBridge();
  ref.onDispose(bridge.dispose);
  return bridge;
}

@Riverpod(keepAlive: true)
VaultEnvironmentClient vaultEnvironmentClient(Ref ref) =>
    ref.watch(platformBridgeProvider).environment;

@Riverpod(keepAlive: true)
BiometricKeystoreClient biometricKeystoreClient(Ref ref) =>
    ref.watch(platformBridgeProvider).biometrics;

@Riverpod(keepAlive: true)
MediaImportClient mediaImportClient(Ref ref) =>
    ref.watch(platformBridgeProvider).mediaImport;

@Riverpod(keepAlive: true)
SystemIntegrationClient systemIntegrationClient(Ref ref) =>
    ref.watch(platformBridgeProvider).system;

@Riverpod(keepAlive: true)
AppleMediaClient appleMediaClient(Ref ref) =>
    ref.watch(platformBridgeProvider).appleMedia;

@Riverpod(keepAlive: true)
NativeHostEventsClient nativeHostEventsClient(Ref ref) =>
    ref.watch(platformBridgeProvider).events;

@Riverpod(keepAlive: true)
PreferencesStore preferencesStore(Ref ref) => SharedPreferencesStore(
  systemClient: ref.watch(systemIntegrationClientProvider),
);

@Riverpod(keepAlive: true)
BoxLabelStore boxLabelStore(Ref ref) => SecureBoxLabelStore(
  systemClient: ref.watch(systemIntegrationClientProvider),
);

@Riverpod(keepAlive: true)
TamalockBundleStore? vaultStoreOverride(Ref ref) => null;

@Riverpod(keepAlive: true)
VaultCapabilities? initialCapabilitiesOverride(Ref ref) => null;

@Riverpod(keepAlive: true)
VoidCallback renderCacheEvictor(Ref ref) => evictGlobalRenderCaches;

@Riverpod(keepAlive: true)
bool bindNativeDropChannel(Ref ref) =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.android);

@Riverpod(keepAlive: true)
bool bindNativeShareTargetChannel(Ref ref) =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux);

@Riverpod(keepAlive: true)
VaultExternalDragExporter externalDragExporter(Ref ref) {
  final exporter = VaultExternalDragExporter(
    source: ref.watch(vaultItemsServiceProvider),
  );
  ref.onDispose(exporter.dispose);
  return exporter;
}

@Riverpod(keepAlive: true)
DesktopDropService desktopDropService(Ref ref) {
  final service = DesktopDropService(
    bindChannel: ref.watch(bindNativeDropChannelProvider),
  );
  final exporter = ref.watch(externalDragExporterProvider);
  service.setExternalDragHandlers(
    onBegin: ({required boxId, required itemIds}) {
      try {
        return exporter.registerSession(boxId: boxId, itemIds: itemIds);
      } catch (_) {
        return null;
      }
    },
    onFulfill: exporter.fulfillItem,
    onCommit: exporter.commitItem,
    onCancel: (dragId, {rollback = false, itemId, destinationPath}) =>
        exporter.cancelSession(
          dragId,
          rollback: rollback,
          itemId: itemId,
          destinationPath: destinationPath,
        ),
  );
  ref.onDispose(service.dispose);
  return service;
}

@Riverpod(keepAlive: true)
ShareTargetService shareTargetService(Ref ref) {
  final service = ShareTargetService(
    bindChannel: ref.watch(bindNativeShareTargetChannelProvider),
  );
  ref.onDispose(service.dispose);
  return service;
}
