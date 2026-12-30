import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:manga_reader_kit/manga_reader_kit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/features/box_browser/browser_item_cards.dart';
import 'package:tamalock/features/manga_reader/manga_reader_controller.dart';
import 'package:tamalock/features/manga_reader/manga_reader_model.dart';
import 'package:tamalock/features/manga_reader/manga_reader_view.dart';
import 'package:tamalock/features/manga_reader/native_page_context_menu.dart';
import 'package:tamalock/features/manga_reader/vault_comic_page_source.dart';
import 'package:tamalock/features/manga_reader/vault_comic_page_widget_source.dart';
import 'package:tamalock/features/media_gallery/media_gallery_view.dart';
import 'package:tamalock/features/media_playback/video_player/video_player_view.dart';
import 'package:tamalock/features/photo_viewer/photo_viewer_controller.dart';
import 'package:tamalock/features/photo_viewer/photo_viewer_model.dart';
import 'package:tamalock/features/photo_viewer/photo_viewer_view.dart';
import 'package:tamalock/features/settings/preferences_controller.dart';
import 'package:tamalock/features/vault/box_catalog_controller.dart';
import 'package:tamalock/features/vault/vault_comic_service.dart';
import 'package:tamalock/features/vault/vault_media_data_service.dart';
import 'package:tamalock/features/vault/vault_providers.dart';
import 'package:tamalock/features/vault/vision_overlay_controller.dart';
import 'package:tamalock/features/vault/vision_overlay_model.dart';
import 'package:tamalock/platform/generated/apple_media_api.g.dart';
import 'package:tamalock/platform/tamalock_platform_bridge.dart';
import 'package:tamalock/i18n/strings.g.dart';
import 'package:tamalock/shared/theme.dart';

import '../fakes/test_media_fixtures.dart';
import '../fakes/test_vault_harness.dart';

