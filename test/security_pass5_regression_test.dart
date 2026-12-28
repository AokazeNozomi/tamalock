import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/chunked_cipher_v2.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/storage/atomic_file_io.dart';
import 'package:tamalock/core/storage/bundle_paths.dart';
import 'package:tamalock/core/storage/vault_blob_repository.dart';
import 'package:tamalock/core/storage/vault_metadata_store.dart';
import 'package:tamalock/core/vault/vault_index.dart';
import 'fakes/mock_vault_repository.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/data/services/desktop_drop_service.dart';
import 'package:tamalock/data/services/vault_external_drag_exporter.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/data/services/encrypted_media_server.dart';
import 'package:tamalock/ui/core/app_dependencies.dart';
import 'package:tamalock/core/documents/offline_document_sanitizer.dart';
import 'package:tamalock/ui/features/file_viewer/view_models/file_viewer_view_model.dart';
import 'fakes/in_memory_preferences_service.dart';

class _RealHttpOverrides extends HttpOverrides {}

class _Pass5Repo extends MockVaultRepository {
  _Pass5Repo() : super(seeded: false);

  final Map<String?, List<VaultItem>> tree = {};
  final Map<String, Uint8List> bytesByItem = {};
  bool useTree = false;

  @override
  VaultItem? findItem(String boxId, String itemId) {
    if (useTree) {
      for (final items in tree.values) {
        for (final item in items) {
          if (item.id == itemId) return item;
        }
      }
      return null;
    }
    return super.findItem(boxId, itemId);
  }

  @override
  Future<List<VaultItem>> listItems({
    required String boxId,
    String? parentFolderId,
  }) async {
    if (useTree) return tree[parentFolderId] ?? const [];
    return super.listItems(boxId: boxId, parentFolderId: parentFolderId);
  }

  @override
  Future<int> readItemPlaintextSize({
    required String boxId,
    required String itemId,
  }) async => reportedSizeByItem[itemId] ?? await super.readItemPlaintextSize(boxId: boxId, itemId: itemId);

  @override
  Future<Uint8List> readItemBytes({
    required String boxId,
    required String itemId,
    int? maxPlaintextBytes,
  }) async {
    final actualSize = actualSizeByItem[itemId];
    if (actualSize != null &&
        maxPlaintextBytes != null &&
        actualSize > maxPlaintextBytes) {
      throw const VaultCryptoException(
        'size_limit_exceeded',
        'Item grew between size check and read.',
      );
    }
    final bytes = bytesByItem[itemId];
    if (bytes != null) return bytes;
    return super.readItemBytes(
      boxId: boxId,
      itemId: itemId,
      maxPlaintextBytes: maxPlaintextBytes,
    );
  }

  final Map<String, int> reportedSizeByItem = {};
  final Map<String, int> actualSizeByItem = {};

