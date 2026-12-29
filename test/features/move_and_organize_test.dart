import 'package:flutter_test/flutter_test.dart';

import '../fakes/test_vault_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('VaultItemsService.moveItems', () {
    test(
      'blocks folder cycles (self & descendant) and moves valid items',
      () async {
        final env = createTestVaultEnv(prefix: 'tamalock_move_org_');
        final seeded = await seedTestVault(env);
        final boxId = seeded.primaryBox.id;
        final trips = seeded.folder;
        final kyoto = await env.items.createFolder(
          boxId: boxId,
          name: 'Kyoto',
          parentFolderId: trips.id,
        );

        await expectLater(
          env.items.moveItems(
            boxId: boxId,
            itemIds: [trips.id],
            targetFolderId: trips.id,
          ),
          throwsStateError,
        );
        await expectLater(
          env.items.moveItems(
            boxId: boxId,
            itemIds: [trips.id],
            targetFolderId: kyoto.id,
          ),
          throwsStateError,
        );

        await env.items.moveItems(
          boxId: boxId,
          itemIds: [seeded.photo.id],
          targetFolderId: kyoto.id,
        );
        final inKyoto = await env.items.listItems(
          boxId: boxId,
          parentFolderId: kyoto.id,
        );
        expect(inKyoto.any((i) => i.id == seeded.photo.id), isTrue);
      },
    );
  });
}