Future<T> _waitUntilState<T>(
  ProviderContainer container,
  ProviderListenable<T> provider,
  bool Function(T state) predicate,
) async {
  final current = container.read(provider);
  if (predicate(current)) return current;
  final c = Completer<T>();
  final sub = container.listen<T>(provider, (_, next) {
    if (predicate(next) && !c.isCompleted) {
      c.complete(next);
    }
  });
  try {
    return await c.future.timeout(const Duration(seconds: 2));
  } finally {
    sub.close();
  }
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

Uint8List _buildTest24PageCbz({String title = 'Blame! Vol. 01'}) {
  final files = <String, Uint8List>{
    'ComicInfo.xml': Uint8List.fromList(
      utf8.encode('<ComicInfo><Title>$title</Title></ComicInfo>'),
    ),
  };
  for (var ch = 1; ch <= 3; ch++) {
    for (var p = 1; p <= 8; p++) {
      final page = p.toString().padLeft(2, '0');
      files['ch0$ch/$page.png'] = kTestPng1x1;
    }
  }
  return buildMinimalTestZip(files);
}

Widget _wrapContainerGlass(
  Widget child, {
  required ProviderContainer container,
  GlobalKey<NavigatorState>? navigatorKey,
  List<ui.DisplayFeature>? displayFeatures,
}) {
  final home = displayFeatures == null
      ? child
      : Builder(
          builder: (ctx) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(displayFeatures: displayFeatures),
            child: child,
          ),
        );
  return UncontrolledProviderScope(
    container: container,
    child: TranslationProvider(
      child: GlassTheme(
        data: const GlassThemeData(
          profile: GlassOpticalProfile.regular,
          respectSystemAccessibility: true,
          accentColor: AppTheme.accentBlue,
        ),
        child: MaterialApp(
          navigatorKey: navigatorKey,
          themeMode: ThemeMode.dark,
          theme: AppTheme.lightTheme(),
          darkTheme: AppTheme.darkTheme(),
          home: home,
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MangaReaderController & VaultComicPageSource', () {
    test(
      'persists global defaults and per-book CRDT bookmarks/wide spreads',
      () async {
        final env = createTestVaultEnv();
        final seeded = await seedTestVault(env);
        final comic = await env.importBytes(
          boxId: seeded.primaryBox.id,
          name: 'blame_vol_01.cbz',
          bytes: _buildTest24PageCbz(),
          kind: VaultItemKind.comic,
          mimeType: 'application/vnd.comicbook+zip',
        );

        final args = MangaReaderArgs(boxId: seeded.primaryBox.id, item: comic);
        final sub = env.container.listen(
          mangaReaderControllerProvider(args),
          (_, _) {},
        );
        addTearDown(sub.close);
        final controller = env.container.read(
          mangaReaderControllerProvider(args).notifier,
        );
        await _waitUntilState(
          env.container,
          mangaReaderControllerProvider(args),
          (s) => !s.isLoading,
        );

        expect(controller.source?.pageCount, 24);
        expect(controller.source?.chapters.length, 3);
        await controller.toggleBookmark(7);
        expect(
          env.container
              .read(mangaReaderControllerProvider(args))
              .bookmarks
              .any((b) => b.pageIndex == 7),
          isTrue,
        );

        await controller.toggleWideSpread(9);
        expect(
          env.container
              .read(mangaReaderControllerProvider(args))
              .wideSpreadPages
              .contains(9),
          isTrue,
        );

        await controller.setPageGridColumns(8);
        expect(
          env.container
              .read(preferencesControllerProvider)
              .mangaPagesGridColumns,
          8,
        );
        controller.settingsController.setBackdrop(ReaderBackdrop.sepia);
        expect(
          env.container.read(preferencesControllerProvider).readerDefaultsJson,
          contains('sepia'),
        );
      },
    );

    test('debounces rapid manga page turns and flushes on dispose', () async {
      final env = createTestVaultEnv();
      final seeded = await seedTestVault(env);
      final comic = await env.importBytes(
        boxId: seeded.primaryBox.id,
        name: 'chapter_24.cbz',
        bytes: _buildTest24PageCbz(),
        kind: VaultItemKind.comic,
        mimeType: 'application/vnd.comicbook+zip',
      );
      final args = MangaReaderArgs(boxId: seeded.primaryBox.id, item: comic);
      final sub = env.container.listen(
        mangaReaderControllerProvider(args),
        (_, _) {},
      );
      final controller = env.container.read(
        mangaReaderControllerProvider(args).notifier,
      );

      await _waitUntilState(
        env.container,
        mangaReaderControllerProvider(args),
        (s) => !s.isLoading,
      );
      final revBefore = env.container
          .read(boxCatalogControllerProvider)
          .metadataRevision(seeded.primaryBox.id);
      controller.onPageChanged(5);
      controller.onPageChanged(6);
      controller.onPageChanged(7);
      expect(
        env.container
            .read(boxCatalogControllerProvider)
            .metadataRevision(seeded.primaryBox.id),
        revBefore,
      );

      // Closing the only listener disposes the auto-dispose controller and flushes progress.
      sub.close();
      await _waitUntilState(
        env.container,
        boxCatalogControllerProvider,
        (s) => s.metadataRevision(seeded.primaryBox.id) > revBefore,
      );
      final updated = (await env.items.listItems(boxId: seeded.primaryBox.id))
          .firstWhere((i) => i.id == comic.id);
      expect(updated.comicProgress?.pageIndex, 7);
    });

    test('VaultComicPageSource zeroizes evicted, cleared, and post-close page buffers', () async {
      final pagesByIndex = <int, Uint8List>{
        for (var i = 0; i < 16; i++)
          i: Uint8List.fromList([i + 1, i + 2, i + 3]),
      };
      final lateGate = Completer<void>();
      final env = createTestVaultEnv(
        extraOverrides: [
          vaultComicServiceProvider.overrideWith(
            (ref) => _FaultyVaultComicService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              comicPagesByIndex: pagesByIndex,
              pageGates: {15: lateGate},
            ),
          ),
        ],
      );
      await env.initialize();
      final pagesMeta = [
        for (var i = 0; i < 16; i++)
          ComicPageMeta(index: i, label: '${i + 1}', width: 100, height: 150),
      ];

      final source = VaultComicPageSource(
        comicService: env.comics,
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
      final p14 = pagesByIndex[14]!;
      source.clearCache();
      expect(p14.every((b) => b == 0), isTrue);

      lateGate.complete();
      expect(await lateFuture, isNull);
      expect(pagesByIndex[15]!.every((b) => b == 0), isTrue);
    });
  });

  group('PhotoViewerController', () {
    test('resolves collections for current photo', () async {
      final env = createTestVaultEnv();
      final seeded = await seedTestVault(env);
      final favorites = await env.items.createCollection(
        boxId: seeded.primaryBox.id,
        name: 'Favorites',
      );
      await env.items.setItemsInCollection(
        boxId: seeded.primaryBox.id,
        itemIds: [seeded.photo.id],
        collectionId: favorites.id,
        member: true,
      );

      final args = PhotoViewerArgs(
        boxId: seeded.primaryBox.id,
        photoIds: [seeded.photo.id],
        initialIndex: 0,
      );
      final sub = env.container.listen(
        photoViewerControllerProvider(args),
        (_, _) {},
      );
      addTearDown(sub.close);
      final controller = env.container.read(
        photoViewerControllerProvider(args).notifier,
      );
      final state = env.container.read(photoViewerControllerProvider(args));

      expect(state.currentPhoto, isNotNull);
      expect(
        controller.collectionNamesFor(state.currentPhoto!),
        contains('Favorites'),
      );
    });

    test('evicts failed load futures from cache so retry succeeds', () async {
      var failedOnce = false;
      final env = createTestVaultEnv(
        extraOverrides: [
          vaultMediaDataServiceProvider.overrideWith(
            (ref) => _FaultyVaultMediaDataService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              onReadItemBytes: (boxId, itemId, maxPlaintextBytes) async {
                if (!failedOnce) {
                  failedOnce = true;
                  throw StateError('transient read failure');
                }
                return Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
              },
            ),
          ),
        ],
      );
      final seeded = await seedTestVault(env);

      final args = PhotoViewerArgs(
        boxId: seeded.primaryBox.id,
        photoIds: [seeded.photo.id],
        initialIndex: 0,
      );
      final sub = env.container.listen(
        photoViewerControllerProvider(args),
        (_, _) {},
      );
      addTearDown(sub.close);
      final controller = env.container.read(
        photoViewerControllerProvider(args).notifier,
      );

      await expectLater(
        controller.loadPhotoBytes(seeded.photo),
        throwsStateError,
      );
      final bytes = await controller.loadPhotoBytes(seeded.photo);
      expect(bytes, isNotEmpty);
    });

    test('zeroizes cached photo buffers on lock', () async {
      final bytesByItem = <String, Uint8List>{};
      final env = createTestVaultEnv(
        extraOverrides: [
          vaultMediaDataServiceProvider.overrideWith(
            (ref) => _FaultyVaultMediaDataService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              bytesByItem: bytesByItem,
            ),
          ),
        ],
      );
      await env.initialize();
      final box = await env.catalog.createBox(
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
      final photo = await env.importBytes(
        boxId: box.id,
        name: 'pic.png',
        bytes: kTestPng1x1,
        kind: VaultItemKind.photo,
        mimeType: 'image/png',
        width: 1,
        height: 1,
      );
      bytesByItem[photo.id] = photoBytes;

      final args = PhotoViewerArgs(
        boxId: box.id,
        photoIds: [photo.id],
        initialIndex: 0,
      );
      final sub = env.container.listen(
        photoViewerControllerProvider(args),
        (_, _) {},
      );
      addTearDown(sub.close);
      final controller = env.container.read(
        photoViewerControllerProvider(args).notifier,
      );
      final loaded = await controller.loadPhotoBytes(photo);
      expect(loaded.any((b) => b != 0), isTrue);

      await env.catalog.lockBox(box.id);
      expect(loaded.every((b) => b == 0), isTrue);
    });

    test('zeroizes evicted in-flight photo buffers', () async {
      final bytesByItem = <String, Uint8List>{};
      final itemGates = <String, Completer<void>>{};
      final env = createTestVaultEnv(
        extraOverrides: [
          vaultMediaDataServiceProvider.overrideWith(
            (ref) => _FaultyVaultMediaDataService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              bytesByItem: bytesByItem,
              itemGates: itemGates,
            ),
          ),
        ],
      );
      await env.initialize();
      final box = await env.catalog.createBox(
        name: 'Photos',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final photos = <VaultItem>[];
      for (var i = 0; i < 10; i++) {
        final item = await env.importBytes(
          boxId: box.id,
          name: 'p$i.png',
          bytes: [...kTestPng1x1, i + 1],
          kind: VaultItemKind.photo,
          mimeType: 'image/png',
          width: 1,
          height: 1,
        );
        photos.add(item);
        bytesByItem[item.id] = Uint8List.fromList([
          0x89,
          0x50,
          0x4E,
          0x47,
          i + 1,
        ]);
      }
      final slowGate = Completer<void>();
      itemGates[photos[0].id] = slowGate;

      final args = PhotoViewerArgs(
        boxId: box.id,
        photoIds: [for (final p in photos) p.id],
        initialIndex: 2,
      );
      final sub = env.container.listen(
        photoViewerControllerProvider(args),
        (_, _) {},
      );
      addTearDown(sub.close);
      final controller = env.container.read(
        photoViewerControllerProvider(args).notifier,
      );

      final evictedLoad = controller.loadPhotoBytes(photos[0]);
      for (var i = 1; i <= 8; i++) {
        await controller.loadPhotoBytes(photos[i]);
      }
      slowGate.complete();
      await expectLater(evictedLoad, throwsStateError);
      expect(bytesByItem[photos[0].id]!.every((b) => b == 0), isTrue);
    });
  });

  group('VisionOverlayController', () {
    test(
      'probes capabilities with caching and discards stale rapid-swipe probes',
      () async {
        final api = _FakeVisionAppleMediaApi();
        final container = ProviderContainer(
          overrides: [
            platformBridgeProvider.overrideWithValue(
              TamalockPlatformBridge(appleMedia: AppleMediaClient(api: api)),
            ),
          ],
        );
        addTearDown(container.dispose);
        const args = VisionOverlayArgs(cacheNamespace: 'probe-test');
        final sub = container.listen(
          visionOverlayControllerProvider(args),
          (_, _) {},
        );
        addTearDown(sub.close);
        final controller = container.read(
          visionOverlayControllerProvider(args).notifier,
        );

        final staleGate = Completer<Uint8List?>();
        final staleFuture = controller.probe(
          cacheKey: 'img-stale',
          loadImageBytes: () => staleGate.future,
        );
        await controller.probe(
          cacheKey: 'img-current',
          loadImageBytes: () async => Uint8List.fromList([1, 2, 3]),
        );
        expect(
          container.read(visionOverlayControllerProvider(args)).hasSubject,
          isTrue,
        );
        expect(
          container.read(visionOverlayControllerProvider(args)).hasText,
          isFalse,
        );
        expect(api.detectCalls, 1);

        staleGate.complete(Uint8List.fromList([9, 9, 9]));
        await staleFuture;
        expect(api.detectCalls, 1);
        expect(
          container.read(visionOverlayControllerProvider(args)).hasSubject,
          isTrue,
        );

        controller.clearCache();
        expect(
          container
              .read(visionOverlayControllerProvider(args))
              .hasAnyCapability,
          isFalse,
        );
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
      final container = ProviderContainer(
        overrides: [
          platformBridgeProvider.overrideWithValue(
            TamalockPlatformBridge(appleMedia: AppleMediaClient(api: api)),
          ),
        ],
      );
      addTearDown(container.dispose);
      const args = VisionOverlayArgs(cacheNamespace: 'toggle-test');
      final sub = container.listen(
        visionOverlayControllerProvider(args),
        (_, _) {},
      );
      addTearDown(sub.close);
      final stageKey = GlobalKey();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(key: stageKey, width: 200, height: 300),
          ),
        ),
      );

      final controller = container.read(
        visionOverlayControllerProvider(args).notifier,
      );

      expect(
        await controller.toggle(
          mode: VisionOverlayMode.subjectLift,
          stageKey: stageKey,
          loadImageBytes: () async => Uint8List.fromList([1, 2, 3]),
        ),
        isNull,
      );
      expect(
        container.read(visionOverlayControllerProvider(args)).isLassoActive,
        isTrue,
      );

      // Toggling same mode dismisses overlay.
      expect(
        await controller.toggle(
          mode: VisionOverlayMode.subjectLift,
          stageKey: stageKey,
          loadImageBytes: () async => Uint8List.fromList([1, 2, 3]),
        ),
        isNull,
      );
      expect(
        container.read(visionOverlayControllerProvider(args)).isActive,
        isFalse,
      );
      expect(api.dismissCalls, greaterThanOrEqualTo(1));

      api.nextStatus = 'no_content';
      final err = await controller.toggle(
        mode: VisionOverlayMode.liveText,
        stageKey: stageKey,
        loadImageBytes: () async => Uint8List.fromList([1, 2, 3]),
      );
      expect(err, contains('No selectable text'));
      expect(
        container.read(visionOverlayControllerProvider(args)).isLiveTextActive,
        isFalse,
      );

      api.nextStatus = 'active';
      await controller.toggle(
        mode: VisionOverlayMode.liveText,
        stageKey: stageKey,
        loadImageBytes: () async => Uint8List.fromList([1, 2, 3]),
      );
      expect(
        container.read(visionOverlayControllerProvider(args)).isLiveTextActive,
        isTrue,
      );

      controller.clearCache();
      expect(
        container.read(visionOverlayControllerProvider(args)).isActive,
        isFalse,
      );
      expect(
        container.read(visionOverlayControllerProvider(args)).hasAnyCapability,
        isFalse,
      );
    });

    testWidgets(
      'aborts toggle() when box locks during loadImageBytes or presentVisionKitOverlay',
      (tester) async {
        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        final boxId = seeded.primaryBox.id;
        final api = _BlockingVisionAppleMediaApi();
        final container = ProviderContainer(
          overrides: [
            platformBridgeProvider.overrideWithValue(
              TamalockPlatformBridge(appleMedia: AppleMediaClient(api: api)),
            ),
            vaultStoreOverrideProvider.overrideWithValue(env.store),
          ],
        );
        addTearDown(container.dispose);
        await tester.runAsync(
          () => container
              .read(boxCatalogControllerProvider.notifier)
              .initialize(),
        );
        final args = VisionOverlayArgs(boxId: boxId, cacheNamespace: 'lock-v');
        final sub = container.listen(
          visionOverlayControllerProvider(args),
          (_, _) {},
        );
        addTearDown(sub.close);
        final stageKey = GlobalKey();
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: SizedBox(key: stageKey, width: 200, height: 300),
            ),
          ),
        );

        final ctrl = container.read(
          visionOverlayControllerProvider(args).notifier,
        );

        // Case A: lock during loadImageBytes -> presentVisionKitOverlay never called.
        final loadC = Completer<Uint8List?>();
        final toggleA = ctrl.toggle(
          mode: VisionOverlayMode.subjectLift,
          stageKey: stageKey,
          loadImageBytes: () => loadC.future,
        );
        await tester.runAsync(
          () => container
              .read(boxCatalogControllerProvider.notifier)
              .lockBox(boxId),
        );
        loadC.complete(Uint8List.fromList([1, 2, 3]));
        await toggleA;
        expect(api.presentCalls, 0);

        // Case B: lock during presentVisionKitOverlay -> dismiss called again after 'active'.
        await tester.runAsync(
          () => container
              .read(boxCatalogControllerProvider.notifier)
              .unlockBox(boxId: boxId, password: 'pw'),
        );
        final presentEntered = Completer<void>();
        final releasePresent = Completer<String>();
        api.onPresent = () async {
          if (!presentEntered.isCompleted) presentEntered.complete();
          return releasePresent.future;
        };
        final dismissBeforeLock = api.dismissCalls;
        final toggleB = ctrl.toggle(
          mode: VisionOverlayMode.liveText,
          stageKey: stageKey,
          loadImageBytes: () async => Uint8List.fromList([4, 5, 6]),
        );
        await tester.runAsync(() => presentEntered.future);
        await tester.runAsync(
          () => container
              .read(boxCatalogControllerProvider.notifier)
              .lockBox(boxId),
        );
        final dismissDuringLock = api.dismissCalls;
        releasePresent.complete('active');
        await toggleB;
        expect(api.dismissCalls, greaterThan(dismissDuringLock));
        expect(dismissDuringLock, greaterThanOrEqualTo(dismissBeforeLock));
        expect(
          container.read(visionOverlayControllerProvider(args)).activeMode,
          isNull,
        );
      },
    );
  });

  group('PhotoViewerView, MediaGalleryView & MangaReaderView Widgets', () {
    testWidgets(
      'PhotoViewerView uses ZoomableMediaViewport, locks PageView when zoomed, and has zero filmstrip',
      (tester) async {
        final env = createTestVaultEnv();
        final data = await tester.runAsync(() async {
          final seeded = await seedTestVault(env);
          final second = await env.importBytes(
            boxId: seeded.primaryBox.id,
            name: 'Second.png',
            bytes: [...kTestPng1x1, 2],
            kind: VaultItemKind.photo,
            mimeType: 'image/png',
            width: 1,
            height: 1,
          );
          return (boxId: seeded.primaryBox.id, photos: [seeded.photo, second]);
        });

        await tester.pumpWidget(
          _wrapContainerGlass(
            PhotoViewerView(
              boxId: data!.boxId,
              photos: data.photos,
              initialIndex: 0,
            ),
            container: env.container,
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        expect(find.text('1 / ${data.photos.length}'), findsOneWidget);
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
        final env = createTestVaultEnv();
        final data = await tester.runAsync(() async {
          final seeded = await seedTestVault(env);
          final mixed = [seeded.photo, seeded.video];
          return (boxId: seeded.primaryBox.id, mixed: mixed);
        });

        await tester.pumpWidget(
          _wrapContainerGlass(
            MediaGalleryView(
              boxId: data!.boxId,
              items: data.mixed,
              initialIndex: 0,
            ),
            container: env.container,
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        expect(find.text('1 / ${data.mixed.length}'), findsOneWidget);
        expect(find.byType(VideoPlayerView), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'MediaGalleryView preserves mounted PhotoViewerView on zoom change and caches video thumbnail future',
      (tester) async {
        final thumbLoadCounts = <String, int>{};
        final env = createTestVaultEnv(
          extraOverrides: [
            vaultMediaDataServiceProvider.overrideWith(
              (ref) => _FaultyVaultMediaDataService(
                catalog: ref.watch(boxCatalogControllerProvider.notifier),
                bridge: ref.watch(platformBridgeProvider),
                defaultThumbnailBytes: base64Decode(
                  kTestPng1x1TransparentBase64,
                ),
                thumbnailLoadCounts: thumbLoadCounts,
              ),
            ),
          ],
        );
        final pngBytes = base64Decode(kTestPng1x1TransparentBase64);
        final data = await tester.runAsync(() async {
          final seeded = await seedTestVault(env);
          final photoItem = await env.items.importStagedFile(
            boxId: seeded.primaryBox.id,
            file: StagedImportFile(
              path: env.writeTempFile('one.png', [...pngBytes, 11]).path,
              name: 'one.png',
              kind: VaultItemKind.photo,
              mimeType: 'image/png',
              width: 1,
              height: 1,
              thumbnailBytes: Uint8List.fromList(pngBytes),
            ),
          );
          final videoItem = await env.items.importStagedFile(
            boxId: seeded.primaryBox.id,
            file: StagedImportFile(
              path: env.writeTempFile('two.mp4', List<int>.filled(128, 9)).path,
              name: 'two.mp4',
              kind: VaultItemKind.video,
              mimeType: 'video/mp4',
              durationSeconds: 30,
              thumbnailBytes: Uint8List.fromList(pngBytes),
            ),
          );
          return (
            boxId: seeded.primaryBox.id,
            photo: photoItem,
            video: videoItem,
          );
        });

        await tester.pumpWidget(
          _wrapContainerGlass(
            MediaGalleryView(
              boxId: data!.boxId,
              items: [data.photo, data.video],
              initialIndex: 0,
            ),
            container: env.container,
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

        final loadsAfterFirstShow = thumbLoadCounts[data.video.id] ?? 0;
        expect(loadsAfterFirstShow, 1);

        await tester.pumpWidget(
          _wrapContainerGlass(
            MediaGalleryView(
              boxId: data.boxId,
              items: [data.photo, data.video],
              initialIndex: 0,
            ),
            container: env.container,
          ),
        );
        await tester.pump();
        expect(thumbLoadCounts[data.video.id], loadsAfterFirstShow);
      },
    );

    testWidgets(
      'PhotoViewerView & MangaReaderView render cleanly in Tabletop & Book Pose',
      (WidgetTester tester) async {
        final env = createTestVaultEnv();
        final data = await tester.runAsync(() async {
          final seeded = await seedTestVault(env);
          final comic = await env.importBytes(
            boxId: seeded.primaryBox.id,
            name: 'blame_vol_01.cbz',
            bytes: _buildTest24PageCbz(title: 'Blame! Vol. 01'),
            kind: VaultItemKind.comic,
            mimeType: 'application/vnd.comicbook+zip',
          );
          return (
            boxId: seeded.primaryBox.id,
            photos: [seeded.photo],
            comic: comic,
          );
        });

        const tabletopFeatures = [
          ui.DisplayFeature(
            bounds: ui.Rect.fromLTWH(0, 437, 626, 16),
            type: ui.DisplayFeatureType.hinge,
            state: ui.DisplayFeatureState.postureHalfOpened,
          ),
        ];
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
          _wrapContainerGlass(
            PhotoViewerView(
              boxId: data!.boxId,
              photos: data.photos,
              initialIndex: 0,
            ),
            container: env.container,
            displayFeatures: tabletopFeatures,
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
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
          _wrapContainerGlass(
            MangaReaderView(
              boxId: data.boxId,
              item: data.comic,
              postureOverride: book,
            ),
            container: env.container,
          ),
        );
        final comicArgs = MangaReaderArgs(boxId: data.boxId, item: data.comic);
        for (var i = 0; i < 100; i++) {
          await tester.pump();
          final s = env.container.read(
            mangaReaderControllerProvider(comicArgs),
          );
          if (!s.isLoading &&
              find.byType(CircularProgressIndicator).evaluate().isEmpty) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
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
        final bytesByItem = <String, Uint8List>{};
        final thumbsByItem = <String, Uint8List>{};
        final itemGates = <String, Completer<void>>{};
        final env = createTestVaultEnv(
          extraOverrides: [
            vaultMediaDataServiceProvider.overrideWith(
              (ref) => _FaultyVaultMediaDataService(
                catalog: ref.watch(boxCatalogControllerProvider.notifier),
                bridge: ref.watch(platformBridgeProvider),
                bytesByItem: bytesByItem,
                thumbsByItem: thumbsByItem,
                itemGates: itemGates,
              ),
            ),
          ],
        );

        final gate = Completer<void>();
        final data = await tester.runAsync(() async {
          final seeded = await seedTestVault(env);
          final photo = await env.items.importStagedFile(
            boxId: seeded.primaryBox.id,
            file: StagedImportFile(
              path: env.writeTempFile('Portrait.png', pngBytes).path,
              name: 'Portrait.png',
              kind: VaultItemKind.photo,
              mimeType: 'image/png',
              width: 1000,
              height: 2000,
              thumbnailBytes: Uint8List.fromList(pngBytes),
            ),
          );
          itemGates[photo.id] = gate;
          bytesByItem[photo.id] = Uint8List.fromList(pngBytes);
          thumbsByItem[photo.id] = thumbBytes;
          return (boxId: seeded.primaryBox.id, photo: photo);
        });

        await tester.pumpWidget(
          _wrapContainerGlass(
            PhotoViewerView(
              boxId: data!.boxId,
              photos: [data.photo],
              initialIndex: 0,
            ),
            container: env.container,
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

        // Unmount PhotoViewerView while keeping the app-level scope mounted
        // (matching popping the route) and verify cached thumbnail is zeroized.
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: const SizedBox.shrink(),
          ),
        );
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
        final bytesByItem = <String, Uint8List>{};
        final thumbsByItem = <String, Uint8List>{};
        final itemGates = <String, Completer<void>>{};
        final env = createTestVaultEnv(
          extraOverrides: [
            vaultMediaDataServiceProvider.overrideWith(
              (ref) => _FaultyVaultMediaDataService(
                catalog: ref.watch(boxCatalogControllerProvider.notifier),
                bridge: ref.watch(platformBridgeProvider),
                bytesByItem: bytesByItem,
                thumbsByItem: thumbsByItem,
                itemGates: itemGates,
              ),
            ),
          ],
        );

        final gate = Completer<void>();
        final data = await tester.runAsync(() async {
          final seeded = await seedTestVault(env);
          final photo = await env.items.importStagedFile(
            boxId: seeded.primaryBox.id,
            file: StagedImportFile(
              path: env.writeTempFile('FlashCheck.png', pngBytes).path,
              name: 'FlashCheck.png',
              kind: VaultItemKind.photo,
              mimeType: 'image/png',
              width: 1000,
              height: 2000,
              thumbnailBytes: Uint8List.fromList(pngBytes),
            ),
          );
          itemGates[photo.id] = gate;
          bytesByItem[photo.id] = Uint8List.fromList(pngBytes);
          thumbsByItem[photo.id] = Uint8List.fromList(pngBytes);
          return (boxId: seeded.primaryBox.id, photo: photo);
        });

        final navKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          _wrapContainerGlass(
            Scaffold(
              body: Center(
                child: SizedBox(
                  width: 200,
                  child: BrowserMasonryTile(
                    boxId: data!.boxId,
                    item: data.photo,
                    selected: false,
                    selectionMode: false,
                    loadThumbnail: (id) =>
                        env.media.loadThumbnail(data.boxId, id),
                    onTap: () {},
                  ),
                ),
              ),
            ),
            container: env.container,
            navigatorKey: navKey,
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
                boxId: data.boxId,
                photos: [data.photo],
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
        final bytesByItem = <String, Uint8List>{};
        final thumbsByItem = <String, Uint8List>{};
        final env = createTestVaultEnv(
          extraOverrides: [
            vaultMediaDataServiceProvider.overrideWith(
              (ref) => _FaultyVaultMediaDataService(
                catalog: ref.watch(boxCatalogControllerProvider.notifier),
                bridge: ref.watch(platformBridgeProvider),
                bytesByItem: bytesByItem,
                thumbsByItem: thumbsByItem,
              ),
            ),
          ],
        );

        final data = await tester.runAsync(() async {
          final seeded = await seedTestVault(env);
          final photo = await env.items.importStagedFile(
            boxId: seeded.primaryBox.id,
            file: StagedImportFile(
              path: env.writeTempFile('Immediate.png', pngBytes).path,
              name: 'Immediate.png',
              kind: VaultItemKind.photo,
              mimeType: 'image/png',
              width: 1000,
              height: 2000,
              thumbnailBytes: Uint8List.fromList(pngBytes),
            ),
          );
          bytesByItem[photo.id] = Uint8List.fromList(pngBytes);
          thumbsByItem[photo.id] = Uint8List.fromList(pngBytes);
          return (boxId: seeded.primaryBox.id, photo: photo);
        });

        final navKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          _wrapContainerGlass(
            Scaffold(
              body: Center(
                child: SizedBox(
                  width: 200,
                  child: BrowserMasonryTile(
                    boxId: data!.boxId,
                    item: data.photo,
                    selected: false,
                    selectionMode: false,
                    loadThumbnail: (id) =>
                        env.media.loadThumbnail(data.boxId, id),
                    onTap: () {},
                  ),
                ),
              ),
            ),
            container: env.container,
            navigatorKey: navKey,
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
                boxId: data.boxId,
                photos: [data.photo],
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
        final env = createTestVaultEnv();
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
          _wrapContainerGlass(
            Scaffold(
              body: Builder(builder: (ctx) => source.buildPageWidget(ctx, 0)!),
            ),
            container: env.container,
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

    test('VaultComicPageWidgetSource compares delegate identity', () {
      final d1 = _CallbackComicPageSource(onLoad: (_) async => null);
      final d2 = _CallbackComicPageSource(onLoad: (_) async => null);
      final w1a = VaultComicPageWidgetSource(d1);
      final w1b = VaultComicPageWidgetSource(d1);
      final w2 = VaultComicPageWidgetSource(d2);
      expect(w1a, equals(w1b));
      expect(w1a.hashCode, equals(w1b.hashCode));
      expect(w1a, isNot(equals(w2)));
    });
  });
}

final class _FaultyVaultComicService extends VaultComicService {
  _FaultyVaultComicService({
    required super.catalog,
    Map<int, Uint8List>? comicPagesByIndex,
    Map<int, Completer<void>>? pageGates,
  }) : comicPagesByIndex = comicPagesByIndex ?? {},
       pageGates = pageGates ?? {};

  final Map<int, Uint8List> comicPagesByIndex;
  final Map<int, Completer<void>> pageGates;

  @override
  Future<Uint8List> readComicPage({
    required String sessionId,
    required int pageIndex,
  }) async {
    final gate = pageGates[pageIndex];
    if (gate != null) await gate.future;
    final bytes = comicPagesByIndex[pageIndex];
    if (bytes != null) return bytes;
    return super.readComicPage(sessionId: sessionId, pageIndex: pageIndex);
  }
}

final class _FaultyVaultMediaDataService extends VaultMediaDataService {
  _FaultyVaultMediaDataService({
    required super.catalog,
    required super.bridge,
    this.onReadItemBytes,
    this.defaultThumbnailBytes,
    Map<String, Uint8List>? bytesByItem,
    Map<String, Uint8List>? thumbsByItem,
    Map<String, Completer<void>>? itemGates,
    Map<String, int>? thumbnailLoadCounts,
  }) : bytesByItem = bytesByItem ?? {},
       thumbsByItem = thumbsByItem ?? {},
       itemGates = itemGates ?? {},
       thumbnailLoadCounts = thumbnailLoadCounts ?? {};

  final Future<Uint8List> Function(
    String boxId,
    String itemId,
    int? maxPlaintextBytes,
  )?
  onReadItemBytes;
  final Uint8List? defaultThumbnailBytes;
  final Map<String, Uint8List> bytesByItem;
  final Map<String, Uint8List> thumbsByItem;
  final Map<String, Completer<void>> itemGates;
  final Map<String, int> thumbnailLoadCounts;

  @override
  Future<Uint8List> readItemBytes({
    required String boxId,
    required String itemId,
    int? maxPlaintextBytes,
  }) async {
    final gate = itemGates[itemId];
    if (gate != null) await gate.future;
    if (onReadItemBytes != null) {
      return onReadItemBytes!(boxId, itemId, maxPlaintextBytes);
    }
    final bytes = bytesByItem[itemId];
    if (bytes != null) return bytes;
    return super.readItemBytes(
      boxId: boxId,
      itemId: itemId,
      maxPlaintextBytes: maxPlaintextBytes,
    );
  }

  @override
  Future<Uint8List?> loadThumbnail(String boxId, String itemId) async {
    thumbnailLoadCounts[itemId] = (thumbnailLoadCounts[itemId] ?? 0) + 1;
    final thumb = thumbsByItem[itemId];
    if (thumb != null) return thumb;
    if (defaultThumbnailBytes != null) return defaultThumbnailBytes;
    return super.loadThumbnail(boxId, itemId);
  }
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
  Future<HostComicSessionManifest> openComicArchive(
    Uint8List bytes,
    String fileExtension,
    String title,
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

class _BlockingVisionAppleMediaApi extends _FakeVisionAppleMediaApi {
  int presentCalls = 0;
  Future<String> Function()? onPresent;

  @override
  Future<String> visionPresentOverlay(
    Uint8List bytes,
    double x,
    double y,
    double width,
    double height,
    String mode,
  ) async {
    presentCalls++;
    if (onPresent != null) return onPresent!();
    return nextStatus;
  }
}