  @override
  Future<void> decryptItemToFile({
    required String boxId,
    required String itemId,
    required File destFile,
    bool Function()? isCancelled,
  }) async {
    if (isCancelled?.call() == true) {
      throw const VaultCryptoException(
        'operation_cancelled',
        'Cancelled before commit.',
      );
    }
    await destFile.parent.create(recursive: true);
    await destFile.writeAsBytes(
      bytesByItem[itemId] ?? utf8.encode('secret-$itemId'),
      flush: true,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Pass 5 Finding 1: Per-promise drag rollback across lock races', () {
    late Directory tempDir;
    late _Pass5Repo repo;
    late BoxSummary box;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('tamalock_p5_f1_');
      repo = _Pass5Repo();
      await repo.initialize();
      box = await repo.createBox(
        name: 'DragP5',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
    });

    tearDown(() async {
      repo.dispose();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('retains rollback metadata across lockBox and cancelSession(rollback: false)', () async {
      final root = VaultItem(
        id: 'folder-root',
        parentFolderId: null,
        kind: VaultItemKind.folder,
        name: 'Root',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final sub = VaultItem(
        id: 'folder-sub',
        parentFolderId: root.id,
        kind: VaultItemKind.folder,
        name: 'NewSub',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final file = VaultItem(
        id: 'item-secret',
        parentFolderId: sub.id,
        kind: VaultItemKind.file,
        name: 'secret.txt',
        mimeType: 'text/plain',
        sizeBytes: 6,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      repo
        ..useTree = true
        ..tree[null] = [root]
        ..tree[root.id] = [sub]
        ..tree[sub.id] = [file]
        ..bytesByItem[file.id] = Uint8List.fromList(utf8.encode('secret'));

      final preExistingDir = Directory('${tempDir.path}/existing')..createSync();
      final userFile = File('${preExistingDir.path}/user.txt')
        ..writeAsStringSync('keep-me');

      final exporter = VaultExternalDragExporter(vaultRepository: repo);
      addTearDown(exporter.dispose);
      final dragId = exporter.registerSession(boxId: box.id, itemIds: [root.id]);

      expect(
        await exporter.fulfillItem(
          dragId: dragId,
          itemId: root.id,
          destinationPath: preExistingDir.path,
        ),
        isTrue,
      );
      expect(exporter.uncommittedExportCount, 1);
      expect(File('${preExistingDir.path}/NewSub/secret.txt').existsSync(), isTrue);

      // Simulate real lock + revocation race before macOS fulfills its reply callback.
      await repo.lockBox(box.id);
      expect(exporter.activeSessionCount, 0);
      exporter.cancelSession(dragId);
      expect(exporter.uncommittedExportCount, 1);

      exporter.cancelSession(
        dragId,
        rollback: true,
        itemId: root.id,
        destinationPath: preExistingDir.path,
      );
      expect(exporter.uncommittedExportCount, 0);
      expect(File('${preExistingDir.path}/NewSub/secret.txt').existsSync(), isFalse);
      expect(Directory('${preExistingDir.path}/NewSub').existsSync(), isFalse);
      expect(preExistingDir.existsSync(), isTrue);
      expect(userFile.readAsStringSync(), 'keep-me');
    });

    test('multi-item drag rollback preserves already-committed sibling', () async {
      final item1 = VaultItem(
        id: 'item-1',
        parentFolderId: null,
        kind: VaultItemKind.file,
        name: 'one.txt',
        mimeType: 'text/plain',
        sizeBytes: 3,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final item2 = VaultItem(
        id: 'folder-2',
        parentFolderId: null,
        kind: VaultItemKind.folder,
        name: 'Two',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final nested = VaultItem(
        id: 'item-2-child',
        parentFolderId: item2.id,
        kind: VaultItemKind.file,
        name: 'two.txt',
        mimeType: 'text/plain',
        sizeBytes: 3,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      repo
        ..useTree = true
        ..tree[null] = [item1, item2]
        ..tree[item2.id] = [nested]
        ..bytesByItem[item1.id] = Uint8List.fromList(utf8.encode('one'))
        ..bytesByItem[nested.id] = Uint8List.fromList(utf8.encode('two'));

      final path1 = '${tempDir.path}/one.txt';
      final dir2 = Directory('${tempDir.path}/dir2')..createSync();
      final unrelated = File('${dir2.path}/unrelated.txt')
        ..writeAsStringSync('stay');

      final exporter = VaultExternalDragExporter(vaultRepository: repo);
      addTearDown(exporter.dispose);
      final dragId = exporter.registerSession(
        boxId: box.id,
        itemIds: [item1.id, item2.id],
      );

      expect(
        await exporter.fulfillItem(
          dragId: dragId,
          itemId: item1.id,
          destinationPath: path1,
        ),
        isTrue,
      );
      exporter.commitItem(
        dragId: dragId,
        itemId: item1.id,
        destinationPath: path1,
      );
      expect(exporter.uncommittedExportCount, 0);

      expect(
        await exporter.fulfillItem(
          dragId: dragId,
          itemId: item2.id,
          destinationPath: dir2.path,
        ),
        isTrue,
      );
      expect(exporter.uncommittedExportCount, 1);

      await repo.lockBox(box.id);
      exporter.cancelSession(
        dragId,
        rollback: true,
        itemId: item2.id,
        destinationPath: dir2.path,
      );

      expect(File(path1).readAsStringSync(), 'one');
      expect(File('${dir2.path}/two.txt').existsSync(), isFalse);
      expect(dir2.existsSync(), isTrue);
      expect(unrelated.readAsStringSync(), 'stay');
      expect(exporter.uncommittedExportCount, 0);
    });

    test('DesktopDropService and AppDependencies route commit and scoped rollback messages', () async {
      final localRepo = _Pass5Repo();
      await localRepo.initialize();
      final localBox = await localRepo.createBox(
        name: 'DragCh',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      const channel = MethodChannel('com.aokazenozomi.tamalock/desktop_drop');
      final dropService = DesktopDropService(channel: channel, bindChannel: true);
      final deps = AppDependencies(
        vaultRepository: localRepo,
        preferencesRepository: PreferencesRepository(
          service: InMemoryPreferencesService(),
        ),
        desktopDropService: dropService,
      );
      addTearDown(deps.dispose);

      Future<void> invokeFromNative(String method, Map<String, Object?> args) async {
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final encoded = const StandardMethodCodec().encodeMethodCall(
          MethodCall(method, args),
        );
        await messenger.handlePlatformMessage(channel.name, encoded, (_) {});
      }

      final item1 = VaultItem(
        id: 'ch-item-1',
        parentFolderId: null,
        kind: VaultItemKind.file,
        name: 'a.txt',
        mimeType: 'text/plain',
        sizeBytes: 1,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final item2 = VaultItem(
        id: 'ch-item-2',
        parentFolderId: null,
        kind: VaultItemKind.file,
        name: 'b.txt',
        mimeType: 'text/plain',
        sizeBytes: 1,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      localRepo
        ..useTree = true
        ..tree[null] = [item1, item2]
        ..bytesByItem[item1.id] = Uint8List.fromList(utf8.encode('a'))
        ..bytesByItem[item2.id] = Uint8List.fromList(utf8.encode('b'));

      final path1 = '${tempDir.path}/a.txt';
      final path2 = '${tempDir.path}/b.txt';
      final dragId = deps.externalDragExporter.registerSession(
        boxId: localBox.id,
        itemIds: [item1.id, item2.id],
      );

      await invokeFromNative('fulfillExternalDragItem', {
        'dragId': dragId,
        'itemId': item1.id,
        'destinationPath': path1,
      });
      await invokeFromNative('commitExternalDragItem', {
        'dragId': dragId,
        'itemId': item1.id,
        'destinationPath': path1,
      });
      await invokeFromNative('fulfillExternalDragItem', {
        'dragId': dragId,
        'itemId': item2.id,
        'destinationPath': path2,
      });
      expect(deps.externalDragExporter.uncommittedExportCount, 1);

      await localRepo.lockBox(localBox.id);
      await invokeFromNative('cancelExternalDragSession', {
        'dragId': dragId,
        'rollback': true,
        'itemId': item2.id,
        'destinationPath': path2,
      });

      expect(File(path1).readAsStringSync(), 'a');
      expect(File(path2).existsSync(), isFalse);
      expect(deps.externalDragExporter.uncommittedExportCount, 0);
    });
  });

  group('Pass 5 Finding 2: Offline HTML/SVG sanitizer hardening', () {
    test('blocks nested-tag splicing, @import splicing, and href attribute splicing', () {
      const htmlCases = [
        '<scr<script></script>ipt>alert(1)</scr<script></script>ipt>',
        '<<script></script>script>alert(1)</<script></script>script>',
        '</<script></script>script>',
        '<if<script></script>rame src="https://evil.test">x</if<script></script>rame>',
        '<li<script></script>nk rel="stylesheet" href="https://evil.test/a.css">',
        '<nos<script></script>cript>hidden</nos<script></script>cript>',
        '<href="https://evil.test"script>alert(1)</script>',
      ];
      for (final raw in htmlCases) {
        final out = sanitizeOfflineHtml(raw).toLowerCase();
        expect(out, isNot(contains('<script')), reason: 'raw: $raw -> $out');
        expect(out, isNot(contains('</script')), reason: 'raw: $raw -> $out');
        expect(out, isNot(contains('<iframe')), reason: 'raw: $raw -> $out');
        expect(out, isNot(contains('<link')), reason: 'raw: $raw -> $out');
        expect(out, isNot(contains('<noscript')), reason: 'raw: $raw -> $out');
      }

      final svgSplice = sanitizeOfflineSvg(
        '<svg><for<script></script>eignObject><div>x</div></for<script></script>eignObject></svg>',
      ).toLowerCase();
      expect(svgSplice, isNot(contains('<foreignobject')));
      expect(svgSplice, isNot(contains('</foreignobject')));

      final importSplice = sanitizeOfflineHtml(
        '<style>@im@import;port "https://evil.test/a.css";</style>',
      ).toLowerCase();
      expect(importSplice, isNot(contains('@import')));
      expect(importSplice, contains('@im/* */port'));
    });

    test('enforces offline allowlist against entity, CSS-escape, path, and SVG data URI bypasses', () {
      final svgOut = sanitizeOfflineSvg(
        '<svg>'
        '<image href="&#x68;ttps://evil.test/p.png"/>'
        '<image href="&#x66;ile:///etc/passwd"/>'
        '<image href="/etc/passwd"/>'
        '<image href="data:image/svg+xml;base64,PHN2Zz4="/>'
        '<rect style="fill:url(&#x68;ttps://evil.test/p.png)"/>'
        '<rect style="fill:url(\\68 ttps://evil.test/p.png)"/>'
        '<rect style="fill:url(/etc/passwd)"/>'
        '<rect style=\'fill:url("https://evil.test/a)b.png")\'/>'
        '</svg>',
      );
      expect(svgOut, isNot(contains('evil.test')));
      expect(svgOut, isNot(contains('/etc/passwd')));
      expect(svgOut, isNot(contains('data:image/svg+xml')));
      expect(svgOut, isNot(contains('&#x68;')));
      expect(svgOut, isNot(contains('&#x66;')));
      expect(svgOut, isNot(contains('\\68')));
      expect(svgOut, contains('fill:none'));

      final htmlOut = sanitizeOfflineHtml(
        '<div style="background:url(&#x68;ttps://evil.test/p.png)">a</div>'
        '<style>div{background:url(\\68 ttps://evil.test/p.png)}</style>'
        '<style>div{background:url(/etc/passwd)}</style>'
        '<style>div{background:url("https://evil.test/a)b.png")}</style>',
      );
      expect(htmlOut, isNot(contains('evil.test')));
      expect(htmlOut, isNot(contains('/etc/passwd')));
      expect(htmlOut, isNot(contains('&#x68;')));
      expect(htmlOut, isNot(contains('\\68')));
      expect(htmlOut, contains('background:none'));
    });

    test('preserves safe local refs, inline raster data URIs, comments, PIs, and runs in linear time', () {
      const safeSvg =
          '<?xml version="1.0"?>'
          '<!-- ok -->'
          '<svg viewBox="0 0 10 10">'
          '<use href="#grad1" xlink:href="#clip1"/>'
          '<rect fill="url(#grad1)"/>'
          '<image href="data:image/png;base64,iVBORw0KGgo="/>'
          '<rect style="fill:url(&quot;x&quot;)"/>'
          '<rect style=\'fill:url("data:image/webp;base64,UklGRg==")\'/>'
          '<text>a &lt; b and a < b</text>'
          '</svg>';
      final cleanSvg = sanitizeOfflineSvg(safeSvg);
      expect(cleanSvg, contains('<?xml version="1.0"?>'));
      expect(cleanSvg, contains('<!-- ok -->'));
      expect(cleanSvg, contains('href="#grad1"'));
      expect(cleanSvg, contains('xlink:href="#clip1"'));
      expect(cleanSvg, contains('fill="url(#grad1)"'));
      expect(cleanSvg, contains('href="data:image/png;base64,iVBORw0KGgo="'));
      expect(cleanSvg, contains('url("data:image/webp;base64,UklGRg==")'));
      expect(cleanSvg, contains('a < b'));
      // HTML-entity quoted url(&quot;x&quot;) must fail closed to none.
      expect(cleanSvg, contains('fill:none'));

      final sw = Stopwatch()..start();
      final unclosedScripts = List.filled(25000, '<script>').join();
      final unclosedUrls = List.filled(25000, 'url("https://evil.test/').join();
      final unclosedImports = List.filled(
        25000,
        '@import "https://evil.test/',
      ).join();
      final htmlPerf = sanitizeOfflineHtml(
        '$unclosedScripts$unclosedUrls$unclosedImports',
      );
      sw.stop();

      expect(sw.elapsedMilliseconds, lessThan(500));
      expect(htmlPerf.toLowerCase(), isNot(contains('<script')));
      expect(htmlPerf.toLowerCase(), isNot(contains('@import')));
      expect(htmlPerf.toLowerCase(), isNot(contains('https://evil.test')));
    });
  });

  group('Pass 6 security regressions', () {
    test('handles repeated comma-less data:image/png;a references in linear time', () {
      final cssPayload = List.filled(3000, 'url(data:image/png;a)').join();
      final hrefPayload = List.filled(3000, '<image href="data:image/png;a"/>').join();
      final sw = Stopwatch()..start();
      final htmlNoComma = sanitizeOfflineHtml(cssPayload);
      final htmlLateComma = sanitizeOfflineHtml('$cssPayload,');
      final svgNoComma = sanitizeOfflineSvg('$cssPayload$hrefPayload');
      final svgLateComma = sanitizeOfflineSvg('$cssPayload$hrefPayload,');
      sw.stop();

      expect(sw.elapsedMilliseconds, lessThan(500));
      expect(htmlNoComma, isNot(contains('data:image/png;a')));
      expect(htmlLateComma, isNot(contains('data:image/png;a')));
      expect(svgNoComma, isNot(contains('data:image/png;a')));
      expect(svgLateComma, isNot(contains('data:image/png;a')));
    });

    test('fails closed at maxUncommittedExports without evicting rollback metadata', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_p6_cap_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final repo = _Pass5Repo();
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'CapBox',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final totalItems = VaultExternalDragExporter.maxUncommittedExports + 1;
      final items = List.generate(
        totalItems,
        (i) => VaultItem(
          id: 'cap-item-$i',
          parentFolderId: null,
          kind: VaultItemKind.file,
          name: 'f$i.txt',
          mimeType: 'text/plain',
          sizeBytes: 1,
          createdAt: DateTime.utc(2026),
          hasThumbnail: false,
        ),
      );
      repo
        ..useTree = true
        ..tree[null] = items;

      final exporter = VaultExternalDragExporter(vaultRepository: repo);
      addTearDown(exporter.dispose);
      final dragId = exporter.registerSession(
        boxId: box.id,
        itemIds: items.map((e) => e.id).toList(),
      );

      for (var i = 0; i < VaultExternalDragExporter.maxUncommittedExports; i++) {
        final ok = await exporter.fulfillItem(
          dragId: dragId,
          itemId: items[i].id,
          destinationPath: '${tempDir.path}/f$i.txt',
        );
        expect(ok, isTrue);
      }
      expect(
        exporter.uncommittedExportCount,
        VaultExternalDragExporter.maxUncommittedExports,
      );

      final overflowIdx = VaultExternalDragExporter.maxUncommittedExports;
      final overflowPath = '${tempDir.path}/f$overflowIdx.txt';
      expect(
        await exporter.fulfillItem(
          dragId: dragId,
          itemId: items[overflowIdx].id,
          destinationPath: overflowPath,
        ),
        isFalse,
      );
      expect(File(overflowPath).existsSync(), isFalse);

      // Committing one completed item frees a slot for the next fulfillment.
      final lastFilled = VaultExternalDragExporter.maxUncommittedExports - 1;
      exporter.commitItem(
        dragId: dragId,
        itemId: items[lastFilled].id,
        destinationPath: '${tempDir.path}/f$lastFilled.txt',
      );
      expect(
        await exporter.fulfillItem(
          dragId: dragId,
          itemId: items[overflowIdx].id,
          destinationPath: overflowPath,
        ),
        isTrue,
      );

      // Locking and rolling back item #0 must still find and delete it.
      await repo.lockBox(box.id);
      exporter.cancelSession(
        dragId,
        rollback: true,
        itemId: items.first.id,
        destinationPath: '${tempDir.path}/f0.txt',
      );
      expect(File('${tempDir.path}/f0.txt').existsSync(), isFalse);
      expect(File('${tempDir.path}/f$lastFilled.txt').existsSync(), isTrue);
    });

    test('strips XML namespace-aliased *:href attributes while preserving local fragments', () {
      const raw =
          '<svg xmlns:x="http://www.w3.org/1999/xlink">'
          '<image x:href="https://evil.test/p.png"/>'
          '<image custom.ns:href="file:///etc/passwd"/>'
          '<image href:href="https://evil.test/p.png"/>'
          '<image xhref:href="https://evil.test/p.png"/>'
          '<image custom.href:href="file:///etc/passwd"/>'
          '<image data-href:href="https://evil.test/p.png"/>'
          '<use x:href="#local-id"/>'
          '<use href:href="#local-id"/>'
          '<use href="#ok"href:href="https://evil.test/p.png"/>'
          '</svg>';
      final out = sanitizeOfflineSvg(raw);
      expect(out, isNot(contains('evil.test')));
      expect(out, isNot(contains('x:href="https')));
      expect(out, isNot(contains('/etc/passwd')));
      expect(out, isNot(contains('custom.ns:href')));
      expect(out, isNot(contains('href:href="https')));
      expect(out, isNot(contains('xhref:href')));
      expect(out, isNot(contains('custom.href:href')));
      expect(out, isNot(contains('data-href:href')));
      expect(out, contains('x:href="#local-id"'));
      expect(out, contains('href:href="#local-id"'));
      expect(out, contains('href="#ok"'));
    });

    test('strips @import rules inside SVG style blocks and prevents @import splicing', () {
      const raw =
          '<svg><style>'
          '@import "https://evil.test/x.css"; '
          "@import 'https://evil.test/y.css'; "
          '@im@import;port "https://evil.test/z.css";'
          '</style></svg>';
      final out = sanitizeOfflineSvg(raw).toLowerCase();
      expect(out, isNot(contains('@import')));
      expect(out, isNot(contains('x.css')));
      expect(out, isNot(contains('y.css')));
      expect(out, contains('@im/* */port'));
    });
  });

  group('Pass 8 security regressions', () {
    test('AtomicFileIo.readBoundedRegularFile rejects missing, symlink, directory, and oversized files', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_p8_read_');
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
        await AtomicFileIo.readBoundedRegularFile(goodFile, maxBytes: 4),
        Uint8List.fromList([1, 2, 3, 4]),
      );
      await expectLater(
        AtomicFileIo.readBoundedRegularFile(bigFile, maxBytes: 4),
        throwsA(
          isA<BoundedFileReadException>().having(
            (e) => e.kind,
            'kind',
            BoundedReadErrorKind.tooLarge,
          ),
        ),
      );
      await expectLater(
        AtomicFileIo.readBoundedRegularFile(missing, maxBytes: 4),
        throwsA(
          isA<BoundedFileReadException>().having(
            (e) => e.kind,
            'kind',
            BoundedReadErrorKind.notFound,
          ),
        ),
      );
      await expectLater(
        AtomicFileIo.readBoundedRegularFile(File(subDir.path), maxBytes: 4),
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
          AtomicFileIo.readBoundedRegularFile(File(link.path), maxBytes: 4),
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

    test('VaultBlobRepository enforces bounded non-symlink reads for trickplay, thumbnail, and subtitle', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_p8_blob_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final paths = BundlePaths(localRootDir: tempDir);
      final bundleDir = Directory('${tempDir.path}/box.tamalock');
      await paths.ensureBundleStructure(bundleDir);
      final blobs = VaultBlobRepository(paths);
      final cache = RamThumbnailLruCache();
      final masterKey = Uint8List.fromList(List.generate(32, (i) => i + 1));
      const itemId = '11111111-1111-4111-8111-111111111111';
      const subId = '22222222-2222-4222-8222-222222222222';

      // Sparse-ish oversized files (> 8 MiB + 64 / > 10 MiB + 64) rejected before reading.
      final bigTrick = paths.trickplayFile(bundleDir, itemId);
      final rafT = await bigTrick.open(mode: FileMode.write);
      await rafT.truncate(VaultBlobRepository.maxTrickplayBytes + 65);
      await rafT.close();
      await expectLater(
        blobs.readTrickplay(
          bundleDir: bundleDir,
          masterKey: masterKey,
          cache: cache,
          itemId: itemId,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );

      final bigThumb = paths.thumbFile(bundleDir, itemId);
      final rafTh = await bigThumb.open(mode: FileMode.write);
      await rafTh.truncate(8 * 1024 * 1024 + 65);
      await rafTh.close();
      await expectLater(
        blobs.readThumbnail(
          bundleDir: bundleDir,
          masterKey: masterKey,
          cache: cache,
          itemId: itemId,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );

      final bigSub = paths.subFile(bundleDir, subId);
      final rafS = await bigSub.open(mode: FileMode.write);
      await rafS.truncate(10 * 1024 * 1024 + 65);
      await rafS.close();
      await expectLater(
        blobs.readSubtitle(
          bundleDir: bundleDir,
          masterKey: masterKey,
          subId: subId,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );

      if (!Platform.isWindows) {
        final victim = File('${tempDir.path}/victim.dat')..writeAsBytesSync([1, 2, 3]);
        await bigTrick.delete();
        await bigThumb.delete();
        await bigSub.delete();
        Link(bigTrick.path).createSync(victim.path);
        Link(bigThumb.path).createSync(victim.path);
        Link(bigSub.path).createSync(victim.path);

        expect(
          await blobs.readTrickplay(
            bundleDir: bundleDir,
            masterKey: masterKey,
            cache: cache,
            itemId: itemId,
          ),
          isNull,
        );
        expect(
          await blobs.readThumbnail(
            bundleDir: bundleDir,
            masterKey: masterKey,
            cache: cache,
            itemId: itemId,
          ),
          isNull,
        );
        await expectLater(
          blobs.readSubtitle(
            bundleDir: bundleDir,
            masterKey: masterKey,
            subId: subId,
          ),
          throwsA(
            isA<VaultCryptoException>().having(
              (e) => e.code,
              'code',
              'corrupted_container',
            ),
          ),
        );
      }
    });

    test('ChunkedCipherV2.decryptFile and FileViewerViewModel enforce maxPlaintextBytes single-handle cap', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_p8_tmi_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final masterKey = Uint8List.fromList(List.generate(32, (i) => i + 7));
      const itemUuid = '33333333-3333-4333-8333-333333333333';
      final tmiFile = File('${tempDir.path}/$itemUuid.tmi');
      final encrypted = await ChunkedCipherV2.encryptBytes(
        plaintext: Uint8List(512),
        masterKey: masterKey,
        itemUuid: itemUuid,
      );
      await tmiFile.writeAsBytes(encrypted, flush: true);

      await expectLater(
        ChunkedCipherV2.decryptFile(
          encryptedFile: tmiFile,
          masterKey: masterKey,
          expectedItemUuid: itemUuid,
          maxPlaintextBytes: 128,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'size_limit_exceeded',
          ),
        ),
      );
      expect(
        (await ChunkedCipherV2.decryptFile(
          encryptedFile: tmiFile,
          masterKey: masterKey,
          expectedItemUuid: itemUuid,
          maxPlaintextBytes: 512,
        )).length,
        512,
      );

      // TOCTOU simulation: size check reports 100 bytes, open read enforces maxPreviewBytes.
      final repo = _Pass5Repo();
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'PreviewCap',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final doc = VaultItem(
        id: 'toctou-doc',
        parentFolderId: null,
        kind: VaultItemKind.file,
        name: 'big.md',
        mimeType: 'text/markdown',
        sizeBytes: 100,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      repo
        ..reportedSizeByItem[doc.id] = 100
        ..actualSizeByItem[doc.id] = FileViewerViewModel.maxPreviewBytes + 1;

      final vm = FileViewerViewModel(
        vaultRepository: repo,
        boxId: box.id,
        item: doc,
      );
      addTearDown(vm.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(vm.state.isLoading, isFalse);
      expect(vm.state.exceedsPreviewLimit, isTrue);
      expect(vm.state.mode, FileViewerMode.binaryFallback);
      expect(vm.state.errorMessage, isNull);
    });
  });

  group('Pass 9 security regressions', () {
    test('POSIX FIFO, symlink, and directory are rejected without blocking via single-fd openRegularFileReadOnly', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_p9_fd_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final masterKey = Uint8List.fromList(List.generate(32, (i) => i + 3));
      const itemUuid = '44444444-4444-4444-8444-444444444444';

      // Directory refused cleanly.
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

      if (!Platform.isWindows) {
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
        final mkfifo = Process.runSync('mkfifo', [fifoPath]);
        expect(mkfifo.exitCode, 0);

        final sw = Stopwatch()..start();
        await expectLater(
          AtomicFileIo.readBoundedRegularFile(File(fifoPath), maxBytes: 1024),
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
      }
    });

    test('VaultMetadataStore.loadAllLogs fails closed on tampered local .tmm and lone tampered peer .tmm', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_p9_tmm_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final paths = BundlePaths(localRootDir: tempDir);
      final bundleDir = Directory('${tempDir.path}/box.tamalock');
      await paths.ensureBundleStructure(bundleDir);
      final masterKey = Uint8List.fromList(List.generate(32, (i) => i + 9));
      const boxId = '55555555-5555-4555-8555-555555555555';
      const localDev = 'device-local-p9';
      const peerDev = 'device-peer-p9';
      final store = VaultMetadataStore(paths: paths, deviceId: localDev);

      // 1. Tampered local .tmm as oversized file fails closed.
      await store.writeInitialLog(
        bundleDir: bundleDir,
        boxId: boxId,
        masterKey: masterKey,
      );
      final loaded = await store.loadAllLogs(
        bundleDir: bundleDir,
        boxId: boxId,
        masterKey: masterKey,
      );
      expect(loaded.length, 1);

      final localFile = paths.metaLogFile(bundleDir, localDev);
      final raf = await localFile.open(mode: FileMode.write);
      await raf.truncate(VaultMetadataStore.maxMetadataLogBytes + 1);
      await raf.close();
      await expectLater(
        store.loadAllLogs(
          bundleDir: bundleDir,
          boxId: boxId,
          masterKey: masterKey,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );

      if (!Platform.isWindows) {
        // 2. Tampered local .tmm as symlink fails closed.
        final victim = File('${tempDir.path}/victim.tmm')
          ..writeAsBytesSync(Uint8List(8));
        await localFile.delete();
        Link(localFile.path).createSync(victim.path);
        await expectLater(
          store.loadAllLogs(
            bundleDir: bundleDir,
            boxId: boxId,
            masterKey: masterKey,
          ),
          throwsA(
            isA<VaultCryptoException>().having(
              (e) => e.code,
              'code',
              'corrupted_container',
            ),
          ),
        );

        // 3. Lone tampered peer .tmm fails closed, while valid local log survives a bad peer.
        await Link(localFile.path).delete();
        final peerFile = paths.metaLogFile(bundleDir, peerDev);
        Link(peerFile.path).createSync(victim.path);
        await expectLater(
          store.loadAllLogs(
            bundleDir: bundleDir,
            boxId: boxId,
            masterKey: masterKey,
          ),
          throwsA(
            isA<VaultCryptoException>().having(
              (e) => e.code,
              'code',
              'corrupted_container',
            ),
          ),
        );

        await store.writeInitialLog(
          bundleDir: bundleDir,
          boxId: boxId,
          masterKey: masterKey,
        );
        final withBadPeer = await store.loadAllLogs(
          bundleDir: bundleDir,
          boxId: boxId,
          masterKey: masterKey,
        );
        expect(withBadPeer.length, 1);
        expect(withBadPeer.single.deviceId, localDev);
      }
    });

    test('EncryptedMediaLoopbackServer._serveSubtitle enforces maxPlaintextBytes and zeroizes buffer', () async {
      final repo = _Pass5Repo();
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'MediaSub',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final video = VaultItem(
        id: 'vid-p9',
        parentFolderId: null,
        kind: VaultItemKind.video,
        name: 'clip.mp4',
        mimeType: 'video/mp4',
        sizeBytes: 64,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final sub = VaultItem(
        id: 'sub-p9',
        parentFolderId: null,
        kind: VaultItemKind.file,
        name: 'track.srt',
        mimeType: 'application/x-subrip',
        sizeBytes: 32,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );

      final server = await EncryptedMediaLoopbackServer.start(
        vaultRepository: repo,
        boxId: box.id,
        videoItem: video,
      );
      addTearDown(server.close);
      final subUrl = server.subtitleUri(sub);

      // 1. Valid subtitle served and zeroized immediately after response closes.
      final subBuf = Uint8List.fromList(utf8.encode('1\n00:00:00,000 --> 00:00:01,000\nHi\n'));
      repo
        ..reportedSizeByItem[sub.id] = subBuf.length
        ..bytesByItem[sub.id] = subBuf;

      await HttpOverrides.runWithHttpOverrides(() async {
        final client = HttpClient();
        try {
          final okReq = await client.getUrl(subUrl);
          final okRes = await okReq.close();
          final body = await utf8.decodeStream(okRes);
          expect(okRes.statusCode, HttpStatus.ok);
          expect(body, contains('Hi'));
          expect(subBuf.every((b) => b == 0), isTrue);

          // 2. TOCTOU oversized subtitle returns 413 Request Entity Too Large.
          repo
            ..reportedSizeByItem[sub.id] = 32
            ..actualSizeByItem[sub.id] = 10 * 1024 * 1024 + 1;
          final bigReq = await client.getUrl(subUrl);
          final bigRes = await bigReq.close();
          await bigRes.drain<void>();
          expect(bigRes.statusCode, HttpStatus.requestEntityTooLarge);
        } finally {
          client.close(force: true);
        }
      }, _RealHttpOverrides());
    });
  });

  group('Pass 10 security regressions', () {
    test('posixReadOnlyNoFollowFlagsForAbi matches exact OS ABI bitmasks without O_DIRECT', () {
      for (final abi in [
        Abi.macosArm64,
        Abi.macosX64,
        Abi.iosArm64,
        Abi.iosX64,
      ]) {
        expect(
          AtomicFileIo.posixReadOnlyNoFollowFlagsForAbi(abi),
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
        final flags = AtomicFileIo.posixReadOnlyNoFollowFlagsForAbi(abi);
        expect(flags, 0x00088800, reason: 'ARM/ARM64 ABI $abi');
        expect(flags & 0x10000, 0, reason: 'Must not set O_DIRECT on $abi');
      }
      for (final abi in [
        Abi.linuxX64,
        Abi.androidX64,
        Abi.linuxRiscv64,
      ]) {
        expect(
          AtomicFileIo.posixReadOnlyNoFollowFlagsForAbi(abi),
          0x000A0800,
          reason: 'x86/x64/RISC-V ABI $abi',
        );
      }
    });

    test('sibling ChunkedCipherV2 readHeaderFromFile and readRangeFromFile reject POSIX FIFO immediately', () async {
      if (Platform.isWindows) return;
      final tempDir = await Directory.systemTemp.createTemp('tamalock_p10_fifo_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final fifoPath = '${tempDir.path}/pipe.tmi';
      expect(Process.runSync('mkfifo', [fifoPath]).exitCode, 0);
      final masterKey = Uint8List.fromList(List.generate(32, (i) => i + 5));
      const itemUuid = '66666666-6666-4666-8666-666666666666';

      final sw = Stopwatch()..start();
      await expectLater(
        ChunkedCipherV2.readHeaderFromFile(
          File(fifoPath),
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
      await expectLater(
        ChunkedCipherV2.readRangeFromFile(
          encryptedFile: File(fifoPath),
          masterKey: masterKey,
          offset: 0,
          length: 16,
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
    });

    test('VaultMetadataStore.loadAllLogs fails closed on symlinked meta/ and 0-byte truncated .tmm logs', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_p10_tmm_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final paths = BundlePaths(localRootDir: tempDir);
      final bundleDir = Directory('${tempDir.path}/box.tamalock');
      await paths.ensureBundleStructure(bundleDir);
      final masterKey = Uint8List.fromList(List.generate(32, (i) => i + 11));
      const boxId = '77777777-7777-4777-8777-777777777777';
      const localDev = 'device-local-p10';
      const peerDev = 'device-peer-p10';
      final store = VaultMetadataStore(paths: paths, deviceId: localDev);

      // 1. 0-byte truncated local .tmm fails closed.
      final localFile = paths.metaLogFile(bundleDir, localDev)
        ..writeAsBytesSync(Uint8List(0));
      await expectLater(
        store.loadAllLogs(
          bundleDir: bundleDir,
          boxId: boxId,
          masterKey: masterKey,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );

      // 2. Lone 0-byte truncated peer .tmm fails closed; valid local log still loads alongside it.
      await localFile.delete();
      paths.metaLogFile(bundleDir, peerDev).writeAsBytesSync(Uint8List(0));
      await expectLater(
        store.loadAllLogs(
          bundleDir: bundleDir,
          boxId: boxId,
          masterKey: masterKey,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );

      await store.writeInitialLog(
        bundleDir: bundleDir,
        boxId: boxId,
        masterKey: masterKey,
      );
      final withBadPeer = await store.loadAllLogs(
        bundleDir: bundleDir,
        boxId: boxId,
        masterKey: masterKey,
      );
      expect(withBadPeer.length, 1);
      expect(withBadPeer.single.deviceId, localDev);

      if (!Platform.isWindows) {
        // 3. Symlinked meta/ directory fails closed.
        final fakeMeta = Directory('${tempDir.path}/fake_meta')..createSync();
        final mDir = paths.metaDir(bundleDir);
        await mDir.delete(recursive: true);
        Link(mDir.path).createSync(fakeMeta.path);
        await expectLater(
          store.loadAllLogs(
            bundleDir: bundleDir,
            boxId: boxId,
            masterKey: masterKey,
          ),
          throwsA(
            isA<VaultCryptoException>().having(
              (e) => e.code,
              'code',
              'corrupted_container',
            ),
          ),
        );
      }
    });
  });

  group('Pass 11 security regressions', () {
    test('posixErrnoSymbolForPlatform selects Darwin, Android Bionic, and glibc symbols', () {
      expect(
        AtomicFileIo.posixErrnoSymbolForPlatform(isApple: true, isAndroid: false),
        '__error',
      );
      expect(
        AtomicFileIo.posixErrnoSymbolForPlatform(isApple: false, isAndroid: true),
        '__errno',
      );
      expect(
        AtomicFileIo.posixErrnoSymbolForPlatform(isApple: false, isAndroid: false),
        '__errno_location',
      );
    });

    test('ChunkedCipherV2.encryptFile rejects symlink and POSIX FIFO without blocking and encrypts regular file', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_p11_enc_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final masterKey = Uint8List.fromList(List.generate(32, (i) => i + 17));
      const itemUuid = '88888888-8888-4888-8888-888888888888';

      final plainFile = File('${tempDir.path}/input.bin')
        ..writeAsBytesSync(Uint8List.fromList(utf8.encode('hello-tamalock')));
      final goodDest = File('${tempDir.path}/good.tmi');
      final header = await ChunkedCipherV2.encryptFile(
        sourceFile: plainFile,
        destFile: goodDest,
        masterKey: masterKey,
        itemUuid: itemUuid,
      );
      expect(header.plaintextSize, 14);
      expect(
        utf8.decode(
          await ChunkedCipherV2.decryptFile(
            encryptedFile: goodDest,
            masterKey: masterKey,
            expectedItemUuid: itemUuid,
          ),
        ),
        'hello-tamalock',
      );

      if (!Platform.isWindows) {
        final symSrc = Link('${tempDir.path}/sym.bin')
          ..createSync(plainFile.path);
        final symDest = File('${tempDir.path}/sym.tmi');
        await expectLater(
          ChunkedCipherV2.encryptFile(
            sourceFile: File(symSrc.path),
            destFile: symDest,
            masterKey: masterKey,
            itemUuid: itemUuid,
          ),
          throwsA(
            isA<VaultCryptoException>().having(
              (e) => e.code,
              'code',
              'corrupted_container',
            ),
          ),
        );
        expect(symDest.existsSync(), isFalse);

        final fifoPath = '${tempDir.path}/pipe.bin';
        expect(Process.runSync('mkfifo', [fifoPath]).exitCode, 0);
        final fifoDest = File('${tempDir.path}/pipe.tmi');
        final sw = Stopwatch()..start();
        await expectLater(
          ChunkedCipherV2.encryptFile(
            sourceFile: File(fifoPath),
            destFile: fifoDest,
            masterKey: masterKey,
            itemUuid: itemUuid,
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
        expect(fifoDest.existsSync(), isFalse);
      }
    });
  });

  group('Pass 12 security regressions', () {
    test('posixLseekSymbolForAbi uses lseek64 on 32-bit Android/Linux and lseek elsewhere', () {
      for (final abi in [
        Abi.androidArm,
        Abi.androidIA32,
        Abi.linuxArm,
        Abi.linuxIA32,
      ]) {
        expect(
          AtomicFileIo.posixLseekSymbolForAbi(abi),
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
          AtomicFileIo.posixLseekSymbolForAbi(abi),
          'lseek',
          reason: '64-bit/Darwin ABI $abi',
        );
      }
    });

    test('BundlePaths.atomicWrite creates mode 0600 and copy helpers reject FIFOs cleanly', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_p12_bp_');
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

      // Valid copy succeeds with mode 0600.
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

      if (!Platform.isWindows) {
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
        await expectLater(
          BundlePaths.copyDirectoryRecursive(
            srcBundle,
            Directory('${tempDir.path}/dst3'),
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
        expect(dstBundle2.existsSync(), isFalse);
      }
    });
  });

  group('Pass 13 security regressions', () {
    test('uniqueSanitizedExportFilename terminates within 180 UTF-8 bytes for colliding long names', () async {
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
          final unique = AtomicFileIo.uniqueSanitizedExportFilename(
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

      // Verify VaultExternalDragExporter handles colliding 180-byte .pdf names in a folder export.
      final tempDir = await Directory.systemTemp.createTemp('tamalock_p13_dup_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final repo = _Pass5Repo();
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'DupExport',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final folder = VaultItem(
        id: 'dup-folder',
        parentFolderId: null,
        kind: VaultItemKind.folder,
        name: 'Dupes',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final longName = '${'a' * 176}.pdf';
      final item1 = VaultItem(
        id: 'dup-1',
        parentFolderId: folder.id,
        kind: VaultItemKind.file,
        name: longName,
        mimeType: 'application/pdf',
        sizeBytes: 3,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final item2 = VaultItem(
        id: 'dup-2',
        parentFolderId: folder.id,
        kind: VaultItemKind.file,
        name: longName,
        mimeType: 'application/pdf',
        sizeBytes: 3,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      repo
        ..useTree = true
        ..tree[null] = [folder]
        ..tree[folder.id] = [item1, item2]
        ..bytesByItem[item1.id] = Uint8List.fromList(utf8.encode('one'))
        ..bytesByItem[item2.id] = Uint8List.fromList(utf8.encode('two'));

      final exporter = VaultExternalDragExporter(vaultRepository: repo);
      addTearDown(exporter.dispose);
      final dragId = exporter.registerSession(boxId: box.id, itemIds: [folder.id]);
      final outDir = Directory('${tempDir.path}/out');
      expect(
        await exporter.fulfillItem(
          dragId: dragId,
          itemId: folder.id,
          destinationPath: outDir.path,
        ),
        isTrue,
      );
      final files = outDir.listSync().whereType<File>().toList();
      expect(files.length, 2);
      expect(files.map((f) => f.readAsStringSync()).toSet(), {'one', 'two'});
    });

    test('AtomicFileIo.copyRegularFilePrivate preserves pre-existing destination on EEXIST', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_p13_eexist_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final src = File('${tempDir.path}/src.bin')..writeAsStringSync('new-data');
      final dst = File('${tempDir.path}/dst.bin')
        ..writeAsStringSync('do-not-delete');

      await expectLater(
        AtomicFileIo.copyRegularFilePrivate(src, dst),
        throwsA(isA<FileSystemException>()),
      );
      expect(dst.existsSync(), isTrue);
      expect(dst.readAsStringSync(), 'do-not-delete');
    });
  });

  group('Pass 14 security regressions', () {
    test('uniqueSanitizedExportFilename handles 2,000 colliding long names linearly', () {
      final usedNames = <String>{};
      final nextSuffixByStem = <String, int>{};
      final longName = '${'a' * 176}.pdf';
      final stopwatch = Stopwatch()..start();
      for (var i = 0; i < 2000; i++) {
        final candidate = AtomicFileIo.uniqueSanitizedExportFilename(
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

    test('Windows exclusive private file creation uses CREATE_NEW, share mode 0, and OPEN_REPARSE_POINT', () {
      expect(AtomicFileIo.win32ExclusiveCreateDisposition, 1);
      expect(AtomicFileIo.win32ExclusiveShareMode, 0);
      expect(
        AtomicFileIo.win32ExclusiveCreateFlags,
        0x00000080 | 0x00200000,
      );
    });
  });

  group('Pass 15 security regressions', () {
    test('offline sanitizer blocks SVG href quote-desync bypasses', () {
      const payloads = [
        '<svg><image data-x="href=\'#" href="https://evil.example/track.png" data-y="\'"/></svg>',
        '<svg><image data-x="href=\'data:image/png," href="https://evil.example/track.png" data-y="\'"/></svg>',
        '<svg><!-- href=\'# --><image href="https://evil.example/track.png"/><!-- \' --></svg>',
        '<svg><image data-x=\'href="#\' href="https://evil.example/track.png" data-y=\'"\'/></svg>',
        '<svg><image data-x=\'href="\' data-y=\'"\' data-z="\'" href="https://evil.example/track.png"/></svg>',
        '<svg><image href=https://evil.example/track.png/></svg>',
        '<svg><desc>href=\'#</desc><image href="https://evil.example/track.png"/><desc>\'</desc></svg>',
      ];
      for (final raw in payloads) {
        final out = sanitizeOfflineSvg(raw).toLowerCase();
        expect(out, isNot(contains('evil.example')), reason: 'Failed on: $raw');
      }
    });

    test('offline sanitizer blocks CSS url() quote-desync bypasses', () {
      const payloads = [
        '<div style=\'content:"url(#"; background-image: url(https://evil.example/track.png); content:")"\'>x</div>',
        '<p>url(#" </p><div style="background:url(https://evil.example/track.png)"></div><p>")</p>',
        '<div style=\'content:"url(data:image/png,"; background-image: url(https://evil.example/track.png); content:")"\'>x</div>',
      ];
      for (final raw in payloads) {
        final out = sanitizeOfflineHtml(raw).toLowerCase();
        expect(out, isNot(contains('evil.example')), reason: 'Failed on: $raw');
      }
    });

    test('offline sanitizer strictly allowlists fragment and raster data URI syntax', () {
      const safe =
          '<svg>'
          '<use href="#grad-1.foo_2"/>'
          '<image href="data:image/png;base64,iVBORw0KGgo="/>'
          '<image href="data:image/png,%89PNG"/>'
          '</svg>';
      final cleanOut = sanitizeOfflineSvg(safe);
      expect(cleanOut, contains('href="#grad-1.foo_2"'));
      expect(cleanOut, contains('href="data:image/png;base64,iVBORw0KGgo="'));
      expect(cleanOut, contains('href="data:image/png,%89PNG"'));

      const rejected =
          '<svg>'
          '<use href="#a b"/>'
          '<image href="data:image/png;base64,AA=BB"/>'
          '<image href="data:image/png;base64,AA&quot;x"/>'
          '<image href="data:image/png;base64,==="/>'
          '<rect style="fill:url(#a b)"/>'
          '</svg>';
      final rejectedOut = sanitizeOfflineSvg(rejected);
      expect(rejectedOut, isNot(contains('#a b')));
      expect(rejectedOut, isNot(contains('AA=BB')));
      expect(rejectedOut, isNot(contains('AA&quot;x')));
      expect(rejectedOut, isNot(contains('===')));
      expect(rejectedOut, contains('fill:none'));
    });

    test('Windows read-only regular-file FFI constants enforce reparse-point refusal', () {
      expect(AtomicFileIo.win32ReadDesiredAccess, 0x80000000);
      expect(AtomicFileIo.win32ReadShareMode, 0x00000005);
      expect(AtomicFileIo.win32ReadCreateDisposition, 3);
      expect(AtomicFileIo.win32ReadCreateFlags, 0x00200000);
      expect(AtomicFileIo.win32FileTypeDisk, 0x0001);
      expect(
        AtomicFileIo.win32BlockedFileAttributes,
        0x00000010 | 0x00000400 | 0x00000040,
      );
    });

    test('uniqueSanitizedExportFilename prevents O(N^2) distinct truncated-bucket collisions', () {
      final longName = '${'a' * 176}.pdf';

      // Ordering 1: identical long names followed by distinct 180-byte colliding names.
      final used1 = <String>{};
      final next1 = <String, int>{};
      final sw1 = Stopwatch()..start();
      for (var i = 0; i < 1000; i++) {
        final name = AtomicFileIo.uniqueSanitizedExportFilename(
          longName,
          used1,
          maxUtf8Bytes: 180,
          nextSuffixByStem: next1,
        );
        expect(utf8.encode(name).length, lessThanOrEqualTo(180));
      }
      for (var i = 100; i < 1000; i++) {
        final name = AtomicFileIo.uniqueSanitizedExportFilename(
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

      // Ordering 2: distinct pre-inserted names followed by colliding copies.
      final used2 = <String>{};
      final next2 = <String, int>{};
      final sw2 = Stopwatch()..start();
      for (var i = 100; i < 1000; i++) {
        final name = AtomicFileIo.uniqueSanitizedExportFilename(
          '${'a' * 170} ($i).pdf',
          used2,
          maxUtf8Bytes: 180,
          nextSuffixByStem: next2,
        );
        expect(utf8.encode(name).length, lessThanOrEqualTo(180));
      }
      for (var i = 0; i < 900; i++) {
        final name = AtomicFileIo.uniqueSanitizedExportFilename(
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

    test('readBoundedRegularFile round-trips multi-chunk files and rejects overflow', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_p15_read_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final payload = Uint8List.fromList(
        List<int>.generate(320 * 1024, (i) => i & 0xFF),
      );
      final file = File('${tempDir.path}/large.bin')..writeAsBytesSync(payload);
      final read = await AtomicFileIo.readBoundedRegularFile(
        file,
        maxBytes: payload.length,
      );
      expect(read, payload);
      await expectLater(
        AtomicFileIo.readBoundedRegularFile(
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
  });

  group('Pass 16 security regressions', () {
    test('offline sanitizer strips DTD internal subsets and blocks entity desync bypasses', () {
      const payloads = [
        '<!DOCTYPE svg [ <!ENTITY x "<!--"> ]><svg><image href="https://evil.example/track.png"/></svg>',
        '<!DOCTYPE svg [ <!ENTITY x "<!--"> ]><svg><image href="https://evil.example/track.png"/><!-- end --></svg>',
        '<!DOCTYPE svg [ <!-- ]> " --> <!ENTITY x "<![CDATA["> ]><svg><image href="https://evil.example/track.png"/><![CDATA[ end ]]></svg>',
        '<!DOCTYPE svg [ <!ENTITY x "<?"> ]><svg><image href="https://evil.example/track.png"/><?end?></svg>',
      ];
      for (final raw in payloads) {
        final out = sanitizeOfflineSvg(raw).toLowerCase();
        expect(out, isNot(contains('evil.example')), reason: 'Failed on: $raw');
        expect(out, isNot(contains('<!doctype')), reason: 'Failed on: $raw');
        expect(out, isNot(contains('<!entity')), reason: 'Failed on: $raw');
      }
    });

    test('offline sanitizer fails closed on unclosed comments, CDATA, PIs, bogus comments, and xml-stylesheet', () {
      const payloads = [
        '<!-- unclosed <svg><image href="https://evil.example/track.png"/></svg>',
        '<![CDATA[ unclosed <svg><image href="https://evil.example/track.png"/></svg>',
        '<?x><svg><image href="https://evil.example/track.png"/></svg>',
        '<!--><svg><image href="https://evil.example/track.png"/><!-- end --></svg>',
        '<!---><svg><image href="https://evil.example/track.png"/><!-- end --></svg>',
        '<!-- a --!><svg><image href="https://evil.example/track.png"/><!-- end --></svg>',
        '<svg><image data-x=\'unclosed><image href="https://evil.example/track.png"/></svg>',
      ];
      for (final raw in payloads) {
        final out = sanitizeOfflineSvg(raw).toLowerCase();
        expect(out, isNot(contains('evil.example')), reason: 'Failed on: $raw');
      }

      const withStylesheet =
          '<?xml version="1.0"?>'
          '<!-- ok -->'
          '<?xml-stylesheet type="text/css" href="https://evil.example/a.css"?>'
          '<svg><use href="#ok"/></svg>';
      final cleaned = sanitizeOfflineSvg(withStylesheet);
      expect(cleaned, contains('<?xml version="1.0"?>'));
      expect(cleaned, contains('<!-- ok -->'));
      expect(cleaned, contains('href="#ok"'));
      expect(cleaned.toLowerCase(), isNot(contains('xml-stylesheet')));
      expect(cleaned.toLowerCase(), isNot(contains('evil.example')));
    });
  });
}
