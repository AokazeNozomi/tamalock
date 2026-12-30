import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/chunked_cipher_v2.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/storage/export_filename_sanitizer.dart';
import 'package:tamalock/core/io/file_handles.dart';
import 'package:tamalock/core/storage/bundle_paths.dart';

void main() {
  group('NativeFileHandles file replacement & root checks', () {
    test('replaces existing files atomically and normalizes roots', () async {
      final tmpDir = await Directory.systemTemp.createTemp('tamalock_atomic_');
      addTearDown(() async {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });
      final target = File('${tmpDir.path}/manifest.tml');
      final staged = File('${tmpDir.path}/manifest.tml.tmp');
      await target.writeAsString('v1');
      await staged.writeAsString('v2');
      await NativeFileHandles.replaceAtomically(staged, target);
      expect(await target.readAsString(), 'v2');
      expect(await staged.exists(), isFalse);

      expect(
        ExportFilenameSanitizer.isPathInsideRoot(
          '/tmp/sync/box-1.tamalock',
          '/tmp/sync/',
        ),
        isTrue,
      );
      expect(
        ExportFilenameSanitizer.isPathInsideRoot(
          '/tmp/sync-other/box-1.tamalock',
          '/tmp/sync',
        ),
        isFalse,
      );
    });

    test('openExclusivePrivateFile writes directly to verified 0600 fd and rejects symlinks', () async {
      if (Platform.isWindows) {
        markTestSkipped('POSIX fd writer check requires non-Windows host.');
        return;
      }
      final tempDir = await Directory.systemTemp.createTemp('tamalock_fdw_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final path = '${tempDir.path}/direct.bin';
      final payload = Uint8List.fromList(
        List.generate(300 * 1024, (i) => i % 251),
      );
      final writer = await NativeFileHandles.openExclusivePrivateFile(path);
      try {
        await writer.writeFrom(payload);
        await writer.flush();
      } finally {
        await writer.close();
      }

      final f = File(path);
      expect(f.statSync().mode & 0x1FF, 0x180);

      await expectLater(
        NativeFileHandles.openExclusivePrivateFile(path),
        throwsA(isA<FileSystemException>()),
      );
      expect(f.readAsBytesSync(), equals(payload));

      final linkPath = '${tempDir.path}/link.bin';
      Link(linkPath).createSync(path);
      await expectLater(
        NativeFileHandles.openExclusivePrivateFile(linkPath),
        throwsA(isA<FileSystemException>()),
      );
    });

    test(
      'copyRegularFilePrivate preserves pre-existing destination on EEXIST',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'tamalock_eexist_',
        );
        addTearDown(() async {
          if (await tempDir.exists()) await tempDir.delete(recursive: true);
        });
        final src = File('${tempDir.path}/src.bin')
          ..writeAsStringSync('new-data');
        final dst = File('${tempDir.path}/dst.bin')
          ..writeAsStringSync('do-not-delete');

        await expectLater(
          NativeFileHandles.copyRegularFilePrivate(src, dst),
          throwsA(isA<FileSystemException>()),
        );
        expect(dst.existsSync(), isTrue);
        expect(dst.readAsStringSync(), 'do-not-delete');
      },
    );
  });

  group('NativeFileHandles.readBoundedRegularFile & non-regular refusal', () {
    test('rejects missing, symlink, directory, and oversized files', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'tamalock_bounded_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final goodFile = File('${tempDir.path}/ok.bin')
        ..writeAsBytesSync(Uint8List.fromList([1, 2, 3, 4]));
      final bigFile = File('${tempDir.path}/big.bin')
        ..writeAsBytesSync(Uint8List(10));
      final subDir = Directory('${tempDir.path}/dir')..createSync();
      final missing = File('${tempDir.path}/missing.bin');

      expect(
        await NativeFileHandles.readBoundedRegularFile(goodFile, maxBytes: 4),
        Uint8List.fromList([1, 2, 3, 4]),
      );
      await expectLater(
        NativeFileHandles.readBoundedRegularFile(bigFile, maxBytes: 4),
        throwsA(
          isA<BoundedFileReadException>().having(
            (e) => e.kind,
            'kind',
            BoundedReadErrorKind.tooLarge,
          ),
        ),
      );
      await expectLater(
        NativeFileHandles.readBoundedRegularFile(missing, maxBytes: 4),
        throwsA(
          isA<BoundedFileReadException>().having(
            (e) => e.kind,
            'kind',
            BoundedReadErrorKind.notFound,
          ),
        ),
      );
      await expectLater(
        NativeFileHandles.readBoundedRegularFile(
          File(subDir.path),
          maxBytes: 4,
        ),
        throwsA(
          isA<BoundedFileReadException>().having(
            (e) => e.kind,
            'kind',
            BoundedReadErrorKind.notRegularFile,
          ),
        ),
      );
      if (!Platform.isWindows) {
        final link = Link('${tempDir.path}/sym.bin')..createSync(goodFile.path);
        await expectLater(
          NativeFileHandles.readBoundedRegularFile(
            File(link.path),
            maxBytes: 4,
          ),
          throwsA(
            isA<BoundedFileReadException>().having(
              (e) => e.kind,
              'kind',
              BoundedReadErrorKind.notRegularFile,
            ),
          ),
        );
      }
    });

    test('round-trips multi-chunk files and rejects overflow', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'tamalock_chunk_rd_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final payload = Uint8List.fromList(
        List<int>.generate(320 * 1024, (i) => i & 0xFF),
      );
      final file = File('${tempDir.path}/large.bin')..writeAsBytesSync(payload);
      final read = await NativeFileHandles.readBoundedRegularFile(
        file,
        maxBytes: payload.length,
      );
      expect(read, payload);
      await expectLater(
        NativeFileHandles.readBoundedRegularFile(
          file,
          maxBytes: payload.length - 1,
        ),
        throwsA(
          isA<BoundedFileReadException>().having(
            (e) => e.kind,
            'kind',
            BoundedReadErrorKind.tooLarge,
          ),
        ),
      );
    });

    test(
      'rejects POSIX FIFO, symlink, and directory without blocking',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'tamalock_fd_ro_',
        );
        addTearDown(() async {
          if (await tempDir.exists()) await tempDir.delete(recursive: true);
        });
        final masterKey = Uint8List.fromList(List.generate(32, (i) => i + 3));
        const itemUuid = '44444444-4444-4444-8444-444444444444';

        final subDir = Directory('${tempDir.path}/dir')..createSync();
        await expectLater(
          ChunkedCipherV2.decryptFile(
            encryptedFile: File(subDir.path),
            masterKey: masterKey,
            expectedItemUuid: itemUuid,
          ),
          throwsA(
            isA<VaultCryptoException>().having(
              (e) => e.code,
              'code',
              'corrupted_container',
            ),
          ),
        );

        if (Platform.isWindows) {
          markTestSkipped(
            'POSIX FIFO/symlink checks require non-Windows host.',
          );
          return;
        }

        final realFile = File('${tempDir.path}/real.tmi')
          ..writeAsBytesSync(Uint8List(64));
        final symFile = Link('${tempDir.path}/sym.tmi')
          ..createSync(realFile.path);
        await expectLater(
          ChunkedCipherV2.decryptFile(
            encryptedFile: File(symFile.path),
            masterKey: masterKey,
            expectedItemUuid: itemUuid,
          ),
          throwsA(
            isA<VaultCryptoException>().having(
              (e) => e.code,
              'code',
              'corrupted_container',
            ),
          ),
        );

        final fifoPath = '${tempDir.path}/pipe.tmi';
        expect(Process.runSync('mkfifo', [fifoPath]).exitCode, 0);

        final sw = Stopwatch()..start();
        await expectLater(
          NativeFileHandles.readBoundedRegularFile(
            File(fifoPath),
            maxBytes: 1024,
          ),
          throwsA(
            isA<BoundedFileReadException>().having(
              (e) => e.kind,
              'kind',
              BoundedReadErrorKind.notRegularFile,
            ),
          ),
        );
        await expectLater(
          ChunkedCipherV2.decryptFile(
            encryptedFile: File(fifoPath),
            masterKey: masterKey,
            expectedItemUuid: itemUuid,
          ),
          throwsA(
            isA<VaultCryptoException>().having(
              (e) => e.code,
              'code',
              'corrupted_container',
            ),
          ),
        );
        sw.stop();
        expect(sw.elapsedMilliseconds, lessThan(500));
      },
    );

    test('BundlePaths.atomicWrite creates mode 0600 and copy helpers reject FIFOs cleanly', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_bp_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final target = File('${tempDir.path}/sub/secret.bin');
      await BundlePaths.atomicWrite(
        target,
        Uint8List.fromList(utf8.encode('ciphertext')),
      );
      expect(target.readAsStringSync(), 'ciphertext');
      if (!Platform.isWindows) {
        expect(target.statSync().mode & 0x1FF, 0x180);
      }

      final srcBundle = Directory('${tempDir.path}/src.tamalock');
      final paths = BundlePaths(localRootDir: tempDir);
      await paths.ensureBundleStructure(srcBundle);
      await BundlePaths.atomicWrite(
        File('${srcBundle.path}/manifest.tml'),
        Uint8List.fromList(utf8.encode('manifest')),
      );
      final goodItem = File('${srcBundle.path}/items/good.tmi');
      await BundlePaths.atomicWrite(
        goodItem,
        Uint8List.fromList(utf8.encode('blob')),
      );
      final dstBundle = Directory('${tempDir.path}/dst.tamalock');
      await BundlePaths.copyBundleWithoutSymlinks(srcBundle, dstBundle);
      final copiedItem = File('${dstBundle.path}/items/good.tmi');
      expect(copiedItem.readAsStringSync(), 'blob');
      if (!Platform.isWindows) {
        expect(copiedItem.statSync().mode & 0x1FF, 0x180);
      }

      if (Platform.isWindows) {
        markTestSkipped('POSIX FIFO copy check requires non-Windows host.');
        return;
      }

      final fifoItem = '${srcBundle.path}/items/pipe.tmi';
      expect(Process.runSync('mkfifo', [fifoItem]).exitCode, 0);
      final dstBundle2 = Directory('${tempDir.path}/dst2.tamalock');
      final sw = Stopwatch()..start();
      await expectLater(
        BundlePaths.copyBundleWithoutSymlinks(srcBundle, dstBundle2),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(500));
      expect(dstBundle2.existsSync(), isFalse);
    });
  });

  group('POSIX cross-architecture ABI tables', () {
    test('posixReadOnlyNoFollowFlagsForAbi matches exact OS ABI bitmasks without O_DIRECT', () {
      for (final abi in [
        Abi.macosArm64,
        Abi.macosX64,
        Abi.iosArm64,
        Abi.iosX64,
      ]) {
        expect(
          NativeFileHandles.posixReadOnlyNoFollowFlagsForAbi(abi),
          0x01000104,
          reason: 'Darwin ABI $abi',
        );
      }
      for (final abi in [
        Abi.linuxArm64,
        Abi.linuxArm,
        Abi.androidArm64,
        Abi.androidArm,
      ]) {
        final flags = NativeFileHandles.posixReadOnlyNoFollowFlagsForAbi(abi);
        expect(flags, 0x00088800, reason: 'ARM/ARM64 ABI $abi');
        expect(flags & 0x10000, 0, reason: 'Must not set O_DIRECT on $abi');
      }
      for (final abi in [Abi.linuxX64, Abi.androidX64, Abi.linuxRiscv64]) {
        expect(
          NativeFileHandles.posixReadOnlyNoFollowFlagsForAbi(abi),
          0x000A0800,
          reason: 'x86/x64/RISC-V ABI $abi',
        );
      }
    });

    test('posixErrnoSymbolForPlatform selects Darwin, Android Bionic, and glibc symbols', () {
      expect(
        NativeFileHandles.posixErrnoSymbolForPlatform(
          isApple: true,
          isAndroid: false,
        ),
        '__error',
      );
      expect(
        NativeFileHandles.posixErrnoSymbolForPlatform(
          isApple: false,
          isAndroid: true,
        ),
        '__errno',
      );
      expect(
        NativeFileHandles.posixErrnoSymbolForPlatform(
          isApple: false,
          isAndroid: false,
        ),
        '__errno_location',
      );
    });

    test('posixLseekSymbolForAbi uses lseek64 on 32-bit Android/Linux and lseek elsewhere', () {
      for (final abi in [
        Abi.androidArm,
        Abi.androidIA32,
        Abi.linuxArm,
        Abi.linuxIA32,
      ]) {
        expect(
          NativeFileHandles.posixLseekSymbolForAbi(abi),
          'lseek64',
          reason: '32-bit ABI $abi',
        );
      }
      for (final abi in [
        Abi.macosArm64,
        Abi.macosX64,
        Abi.iosArm64,
        Abi.androidArm64,
        Abi.androidX64,
        Abi.linuxArm64,
        Abi.linuxX64,
        Abi.linuxRiscv64,
      ]) {
        expect(
          NativeFileHandles.posixLseekSymbolForAbi(abi),
          'lseek',
          reason: '64-bit/Darwin ABI $abi',
        );
      }
    });
  });

  group('Export filename sanitization & deduplication', () {
    test('neutralizes ADS colons, illegal chars, reserved Windows names, and UTF-8 byte overflows', () {
      expect(
        ExportFilenameSanitizer.sanitizeExportFilename('report.txt:hidden'),
        'report.txt_hidden',
      );
      expect(
        ExportFilenameSanitizer.sanitizeExportFilename('a<b>c:d"e|f?g*.txt'),
        'a_b_c_d_e_f_g_.txt',
      );
      expect(ExportFilenameSanitizer.sanitizeExportFilename('CON'), '_CON');
      expect(
        ExportFilenameSanitizer.sanitizeExportFilename('nul.txt'),
        '_nul.txt',
      );
      expect(
        ExportFilenameSanitizer.sanitizeExportFilename('com1.log'),
        '_com1.log',
      );
      expect(
        ExportFilenameSanitizer.sanitizeExportFilename('LPT9.pdf'),
        '_LPT9.pdf',
      );
      expect(
        ExportFilenameSanitizer.sanitizeExportFilename('trail. . '),
        'trail',
      );

      final emojiName = '${List.filled(100, '🔐').join()}.png';
      final sanitized = ExportFilenameSanitizer.sanitizeExportFilename(
        emojiName,
        maxUtf8Bytes: 180,
      );
      expect(utf8.encode(sanitized).length, lessThanOrEqualTo(180));
      expect(sanitized.endsWith('.png'), isTrue);
      expect(utf8.decode(utf8.encode(sanitized)), sanitized);
    });

    test('neutralizes reserved DOS names exposed by truncation and leading spaces/dots', () {
      expect(
        ExportFilenameSanitizer.sanitizeExportFilename('CON${' ' * 180}a.txt'),
        '_CON.txt',
      );
      expect(
        ExportFilenameSanitizer.sanitizeExportFilename('NUL${' ' * 180}a'),
        '_NUL',
      );
      expect(
        ExportFilenameSanitizer.sanitizeExportFilename('...   CON.log'),
        '_CON.log',
      );
      final tight = ExportFilenameSanitizer.sanitizeExportFilename(
        'COM1${' ' * 10}x.txt',
        maxUtf8Bytes: 8,
      );
      expect(utf8.encode(tight).length, lessThanOrEqualTo(8));
      expect(tight.toUpperCase().startsWith('COM1.'), isFalse);
      expect(tight.toUpperCase() == 'COM1', isFalse);

      final conTrail = ExportFilenameSanitizer.sanitizeExportFilename(
        'CON.${' ' * 175}a',
        maxUtf8Bytes: 180,
      );
      expect(conTrail, '_CON');
      expect(utf8.encode(conTrail).length, lessThanOrEqualTo(180));
      final nulTrail = ExportFilenameSanitizer.sanitizeExportFilename(
        'NUL.${'.' * 175}x',
        maxUtf8Bytes: 180,
      );
      expect(nulTrail, '_NUL.x');
      expect(utf8.encode(nulTrail).length, lessThanOrEqualTo(180));
    });

    test('uniqueSanitizedExportFilename terminates within 180 UTF-8 bytes for colliding long names', () {
      final inputs = [
        'a' * 180,
        '漢' * 60,
        '${'a' * 176}.pdf',
        '${'a' * 172}.pdf',
      ];
      final sw = Stopwatch()..start();
      for (final raw in inputs) {
        final used = <String>{};
        final generated = <String>[];
        for (var i = 0; i < 20; i++) {
          final unique = ExportFilenameSanitizer.uniqueSanitizedExportFilename(
            raw,
            used,
            fallback: 'item',
            maxUtf8Bytes: 180,
          );
          expect(utf8.encode(unique).length, lessThanOrEqualTo(180));
          generated.add(unique.toLowerCase());
        }
        expect(generated.toSet().length, 20);
      }
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(100));
    });

    test('uniqueSanitizedExportFilename handles 2,000 colliding long names linearly', () {
      final usedNames = <String>{};
      final nextSuffixByStem = <String, int>{};
      final longName = '${'a' * 176}.pdf';
      final stopwatch = Stopwatch()..start();
      for (var i = 0; i < 2000; i++) {
        final candidate = ExportFilenameSanitizer.uniqueSanitizedExportFilename(
          longName,
          usedNames,
          maxUtf8Bytes: 180,
          nextSuffixByStem: nextSuffixByStem,
        );
        expect(utf8.encode(candidate).length, lessThanOrEqualTo(180));
        expect(candidate.endsWith('.pdf'), isTrue);
      }
      stopwatch.stop();
      expect(usedNames.length, 2000);
      expect(stopwatch.elapsedMilliseconds, lessThan(250));
    });

    test('uniqueSanitizedExportFilename prevents O(N^2) distinct truncated-bucket collisions', () {
      final longName = '${'a' * 176}.pdf';

      final used1 = <String>{};
      final next1 = <String, int>{};
      final sw1 = Stopwatch()..start();
      for (var i = 0; i < 1000; i++) {
        final name = ExportFilenameSanitizer.uniqueSanitizedExportFilename(
          longName,
          used1,
          maxUtf8Bytes: 180,
          nextSuffixByStem: next1,
        );
        expect(utf8.encode(name).length, lessThanOrEqualTo(180));
      }
      for (var i = 100; i < 1000; i++) {
        final name = ExportFilenameSanitizer.uniqueSanitizedExportFilename(
          '${'a' * 170} ($i).pdf',
          used1,
          maxUtf8Bytes: 180,
          nextSuffixByStem: next1,
        );
        expect(utf8.encode(name).length, lessThanOrEqualTo(180));
      }
      sw1.stop();
      expect(used1.length, 1900);
      expect(sw1.elapsedMilliseconds, lessThan(250));

      final used2 = <String>{};
      final next2 = <String, int>{};
      final sw2 = Stopwatch()..start();
      for (var i = 100; i < 1000; i++) {
        final name = ExportFilenameSanitizer.uniqueSanitizedExportFilename(
          '${'a' * 170} ($i).pdf',
          used2,
          maxUtf8Bytes: 180,
          nextSuffixByStem: next2,
        );
        expect(utf8.encode(name).length, lessThanOrEqualTo(180));
      }
      for (var i = 0; i < 900; i++) {
        final name = ExportFilenameSanitizer.uniqueSanitizedExportFilename(
          longName,
          used2,
          maxUtf8Bytes: 180,
          nextSuffixByStem: next2,
        );
        expect(utf8.encode(name).length, lessThanOrEqualTo(180));
      }
      sw2.stop();
      expect(used2.length, 1800);
      expect(sw2.elapsedMilliseconds, lessThan(250));
    });

    test('readBoundedRegularFile reports notFound for missing parent dir and notRegularFile for dangling symlink', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'tamalock_missing_sub_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final missingUnderMissingParent = File(
        '${tempDir.path}/subs/missing.tms',
      );
      await expectLater(
        NativeFileHandles.readBoundedRegularFile(
          missingUnderMissingParent,
          maxBytes: 1024,
        ),
        throwsA(
          isA<BoundedFileReadException>().having(
            (e) => e.kind,
            'kind',
            BoundedReadErrorKind.notFound,
          ),
        ),
      );

      final danglingLinkPath = '${tempDir.path}/dangling.tms';
      try {
        Link(danglingLinkPath).createSync('${tempDir.path}/does_not_exist');
      } on FileSystemException {
        if (Platform.isWindows) {
          return;
        }
        rethrow;
      }
      await expectLater(
        NativeFileHandles.readBoundedRegularFile(
          File(danglingLinkPath),
          maxBytes: 1024,
        ),
        throwsA(
          isA<BoundedFileReadException>().having(
            (e) => e.kind,
            'kind',
            BoundedReadErrorKind.notRegularFile,
          ),
        ),
      );
    });
  });
}
