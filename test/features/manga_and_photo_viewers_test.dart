import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:manga_reader_kit/manga_reader_kit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/platform/generated/apple_media_api.g.dart';
import 'package:tamalock/platform/tamalock_platform_bridge.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/theme/app_theme.dart';
import 'package:tamalock/ui/core/vision_overlay_controller.dart';
import 'package:tamalock/ui/features/box_browser/views/browser_item_cards.dart';
import 'package:tamalock/ui/features/manga_reader/view_models/manga_reader_view_model.dart';
import 'package:tamalock/ui/features/manga_reader/views/manga_reader_view.dart';
import 'package:tamalock/ui/features/manga_reader/views/native_page_context_menu.dart';
import 'package:tamalock/ui/features/manga_reader/views/synthetic_manga_page_card.dart';
import 'package:tamalock/ui/features/media_gallery/views/media_gallery_view.dart';
import 'package:tamalock/ui/features/photo_viewer/view_models/photo_viewer_view_model.dart';
import 'package:tamalock/ui/features/photo_viewer/views/photo_viewer_view.dart';
import 'package:tamalock/ui/features/video_player/views/video_player_view.dart';

import '../fakes/in_memory_preferences_service.dart';
import '../fakes/mock_vault_repository.dart';
import '../fakes/test_media_fixtures.dart';

Future<void> _waitUntil(
  ChangeNotifier notifier,
  bool Function() predicate,
) async {
  if (predicate()) return;
  final c = Completer<void>();
  void listener() {
    if (predicate() && !c.isCompleted) {
      notifier.removeListener(listener);
      c.complete();
    }
  }

  notifier.addListener(listener);
  await c.future.timeout(const Duration(seconds: 2));
}

