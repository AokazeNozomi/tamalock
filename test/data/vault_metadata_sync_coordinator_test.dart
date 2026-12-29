import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/data/repositories/vault_metadata_sync_coordinator.dart';
import 'package:tamalock/platform/tamalock_platform_bridge.dart';

import '../fakes/test_media_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('VaultMetadataSyncCoordinator regressions', () {
    test('stop(boxId) cancels watcher/snapshot regardless of UUID casing', () async {
      final ctx = await createFastTestStore(prefix: 'tamalock_sync_case_');
      final session = await ctx.store.createBox(
        name: 'Case Box',
        password: 'pw',
      );
      final coordinator = VaultMetadataSyncCoordinator(
        getStore: () => ctx.store,
        bridge: TamalockPlatformBridge(),
        getBoxes: () => const [],
        onExternalLock: (_) async {},
        onBoxesChanged: () async {},
      );
      addTearDown(coordinator.stopAll);

      coordinator.watch(session);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      coordinator.stop(session.boxId.toUpperCase());

      // Verify a subsequent watcher cycle with lowercase id starts cleanly and
      // does not retain a stale snapshot generation under mixed casing.
      coordinator.bumpMetadataRevision(session.boxId.toUpperCase());
      expect(coordinator.metadataRevision(session.boxId.toLowerCase()), 1);
      expect(coordinator.metadataRevision(session.boxId.toUpperCase()), 1);
      expect(coordinator.activeWatcherCountForTesting, 0);
    });
  });
}
