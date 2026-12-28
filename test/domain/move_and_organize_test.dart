import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/domain/use_cases/move_and_organize_items_use_case.dart';

import '../fakes/mock_vault_repository.dart';

void main() {
  group('MoveAndOrganizeItemsUseCase', () {
    test('blocks folder cycles (self & descendant) and moves valid items', () async {
      final repo = MockVaultRepository(seeded: true);
      addTearDown(repo.dispose);
      await repo.initialize();
      final useCase = MoveAndOrganizeItemsUseCase(vaultRepository: repo);

      await expectLater(
        useCase.moveItems(
          boxId: 'box-manga',
          itemIds: ['folder-trips'],
          targetFolderId: 'folder-trips',
        ),
        throwsStateError,
      );
      await expectLater(
        useCase.moveItems(
          boxId: 'box-manga',
          itemIds: ['folder-trips'],
          targetFolderId: 'folder-kyoto',
        ),
        throwsStateError,
      );

      await useCase.moveItems(
        boxId: 'box-manga',
        itemIds: ['item-photo-1'],
        targetFolderId: 'folder-kyoto',
      );
      final inKyoto = await repo.listItems(
        boxId: 'box-manga',
        parentFolderId: 'folder-kyoto',
      );
      expect(inKyoto.any((i) => i.id == 'item-photo-1'), isTrue);
    });
  });
}
