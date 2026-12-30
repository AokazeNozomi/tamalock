import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'package:tamalock/features/media_playback/audio_player/audio_playback_controller.dart';
import 'package:tamalock/features/media_playback/audio_player/audio_playback_model.dart';
import 'package:tamalock/features/media_playback/audio_player/audio_player_view.dart';
import 'package:tamalock/features/media_playback/audio_player/audio_queue_control_strip.dart';
import 'package:tamalock/features/media_playback/audio_player/audio_sleep_timer_controller.dart';
import 'package:tamalock/features/media_playback/media_clip_store.dart';
import 'package:tamalock/features/media_playback/media_playback_providers.dart';
import 'package:tamalock/features/media_playback/video_player/video_player_controller.dart';
import 'package:tamalock/features/media_playback/video_player/video_player_model.dart';
import 'package:tamalock/features/settings/preferences_controller.dart';
import 'package:tamalock/features/vault/box_catalog_controller.dart';
import 'package:tamalock/features/vault/vault_items_service.dart';
import 'package:tamalock/features/vault/vault_media_data_service.dart';
import 'package:tamalock/features/vault/vault_providers.dart';
import 'package:tamalock/i18n/strings.g.dart';

import '../fakes/in_memory_preferences_service.dart';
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

class _TrackingSubtitleMediaDataService extends VaultMediaDataService {
  _TrackingSubtitleMediaDataService({
    required super.catalog,
    required super.bridge,
  });

  final List<Uint8List> returnedSubtitleBuffers = [];

