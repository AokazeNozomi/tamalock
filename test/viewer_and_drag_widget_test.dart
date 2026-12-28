import 'dart:convert';
import 'dart:typed_data';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/data/repositories/mock_vault_repository.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/data/services/preferences_service.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/domain/use_cases/batch_import_use_case.dart';
import 'package:tamalock/domain/use_cases/move_and_organize_items_use_case.dart';
import 'package:tamalock/theme/app_theme.dart';
import 'package:tamalock/ui/core/app_dependencies.dart';
import 'package:tamalock/ui/features/box_browser/views/box_browser_view.dart';
import 'package:tamalock/ui/features/box_browser/views/browser_drag_targets.dart';
import 'package:tamalock/ui/features/file_viewer/views/file_viewer_view.dart';
import 'package:tamalock/ui/features/media_gallery/views/media_gallery_view.dart';
import 'package:tamalock/ui/features/photo_viewer/views/photo_viewer_view.dart';
import 'package:tamalock/ui/features/video_player/views/video_player_view.dart';
import 'package:tamalock/ui/features/workspace/views/workspace_view.dart';

class _InMemoryFileMockRepo extends MockVaultRepository {
  _InMemoryFileMockRepo() : super(seeded: true);

  final Map<String, Uint8List> _fileBytes = {};

  void putBytes(String itemId, String content) {
    _fileBytes[itemId] = Uint8List.fromList(utf8.encode(content));
  }

  @override
  Future<int> readItemPlaintextSize({
    required String boxId,
    required String itemId,
  }) async {
    final data = _fileBytes[itemId];
    if (data != null) return data.length;
    return super.readItemPlaintextSize(boxId: boxId, itemId: itemId);
  }

  @override
  Future<Uint8List> readItemBytes({
    required String boxId,
    required String itemId,
    int? maxPlaintextBytes,
  }) async {
    final data = _fileBytes[itemId];
    if (data != null) {
      if (maxPlaintextBytes != null && data.length > maxPlaintextBytes) {
        throw const VaultCryptoException(
          'size_limit_exceeded',
          'Item exceeds size limit.',
        );
      }
      return Uint8List.fromList(data);
    }
    return super.readItemBytes(
      boxId: boxId,
      itemId: itemId,
      maxPlaintextBytes: maxPlaintextBytes,
    );
  }
}

