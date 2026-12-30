import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/platform/box_label_store.dart';

class _ControllableSecureStorage extends FlutterSecureStorage {
  _ControllableSecureStorage();

  final Map<String, String> values = {};
  Object? nextWriteError;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => values[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    final err = nextWriteError;
    if (err != null) {
      nextWriteError = null;
      throw err;
    }
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SecureBoxLabelStore write queue error handling', () {
    test('propagates non-PlatformException errors while keeping subsequent queued writes working', () async {
      final storage = _ControllableSecureStorage();
      final store = SecureBoxLabelStore(
        storage: storage,
        useLocalSecureStorage: true,
      );

      storage.nextWriteError = StateError('unexpected write error');
      final firstSet = store.setLabel('box-1', 'Alpha');
      final secondSet = store.setLabel('box-2', 'Beta');
      await expectLater(firstSet, throwsA(isA<StateError>()));
      await secondSet;

      final afterSet = await store.load();
      expect(afterSet.labelFor('box-1'), isNull);
      expect(afterSet.labelFor('box-2'), 'Beta');

      storage.nextWriteError = StateError('unexpected delete error');
      final firstDelete = store.deleteLabel('box-2');
      final secondDelete = store.deleteLabel('box-2');
      await expectLater(firstDelete, throwsA(isA<StateError>()));
      await secondDelete;

      final afterDelete = await store.load();
      expect(afterDelete.labelFor('box-2'), isNull);
    });

    test(
      'still swallows PlatformException on write and keeps queue working',
      () async {
        final storage = _ControllableSecureStorage();
        final store = SecureBoxLabelStore(
          storage: storage,
          useLocalSecureStorage: true,
        );

        storage.nextWriteError = PlatformException(
          code: 'keystore_unavailable',
          message: 'OS credential store temporarily locked',
        );
        await store.setLabel('box-1', 'Alpha');
        await store.setLabel('box-2', 'Beta');

        final loaded = await store.load();
        expect(loaded.labelFor('box-1'), isNull);
        expect(loaded.labelFor('box-2'), 'Beta');
      },
    );
  });
}
