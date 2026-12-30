import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/core/media/trickplay_pack.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/features/media_playback/media_clip_store.dart';
import 'package:tamalock/features/media_playback/video_player/video_player_controller.dart';
import 'package:tamalock/features/media_playback/video_player/video_player_model.dart';
import 'package:tamalock/features/media_playback/video_player/video_player_view.dart';
import 'package:tamalock/features/vault/box_catalog_controller.dart';
import 'package:tamalock/features/vault/vault_items_service.dart';
import 'package:tamalock/features/vault/vault_media_data_service.dart';
import 'package:tamalock/features/vault/vault_providers.dart';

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

Future<void> _pumpUntilVideoLoaded(
  WidgetTester tester,
  ProviderContainer container,
  VideoPlayerArgs args,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump();
    if (!container.read(videoPlayerControllerProvider(args)).isInitializing) {
      await tester.pumpAndSettle();
      return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  throw TimeoutException('Timed out waiting for VideoPlayerController init.');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('VideoPlayerController', () {
    test('manages dual subtitle tracks and A–B clip markers', () async {
      final env = createTestVaultEnv();
      final seeded = await seedTestVault(env);
      await env.media.attachSubtitleBytes(
        boxId: seeded.primaryBox.id,
        itemId: seeded.video.id,
        subtitleBytes: Uint8List.fromList(
          utf8.encode('1\n00:00:01,000 --> 00:00:03,000\nSub 1\n'),
        ),
        label: 'EN',
        languageCode: 'en',
        format: 'srt',
      );
      await env.media.attachSubtitleBytes(
        boxId: seeded.primaryBox.id,
        itemId: seeded.video.id,
        subtitleBytes: Uint8List.fromList(
          utf8.encode('1\n00:00:01,000 --> 00:00:03,000\nSub 2\n'),
        ),
        label: 'JA',
        languageCode: 'ja',
        format: 'srt',
      );

      final args = VideoPlayerArgs(
        boxId: seeded.primaryBox.id,
        item: seeded.video,
      );
      final sub = env.container.listen(
        videoPlayerControllerProvider(args),
        (_, _) {},
      );
      addTearDown(sub.close);
      final controller = env.container.read(
        videoPlayerControllerProvider(args).notifier,
      );
      final initial = await _waitUntilState(
        env.container,
        videoPlayerControllerProvider(args),
        (s) => !s.isInitializing,
      );

      expect(initial.tracks.length, 2);
      expect(initial.primaryTrackId, isNotNull);
      await controller.toggleSecondaryTrack(initial.tracks[1].id);
      expect(
        env.container
            .read(videoPlayerControllerProvider(args))
            .secondaryTrackId,
        initial.tracks[1].id,
      );

      await controller.seekToSeconds(10);
      await controller.toggleMarkRangeClip();
      expect(
        env.container
            .read(videoPlayerControllerProvider(args))
            .pendingMarkStartSeconds,
        10,
      );
      await controller.seekToSeconds(22);
      await controller.toggleMarkRangeClip();
      final updated = env.container.read(videoPlayerControllerProvider(args));
      expect(updated.selectedScrubberClip?.isLooping, isTrue);
      expect(updated.activeLoopLabel, contains('A–B'));
    });

    test('mergeDualVaultTracks keeps secondary match for short cue overlapping long sign cue', () async {
      final env = createTestVaultEnv();
      await env.initialize();
      final box = await env.catalog.createBox(
        name: 'Overlap Subs',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final video = await env.importBytes(
        boxId: box.id,
        name: 'sign.mp4',
        bytes: List<int>.filled(32, 1),
        kind: VaultItemKind.video,
        mimeType: 'video/mp4',
      );
      final primary = await env.media.attachSubtitleBytes(
        boxId: box.id,
        itemId: video.id,
        subtitleBytes: Uint8List.fromList(
          utf8.encode(
            '1\n00:00:01,000 --> 00:00:10,000\nLong Sign\n\n'
            '2\n00:00:02,000 --> 00:00:04,000\nShort Line\n',
          ),
        ),
        label: 'EN',
        languageCode: 'en',
        format: 'srt',
      );
      final secondary = await env.media.attachSubtitleBytes(
        boxId: box.id,
        itemId: video.id,
        subtitleBytes: Uint8List.fromList(
          utf8.encode(
            '1\n00:00:02,000 --> 00:00:04,000\nJA Short\n\n'
            '2\n00:00:04,500 --> 00:00:06,500\nJA Sign\n',
          ),
        ),
        label: 'JA',
        languageCode: 'ja',
        format: 'srt',
      );
      final store = MediaClipStore(
        mediaService: env.media,
        boxId: box.id,
        itemId: video.id,
      );
      final merged = await store.mergeDualVaultTracks(
        primarySubId: primary!.subId,
        secondarySubId: secondary!.subId,
      );
      expect(merged, hasLength(2));
      expect(merged[0].secondaryText, 'JA Sign');
      expect(merged[1].secondaryText, 'JA Short');
    });

    test('zeroizes thumbnailBytes and trickplayPack on lock', () async {
      final thumb = Uint8List.fromList([11, 22, 33, 44]);
      final packBytes = TrickplayPack.encode([
        Uint8List.fromList([9, 8, 7, 6]),
      ]);
      final env = createTestVaultEnv(
        extraOverrides: [
          vaultMediaDataServiceProvider.overrideWith(
            (ref) => _StubVideoMediaDataService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              defaultThumbnailBytes: thumb,
              defaultTrickplayBytes: packBytes,
            ),
          ),
        ],
      );
      await env.initialize();
      final box = await env.catalog.createBox(
        name: 'Videos',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final video = await env.items.importStagedFile(
        boxId: box.id,
        file: StagedImportFile(
          path: env.writeTempFile('clip.mp4', List<int>.filled(128, 1)).path,
          name: 'clip.mp4',
          kind: VaultItemKind.video,
          mimeType: 'video/mp4',
          durationSeconds: 30,
          thumbnailBytes: Uint8List.fromList(kTestPng1x1),
        ),
      );
      final videoWithTrickplay = video.copyWith(hasTrickplay: true);

      final args = VideoPlayerArgs(boxId: box.id, item: videoWithTrickplay);
      final sub = env.container.listen(
        videoPlayerControllerProvider(args),
        (_, _) {},
      );
      addTearDown(sub.close);
      final state = await _waitUntilState(
        env.container,
        videoPlayerControllerProvider(args),
        (s) => s.thumbnailBytes != null && s.trickplayPack != null,
      );
      expect(state.thumbnailBytes, same(thumb));
      expect(state.trickplayPack, isNotNull);

      await env.catalog.lockBox(box.id);
      expect(thumb.every((b) => b == 0), isTrue);
      expect(packBytes.every((b) => b == 0), isTrue);
    });

    test('rolls back _deleted on failed deleteCurrent so onDispose persists progress', () async {
      final env = createTestVaultEnv(
        extraOverrides: [
          vaultItemsServiceProvider.overrideWith(
            (ref) => _FailingDeleteVaultItemsService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
            ),
          ),
        ],
      );
      final seeded = await seedTestVault(env);
      final args = VideoPlayerArgs(
        boxId: seeded.primaryBox.id,
        item: seeded.video,
      );
      final sub = env.container.listen(
        videoPlayerControllerProvider(args),
        (_, _) {},
      );
      final controller = env.container.read(
        videoPlayerControllerProvider(args).notifier,
      );
      await _waitUntilState(
        env.container,
        videoPlayerControllerProvider(args),
        (s) => !s.isInitializing,
      );

      await controller.seekToSeconds(42.0, persist: false);
      await expectLater(controller.deleteCurrent(), throwsA(isA<StateError>()));

      final media = env.media;
      sub.close();
      // Wait for auto-dispose and onDispose's unawaited persistMediaProgress.
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      MediaPlaybackProgress? saved;
      while (DateTime.now().isBefore(deadline)) {
        saved = media.mediaProgressForItem(
          seeded.primaryBox.id,
          seeded.video.id,
        );
        if (saved != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      if (saved == null) {
        throw TimeoutException(
          'Timed out waiting for disposed video progress to persist.',
        );
      }
      expect(saved.positionSeconds, closeTo(42.0, 0.5));
    });
  });

  group('Video Player Smoke Tests', () {
    testWidgets('VideoPlayerView renders cleanly in Tabletop posture', (
      WidgetTester tester,
    ) async {
      final env = createTestVaultEnv();
      final data = await tester.runAsync(() async {
        final seeded = await seedTestVault(env);
        return (boxId: seeded.primaryBox.id, video: seeded.video);
      });

      const tabletop = FoldPostureGeometry(
        posture: FoldPosture.tabletop,
        hingeBounds: ui.Rect.fromLTWH(0, 437, 626, 16),
      );

      tester.view.physicalSize = const Size(626, 890);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final args = VideoPlayerArgs(boxId: data!.boxId, item: data.video);
      await tester.pumpWidget(
        wrapContainerGlass(
          env.container,
          VideoPlayerView(
            boxId: data.boxId,
            item: data.video,
            postureOverride: tabletop,
          ),
        ),
      );
      await _pumpUntilVideoLoaded(tester, env.container, args);
      expect(find.text('Clips'), findsOneWidget);
      expect(find.bySemanticsLabel('Close'), findsOneWidget);
      await tester.tapAt(const Offset(313, 220));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Close'), findsNothing);
      await tester.tapAt(const Offset(313, 220));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Close'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'VideoPlayerView shows SnackBar and skips onItemDeleted when delete fails',
      (tester) async {
        final env = createTestVaultEnv(
          extraOverrides: [
            vaultItemsServiceProvider.overrideWith(
              (ref) => _FailingDeleteVaultItemsService(
                catalog: ref.watch(boxCatalogControllerProvider.notifier),
                bridge: ref.watch(platformBridgeProvider),
              ),
            ),
          ],
        );
        final data = await tester.runAsync(() async {
          final seeded = await seedTestVault(env);
          return (boxId: seeded.primaryBox.id, video: seeded.video);
        });
        var deletedCallbackCalled = false;
        final args = VideoPlayerArgs(boxId: data!.boxId, item: data.video);

        tester.view.physicalSize = const Size(1024, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          wrapContainerGlass(
            env.container,
            VideoPlayerView(
              boxId: data.boxId,
              item: data.video,
              onItemDeleted: () => deletedCallbackCalled = true,
            ),
          ),
        );
        await _pumpUntilVideoLoaded(tester, env.container, args);

        await tester.tap(find.bySemanticsLabel('More Options'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();

        await tester.tap(
          find.descendant(
            of: find.byType(GlassDialog),
            matching: find.widgetWithText(GlassButton, 'Delete'),
          ),
        );
        await pumpUntil(
          tester,
          () => find.byType(SnackBar).evaluate().isNotEmpty,
          reason: 'Timed out waiting for delete-failure SnackBar.',
        );

        expect(find.textContaining('delete failed'), findsOneWidget);
        expect(deletedCallbackCalled, isFalse);
      },
    );
  });
}

final class _StubVideoMediaDataService extends VaultMediaDataService {
  _StubVideoMediaDataService({
    required super.catalog,
    required super.bridge,
    this.defaultThumbnailBytes,
    this.defaultTrickplayBytes,
  });

  final Uint8List? defaultThumbnailBytes;
  final Uint8List? defaultTrickplayBytes;

  @override
  Future<Uint8List?> loadThumbnail(String boxId, String itemId) async {
    if (defaultThumbnailBytes != null) return defaultThumbnailBytes;
    return super.loadThumbnail(boxId, itemId);
  }

  @override
  Future<Uint8List?> loadTrickplay(String boxId, String itemId) async {
    if (defaultTrickplayBytes != null) return defaultTrickplayBytes;
    return super.loadTrickplay(boxId, itemId);
  }
}

final class _FailingDeleteVaultItemsService extends VaultItemsService {
  const _FailingDeleteVaultItemsService({
    required super.catalog,
    required super.bridge,
  });

  @override
  Future<void> deleteItem({
    required String boxId,
    required String itemId,
  }) async {
    throw StateError('delete failed');
  }
}