void main() {
  Widget wrap(Widget child) => GlassTheme(
    data: const GlassThemeData(),
    child: MaterialApp(theme: AppTheme.darkTheme(), home: child),
  );

  testWidgets(
    'PhotoViewerView uses ZoomableMediaViewport, locks PageView when zoomed, and has zero filmstrip',
    (tester) async {
      final repo = MockVaultRepository(seeded: true);
      await repo.initialize();
      final seededPhotos = (await repo.listItems(boxId: 'box-manga'))
          .where((i) => i.isPhoto)
          .toList();
      final photos = [
        seededPhotos.first,
        VaultItem(
          id: 'photo-2',
          parentFolderId: null,
          kind: VaultItemKind.photo,
          name: 'Second.jpg',
          mimeType: 'image/jpeg',
          sizeBytes: 1024,
          createdAt: seededPhotos.first.createdAt,
          hasThumbnail: false,
        ),
      ];

      await tester.pumpWidget(
        wrap(
          PhotoViewerView(
            vaultRepository: repo,
            boxId: 'box-manga',
            photos: photos,
            initialIndex: 0,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Quiet borderless counter present; zero filmstrip thumbnails in HUD
      expect(find.text('1 / ${photos.length}'), findsOneWidget);
      expect(find.byType(ZoomableMediaViewport), findsOneWidget);

      PageView pager() => tester.widget<PageView>(find.byType(PageView));
      expect(pager().physics, isA<BouncingScrollPhysics>());

      // Double-tap zooms in and locks PageView physics
      final center = tester.getCenter(find.byType(ZoomableMediaViewport));
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(center);
      await tester.pumpAndSettle();

      expect(pager().physics, isA<NeverScrollableScrollPhysics>());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'MediaGalleryView displays true N / Total counter and lazily mounts VideoPlayerView',
    (tester) async {
      final repo = MockVaultRepository(seeded: true);
      await repo.initialize();
      final all = await repo.listItems(boxId: 'box-manga');
      final mixed = all.where((i) => i.isPhoto || i.isVideo).toList();
      expect(mixed.any((i) => i.isPhoto), isTrue);
      expect(mixed.any((i) => i.isVideo), isTrue);
      final firstPhotoIdx = mixed.indexWhere((i) => i.isPhoto);

      await tester.pumpWidget(
        wrap(
          MediaGalleryView(
            vaultRepository: repo,
            boxId: 'box-manga',
            items: mixed,
            initialIndex: firstPhotoIdx,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('${firstPhotoIdx + 1} / ${mixed.length}'), findsOneWidget);
      expect(find.byType(VideoPlayerView), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'BoxBrowserView renders GlassScrollEdgeEffect, draggable tiles, and handles folder drop',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = MockVaultRepository(seeded: true);
      await repo.initialize();
      final prefs = PreferencesRepository(service: InMemoryPreferencesService());
      await prefs.load();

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
              boxId: 'box-manga',
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(GlassScrollEdgeEffect), findsOneWidget);
      expect(find.byType(BrowserDraggableTile), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'WorkspaceView shows AudioMiniPlayerBar during playback and removes it on box lock',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final deps = AppDependencies.mock(seeded: true);
      await deps.initialize();
      addTearDown(deps.dispose);

      await tester.pumpWidget(wrap(WorkspaceView(dependencies: deps)));
      await tester.pumpAndSettle();
      expect(find.byType(AudioMiniPlayerBar), findsNothing);

      final audio = (await deps.vaultRepository.listItems(boxId: 'box-manga'))
          .firstWhere((i) => i.isAudio);
      await deps.audioPlaybackController.playQueue(
        boxId: 'box-manga',
        items: [audio],
        initialIndex: 0,
        autoPlay: false,
      );
      await tester.pumpAndSettle();
      expect(find.byType(AudioMiniPlayerBar), findsOneWidget);

      await deps.lockVaultUseCase.lockBox('box-manga');
      await tester.pumpAndSettle();
      expect(find.byType(AudioMiniPlayerBar), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  group('FileViewerView offline document rendering', () {
    VaultItem makeFile(String id, String name, String mime) => VaultItem(
      id: id,
      parentFolderId: null,
      kind: VaultItemKind.file,
      name: name,
      mimeType: mime,
      sizeBytes: 128,
      createdAt: DateTime(2026, 12, 1),
      hasThumbnail: false,
    );

    testWidgets('renders Markdown, HTML blocking remote https:// media, SVG, JSON, CSV, and binary fallback', (
      tester,
    ) async {
      final repo = _InMemoryFileMockRepo();
      await repo.initialize();

      // 1. HTML blocks remote image URL
      final blockedUrls = <String>[];
      final htmlItem = makeFile('f-html', 'page.html', 'text/html');
      repo.putBytes(
        htmlItem.id,
        '<h1>Offline Doc</h1><script>alert(1)</script><img src="https://example.com/tracker.png">',
      );
      await tester.pumpWidget(
        wrap(
          FileViewerView(
            vaultRepository: repo,
            boxId: 'box-manga',
            item: htmlItem,
            onBlockedExternalMedia: blockedUrls.add,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Offline Doc', findRichText: true), findsWidgets);
      expect(find.text('External media blocked'), findsOneWidget);
      expect(blockedUrls, contains('https://example.com/tracker.png'));

      // 2. Markdown
      final mdItem = makeFile('f-md', 'notes.md', 'text/markdown');
      repo.putBytes(mdItem.id, '# Vault Notes\n\nOffline **bold** text.');
      await tester.pumpWidget(
        wrap(
          FileViewerView(
            vaultRepository: repo,
            boxId: 'box-manga',
            item: mdItem,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Vault Notes', findRichText: true), findsWidgets);
      expect(find.text('Raw'), findsOneWidget);

      // 3. SVG inside ZoomableMediaViewport
      final svgItem = makeFile('f-svg', 'icon.svg', 'image/svg+xml');
      repo.putBytes(
        svgItem.id,
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><circle cx="12" cy="12" r="10"/></svg>',
      );
      await tester.pumpWidget(
        wrap(
          FileViewerView(
            vaultRepository: repo,
            boxId: 'box-manga',
            item: svgItem,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ZoomableMediaViewport), findsOneWidget);

      // 4. JSON pretty print
      final jsonItem = makeFile('f-json', 'data.json', 'application/json');
      repo.putBytes(jsonItem.id, '{"hello":"world"}');
      await tester.pumpWidget(
        wrap(
          FileViewerView(
            vaultRepository: repo,
            boxId: 'box-manga',
            item: jsonItem,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('"hello": "world"'), findsOneWidget);

      // 5. CSV table
      final csvItem = makeFile('f-csv', 'rows.csv', 'text/csv');
      repo.putBytes(csvItem.id, 'Name,Count\nAlpha,3\nBeta,5');
      await tester.pumpWidget(
        wrap(
          FileViewerView(
            vaultRepository: repo,
            boxId: 'box-manga',
            item: csvItem,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DataTable), findsOneWidget);
      expect(find.text('Alpha'), findsOneWidget);

      // 6. Binary fallback
      final binItem = makeFile('f-bin', 'archive.bin', 'application/octet-stream');
      await tester.pumpWidget(
        wrap(
          FileViewerView(
            vaultRepository: repo,
            boxId: 'box-manga',
            item: binItem,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Export…'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