  @override
  Future<Uint8List> readSubtitleBytes({
    required String boxId,
    required String subId,
  }) async {
    final buf = await super.readSubtitleBytes(boxId: boxId, subId: subId);
    returnedSubtitleBuffers.add(buf);
    return buf;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MediaClipStore', () {
    test('shouldLoopBack enforces looping range bounds', () {
      const point = MediaClipBookmark(id: 'p', title: 'Mark', startSeconds: 10);
      const nonLoopRange = MediaClipBookmark(
        id: 'n',
        title: 'Range',
        startSeconds: 10,
        endSeconds: 20,
        isLooping: false,
      );
      const loopRange = MediaClipBookmark(
        id: 'l',
        title: 'Loop',
        startSeconds: 10,
        endSeconds: 20,
        isLooping: true,
      );

      expect(MediaClipStore.shouldLoopBack(null, 25), isFalse);
      expect(MediaClipStore.shouldLoopBack(point, 25), isFalse);
      expect(MediaClipStore.shouldLoopBack(nonLoopRange, 25), isFalse);
      expect(MediaClipStore.shouldLoopBack(loopRange, 19.9), isFalse);
      expect(MediaClipStore.shouldLoopBack(loopRange, 20.0), isTrue);
      expect(MediaClipStore.shouldLoopBack(loopRange, 22.5), isTrue);
    });

    test('performs CRUD for point/range clips and toggleLoopClip', () async {
      final env = createTestVaultEnv();
      final seeded = await seedTestVault(env);

      final emptyEnv = createTestVaultEnv();
      final emptyStore = MediaClipStore(
        mediaService: emptyEnv.media,
        boxId: 'unused',
        itemId: 'unused',
      );
      expect(emptyStore.loadClips(), isEmpty);

      final realStore = MediaClipStore(
        mediaService: env.media,
        boxId: seeded.primaryBox.id,
        itemId: seeded.video.id,
      );
      final initialCount = realStore.loadClips().length;

      final pointId = await realStore.markPointClip(
        positionSeconds: 33,
        label: 'Key Line',
      );
      final point = realStore.loadClips().singleWhere((c) => c.id == pointId);
      expect(point.isRange, isFalse);
      expect(await realStore.toggleLoopClip(point), isFalse);

      // Swapped A/B bounds normalize cleanly to [12, 28].
      final rangeId = await realStore.createRangeClip(
        startSeconds: 28,
        endSeconds: 12,
        existingClipCount: initialCount,
      );
      final range = realStore.loadClips().singleWhere((c) => c.id == rangeId);
      expect(range.isRange, isTrue);
      expect(range.startSeconds, 12);
      expect(range.endSeconds, 28);
      expect(range.isLooping, isTrue);

      expect(await realStore.toggleLoopClip(range), isFalse);
      expect(
        realStore.loadClips().singleWhere((c) => c.id == rangeId).isLooping,
        isFalse,
      );

      // Too-short span (<0.5s) degrades to point clip.
      final tinyId = await realStore.createRangeClip(
        startSeconds: 40,
        endSeconds: 40.2,
        existingClipCount: initialCount + 1,
      );
      expect(
        realStore.loadClips().singleWhere((c) => c.id == tinyId).isRange,
        isFalse,
      );

      await realStore.deleteClip(range);
      expect(realStore.loadClips().any((c) => c.id == rangeId), isFalse);
    });

    test('mergeDualVaultTracks performs two-pointer merge with zeroized source buffers', () async {
      late _TrackingSubtitleMediaDataService trackingMedia;
      final env = createTestVaultEnv(
        extraOverrides: [
          vaultMediaDataServiceProvider.overrideWith((ref) {
            trackingMedia = _TrackingSubtitleMediaDataService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
            );
            return trackingMedia;
          }),
        ],
      );
      await env.initialize();
      final box = await env.catalog.createBox(
        name: 'Subs',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final video = await env.importBytes(
        boxId: box.id,
        name: 'ep.mp4',
        bytes: List<int>.filled(64, 1),
        kind: VaultItemKind.video,
        mimeType: 'video/mp4',
      );
      final primary = await env.media.attachSubtitleBytes(
        boxId: box.id,
        itemId: video.id,
        subtitleBytes: Uint8List.fromList(
          utf8.encode(
            '1\n00:00:01,000 --> 00:00:03,000\nLine 1\n\n'
            '2\n00:00:05,000 --> 00:00:07,000\nLine 2\n\n'
            '3\n00:00:10,000 --> 00:00:12,000\nLine 3\n',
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
            '1\n00:00:00,500 --> 00:00:03,500\nJP 1\n\n'
            '2\n00:00:09,500 --> 00:00:12,500\nJP 3\n',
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
        idPrefix: 'v',
      );
      expect(merged, hasLength(3));
      expect(merged[0].id, 'v-0');
      expect(merged[0].primaryText, 'Line 1');
      expect(merged[0].secondaryText, 'JP 1');
      expect(merged[1].primaryText, 'Line 2');
      expect(merged[1].secondaryText, isNull);
      expect(merged[2].primaryText, 'Line 3');
      expect(merged[2].secondaryText, 'JP 3');
      expect(trackingMedia.returnedSubtitleBuffers, hasLength(2));
      for (final buf in trackingMedia.returnedSubtitleBuffers) {
        expect(buf.every((b) => b == 0), isTrue);
      }
    });
  });

  group('AudioPlaybackController', () {
    test(
      'loads dual lyrics, loops A–B clip, and respects lock privacy',
      () async {
        final env = createTestVaultEnv();
        final seeded = await seedTestVault(env);
        await env.media.attachSubtitleBytes(
          boxId: seeded.primaryBox.id,
          itemId: seeded.audio.id,
          subtitleBytes: Uint8List.fromList(
            utf8.encode('1\n00:00:01,000 --> 00:00:04,000\nPrimary lyric\n'),
          ),
          label: 'EN',
          languageCode: 'en',
          format: 'srt',
        );
        await env.media.attachSubtitleBytes(
          boxId: seeded.primaryBox.id,
          itemId: seeded.audio.id,
          subtitleBytes: Uint8List.fromList(
            utf8.encode('1\n00:00:00,500 --> 00:00:04,500\nSecondary lyric\n'),
          ),
          label: 'JA',
          languageCode: 'ja',
          format: 'srt',
        );
        await env.media.upsertClipBookmark(
          boxId: seeded.primaryBox.id,
          itemId: seeded.audio.id,
          startMs: 10000,
          endMs: 25000,
          label: 'Chorus',
          isLooping: false,
        );
        await env.media.upsertClipBookmark(
          boxId: seeded.primaryBox.id,
          itemId: seeded.audio.id,
          startMs: 40000,
          label: 'Bridge',
        );

        final controller = env.container.read(
          audioPlaybackControllerProvider.notifier,
        );
        await controller.playQueue(
          boxId: seeded.primaryBox.id,
          items: [seeded.audio],
          initialIndex: 0,
          autoPlay: false,
        );
        final state = await _waitUntilState(
          env.container,
          audioPlaybackControllerProvider,
          (s) => !s.isLoading,
        );

        expect(state.tracks.length, 2);
        expect(state.cues, isNotEmpty);
        expect(state.cues.first.secondaryText, isNotNull);
        expect(state.clips.length, 2);

        final rangeClip = state.clips.firstWhere((c) => c.isRange);
        await controller.toggleLoopClip(rangeClip);
        final afterLoop = env.container.read(audioPlaybackControllerProvider);
        expect(afterLoop.selectedClip?.isLooping, isTrue);
        expect(afterLoop.selectedClipStartFraction, isNotNull);
        expect(afterLoop.selectedClipEndFraction, isNotNull);

        // Verify A–B loop wraps back to startSeconds when crossing endSeconds.
        await controller.seekToSeconds(rangeClip.endSeconds! + 0.5);
        await controller.togglePlay();
        final wrapped = Completer<void>();
        void onLoopPos() {
          final pos = controller.currentPositionSeconds;
          if (pos >= rangeClip.startSeconds &&
              pos <= rangeClip.endSeconds! &&
              !wrapped.isCompleted) {
            wrapped.complete();
          }
        }

        controller.positionSecondsListenable.addListener(onLoopPos);
        try {
          onLoopPos();
          await wrapped.future.timeout(const Duration(seconds: 2));
        } finally {
          controller.positionSecondsListenable.removeListener(onLoopPos);
        }
        expect(
          controller.currentPositionSeconds,
          inInclusiveRange(rangeClip.startSeconds, rangeClip.endSeconds!),
        );
        controller.pause();

        // Verify lock-screen privacy redacts real metadata until opted in.
        expect(
          env.container
              .read(preferencesControllerProvider)
              .showMediaInfoOnLockScreen,
          isFalse,
        );
        expect(env.bridge.nowPlayingCalls, isNotEmpty);
        expect(
          env.bridge.nowPlayingCalls.last.title,
          t.mediaPlayback.nowPlaying.privacyTitle,
        );
        await env.prefs.setShowMediaInfoOnLockScreen(true);
        await controller.togglePlay();
        expect(
          env.bridge.nowPlayingCalls.last.title,
          seeded.audio.displayTitle,
        );
        controller.pause();
      },
    );

    test('supports queue navigation, repeat/shuffle, video-pause guard, and lockout teardown', () async {
      final env = createTestVaultEnv();
      final seeded = await seedTestVault(env);
      final secondAudio = await env.importBytes(
        boxId: seeded.primaryBox.id,
        name: 'Track 2.mp3',
        bytes: List<int>.filled(128, 6),
        kind: VaultItemKind.audio,
        mimeType: 'audio/mpeg',
        durationSeconds: 180,
      );
      final controller = env.container.read(
        audioPlaybackControllerProvider.notifier,
      );

      await controller.playQueue(
        boxId: seeded.primaryBox.id,
        items: [seeded.audio, secondAudio],
        initialIndex: 0,
        autoPlay: true,
      );
      final started = env.container.read(audioPlaybackControllerProvider);
      expect(started.hasActiveTrack, isTrue);
      expect(started.isPlaying, isTrue);
      expect(started.hasNext, isTrue);

      await controller.skipNext();
      expect(
        env.container.read(audioPlaybackControllerProvider).currentIndex,
        1,
      );

      controller.cycleRepeatMode();
      expect(
        env.container.read(audioPlaybackControllerProvider).repeatMode,
        AudioRepeatMode.all,
      );
      controller.toggleShuffle();
      expect(
        env.container.read(audioPlaybackControllerProvider).shuffleEnabled,
        isTrue,
      );

      controller.pause();
      expect(
        env.container.read(audioPlaybackControllerProvider).isPlaying,
        isFalse,
      );

      await env.catalog.lockBox(seeded.primaryBox.id);
      final locked = env.container.read(audioPlaybackControllerProvider);
      expect(locked.hasActiveTrack, isFalse);
      expect(locked.isPlaying, isFalse);
    });

    test('AudioPlaybackState.hasNext is true on last track when shuffleEnabled and queue > 1', () {
      final entry = AudioQueueEntry(
        boxId: 'b',
        item: VaultItem(
          id: 'i1',
          parentFolderId: null,
          kind: VaultItemKind.audio,
          name: 't1.mp3',
          mimeType: 'audio/mpeg',
          sizeBytes: 10,
          createdAt: DateTime.utc(2026),
          hasThumbnail: false,
        ),
      );
      final state = AudioPlaybackState(
        queue: [entry, entry],
        currentIndex: 1,
        shuffleEnabled: true,
      );
      expect(state.hasNext, isTrue);
    });

    testWidgets('setPlaybackRate(1.75) updates directly without looping', (
      tester,
    ) async {
      final env = createTestVaultEnv();
      await tester.runAsync(() => env.initialize());

      final controller = env.container.read(
        audioPlaybackControllerProvider.notifier,
      );

      await controller.setPlaybackRate(1.75);
      expect(
        env.container.read(audioPlaybackControllerProvider).playbackRate,
        1.75,
      );
    });

    testWidgets(
      'wall-clock sleep timer sets deadline, avoids per-second notifications, and clears on expiry',
      (tester) async {
        final env = createTestVaultEnv();
        await tester.runAsync(() => env.initialize());

        final controller = env.container.read(
          audioPlaybackControllerProvider.notifier,
        );

        var notifications = 0;
        final sub = env.container.listen<DateTime?>(
          audioSleepTimerControllerProvider,
          (_, _) => notifications++,
        );
        addTearDown(sub.close);

        controller.setSleepTimerMinutes(1);
        final deadline = env.container.read(audioSleepTimerControllerProvider);
        expect(deadline, isNotNull);
        expect(
          env.container
              .read(audioSleepTimerControllerProvider.notifier)
              .remainingSeconds,
          inInclusiveRange(58, 60),
        );
        expect(
          env.container.read(audioPlaybackControllerProvider).isPlaying,
          isFalse,
        );

        final afterSetNotifications = notifications;
        await tester.pump(const Duration(seconds: 30));
        expect(notifications, afterSetNotifications);

        await tester.pump(const Duration(seconds: 30));
        expect(env.container.read(audioSleepTimerControllerProvider), isNull);
        expect(notifications, afterSetNotifications + 1);
      },
    );

    testWidgets('zeroizes artworkBytes on stopAll', (tester) async {
      final artwork = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);
      final env = createTestVaultEnv(
        extraOverrides: [
          vaultMediaDataServiceProvider.overrideWith(
            (ref) => _FaultyVaultMediaDataService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              defaultThumbnailBytes: artwork,
            ),
          ),
        ],
      );
      final data = await tester.runAsync(() async {
        await env.initialize();
        final box = await env.catalog.createBox(
          name: 'Audio',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        final track = await env.items.importStagedFile(
          boxId: box.id,
          file: StagedImportFile(
            path: env.writeTempFile('song.mp3', List<int>.filled(64, 1)).path,
            name: 'song.mp3',
            kind: VaultItemKind.audio,
            mimeType: 'audio/mpeg',
            durationSeconds: 120,
            thumbnailBytes: Uint8List.fromList(kTestPng1x1),
          ),
        );
        return (boxId: box.id, track: track);
      });

      final controller = env.container.read(
        audioPlaybackControllerProvider.notifier,
      );
      await tester.runAsync(
        () => controller.playQueue(
          boxId: data!.boxId,
          items: [data.track],
          initialIndex: 0,
        ),
      );
      expect(
        env.container.read(audioPlaybackControllerProvider).artworkBytes,
        same(artwork),
      );

      controller.stopAll();
      await tester.pump();
      expect(artwork.every((b) => b == 0), isTrue);
    });

    testWidgets('zeroizes track 1 artwork when switching to track 2', (
      tester,
    ) async {
      final art1 = Uint8List.fromList([1, 2, 3, 4, 5]);
      final art2 = Uint8List.fromList([9, 8, 7, 6, 5]);
      final thumbsByItem = <String, Uint8List>{};
      final env = createTestVaultEnv(
        extraOverrides: [
          vaultMediaDataServiceProvider.overrideWith(
            (ref) => _FaultyVaultMediaDataService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              thumbsByItem: thumbsByItem,
            ),
          ),
        ],
      );
      final data = await tester.runAsync(() async {
        await env.initialize();
        final box = await env.catalog.createBox(
          name: 'Audio',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        final t1 = await env.items.importStagedFile(
          boxId: box.id,
          file: StagedImportFile(
            path: env.writeTempFile('one.mp3', List<int>.filled(32, 1)).path,
            name: 'one.mp3',
            kind: VaultItemKind.audio,
            mimeType: 'audio/mpeg',
            durationSeconds: 60,
            thumbnailBytes: Uint8List.fromList(kTestPng1x1),
          ),
        );
        final t2 = await env.items.importStagedFile(
          boxId: box.id,
          file: StagedImportFile(
            path: env.writeTempFile('two.mp3', List<int>.filled(32, 2)).path,
            name: 'two.mp3',
            kind: VaultItemKind.audio,
            mimeType: 'audio/mpeg',
            durationSeconds: 60,
            thumbnailBytes: Uint8List.fromList(kTestPng1x1),
          ),
        );
        thumbsByItem[t1.id] = art1;
        thumbsByItem[t2.id] = art2;
        return (boxId: box.id, t1: t1, t2: t2);
      });

      final controller = env.container.read(
        audioPlaybackControllerProvider.notifier,
      );
      await tester.runAsync(
        () => controller.playQueue(
          boxId: data!.boxId,
          items: [data.t1, data.t2],
          initialIndex: 0,
        ),
      );
      expect(art1.any((b) => b != 0), isTrue);

      await tester.runAsync(() => controller.playTrackAtIndex(1));
      await tester.pump();
      expect(art1.every((b) => b == 0), isTrue);
      expect(
        env.container.read(audioPlaybackControllerProvider).artworkBytes,
        same(art2),
      );
    });

    test('zeroizes pending artwork when cue reload throws', () async {
      final thumbsByItem = <String, Uint8List>{};
      final env = createTestVaultEnv(
        extraOverrides: [
          vaultMediaDataServiceProvider.overrideWith(
            (ref) => _FaultyVaultMediaDataService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              thumbsByItem: thumbsByItem,
              onSubtitleTracksForItem: (_, itemId) => [
                VaultSubtitleTrack(
                  subId: 'sub-1',
                  itemId: itemId,
                  label: 'EN',
                  languageCode: 'en',
                  format: 'srt',
                  source: 'imported',
                ),
              ],
              onReadSubtitleBytes: (_, _) async {
                throw const VaultCryptoException(
                  'box_locked',
                  'Box locked mid-load.',
                );
              },
            ),
          ),
        ],
      );
      await env.initialize();
      final box = await env.catalog.createBox(
        name: 'Audio',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final thumb = Uint8List.fromList([0xAA, 0xBB, 0xCC, 0xDD]);
      final track = await env.items.importStagedFile(
        boxId: box.id,
        file: StagedImportFile(
          path: env.writeTempFile('song.mp3', List<int>.filled(32, 1)).path,
          name: 'song.mp3',
          kind: VaultItemKind.audio,
          mimeType: 'audio/mpeg',
          durationSeconds: 60,
          thumbnailBytes: Uint8List.fromList(kTestPng1x1),
        ),
      );
      thumbsByItem[track.id] = thumb;

      final controller = env.container.read(
        audioPlaybackControllerProvider.notifier,
      );
      await controller.playQueue(
        boxId: box.id,
        items: [track],
        initialIndex: 0,
      );
      expect(thumb.every((b) => b == 0), isTrue);
    });

    test('does not resurrect locked track metadata when box locks during _persistProgressNow', () async {
      final persistEntered = Completer<void>();
      final releasePersist = Completer<void>();
      var persistCalls = 0;
      final env = createTestVaultEnv(
        extraOverrides: [
          vaultMediaDataServiceProvider.overrideWith(
            (ref) => _FaultyVaultMediaDataService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              onUpdateMediaProgress: () async {
                persistCalls++;
                if (!persistEntered.isCompleted) persistEntered.complete();
                await releasePersist.future;
              },
            ),
          ),
        ],
      );
      await env.initialize();
      final box = await env.catalog.createBox(
        name: 'Audio Lock',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final track1 = await env.items.importStagedFile(
        boxId: box.id,
        file: StagedImportFile(
          path: env.writeTempFile('t1.mp3', List<int>.filled(32, 1)).path,
          name: 't1.mp3',
          kind: VaultItemKind.audio,
          mimeType: 'audio/mpeg',
          durationSeconds: 60,
        ),
      );
      final track2 = await env.items.importStagedFile(
        boxId: box.id,
        file: StagedImportFile(
          path: env.writeTempFile('t2.mp3', List<int>.filled(32, 2)).path,
          name: 't2.mp3',
          kind: VaultItemKind.audio,
          mimeType: 'audio/mpeg',
          durationSeconds: 60,
        ),
      );

      final ctrl = env.container.read(audioPlaybackControllerProvider.notifier);
      await ctrl.playQueue(
        boxId: box.id,
        items: [track1, track2],
        initialIndex: 0,
      );

      // Case A: lock during playQueue persist.
      final switchFuture = ctrl.playQueue(
        boxId: box.id,
        items: [track1, track2],
        initialIndex: 1,
      );
      await persistEntered.future;
      await env.catalog.lockBox(box.id);
      releasePersist.complete();
      await switchFuture;

      final afterQueueLock = env.container.read(
        audioPlaybackControllerProvider,
      );
      expect(persistCalls, greaterThanOrEqualTo(1));
      expect(afterQueueLock.hasActiveTrack, isFalse);
      expect(afterQueueLock.queue, isEmpty);

      // Case B: lock during playTrackAtIndex persist.
      await env.catalog.unlockBox(boxId: box.id, password: 'pw');
      final persistEnteredB = Completer<void>();
      final releasePersistB = Completer<void>();
      final envB = createTestVaultEnv(
        extraOverrides: [
          vaultMediaDataServiceProvider.overrideWith(
            (ref) => _FaultyVaultMediaDataService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              onUpdateMediaProgress: () async {
                if (!persistEnteredB.isCompleted) persistEnteredB.complete();
                await releasePersistB.future;
              },
            ),
          ),
        ],
      );
      await envB.initialize();
      final boxB = await envB.catalog.createBox(
        name: 'Audio Lock B',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final b1 = await envB.items.importStagedFile(
        boxId: boxB.id,
        file: StagedImportFile(
          path: envB.writeTempFile('b1.mp3', List<int>.filled(32, 3)).path,
          name: 'b1.mp3',
          kind: VaultItemKind.audio,
          mimeType: 'audio/mpeg',
          durationSeconds: 60,
        ),
      );
      final b2 = await envB.items.importStagedFile(
        boxId: boxB.id,
        file: StagedImportFile(
          path: envB.writeTempFile('b2.mp3', List<int>.filled(32, 4)).path,
          name: 'b2.mp3',
          kind: VaultItemKind.audio,
          mimeType: 'audio/mpeg',
          durationSeconds: 60,
        ),
      );
      final ctrlB = envB.container.read(
        audioPlaybackControllerProvider.notifier,
      );
      await ctrlB.playQueue(boxId: boxB.id, items: [b1, b2], initialIndex: 0);
      final nextFuture = ctrlB.playTrackAtIndex(1);
      await persistEnteredB.future;
      await envB.catalog.lockBox(boxB.id);
      releasePersistB.complete();
      await nextFuture;

      final afterIdxLock = envB.container.read(audioPlaybackControllerProvider);
      expect(afterIdxLock.hasActiveTrack, isFalse);
      expect(afterIdxLock.queue, isEmpty);
      expect(afterIdxLock.currentIndex, -1);
    });

    testWidgets(
      'AudioPlayerView._ensureQueued does not double-load while playQueue awaits persist',
      (tester) async {
        final persistEntered = Completer<void>();
        final releasePersist = Completer<void>();
        var sizeReadsForTrack2 = 0;
        var persistCalls = 0;
        String? track2Id;

        final env = createTestVaultEnv(
          extraOverrides: [
            vaultMediaDataServiceProvider.overrideWith(
              (ref) => _FaultyVaultMediaDataService(
                catalog: ref.watch(boxCatalogControllerProvider.notifier),
                bridge: ref.watch(platformBridgeProvider),
                onUpdateMediaProgress: () async {
                  persistCalls++;
                  if (!persistEntered.isCompleted) persistEntered.complete();
                  await releasePersist.future;
                },
                onReadItemPlaintextSize: (boxId, itemId) async {
                  if (itemId == track2Id) sizeReadsForTrack2++;
                  return 0;
                },
              ),
            ),
          ],
        );
        await tester.runAsync(() => env.initialize());
        final box = (await tester.runAsync(
          () => env.catalog.createBox(
            name: 'Audio Switch',
            unlockPolicy: UnlockPolicy.passwordOnly,
            password: 'pw',
          ),
        ))!;
        final track1 = (await tester.runAsync(
          () => env.items.importStagedFile(
            boxId: box.id,
            file: StagedImportFile(
              path: env.writeTempFile('s1.mp3', List<int>.filled(32, 5)).path,
              name: 's1.mp3',
              kind: VaultItemKind.audio,
              mimeType: 'audio/mpeg',
              durationSeconds: 60,
            ),
          ),
        ))!;
        final track2 = (await tester.runAsync(
          () => env.items.importStagedFile(
            boxId: box.id,
            file: StagedImportFile(
              path: env.writeTempFile('s2.mp3', List<int>.filled(32, 6)).path,
              name: 's2.mp3',
              kind: VaultItemKind.audio,
              mimeType: 'audio/mpeg',
              durationSeconds: 60,
            ),
          ),
        ))!;
        track2Id = track2.id;

        final ctrl = env.container.read(
          audioPlaybackControllerProvider.notifier,
        );
        await tester.runAsync(
          () => ctrl.playQueue(
            boxId: box.id,
            items: [track1, track2],
            initialIndex: 0,
          ),
        );

        final switchFuture = ctrl.playQueue(
          boxId: box.id,
          items: [track1, track2],
          initialIndex: 1,
        );
        await tester.runAsync(() => persistEntered.future);

        await tester.pumpWidget(
          wrapContainerGlass(
            env.container,
            AudioPlayerView(
              boxId: box.id,
              item: track2,
              siblingAudioItems: [track1, track2],
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        releasePersist.complete();
        await tester.runAsync(() async {
          await switchFuture;
          await _waitUntilState(
            env.container,
            audioPlaybackControllerProvider,
            (s) => !s.isLoading && s.currentEntry?.item.id == track2.id,
          );
        });
        await tester.pump();
        await tester.pump();

        expect(persistCalls, 1);
        expect(sizeReadsForTrack2, 1);
      },
    );
  });

  group('Audio Player Smoke Tests', () {
    testWidgets('AudioPlayerView renders cleanly in Tabletop posture', (
      WidgetTester tester,
    ) async {
      final env = createTestVaultEnv();
      final data = await tester.runAsync(() async {
        final seeded = await seedTestVault(env);
        return (boxId: seeded.primaryBox.id, audio: seeded.audio);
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

      await tester.pumpWidget(
        wrapContainerGlass(
          env.container,
          AudioPlayerView(
            boxId: data!.boxId,
            item: data.audio,
            postureOverride: tabletop,
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => _waitUntilState(
          env.container,
          audioPlaybackControllerProvider,
          (s) => s.hasActiveTrack && !s.isLoading,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Clips'), findsOneWidget);
      expect(find.text('Transcript'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'AudioPlayerView renders errorMessage visibly when track load fails',
      (tester) async {
        final env = createTestVaultEnv(
          extraOverrides: [
            vaultMediaDataServiceProvider.overrideWith(
              (ref) => _FaultyVaultMediaDataService(
                catalog: ref.watch(boxCatalogControllerProvider.notifier),
                bridge: ref.watch(platformBridgeProvider),
                onReadItemPlaintextSize: (_, _) async =>
                    throw StateError('Audio blob corrupted'),
              ),
            ),
          ],
        );
        final data = await tester.runAsync(() async {
          final seeded = await seedTestVault(env);
          return (boxId: seeded.primaryBox.id, audio: seeded.audio);
        });

        await tester.pumpWidget(
          wrapContainerGlass(
            env.container,
            AudioPlayerView(boxId: data!.boxId, item: data.audio),
          ),
        );
        await tester.pump();
        await tester.runAsync(
          () => _waitUntilState(
            env.container,
            audioPlaybackControllerProvider,
            (s) => s.errorMessage != null,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Audio blob corrupted'), findsOneWidget);
      },
    );

    testWidgets(
      'AudioPlaybackController leaves waveformBars empty without EXIF waveform and flushes progress in playQueue',
      (tester) async {
        final env = createTestVaultEnv();
        final data = await tester.runAsync(() async {
          final seeded = await seedTestVault(env);
          final track2 = await env.importBytes(
            boxId: seeded.primaryBox.id,
            name: 'Track 2.mp3',
            bytes: List<int>.filled(128, 6),
            kind: VaultItemKind.audio,
            mimeType: 'audio/mpeg',
            durationSeconds: 180,
          );
          return (
            boxId: seeded.primaryBox.id,
            track1: seeded.audio,
            track2: track2,
          );
        });
        final controller = env.container.read(
          audioPlaybackControllerProvider.notifier,
        );

        await tester.runAsync(
          () => controller.playQueue(
            boxId: data!.boxId,
            items: [data.track1.copyWith(exif: const {})],
            initialIndex: 0,
            autoPlay: false,
          ),
        );
        expect(
          env.container.read(audioPlaybackControllerProvider).waveformBars,
          isEmpty,
        );

        await tester.runAsync(() async {
          await controller.seekToSeconds(42.0);
          await controller.playQueue(
            boxId: data!.boxId,
            items: [data.track2],
            initialIndex: 0,
            autoPlay: false,
          );
        });
        final saved = env.media.mediaProgressForItem(
          data!.boxId,
          data.track1.id,
        );
        expect(saved, isNotNull);
        expect(saved!.positionSeconds, closeTo(42.0, 0.5));
      },
    );
  });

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
      final videoArgs = VideoPlayerArgs(boxId: box.id, item: videoItem);
      final videoSub = container.listen(
        videoPlayerControllerProvider(videoArgs),
        (_, _) {},
      );
      addTearDown(videoSub.close);
      await _waitUntilState(
        container,
        videoPlayerControllerProvider(videoArgs),
        (s) => !s.isInitializing,
      );
      expect(
        container.read(videoPlayerControllerProvider(videoArgs)).isInitializing,
        isFalse,
      );
      expect(
        container.read(audioPlaybackControllerProvider).isPlaying,
        isFalse,
      );

      // seekToSeconds/pause persist asynchronously; wait for flush before locking.
      final flushDeadline = DateTime.now().add(const Duration(seconds: 2));
      while (items.findItem(box.id, audioItem.id)?.mediaProgress == null) {
        if (DateTime.now().isAfter(flushDeadline)) {
          throw TimeoutException(
            'Timed out waiting for audio progress flush before lock.',
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }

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
        final audioCtrl = capturedRef.read(
          audioPlaybackControllerProvider.notifier,
        );
        await tester.runAsync(() async {
          final advanced = Completer<void>();
          void onPos() {
            if (audioCtrl.currentPositionSeconds > posBefore &&
                !advanced.isCompleted) {
              advanced.complete();
            }
          }

          audioCtrl.positionSecondsListenable.addListener(onPos);
          try {
            onPos();
            await advanced.future.timeout(const Duration(seconds: 2));
          } finally {
            audioCtrl.positionSecondsListenable.removeListener(onPos);
          }
        });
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

    testWidgets(
      'SleepTimerBadge counts down at minute boundaries and disappears',
      (tester) async {
        var clock = DateTime.utc(2026, 1, 1, 12, 0, 0);
        final expiresAt = clock.add(const Duration(minutes: 2));

        await tester.pumpWidget(
          TranslationProvider(
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: SleepTimerBadge(expiresAt: expiresAt, now: () => clock),
            ),
          ),
        );
        expect(find.text('2m'), findsOneWidget);

        clock = clock.add(const Duration(minutes: 1));
        await tester.pump(const Duration(minutes: 1, milliseconds: 60));
        expect(find.text('1m'), findsOneWidget);

        clock = clock.add(const Duration(minutes: 1));
        await tester.pump(const Duration(minutes: 1, milliseconds: 60));
        expect(find.byType(Text), findsNothing);
      },
    );
  });
}

final class _FaultyVaultMediaDataService extends VaultMediaDataService {
  _FaultyVaultMediaDataService({
    required super.catalog,
    required super.bridge,
    this.defaultThumbnailBytes,
    this.onReadItemPlaintextSize,
    this.onSubtitleTracksForItem,
    this.onReadSubtitleBytes,
    this.onUpdateMediaProgress,
    Map<String, Uint8List>? thumbsByItem,
  }) : thumbsByItem = thumbsByItem ?? {};

  final Uint8List? defaultThumbnailBytes;
  final Future<int> Function(String boxId, String itemId)?
  onReadItemPlaintextSize;
  final List<VaultSubtitleTrack> Function(String boxId, String itemId)?
  onSubtitleTracksForItem;
  final Future<Uint8List> Function(String boxId, String subId)?
  onReadSubtitleBytes;
  final Future<void> Function()? onUpdateMediaProgress;
  final Map<String, Uint8List> thumbsByItem;

  @override
  Future<Uint8List?> loadThumbnail(String boxId, String itemId) async {
    final thumb = thumbsByItem[itemId];
    if (thumb != null) return thumb;
    if (defaultThumbnailBytes != null) return defaultThumbnailBytes;
    return super.loadThumbnail(boxId, itemId);
  }

  @override
  Future<int> readItemPlaintextSize({
    required String boxId,
    required String itemId,
  }) {
    if (onReadItemPlaintextSize != null) {
      return onReadItemPlaintextSize!(boxId, itemId);
    }
    return super.readItemPlaintextSize(boxId: boxId, itemId: itemId);
  }

  @override
  List<VaultSubtitleTrack> subtitleTracksForItem(String boxId, String itemId) {
    if (onSubtitleTracksForItem != null) {
      return onSubtitleTracksForItem!(boxId, itemId);
    }
    return super.subtitleTracksForItem(boxId, itemId);
  }

  @override
  Future<Uint8List> readSubtitleBytes({
    required String boxId,
    required String subId,
  }) {
    if (onReadSubtitleBytes != null) {
      return onReadSubtitleBytes!(boxId, subId);
    }
    return super.readSubtitleBytes(boxId: boxId, subId: subId);
  }

  @override
  Future<void> updateMediaProgress({
    required String boxId,
    required String itemId,
    required int positionMilliseconds,
    required int durationMilliseconds,
    double playbackRate = 1.0,
    String? audioTrackId,
    String? primarySubtitleId,
    String? secondarySubtitleId,
    int? lastOpenedAtMilliseconds,
  }) async {
    if (onUpdateMediaProgress != null) {
      await onUpdateMediaProgress!();
      return;
    }
    await super.updateMediaProgress(
      boxId: boxId,
      itemId: itemId,
      positionMilliseconds: positionMilliseconds,
      durationMilliseconds: durationMilliseconds,
      playbackRate: playbackRate,
      audioTrackId: audioTrackId,
      primarySubtitleId: primarySubtitleId,
      secondarySubtitleId: secondarySubtitleId,
      lastOpenedAtMilliseconds: lastOpenedAtMilliseconds,
    );
  }
}
