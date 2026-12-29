import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'package:tamalock/features/media_playback/audio_player/audio_playback_controller.dart';
import 'package:tamalock/features/media_playback/audio_player/audio_sleep_timer_controller.dart';
import 'package:tamalock/features/media_playback/media_playback_providers.dart';
import 'package:tamalock/features/media_playback/video_player/video_player_controller.dart';
import 'package:tamalock/features/media_playback/video_player/video_player_model.dart';
import 'package:tamalock/features/vault/box_catalog_controller.dart';
import 'package:tamalock/features/vault/vault_items_service.dart';
import 'package:tamalock/features/vault/vault_providers.dart';

import '../fakes/in_memory_preferences_service.dart';
import '../fakes/test_media_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Pass 2C.2 Riverpod Media Playback', () {
    test('AudioPlaybackController flushes progress, tears down on lock, and VideoPlayerController pauses audio', () async {
      final ctx = await createFastTestStore(prefix: 'tamalock_2c2_media_');
      final bridge = InMemoryTestPlatformBridge(ctx.root);
      final container = ProviderContainer.test(
        overrides: [
          vaultStoreOverrideProvider.overrideWithValue(ctx.store),
          platformBridgeProvider.overrideWithValue(bridge),
          preferencesStoreProvider.overrideWithValue(
            InMemoryPreferencesService(),
          ),
          renderCacheEvictorProvider.overrideWithValue(() {}),
          nativeMediaPlaybackEnabledProvider.overrideWithValue(false),
        ],
      );

      final catalog = container.read(boxCatalogControllerProvider.notifier);
      final items = container.read(vaultItemsServiceProvider);
      await catalog.initialize();
      final box = await catalog.createBox(
        name: 'AudioBox',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );

      final audioFile = File('${ctx.root.path}/track.mp3')
        ..writeAsBytesSync(List<int>.filled(64, 1));
      final videoFile = File('${ctx.root.path}/clip.mp4')
        ..writeAsBytesSync(List<int>.filled(64, 2));
      final audioItem = await items.importStagedFile(
        boxId: box.id,
        file: StagedImportFile(
          path: audioFile.path,
          name: 'track.mp3',
          kind: VaultItemKind.audio,
          mimeType: 'audio/mpeg',
          durationSeconds: 120,
        ),
      );
      final videoItem = await items.importStagedFile(
        boxId: box.id,
        file: StagedImportFile(
          path: videoFile.path,
          name: 'clip.mp4',
          kind: VaultItemKind.video,
          mimeType: 'video/mp4',
          durationSeconds: 60,
        ),
      );

      final audioCtrl = container.read(
        audioPlaybackControllerProvider.notifier,
      );
      await audioCtrl.playQueue(
        boxId: box.id,
        items: [audioItem],
        initialIndex: 0,
        autoPlay: true,
      );
      expect(container.read(audioPlaybackControllerProvider).isPlaying, isTrue);
      await audioCtrl.seekToSeconds(42.0);
      audioCtrl.setSleepTimerMinutes(15);
      expect(container.read(audioSleepTimerControllerProvider), isNotNull);

      // Starting VideoPlayerController pauses active audio playback.
      final videoArgs = VideoPlayerArgs(
        boxId: box.id,
        item: videoItem,
        enableNativePlayback: false,
      );
      final videoSub = container.listen(
        videoPlayerControllerProvider(videoArgs),
        (_, _) {},
      );
      addTearDown(videoSub.close);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(
        container.read(videoPlayerControllerProvider(videoArgs)).isInitializing,
        isFalse,
      );
      expect(
        container.read(audioPlaybackControllerProvider).isPlaying,
        isFalse,
      );

      // Lock flushes audio progress, clears playback/sleep timer, and locks out video.
      await catalog.lockBox(box.id);
      expect(
        container.read(audioPlaybackControllerProvider).hasActiveTrack,
        isFalse,
      );
      expect(container.read(audioSleepTimerControllerProvider), isNull);
      expect(
        container
            .read(videoPlayerControllerProvider(videoArgs).notifier)
            .isBoxLockedOut,
        isTrue,
      );
      await catalog.unlockBox(boxId: box.id, password: 'pw');
      final persistedAudio = items.findItem(box.id, audioItem.id);
      expect(
        persistedAudio?.mediaProgress?.positionSeconds,
        closeTo(42.0, 1.0),
      );
    });

    testWidgets(
      '1s sleep timer and 100ms position ticks do NOT rebuild coarse mini-player watchers',
      (tester) async {
        final root = Directory.systemTemp.createTempSync('tamalock_2c2_iso_');
        addTearDown(() {
          if (root.existsSync()) root.deleteSync(recursive: true);
        });
        final store = TamalockBundleStore(
          localRootDir: Directory('${root.path}/local'),
          deviceId: 'test-device-iso',
          defaultArgon2Params: Argon2idParams.testing,
        );
        final bridge = InMemoryTestPlatformBridge(root);
        late WidgetRef capturedRef;
        var coarseRebuilds = 0;
        var sleepRebuilds = 0;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              vaultStoreOverrideProvider.overrideWithValue(store),
              platformBridgeProvider.overrideWithValue(bridge),
              preferencesStoreProvider.overrideWithValue(
                InMemoryPreferencesService(),
              ),
              renderCacheEvictorProvider.overrideWithValue(() {}),
              nativeMediaPlaybackEnabledProvider.overrideWithValue(false),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Column(
                  children: [
                    Consumer(
                      builder: (_, ref, _) {
                        capturedRef = ref;
                        coarseRebuilds++;
                        final hasTrack = ref.watch(
                          audioPlaybackControllerProvider.select(
                            (s) => s.hasActiveTrack,
                          ),
                        );
                        final isPlaying = ref.watch(
                          audioPlaybackControllerProvider.select(
                            (s) => s.isPlaying,
                          ),
                        );
                        final title = ref.watch(
                          audioPlaybackControllerProvider.select(
                            (s) => s.title,
                          ),
                        );
                        return Text('$hasTrack:$isPlaying:$title');
                      },
                    ),
                    Consumer(
                      builder: (_, ref, _) {
                        sleepRebuilds++;
                        final left = ref.watch(
                          audioSleepTimerControllerProvider,
                        );
                        return Text('sleep:$left');
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final boxAndItem = await tester.runAsync(() async {
          final catalog = capturedRef.read(
            boxCatalogControllerProvider.notifier,
          );
          final items = capturedRef.read(vaultItemsServiceProvider);
          await catalog.initialize();
          final box = await catalog.createBox(
            name: 'IsoBox',
            unlockPolicy: UnlockPolicy.passwordOnly,
            password: 'pw',
          );
          final audioFile = File('${root.path}/song.mp3')
            ..writeAsBytesSync(List<int>.filled(64, 3));
          final audioItem = await items.importStagedFile(
            boxId: box.id,
            file: StagedImportFile(
              path: audioFile.path,
              name: 'song.mp3',
              kind: VaultItemKind.audio,
              mimeType: 'audio/mpeg',
              durationSeconds: 180,
            ),
          );
          return (boxId: box.id, item: audioItem);
        });
        expect(boxAndItem, isNotNull);

        await tester.runAsync(() async {
          await capturedRef
              .read(audioPlaybackControllerProvider.notifier)
              .playQueue(
                boxId: boxAndItem!.boxId,
                items: [boxAndItem.item],
                initialIndex: 0,
                autoPlay: true,
              );
        });
        capturedRef
            .read(audioPlaybackControllerProvider.notifier)
            .setSleepTimerMinutes(5);
        await tester.pump();

        final coarseBaseline = coarseRebuilds;
        final sleepBaseline = sleepRebuilds;
        final posBefore = capturedRef
            .read(audioPlaybackControllerProvider.notifier)
            .currentPositionSeconds;

        for (var i = 0; i < 3; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 250)),
        );
        await tester.pump();

        final posAfter = capturedRef
            .read(audioPlaybackControllerProvider.notifier)
            .currentPositionSeconds;

        expect(posAfter, greaterThan(posBefore));
        // Wall-clock deadline timer triggers zero per-second rebuilds.
        expect(sleepRebuilds - sleepBaseline, 0);
        expect(coarseRebuilds - coarseBaseline, 0);

        capturedRef.read(audioPlaybackControllerProvider.notifier).stopAll();
        await tester.pump();
      },
    );
  });
}