Future<void> _waitForDecodedRawImage(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
    final hasDecoded = tester
        .widgetList<RawImage>(find.byType(RawImage))
        .any((img) => img.image != null);
    if (hasDecoded) return;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget wrapGlass(Widget child) => GlassTheme(
    data: const GlassThemeData(),
    child: MaterialApp(theme: AppTheme.darkTheme(), home: child),
  );

  group('MangaReaderViewModel & VaultComicPageSource', () {
    test(
      'persists global defaults and per-book CRDT bookmarks/wide spreads',
      () async {
        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final comic = (await repo.listItems(boxId: 'box-manga'))
            .firstWhere((i) => i.isComic);

        final vm = MangaReaderViewModel(
          vaultRepository: repo,
          preferencesRepository: prefs,
          boxId: 'box-manga',
          item: comic,
        );
        addTearDown(vm.dispose);
        await _waitUntil(vm, () => !vm.state.isLoading);

        expect(vm.source?.pageCount, 24);
        expect(vm.source?.chapters.length, 3);
        await vm.toggleBookmark(7);
        expect(vm.state.bookmarks.any((b) => b.pageIndex == 7), isTrue);

        await vm.toggleWideSpread(9);
        expect(vm.state.wideSpreadPages.contains(9), isTrue);

        await vm.setPageGridColumns(8);
        expect(prefs.preferences.mangaPagesGridColumns, 8);
        vm.settingsController.setBackdrop(ReaderBackdrop.sepia);
        expect(prefs.preferences.readerDefaultsJson, contains('sepia'));
      },
    );

    test('debounces rapid manga page turns and flushes on dispose', () async {
      final repo = MockVaultRepository(seeded: true);
      addTearDown(repo.dispose);
      final prefs = PreferencesRepository(store: InMemoryPreferencesService());
      addTearDown(prefs.dispose);
      final comic = (await repo.listItems(boxId: 'box-manga'))
          .firstWhere((i) => i.id == 'item-cbz-1');
      final vm = MangaReaderViewModel(
        vaultRepository: repo,
        preferencesRepository: prefs,
        boxId: 'box-manga',
        item: comic,
      );

      await _waitUntil(vm, () => !vm.state.isLoading);
      final revBefore = repo.metadataRevision('box-manga');
      vm.onPageChanged(5);
      vm.onPageChanged(6);
      vm.onPageChanged(7);
      expect(repo.metadataRevision('box-manga'), revBefore);

      vm.dispose();
      expect(repo.metadataRevision('box-manga'), greaterThan(revBefore));
      final updated = (await repo.listItems(boxId: 'box-manga'))
          .firstWhere((i) => i.id == 'item-cbz-1');
      expect(updated.comicProgress?.pageIndex, 7);
    });

    test('VaultComicPageSource zeroizes evicted, cleared, and post-close page buffers', () async {
      final repo = MockVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final pagesMeta = [
        for (var i = 0; i < 16; i++)
          ComicPageMeta(index: i, label: '${i + 1}', width: 100, height: 150),
      ];
      for (var i = 0; i < 16; i++) {
        repo.comicPagesByIndex[i] = Uint8List.fromList([i + 1, i + 2, i + 3]);
      }
      final lateGate = Completer<void>();
      repo.pageGates[15] = lateGate;

      final source = VaultComicPageSource(
        vaultRepository: repo,
        sessionId: 'sess-1',
        title: 'Comic',
        pages: pagesMeta,
        chapters: const [],
      );

      final p0 = await source.loadPageBytes(0);
      expect(p0, isNotNull);
      for (var i = 1; i < 15; i++) {
        await source.loadPageBytes(i);
      }
      expect(p0!.every((b) => b == 0), isTrue);

      final lateFuture = source.loadPageBytes(15);
      final p14 = repo.comicPagesByIndex[14]!;
      source.clearCache();
      expect(p14.every((b) => b == 0), isTrue);

      lateGate.complete();
      expect(await lateFuture, isNull);
      expect(repo.comicPagesByIndex[15]!.every((b) => b == 0), isTrue);
    });
  });

  group('PhotoViewerViewModel', () {
    test('resolves collections for current photo', () async {
      final repo = MockVaultRepository(seeded: true);
      addTearDown(repo.dispose);
      await repo.initialize();
      final photos = (await repo.listItems(boxId: 'box-manga'))
          .where((i) => i.isPhoto)
          .toList();

      final vm = PhotoViewerViewModel(
        vaultRepository: repo,
        boxId: 'box-manga',
        photos: photos,
        initialIndex: 0,
      );
      addTearDown(vm.dispose);

      expect(vm.state.currentPhoto, isNotNull);
      expect(
        vm.collectionNamesFor(vm.state.currentPhoto!),
        contains('Favorites'),
      );
    });

    test('evicts failed load futures from cache so retry succeeds', () async {
      var failedOnce = false;
      final repo = MockVaultRepository(seeded: true)
        ..onReadItemBytes = (boxId, itemId, maxPlaintextBytes) async {
          if (!failedOnce) {
            failedOnce = true;
            throw StateError('transient read failure');
          }
          return Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
        };
      addTearDown(repo.dispose);
      await repo.initialize();
      final photos = (await repo.listItems(boxId: 'box-manga'))
          .where((i) => i.isPhoto)
          .toList();

      final vm = PhotoViewerViewModel(
        vaultRepository: repo,
        boxId: 'box-manga',
        photos: photos,
        initialIndex: 0,
      );
      addTearDown(vm.dispose);

      await expectLater(vm.loadPhotoBytes(photos.first), throwsStateError);
      final bytes = await vm.loadPhotoBytes(photos.first);
      expect(bytes, isNotEmpty);
    });

    test('zeroizes cached photo buffers on lock', () async {
      final repo = MockVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'Photos',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final photoBytes = Uint8List.fromList([
        0x89,
        0x50,
        0x4E,
        0x47,
        1,
        2,
        3,
        4,
      ]);
      final photo = VaultItem(
        id: 'photo-1',
        parentFolderId: null,
        kind: VaultItemKind.photo,
        name: 'pic.png',
        mimeType: 'image/png',
        sizeBytes: photoBytes.length,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      repo.bytesByItem[photo.id] = photoBytes;

      final vm = PhotoViewerViewModel(
        vaultRepository: repo,
        boxId: box.id,
        photos: [photo],
        initialIndex: 0,
      );
      addTearDown(vm.dispose);
      final loaded = await vm.loadPhotoBytes(photo);
      expect(loaded.any((b) => b != 0), isTrue);

      await repo.lockBox(box.id);
      expect(loaded.every((b) => b == 0), isTrue);
    });

    test('zeroizes evicted in-flight photo buffers', () async {
      final repo = MockVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'Photos',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final photos = [
        for (var i = 0; i < 10; i++)
          VaultItem(
            id: 'p-$i',
            parentFolderId: null,
            kind: VaultItemKind.photo,
            name: 'p$i.png',
            mimeType: 'image/png',
            sizeBytes: 8,
            createdAt: DateTime.utc(2026),
            hasThumbnail: false,
          ),
      ];
      for (var i = 0; i < 10; i++) {
        repo.bytesByItem['p-$i'] = Uint8List.fromList([
          0x89,
          0x50,
          0x4E,
          0x47,
          i + 1,
        ]);
      }
      final slowGate = Completer<void>();
      repo.itemGates['p-0'] = slowGate;

      final vm = PhotoViewerViewModel(
        vaultRepository: repo,
        boxId: box.id,
        photos: photos,
        initialIndex: 2,
      );
      addTearDown(vm.dispose);

      final evictedLoad = vm.loadPhotoBytes(photos[0]);
      for (var i = 1; i <= 8; i++) {
        await vm.loadPhotoBytes(photos[i]);
      }
      slowGate.complete();
      await expectLater(evictedLoad, throwsStateError);
      expect(repo.bytesByItem['p-0']!.every((b) => b == 0), isTrue);
    });
  });

  group('VisionOverlayController', () {
    test(
      'probes capabilities with caching and discards stale rapid-swipe probes',
      () async {
        final api = _FakeVisionAppleMediaApi();
        final controller = VisionOverlayController(
          platformBridge: TamalockPlatformBridge(
            appleMedia: AppleMediaClient(api: api),
          ),
        );
        addTearDown(controller.dispose);

        final staleGate = Completer<Uint8List?>();
        final staleFuture = controller.probe(
          cacheKey: 'img-stale',
          loadImageBytes: () => staleGate.future,
        );
        await controller.probe(
          cacheKey: 'img-current',
          loadImageBytes: () async => Uint8List.fromList([1, 2, 3]),
        );
        expect(controller.hasSubject, isTrue);
        expect(controller.hasText, isFalse);
        expect(api.detectCalls, 1);

        staleGate.complete(Uint8List.fromList([9, 9, 9]));
        await staleFuture;
        expect(api.detectCalls, 1);
        expect(controller.hasSubject, isTrue);

        controller.clearCache();
        expect(controller.hasAnyCapability, isFalse);
        await controller.probe(
          cacheKey: 'img-current',
          loadImageBytes: () async => Uint8List.fromList([1, 2, 3]),
        );
        expect(api.detectCalls, 2);
      },
    );

    testWidgets('toggles lasso and liveText modes and clears on lockout', (
      tester,
    ) async {
      final api = _FakeVisionAppleMediaApi();
      final stageKey = GlobalKey();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(key: stageKey, width: 200, height: 300),
        ),
      );

      final controller = VisionOverlayController(
        platformBridge: TamalockPlatformBridge(
          appleMedia: AppleMediaClient(api: api),
        ),
      );
      addTearDown(controller.dispose);

      expect(
        await controller.toggle(
          mode: VisionOverlayMode.subjectLift,
          stageKey: stageKey,
          loadImageBytes: () async => Uint8List.fromList([1, 2, 3]),
        ),
        isNull,
      );
      expect(controller.isLassoActive, isTrue);

      // Toggling same mode dismisses overlay.
      expect(
        await controller.toggle(
          mode: VisionOverlayMode.subjectLift,
          stageKey: stageKey,
          loadImageBytes: () async => Uint8List.fromList([1, 2, 3]),
        ),
        isNull,
      );
      expect(controller.isActive, isFalse);
      expect(api.dismissCalls, greaterThanOrEqualTo(1));

      api.nextStatus = 'no_content';
      final err = await controller.toggle(
        mode: VisionOverlayMode.liveText,
        stageKey: stageKey,
        loadImageBytes: () async => Uint8List.fromList([1, 2, 3]),
      );
      expect(err, contains('No selectable text'));
      expect(controller.isLiveTextActive, isFalse);

      api.nextStatus = 'active';
      await controller.toggle(
        mode: VisionOverlayMode.liveText,
        stageKey: stageKey,
        loadImageBytes: () async => Uint8List.fromList([1, 2, 3]),
      );
      expect(controller.isLiveTextActive, isTrue);

      controller.clearCache();
      expect(controller.isActive, isFalse);
      expect(controller.hasAnyCapability, isFalse);
    });
  });

  group('PhotoViewerView, MediaGalleryView & MangaReaderView Widgets', () {
    testWidgets(
      'PhotoViewerView uses ZoomableMediaViewport, locks PageView when zoomed, and has zero filmstrip',
      (tester) async {
        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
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
          wrapGlass(
            PhotoViewerView(
              vaultRepository: repo,
              boxId: 'box-manga',
              photos: photos,
              initialIndex: 0,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('1 / ${photos.length}'), findsOneWidget);
        expect(find.byType(ZoomableMediaViewport), findsOneWidget);

        PageView pager() => tester.widget<PageView>(find.byType(PageView));
        expect(pager().physics, isA<BouncingScrollPhysics>());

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
        addTearDown(repo.dispose);
        await repo.initialize();
        final mixed = (await repo.listItems(boxId: 'box-manga'))
            .where((i) => i.isPhoto || i.isVideo)
            .toList();
        final firstPhotoIdx = mixed.indexWhere((i) => i.isPhoto);

        await tester.pumpWidget(
          wrapGlass(
            MediaGalleryView(
              vaultRepository: repo,
              boxId: 'box-manga',
              items: mixed,
              initialIndex: firstPhotoIdx,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('${firstPhotoIdx + 1} / ${mixed.length}'),
          findsOneWidget,
        );
        expect(find.byType(VideoPlayerView), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'MediaGalleryView preserves mounted PhotoViewerView on zoom change and caches video thumbnail future',
      (tester) async {
        final repo = MockVaultRepository(seeded: true)
          ..defaultThumbnailBytes = base64Decode(kTestPng1x1TransparentBase64);
        addTearDown(repo.dispose);
        await repo.initialize();

        final photoItem = VaultItem(
          id: 'photo-1',
          parentFolderId: null,
          kind: VaultItemKind.photo,
          name: 'one.png',
          mimeType: 'image/png',
          sizeBytes: 64,
          createdAt: DateTime.utc(2026, 1, 1),
          hasThumbnail: true,
        );
        final videoItem = VaultItem(
          id: 'video-1',
          parentFolderId: null,
          kind: VaultItemKind.video,
          name: 'two.mp4',
          mimeType: 'video/mp4',
          sizeBytes: 128,
          createdAt: DateTime.utc(2026, 1, 2),
          hasThumbnail: true,
        );

        await tester.pumpWidget(
          wrapGlass(
            MediaGalleryView(
              vaultRepository: repo,
              boxId: 'box-manga',
              items: [photoItem, videoItem],
              initialIndex: 0,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final photoStateBefore = tester.state(find.byType(PhotoViewerView));
        final photoWidget = tester.widget<PhotoViewerView>(
          find.byType(PhotoViewerView),
        );
        photoWidget.onZoomChanged?.call(true);
        await tester.pump();
        expect(
          identical(
            photoStateBefore,
            tester.state(find.byType(PhotoViewerView)),
          ),
          isTrue,
        );

        photoWidget.onZoomChanged?.call(false);
        await tester.pump();
        photoWidget.onNavigateNext?.call();
        await tester.pumpAndSettle();

        final loadsAfterFirstShow = repo.thumbnailLoadCounts['video-1'] ?? 0;
        expect(loadsAfterFirstShow, 1);

        await tester.pumpWidget(
          wrapGlass(
            MediaGalleryView(
              vaultRepository: repo,
              boxId: 'box-manga',
              items: [photoItem, videoItem],
              initialIndex: 0,
            ),
          ),
        );
        await tester.pump();
        expect(repo.thumbnailLoadCounts['video-1'], loadsAfterFirstShow);
      },
    );

    testWidgets(
      'PhotoViewerView & MangaReaderView render cleanly in Tabletop & Book Pose',
      (WidgetTester tester) async {
        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final items = await repo.listItems(boxId: 'box-manga');
        final comic = items.firstWhere((i) => i.isComic);
        final photos = items.where((i) => i.isPhoto).toList();

        const tabletop = FoldPostureGeometry(
          posture: FoldPosture.tabletop,
          hingeBounds: ui.Rect.fromLTWH(0, 437, 626, 16),
        );
        const book = FoldPostureGeometry(
          posture: FoldPosture.bookHalfOpened,
          hingeBounds: ui.Rect.fromLTWH(437, 0, 16, 626),
        );

        tester.view.physicalSize = const Size(626, 890);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme(),
            home: PhotoViewerView(
              vaultRepository: repo,
              boxId: 'box-manga',
              photos: photos,
              initialIndex: 0,
              postureOverride: tabletop,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('DETAILS'), findsOneWidget);
        expect(find.bySemanticsLabel('Back'), findsOneWidget);
        await tester.tapAt(const Offset(313, 220));
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('Back'), findsNothing);
        await tester.tapAt(const Offset(313, 220));
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('Back'), findsOneWidget);
        expect(tester.takeException(), isNull);

        tester.view.physicalSize = const Size(890, 626);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme(),
            home: MangaReaderView(
              vaultRepository: repo,
              preferencesRepository: prefs,
              boxId: 'box-manga',
              item: comic,
              postureOverride: book,
              useNativeContextMenu: false,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Blame! Vol. 01'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'PhotoViewerView reserves full aspect-ratio Hero rect while loading, uses ResizeImage at 1.0x and MemoryImage when zoomed, and zeroizes thumbnails',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final pngBytes = base64Decode(kTestPng1x1TransparentBase64);
        final thumbBytes = Uint8List.fromList(pngBytes);
        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();

        final gate = Completer<void>();
        final photo = VaultItem(
          id: 'hero-photo-1',
          parentFolderId: null,
          kind: VaultItemKind.photo,
          name: 'Portrait.png',
          mimeType: 'image/png',
          sizeBytes: pngBytes.length,
          createdAt: DateTime.utc(2026, 1, 1),
          width: 1000,
          height: 2000,
          hasThumbnail: true,
        );
        repo
          ..itemGates[photo.id] = gate
          ..bytesByItem[photo.id] = Uint8List.fromList(pngBytes)
          ..thumbsByItem[photo.id] = thumbBytes;

        await tester.pumpWidget(
          wrapGlass(
            PhotoViewerView(
              vaultRepository: repo,
              boxId: 'box-manga',
              photos: [photo],
              initialIndex: 0,
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        final heroSize = tester.getSize(find.byType(Hero));
        expect(heroSize.width, closeTo(400.0, 1.0));
        expect(heroSize.height, closeTo(800.0, 1.0));

        gate.complete();
        await tester.pumpAndSettle();
        for (var i = 0; i < 40; i++) {
          if (find.byType(Image).evaluate().length == 1) break;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }

        Image displayedImage() => tester.widget<Image>(find.byType(Image));
        final unzoomedProvider = displayedImage().image;
        expect(unzoomedProvider, isA<ResizeImage>());
        expect((unzoomedProvider as ResizeImage).policy, ResizeImagePolicy.fit);
        expect(displayedImage().filterQuality, FilterQuality.low);

        final center = tester.getCenter(find.byType(ZoomableMediaViewport));
        await tester.tapAt(center);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(center);
        await tester.pumpAndSettle();

        expect(displayedImage().image, isA<MemoryImage>());
        expect(displayedImage().filterQuality, FilterQuality.medium);

        // Dispose widget tree and verify cached thumbnail buffer was zeroized.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(thumbBytes.every((b) => b == 0), isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'PhotoViewerView Hero flight reuses cached grid thumbnail with zero black flash on frame 0 and mid-flight decode',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          PaintingBinding.instance.imageCache.clear();
          PaintingBinding.instance.imageCache.clearLiveImages();
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final pngBytes = base64Decode(kTestPng1x1TransparentBase64);
        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();

        final gate = Completer<void>();
        final photo = VaultItem(
          id: 'hero-flash-photo-1',
          parentFolderId: null,
          kind: VaultItemKind.photo,
          name: 'FlashCheck.png',
          mimeType: 'image/png',
          sizeBytes: pngBytes.length,
          createdAt: DateTime.utc(2026, 1, 1),
          width: 1000,
          height: 2000,
          hasThumbnail: true,
        );
        repo
          ..itemGates[photo.id] = gate
          ..bytesByItem[photo.id] = Uint8List.fromList(pngBytes)
          ..thumbsByItem[photo.id] = Uint8List.fromList(pngBytes);

        final navKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          GlassTheme(
            data: const GlassThemeData(),
            child: MaterialApp(
              navigatorKey: navKey,
              theme: AppTheme.darkTheme(),
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 200,
                    child: BrowserMasonryTile(
                      boxId: 'box-manga',
                      item: photo,
                      selected: false,
                      selectionMode: false,
                      loadThumbnail: (id) =>
                          repo.loadThumbnail('box-manga', id),
                      onTap: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _waitForDecodedRawImage(tester);

        // Confirm the grid tile populated the shared thumbnail texture.
        expect(
          tester
              .widgetList<RawImage>(find.byType(RawImage))
              .any((img) => img.image != null),
          isTrue,
        );

        unawaited(
          navKey.currentState!.push<void>(
            PageRouteBuilder<void>(
              opaque: false,
              barrierColor: Colors.transparent,
              transitionDuration: const Duration(milliseconds: 300),
              reverseTransitionDuration: const Duration(milliseconds: 260),
              pageBuilder: (_, _, _) => PhotoViewerView(
                vaultRepository: repo,
                boxId: 'box-manga',
                photos: [photo],
                initialIndex: 0,
              ),
              transitionsBuilder: (_, _, _, child) => child,
            ),
          ),
        );

        // Frame 0 and mid-flight while full bytes are still gated.
        await tester.pump();
        expect(
          find.byWidgetPredicate(
            (w) => w is ColoredBox && w.color == const Color(0xFF12151E),
          ),
          findsNothing,
        );
        expect(
          tester
              .widgetList<RawImage>(find.byType(RawImage))
              .any((img) => img.image != null),
          isTrue,
        );

        await tester.pump(const Duration(milliseconds: 50));
        expect(
          find.byWidgetPredicate(
            (w) => w is ColoredBox && w.color == const Color(0xFF12151E),
          ),
          findsNothing,
        );
        expect(
          tester
              .widgetList<RawImage>(find.byType(RawImage))
              .any((img) => img.image != null),
          isTrue,
        );

        // Resolve full bytes mid-flight before ResizeImage finishes decoding.
        gate.complete();
        await tester.pump();
        final midFlightImages = tester
            .widgetList<RawImage>(find.byType(RawImage))
            .toList();
        expect(midFlightImages, isNotEmpty);
        expect(midFlightImages.every((img) => img.image != null), isTrue);

        await tester.pumpAndSettle();
        await _waitForDecodedRawImage(tester);
        final settledImage = tester.widget<Image>(find.byType(Image));
        expect(settledImage.image, isA<ResizeImage>());
        expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'PhotoViewerView keeps cached thumbnail visible on frame 0 when full bytes resolve immediately',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          PaintingBinding.instance.imageCache.clear();
          PaintingBinding.instance.imageCache.clearLiveImages();
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final pngBytes = base64Decode(kTestPng1x1TransparentBase64);
        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();

        final photo = VaultItem(
          id: 'hero-flash-photo-2',
          parentFolderId: null,
          kind: VaultItemKind.photo,
          name: 'Immediate.png',
          mimeType: 'image/png',
          sizeBytes: pngBytes.length,
          createdAt: DateTime.utc(2026, 1, 1),
          width: 1000,
          height: 2000,
          hasThumbnail: true,
        );
        repo
          ..bytesByItem[photo.id] = Uint8List.fromList(pngBytes)
          ..thumbsByItem[photo.id] = Uint8List.fromList(pngBytes);

        final navKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          GlassTheme(
            data: const GlassThemeData(),
            child: MaterialApp(
              navigatorKey: navKey,
              theme: AppTheme.darkTheme(),
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 200,
                    child: BrowserMasonryTile(
                      boxId: 'box-manga',
                      item: photo,
                      selected: false,
                      selectionMode: false,
                      loadThumbnail: (id) =>
                          repo.loadThumbnail('box-manga', id),
                      onTap: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _waitForDecodedRawImage(tester);

        unawaited(
          navKey.currentState!.push<void>(
            PageRouteBuilder<void>(
              opaque: false,
              barrierColor: Colors.transparent,
              transitionDuration: const Duration(milliseconds: 300),
              reverseTransitionDuration: const Duration(milliseconds: 260),
              pageBuilder: (_, _, _) => PhotoViewerView(
                vaultRepository: repo,
                boxId: 'box-manga',
                photos: [photo],
                initialIndex: 0,
              ),
              transitionsBuilder: (_, _, _, child) => child,
            ),
          ),
        );

        await tester.pump();
        await tester.pump();
        final frameImages = tester
            .widgetList<RawImage>(find.byType(RawImage))
            .toList();
        expect(frameImages, isNotEmpty);
        expect(frameImages.every((img) => img.image != null), isTrue);

        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'VaultComicPageWidgetSource renders error tile with Retry instead of fake synthetic card',
      (WidgetTester tester) async {
        var attempts = 0;
        final source = VaultComicPageWidgetSource(
          _CallbackComicPageSource(
            onLoad: (_) async {
              attempts++;
              return attempts == 1 ? Uint8List(0) : kTestPng1x1;
            },
          ),
        );
        await tester.pumpWidget(
          wrapGlass(
            Scaffold(
              body: Builder(builder: (ctx) => source.buildPageWidget(ctx, 0)!),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Failed to load page 1'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);

        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(attempts, 2);
        expect(find.byType(Image), findsOneWidget);
      },
    );

    test(
      'NativePageContextMenuRegistry instances are isolated from each other',
      () {
        final a = NativePageContextMenuRegistry();
        final b = NativePageContextMenuRegistry();
        final tokenA = Object();
        a.register(
          0,
          token: tokenA,
          actions: const [],
          resolveRect: () => const Rect.fromLTWH(0, 0, 100, 100),
        );
        expect(a.regionCountForTesting, 1);
        expect(b.regionCountForTesting, 0);
      },
    );
  });
}

final class _CallbackComicPageSource extends ComicPageSource {
  _CallbackComicPageSource({required this.onLoad});

  final Future<Uint8List?> Function(int index) onLoad;

  @override
  String get title => 'Test Comic';

  @override
  List<ComicPageMeta> get pages => const [
    ComicPageMeta(index: 0, label: 'Page 1'),
  ];

  @override
  List<ComicChapter> get chapters => const [];

  @override
  int get pageCount => 1;

  @override
  Future<Uint8List?> loadPageBytes(int pageIndex) => onLoad(pageIndex);
}

class _FakeVisionAppleMediaApi extends AppleMediaApi {
  int detectCalls = 0;
  int dismissCalls = 0;
  String nextStatus = 'active';

  @override
  Future<HostComicSessionManifest> openComicSession(
    String boxId,
    String itemId,
  ) async => throw UnimplementedError();

  @override
  Future<Uint8List> readComicPage(String sessionId, int pageIndex) async =>
      throw UnimplementedError();

  @override
  Future<void> closeComicSession(String sessionId) async {}

  @override
  Future<HostPdfDocumentInfo?> pdfOpenFromBytes(Uint8List bytes) async => null;

  @override
  Future<Uint8List?> pdfRenderPage(
    String sessionId,
    int pageIndex,
    int maxPixelDimension,
  ) async => null;

  @override
  Future<void> pdfClose(String sessionId) async {}

  @override
  Future<void> setPageContextMenus(
    List<HostPageContextMenuRegion> regions,
  ) async {}

  @override
  Future<String> visionPresentOverlay(
    Uint8List bytes,
    double x,
    double y,
    double width,
    double height,
    String mode,
  ) async => nextStatus;

  @override
  Future<HostVisionCapabilities> visionDetectCapabilities(
    Uint8List bytes,
  ) async {
    detectCalls++;
    return HostVisionCapabilities(hasSubject: true, hasText: false);
  }

  @override
  Future<void> visionDismissOverlay() async {
    dismissCalls++;
  }
}
