import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/data/repositories/mock_vault_repository.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/data/services/desktop_drop_service.dart';
import 'package:tamalock/data/services/preferences_service.dart';
import 'package:tamalock/data/services/vault_external_drag_exporter.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/domain/use_cases/batch_import_use_case.dart';
import 'package:tamalock/domain/use_cases/move_and_organize_items_use_case.dart';
import 'package:tamalock/theme/app_theme.dart';
import 'package:tamalock/ui/features/box_browser/views/box_browser_view.dart';
import 'package:tamalock/ui/features/box_browser/views/browser_drag_targets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget wrap(Widget child) => GlassTheme(
    data: const GlassThemeData(),
    child: MaterialApp(theme: AppTheme.darkTheme(), home: child),
  );

  group('DesktopDropService coordinate drop-in', () {
    test('propagates dragEntered, dragUpdated, dragExited, and filesDropped coordinates', () async {
      const channel = MethodChannel('com.aokazenozomi.tamalock/desktop_drop_p4_test');
      final service = DesktopDropService(channel: channel, bindChannel: true);
      addTearDown(service.dispose);

      final events = <DesktopFileDropEvent>[];
      final sub = service.droppedEvents.listen(events.add);
      addTearDown(sub.cancel);

      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const codec = StandardMethodCodec();

      Future<void> send(String method, Map<String, dynamic>? args) async {
        await messenger.handlePlatformMessage(
          channel.name,
          codec.encodeMethodCall(MethodCall(method, args)),
          (_) {},
        );
      }

      await send('dragEntered', {'x': 120.5, 'y': 44.0});
      expect(service.isDragging.value, isTrue);
      expect(service.dragPosition.value, const Offset(120.5, 44.0));

      await send('dragUpdated', {'x': 240.0, 'y': 180.0});
      expect(service.isDragging.value, isTrue);
      expect(service.dragPosition.value, const Offset(240.0, 180.0));

      await send('filesDropped', {
        'x': 250.0,
        'y': 190.0,
        'files': [
          {
            'path': '/tmp/sample.jpg',
            'name': 'sample.jpg',
            'kind': 'photo',
            'mimeType': 'image/jpeg',
            'deleteAfterImport': true,
          },
        ],
      });
      await Future<void>.delayed(Duration.zero);

      expect(service.isDragging.value, isFalse);
      expect(service.dragPosition.value, isNull);
      expect(events, hasLength(1));
      expect(events.single.position, const Offset(250.0, 190.0));
      expect(events.single.files.single.name, 'sample.jpg');

      await send('dragEntered', {'x': 10.0, 'y': 10.0});
      expect(service.isDragging.value, isTrue);
      await send('dragExited', null);
      expect(service.isDragging.value, isFalse);
      expect(service.dragPosition.value, isNull);
    });
  });

  group('BrowserDraggableTile cross-platform external drag triggers', () {
    VaultItem makeItem(String id, VaultItemKind kind, String name) => VaultItem(
      id: id,
      parentFolderId: null,
      kind: kind,
      name: name,
      mimeType: kind == VaultItemKind.folder ? 'inode/directory' : 'image/jpeg',
      sizeBytes: kind == VaultItemKind.folder ? 0 : 128,
      createdAt: DateTime(2026, 12, 1),
      hasThumbnail: false,
    );

    for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
      testWidgets('fires onExternalDragStarted at window edge on $platform', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          tester.view.physicalSize = const Size(800, 600);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final item = makeItem('item-1', VaultItemKind.photo, 'cover.jpg');
          final calls = <(VaultDragPayload, Offset)>[];
          await tester.pumpWidget(
            wrap(
              Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 120,
                    height: 120,
                    child: BrowserDraggableTile(
                      boxId: 'box-a',
                      item: item,
                      payload: const VaultDragPayload(
                        boxId: 'box-a',
                        itemIds: ['item-1'],
                      ),
                      borderRadius: 12,
                      enableManualReorder: false,
                      sameKindIds: const {'item-1'},
                      externalHovered: false,
                      onMoveIntoFolder: (_, _) {},
                      onSpringLoadFolder: (_) {},
                      onReorderItem: (_, _) {},
                      onExternalDragStarted: (p, pos) => calls.add((p, pos)),
                      child: const ColoredBox(color: Colors.blue),
                    ),
                  ),
                ),
              ),
            ),
          );

          final gesture = await tester.startGesture(
            tester.getCenter(find.byType(BrowserDraggableTile)),
          );
          await tester.pump(const Duration(milliseconds: 20));
          await gesture.moveTo(const Offset(4, 300));
          await tester.pump(const Duration(milliseconds: 20));
          await gesture.up();
          await tester.pump();

          expect(calls, hasLength(1));
          expect(calls.single.$1.itemIds, ['item-1']);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }

    testWidgets('fires onExternalDragStarted on Android LongPressDraggable edge drag', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        tester.view.physicalSize = const Size(800, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final item = makeItem('item-a', VaultItemKind.photo, 'page.png');
        final calls = <(VaultDragPayload, Offset)>[];
        await tester.pumpWidget(
          wrap(
            Scaffold(
              body: Center(
                child: SizedBox(
                  width: 120,
                  height: 120,
                  child: BrowserDraggableTile(
                    boxId: 'box-a',
                    item: item,
                    payload: const VaultDragPayload(
                      boxId: 'box-a',
                      itemIds: ['item-a'],
                    ),
                    borderRadius: 12,
                    enableManualReorder: false,
                    sameKindIds: const {'item-a'},
                    externalHovered: false,
                    onMoveIntoFolder: (_, _) {},
                    onSpringLoadFolder: (_) {},
                    onReorderItem: (_, _) {},
                    onExternalDragStarted: (p, pos) => calls.add((p, pos)),
                    child: const ColoredBox(color: Colors.green),
                  ),
                ),
              ),
            ),
          ),
        );

        final gesture = await tester.startGesture(
          tester.getCenter(find.byType(BrowserDraggableTile)),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveTo(const Offset(8, 300));
        await tester.pump(const Duration(milliseconds: 20));
        await gesture.up();
        await tester.pump();

        expect(calls, hasLength(1));
        expect(calls.single.$1.itemIds, ['item-a']);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('stationary long-press on Android triggers onStationaryLongPress without external drag', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        tester.view.physicalSize = const Size(800, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final item = makeItem('item-s', VaultItemKind.photo, 'still.png');
        var externalDrags = 0;
        var stationaryToggles = 0;
        await tester.pumpWidget(
          wrap(
            Scaffold(
              body: Center(
                child: SizedBox(
                  width: 120,
                  height: 120,
                  child: BrowserDraggableTile(
                    boxId: 'box-a',
                    item: item,
                    payload: const VaultDragPayload(
                      boxId: 'box-a',
                      itemIds: ['item-s'],
                    ),
                    borderRadius: 12,
                    enableManualReorder: false,
                    sameKindIds: const {'item-s'},
                    externalHovered: false,
                    onMoveIntoFolder: (_, _) {},
                    onSpringLoadFolder: (_) {},
                    onReorderItem: (_, _) {},
                    onExternalDragStarted: (_, _) => externalDrags++,
                    onStationaryLongPress: () => stationaryToggles++,
                    child: const ColoredBox(color: Colors.purple),
                  ),
                ),
              ),
            ),
          ),
        );

        final gesture = await tester.startGesture(
          tester.getCenter(find.byType(BrowserDraggableTile)),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.up();
        await tester.pump();

        expect(externalDrags, 0);
        expect(stationaryToggles, 1);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('BoxBrowserView external drag initiation', () {
    Future<List<Map<String, dynamic>>> runDragOnPlatform({
      required WidgetTester tester,
      required TargetPlatform platform,
      required bool targetFolder,
    }) async {
      debugDefaultTargetPlatformOverride = platform;
      final startedCalls = <Map<String, dynamic>>[];
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('com.aokazenozomi.tamalock/desktop_drop_box_${1}');
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'startExternalDrag') {
          startedCalls.add(
            Map<String, dynamic>.from(call.arguments as Map<dynamic, dynamic>),
          );
          return true;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      try {
        tester.view.physicalSize = const Size(1024, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = MockVaultRepository(seeded: true);
        await repo.initialize();
        final prefs = PreferencesRepository(service: InMemoryPreferencesService());
        await prefs.load();
        final dropService = DesktopDropService(channel: channel, bindChannel: true);
        final exporter = VaultExternalDragExporter(vaultRepository: repo);
        addTearDown(dropService.dispose);
        addTearDown(exporter.dispose);

        await tester.pumpWidget(
          wrap(
            Scaffold(
              body: BoxBrowserView(
                vaultRepository: repo,
                preferencesRepository: prefs,
                batchImportUseCase: BatchImportUseCase(vaultRepository: repo),
                moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
                  vaultRepository: repo,
                ),
                desktopDropService: dropService,
                externalDragExporter: exporter,
                boxId: 'box-manga',
                onOpenItem: (_, _) {},
                onOpenBoxSettings: () {},
                onLockBox: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final tiles = tester.widgetList<BrowserDraggableTile>(
          find.byType(BrowserDraggableTile),
        );
        final targetTile = tiles.firstWhere(
          (t) => targetFolder ? t.item.isFolder : !t.item.isFolder,
        );
        final finder = find.byWidget(targetTile);
        final gesture = await tester.startGesture(tester.getCenter(finder));
        if (platform == TargetPlatform.android) {
          await tester.pump(const Duration(milliseconds: 600));
        } else {
          await tester.pump(const Duration(milliseconds: 20));
        }
        await gesture.moveBy(const Offset(-30, 0));
        await tester.pump(const Duration(milliseconds: 20));
        await gesture.moveTo(const Offset(4, 300));
        await tester.pump(const Duration(milliseconds: 40));
        await gesture.up();
        await tester.pumpAndSettle();

        await tester.pumpWidget(const SizedBox.shrink());
        return startedCalls;
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }

    testWidgets('starts external drag on Windows and Linux', (tester) async {
      final winCalls = await runDragOnPlatform(
        tester: tester,
        platform: TargetPlatform.windows,
        targetFolder: false,
      );
      expect(winCalls, hasLength(1));
      expect((winCalls.single['items'] as List).isNotEmpty, isTrue);

      final linuxCalls = await runDragOnPlatform(
        tester: tester,
        platform: TargetPlatform.linux,
        targetFolder: false,
      );
      expect(linuxCalls, hasLength(1));
      expect((linuxCalls.single['items'] as List).isNotEmpty, isTrue);
    });

    testWidgets('starts external drag for files on Android and skips folders', (tester) async {
      final fileCalls = await runDragOnPlatform(
        tester: tester,
        platform: TargetPlatform.android,
        targetFolder: false,
      );
      expect(fileCalls, hasLength(1));
      expect((fileCalls.single['items'] as List).isNotEmpty, isTrue);

      final folderCalls = await runDragOnPlatform(
        tester: tester,
        platform: TargetPlatform.android,
        targetFolder: true,
      );
      expect(folderCalls, isEmpty);
    });
  });
}
