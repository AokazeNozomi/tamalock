import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/io/file_handles.dart';
import 'package:tamalock/core/io/io_worker.dart';

void main() {
  group('IoWorker', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('tamalock_io_worker_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('reads bounded regular files and performs private copies on worker isolate', () async {
      final worker = IoWorker();
      addTearDown(worker.dispose);

      final payload = Uint8List.fromList(
        List<int>.generate(128 * 1024 + 37, (i) => (i * 31 + 17) & 0xFF),
      );
      final src = File('${tempDir.path}/src.bin');
      await src.writeAsBytes(payload, flush: true);

      final readBytes = await worker.readBoundedRegularFile(
        src.path,
        maxBytes: payload.length,
      );
      expect(worker.isRunning, isTrue);
      expect(readBytes, payload);

      final dst = File('${tempDir.path}/dst.bin');
      await worker.copyRegularFilePrivate(src.path, dst.path);
      expect(worker.isRunning, isTrue);
      expect(await dst.readAsBytes(), payload);
    });

    test(
      'handles concurrent read and copy requests on the shared worker',
      () async {
        final worker = IoWorker();
        addTearDown(worker.dispose);

        final files = <File>[];
        final payloads = <Uint8List>[];
        for (var i = 0; i < 6; i++) {
          final data = Uint8List.fromList(
            List<int>.generate(16 * 1024 + i * 13, (j) => (i * 53 + j) & 0xFF),
          );
          final file = File('${tempDir.path}/item_$i.bin');
          await file.writeAsBytes(data, flush: true);
          files.add(file);
          payloads.add(data);
        }

        final reads = Future.wait([
          for (var i = 0; i < files.length; i++)
            worker.readBoundedRegularFile(
              files[i].path,
              maxBytes: payloads[i].length,
            ),
        ]);
        final copies = Future.wait([
          for (var i = 0; i < files.length; i++)
            worker.copyRegularFilePrivate(
              files[i].path,
              '${tempDir.path}/copy_$i.bin',
            ),
        ]);

        final readResults = await reads;
        await copies;
        expect(worker.isRunning, isTrue);
        for (var i = 0; i < files.length; i++) {
          expect(readResults[i], payloads[i]);
          expect(
            await File('${tempDir.path}/copy_$i.bin').readAsBytes(),
            payloads[i],
          );
        }
      },
    );

    test(
      'marshals BoundedFileReadException for missing and oversized files',
      () async {
        final worker = IoWorker();
        addTearDown(worker.dispose);

        final missingPath = '${tempDir.path}/does_not_exist.bin';
        await expectLater(
          worker.readBoundedRegularFile(missingPath, maxBytes: 1024),
          throwsA(
            isA<BoundedFileReadException>().having(
              (e) => e.kind,
              'kind',
              BoundedReadErrorKind.notFound,
            ),
          ),
        );

        final bigFile = File('${tempDir.path}/big.bin');
        await bigFile.writeAsBytes(Uint8List(128), flush: true);
        await expectLater(
          worker.readBoundedRegularFile(bigFile.path, maxBytes: 64),
          throwsA(
            isA<BoundedFileReadException>().having(
              (e) => e.kind,
              'kind',
              BoundedReadErrorKind.tooLarge,
            ),
          ),
        );
      },
    );

    test('marshals FileSystemException with preserved path', () async {
      final worker = IoWorker();
      addTearDown(worker.dispose);

      final src = File('${tempDir.path}/src.bin');
      await src.writeAsBytes(Uint8List.fromList([1, 2, 3, 4]), flush: true);
      final existingDst = File('${tempDir.path}/existing.bin');
      await existingDst.writeAsBytes(Uint8List.fromList([9]), flush: true);

      await expectLater(
        worker.copyRegularFilePrivate(src.path, existingDst.path),
        throwsA(
          isA<FileSystemException>()
              .having((e) => e.path, 'path', existingDst.path)
              .having((e) => e.message, 'message', isNotEmpty),
        ),
      );
      expect(await existingDst.readAsBytes(), [9]);
    });

    test(
      'shuts down after idleTimeout and cleanly respawns on next request',
      () async {
        final worker = IoWorker(idleTimeout: const Duration(milliseconds: 80));
        addTearDown(worker.dispose);

        final data = Uint8List.fromList([10, 20, 30, 40]);
        final file = File('${tempDir.path}/idle.bin');
        await file.writeAsBytes(data, flush: true);

        expect(
          await worker.readBoundedRegularFile(file.path, maxBytes: 1024),
          data,
        );
        expect(worker.isRunning, isTrue);

        await Future<void>.delayed(const Duration(milliseconds: 180));
        expect(worker.isRunning, isFalse);

        expect(
          await worker.readBoundedRegularFile(file.path, maxBytes: 1024),
          data,
        );
        expect(worker.isRunning, isTrue);
      },
    );

    test(
      'dispose during in-flight spawn or request does not set _spawnFailed',
      () async {
        final worker = IoWorker();
        addTearDown(worker.dispose);

        final data = Uint8List.fromList([42, 43, 44, 45]);
        final file = File('${tempDir.path}/race.bin');
        await file.writeAsBytes(data, flush: true);

        final inflight = worker.readBoundedRegularFile(
          file.path,
          maxBytes: 1024,
        );
        final disposeFuture = worker.dispose();

        await expectLater(inflight, throwsA(isA<StateError>()));
        await disposeFuture;
        expect(worker.isRunning, isFalse);

        final afterDispose = await worker.readBoundedRegularFile(
          file.path,
          maxBytes: 1024,
        );
        expect(afterDispose, data);
        expect(worker.isRunning, isTrue);
      },
    );
  });
}
