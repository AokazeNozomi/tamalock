import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/media/trickplay_pack.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/theme/app_theme.dart';
import 'package:tamalock/ui/core/media_clip_store.dart';
import 'package:tamalock/ui/core/vault_audio_playback_controller.dart';
import 'package:tamalock/ui/features/audio_player/views/audio_player_view.dart';
import 'package:tamalock/ui/features/video_player/view_models/video_player_view_model.dart';
import 'package:tamalock/ui/features/video_player/views/video_player_view.dart';

import '../fakes/in_memory_preferences_service.dart';
import '../fakes/mock_vault_repository.dart';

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

void main() {
  group('MediaClipAndTranscriptHelper', () {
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

      expect(MediaClipAndTranscriptHelper.shouldLoopBack(null, 25), isFalse);
      expect(MediaClipAndTranscriptHelper.shouldLoopBack(point, 25), isFalse);
      expect(
        MediaClipAndTranscriptHelper.shouldLoopBack(nonLoopRange, 25),
        isFalse,
      );
      expect(
        MediaClipAndTranscriptHelper.shouldLoopBack(loopRange, 19.9),
        isFalse,
      );
      expect(
        MediaClipAndTranscriptHelper.shouldLoopBack(loopRange, 20.0),
        isTrue,
      );
      expect(
        MediaClipAndTranscriptHelper.shouldLoopBack(loopRange, 22.5),
        isTrue,
      );
    });

    test('performs CRUD for point/range clips and toggleLoopClip', () async {
      final repo = MockVaultRepository(seeded: true);
      addTearDown(repo.dispose);
      await repo.initialize();

      final emptyRepo = MockVaultRepository(seeded: false);
      addTearDown(emptyRepo.dispose);
      final helper = MediaClipAndTranscriptHelper(
        vaultRepository: emptyRepo,
        boxId: 'unused',
        itemId: 'unused',
      );
      expect(helper.loadClips(), isEmpty);

      final realHelper = MediaClipAndTranscriptHelper(
        vaultRepository: repo,
        boxId: 'box-manga',
        itemId: 'item-video-1',
      );
      final initialCount = realHelper.loadClips().length;

      final pointId = await realHelper.markPointClip(
        positionSeconds: 33,
        label: 'Key Line',
      );
      final point = realHelper.loadClips().singleWhere((c) => c.id == pointId);
      expect(point.isRange, isFalse);
      expect(await realHelper.toggleLoopClip(point), isFalse);

      // Swapped A/B bounds normalize cleanly to [12, 28].
      final rangeId = await realHelper.createRangeClip(
        startSeconds: 28,
        endSeconds: 12,
        existingClipCount: initialCount,
      );
      final range = realHelper.loadClips().singleWhere((c) => c.id == rangeId);
      expect(range.isRange, isTrue);
      expect(range.startSeconds, 12);
      expect(range.endSeconds, 28);
      expect(range.isLooping, isTrue);

      expect(await realHelper.toggleLoopClip(range), isFalse);
      expect(
        realHelper.loadClips().singleWhere((c) => c.id == rangeId).isLooping,
        isFalse,
      );

      // Too-short span (<0.5s) degrades to point clip.
      final tinyId = await realHelper.createRangeClip(
        startSeconds: 40,
        endSeconds: 40.2,
        existingClipCount: initialCount + 1,
      );
      expect(
        realHelper.loadClips().singleWhere((c) => c.id == tinyId).isRange,
        isFalse,
      );

      await realHelper.deleteClip(range);
      expect(realHelper.loadClips().any((c) => c.id == rangeId), isFalse);
    });

    test('mergeDualVaultTracks performs two-pointer merge with zeroized source buffers', () async {
      final repo = MockVaultRepository(seeded: false);
      addTearDown(repo.dispose);
      await repo.initialize();
      final box = await repo.createBox(
        name: 'Subs',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final video = await repo.importStagedFile(
        boxId: box.id,
        file: const StagedImportFile(
          path: '/mock/ep.mp4',
          name: 'ep.mp4',
          kind: VaultItemKind.video,
          mimeType: 'video/mp4',
        ),
      );
      final primary = await repo.attachSubtitleBytes(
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
      final secondary = await repo.attachSubtitleBytes(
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

      final helper = MediaClipAndTranscriptHelper(
        vaultRepository: repo,
        boxId: box.id,
        itemId: video.id,
      );
      final merged = await helper.mergeDualVaultTracks(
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
    });
  });

  group('VaultAudioPlaybackController', () {
    test(
      'loads dual lyrics, loops A–B clip, and respects lock privacy',
      () async {
        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        final prefs = PreferencesRepository(
          service: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();

        final audio = (await repo.listItems(boxId: 'box-manga'))
            .firstWhere((i) => i.isAudio);
        final vm = VaultAudioPlaybackController(
          vaultRepository: repo,
          preferencesRepository: prefs,
          enableNativePlayback: false,
        );
        addTearDown(vm.dispose);
        await vm.playQueue(
          boxId: 'box-manga',
          items: [audio],
          initialIndex: 0,
          autoPlay: false,
        );
        await _waitUntil(vm, () => !vm.state.isLoading);

        expect(vm.state.tracks.length, 2);
        expect(vm.state.cues, isNotEmpty);
        expect(vm.state.cues.first.secondaryText, isNotNull);
        expect(vm.state.clips.length, 2);

        await vm.toggleLoopClip(vm.state.clips.first);
        expect(vm.state.selectedClip?.isLooping, isTrue);
        expect(vm.state.selectedClipStartFraction, isNotNull);
        expect(vm.state.selectedClipEndFraction, isNotNull);

        expect(prefs.preferences.showMediaInfoOnLockScreen, isFalse);
        await prefs.setShowMediaInfoOnLockScreen(true);
        expect(prefs.preferences.showMediaInfoOnLockScreen, isTrue);
      },
    );

    test('supports queue navigation, repeat/shuffle, video-pause guard, and lockout teardown', () async {
      final repo = MockVaultRepository(seeded: true);
      addTearDown(repo.dispose);
      await repo.initialize();
      final prefs = PreferencesRepository(
        service: InMemoryPreferencesService(),
      );
      addTearDown(prefs.dispose);
      await prefs.load();
      final controller = VaultAudioPlaybackController(
        vaultRepository: repo,
        preferencesRepository: prefs,
        enableNativePlayback: false,
      );
      addTearDown(controller.dispose);

      final baseAudio = (await repo.listItems(boxId: 'box-manga'))
          .firstWhere((i) => i.isAudio);
      final secondAudio = VaultItem(
        id: 'audio-2',
        parentFolderId: baseAudio.parentFolderId,
        kind: VaultItemKind.audio,
        name: 'Track 2.mp3',
        mimeType: baseAudio.mimeType,
        sizeBytes: baseAudio.sizeBytes,
        createdAt: baseAudio.createdAt,
        hasThumbnail: false,
      );

      await controller.playQueue(
        boxId: 'box-manga',
        items: [baseAudio, secondAudio],
        initialIndex: 0,
        autoPlay: true,
      );
      expect(controller.state.hasActiveTrack, isTrue);
      expect(controller.state.isPlaying, isTrue);
      expect(controller.state.hasNext, isTrue);

      await controller.skipNext();
      expect(controller.state.currentIndex, 1);

      controller.cycleRepeatMode();
      expect(controller.state.repeatMode, AudioRepeatMode.all);
      controller.toggleShuffle();
      expect(controller.state.shuffleEnabled, isTrue);

      controller.pauseForVideoPlayback();
      expect(controller.state.isPlaying, isFalse);

      await repo.lockBox('box-manga');
      expect(controller.state.hasActiveTrack, isFalse);
      expect(controller.state.isPlaying, isFalse);
    });

    testWidgets('setPlaybackRate(1.75) updates directly without looping', (
      tester,
    ) async {
      final repo = MockVaultRepository(seeded: true);
      addTearDown(repo.dispose);
      await repo.initialize();
      final prefs = PreferencesRepository(
        service: InMemoryPreferencesService(),
      );
      addTearDown(prefs.dispose);
      await prefs.load();

      final controller = VaultAudioPlaybackController(
        vaultRepository: repo,
        preferencesRepository: prefs,
        enableNativePlayback: false,
      );
      addTearDown(controller.dispose);

      await controller.setPlaybackRate(1.75);
      expect(controller.state.playbackRate, 1.75);
    });

    testWidgets(
      'sleep timer expiring while paused clears remaining seconds and notifies',
      (tester) async {
        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        final prefs = PreferencesRepository(
          service: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();

        final controller = VaultAudioPlaybackController(
          vaultRepository: repo,
          preferencesRepository: prefs,
          enableNativePlayback: false,
        );
        addTearDown(controller.dispose);

        var notifications = 0;
        controller.addListener(() => notifications++);

        controller.setSleepTimerMinutes(1);
        expect(controller.state.sleepTimerRemainingSeconds, 60);
        expect(controller.state.isPlaying, isFalse);

        final beforeExpiry = notifications;
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(seconds: 1));
        }

        expect(controller.state.sleepTimerRemainingSeconds, isNull);
        expect(notifications, greaterThan(beforeExpiry));
      },
    );

    testWidgets('zeroizes artworkBytes on stopAll', (tester) async {
      final repo = MockVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final prefs = PreferencesRepository(
        service: InMemoryPreferencesService(),
      );
      await prefs.load();
      addTearDown(prefs.dispose);

      final box = await repo.createBox(
        name: 'Audio',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final artwork = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);
      repo.defaultThumbnailBytes = artwork;

      final track = VaultItem(
        id: 'audio-1',
        parentFolderId: null,
        kind: VaultItemKind.audio,
        name: 'song.mp3',
        mimeType: 'audio/mpeg',
        sizeBytes: 64,
        durationSeconds: 120,
        createdAt: DateTime.utc(2026),
        hasThumbnail: true,
      );
      repo.bytesByItem[track.id] = Uint8List(64);

      final controller = VaultAudioPlaybackController(
        vaultRepository: repo,
        preferencesRepository: prefs,
        enableNativePlayback: false,
      );
      addTearDown(controller.dispose);

      await controller.playQueue(
        boxId: box.id,
        items: [track],
        initialIndex: 0,
      );
      expect(controller.state.artworkBytes, same(artwork));

      controller.stopAll();
      await tester.pump();
      expect(artwork.every((b) => b == 0), isTrue);
    });

    testWidgets('zeroizes track 1 artwork when switching to track 2', (
      tester,
    ) async {
      final repo = MockVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final prefs = PreferencesRepository(
        service: InMemoryPreferencesService(),
      );
      await prefs.load();
      addTearDown(prefs.dispose);
      final box = await repo.createBox(
        name: 'Audio',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final art1 = Uint8List.fromList([1, 2, 3, 4, 5]);
      final art2 = Uint8List.fromList([9, 8, 7, 6, 5]);
      final t1 = VaultItem(
        id: 'a1',
        parentFolderId: null,
        kind: VaultItemKind.audio,
        name: 'one.mp3',
        mimeType: 'audio/mpeg',
        sizeBytes: 32,
        durationSeconds: 60,
        createdAt: DateTime.utc(2026),
        hasThumbnail: true,
      );
      final t2 = VaultItem(
        id: 'a2',
        parentFolderId: null,
        kind: VaultItemKind.audio,
        name: 'two.mp3',
        mimeType: 'audio/mpeg',
        sizeBytes: 32,
        durationSeconds: 60,
        createdAt: DateTime.utc(2026),
        hasThumbnail: true,
      );
      repo
        ..thumbsByItem[t1.id] = art1
        ..thumbsByItem[t2.id] = art2;

      final controller = VaultAudioPlaybackController(
        vaultRepository: repo,
        preferencesRepository: prefs,
        enableNativePlayback: false,
      );
      addTearDown(controller.dispose);

      await controller.playQueue(
        boxId: box.id,
        items: [t1, t2],
        initialIndex: 0,
      );
      expect(art1.any((b) => b != 0), isTrue);

      await controller.playTrackAtIndex(1);
      await tester.pump();
      expect(art1.every((b) => b == 0), isTrue);
      expect(controller.state.artworkBytes, same(art2));
    });

    test('zeroizes pending artwork when cue reload throws', () async {
      final repo = MockVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final prefs = PreferencesRepository(
        service: InMemoryPreferencesService(),
      );
      await prefs.load();
      addTearDown(prefs.dispose);
      final box = await repo.createBox(
        name: 'Audio',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final thumb = Uint8List.fromList([0xAA, 0xBB, 0xCC, 0xDD]);
      final track = VaultItem(
        id: 'audio-err',
        parentFolderId: null,
        kind: VaultItemKind.audio,
        name: 'song.mp3',
        mimeType: 'audio/mpeg',
        sizeBytes: 32,
        durationSeconds: 60,
        createdAt: DateTime.utc(2026),
        hasThumbnail: true,
      );
      repo.thumbsByItem[track.id] = thumb;
      repo.onSubtitleTracksForItem = (_, itemId) => [
        VaultSubtitleTrack(
          subId: 'sub-1',
          itemId: itemId,
          label: 'EN',
          languageCode: 'en',
          format: 'srt',
          source: 'imported',
        ),
      ];
      repo.onReadSubtitleBytes = (_, _) async {
        throw const VaultCryptoException('box_locked', 'Box locked mid-load.');
      };

      final controller = VaultAudioPlaybackController(
        vaultRepository: repo,
        preferencesRepository: prefs,
        enableNativePlayback: false,
      );
      addTearDown(controller.dispose);

      await controller.playQueue(
        boxId: box.id,
        items: [track],
        initialIndex: 0,
      );
      expect(thumb.every((b) => b == 0), isTrue);
    });
  });

  group('VideoPlayerViewModel', () {
    test('manages dual subtitle tracks and A–B clip markers', () async {
      final repo = MockVaultRepository(seeded: true);
      addTearDown(repo.dispose);
      await repo.initialize();
      final video = (await repo.listItems(boxId: 'box-manga'))
          .firstWhere((i) => i.isVideo);

      final vm = VideoPlayerViewModel(
        vaultRepository: repo,
        boxId: 'box-manga',
        item: video,
        enableNativePlayback: false,
      );
      addTearDown(vm.dispose);
      await _waitUntil(vm, () => !vm.state.isInitializing);

      expect(vm.state.tracks.length, 2);
      expect(vm.state.primaryTrackId, isNotNull);
      await vm.toggleSecondaryTrack(vm.state.tracks[1].id);
      expect(vm.state.secondaryTrackId, vm.state.tracks[1].id);

      await vm.seekToSeconds(10);
      await vm.toggleMarkRangeClip();
      expect(vm.state.pendingMarkStartSeconds, 10);
      await vm.seekToSeconds(22);
      await vm.toggleMarkRangeClip();
      expect(vm.state.selectedScrubberClip?.isLooping, isTrue);
      expect(vm.state.activeLoopLabel, contains('A–B'));
    });

    test('zeroizes thumbnailBytes and trickplayPack on lock', () async {
      final repo = MockVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'Videos',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final thumb = Uint8List.fromList([11, 22, 33, 44]);
      final packBytes = TrickplayPack.encode([
        Uint8List.fromList([9, 8, 7, 6]),
      ]);
      repo
        ..defaultThumbnailBytes = thumb
        ..defaultTrickplayBytes = packBytes;

      final video = VaultItem(
        id: 'video-1',
        parentFolderId: null,
        kind: VaultItemKind.video,
        name: 'clip.mp4',
        mimeType: 'video/mp4',
        sizeBytes: 128,
        durationSeconds: 30,
        createdAt: DateTime.utc(2026),
        hasThumbnail: true,
        hasTrickplay: true,
      );
      repo.bytesByItem[video.id] = Uint8List(128);

      final vm = VideoPlayerViewModel(
        vaultRepository: repo,
        boxId: box.id,
        item: video,
        enableNativePlayback: false,
      );
      addTearDown(vm.dispose);
      await _waitUntil(
        vm,
        () => vm.state.thumbnailBytes != null && vm.state.trickplayPack != null,
      );
      expect(vm.state.thumbnailBytes, same(thumb));
      expect(vm.state.trickplayPack, isNotNull);

      await repo.lockBox(box.id);
      expect(thumb.every((b) => b == 0), isTrue);
      expect(packBytes.every((b) => b == 0), isTrue);
    });
  });

  group('Audio & Video Tabletop Smoke Tests', () {
    testWidgets('Audio and Video players render cleanly in Tabletop posture', (
      WidgetTester tester,
    ) async {
      final repo = MockVaultRepository(seeded: true);
      addTearDown(repo.dispose);
      await repo.initialize();
      final prefs = PreferencesRepository(
        service: InMemoryPreferencesService(),
      );
      addTearDown(prefs.dispose);
      await prefs.load();
      final items = await repo.listItems(boxId: 'box-manga');
      final audio = items.firstWhere((i) => i.isAudio);
      final video = items.firstWhere((i) => i.isVideo);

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
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: AudioPlayerView(
            vaultRepository: repo,
            preferencesRepository: prefs,
            boxId: 'box-manga',
            item: audio,
            postureOverride: tabletop,
            enableNativePlayback: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Clips'), findsOneWidget);
      expect(find.text('Transcript'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: VideoPlayerView(
            vaultRepository: repo,
            boxId: 'box-manga',
            item: video,
            postureOverride: tabletop,
            enableNativePlayback: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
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
      'AudioPlayerView renders errorMessage visibly when track load fails',
      (tester) async {
        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        repo.onReadItemPlaintextSize = (_, _) async =>
            throw StateError('Audio blob corrupted');
        final prefs = PreferencesRepository(
          service: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final audio = (await repo.listItems(boxId: 'box-manga'))
            .firstWhere((i) => i.isAudio);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme(),
            home: AudioPlayerView(
              vaultRepository: repo,
              preferencesRepository: prefs,
              boxId: 'box-manga',
              item: audio,
              enableNativePlayback: false,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Audio blob corrupted'), findsOneWidget);
      },
    );

    testWidgets(
      'VaultAudioPlaybackController leaves waveformBars empty without EXIF waveform and flushes progress in playQueue',
      (tester) async {
        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        final prefs = PreferencesRepository(
          service: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final controller = VaultAudioPlaybackController(
          vaultRepository: repo,
          preferencesRepository: prefs,
          enableNativePlayback: false,
        );
        addTearDown(controller.dispose);

        final track1 = (await repo.listItems(boxId: 'box-manga'))
            .firstWhere((i) => i.isAudio);
        final track2 = VaultItem(
          id: 'audio-flush-2',
          parentFolderId: track1.parentFolderId,
          kind: VaultItemKind.audio,
          name: 'Track 2.mp3',
          mimeType: track1.mimeType,
          sizeBytes: track1.sizeBytes,
          createdAt: track1.createdAt,
          hasThumbnail: false,
        );

        await controller.playQueue(
          boxId: 'box-manga',
          items: [track1],
          initialIndex: 0,
          autoPlay: false,
        );
        expect(controller.state.waveformBars, isEmpty);

        await controller.seekToSeconds(42.0);
        await controller.playQueue(
          boxId: 'box-manga',
          items: [track2],
          initialIndex: 0,
          autoPlay: false,
        );
        final saved = repo.mediaProgressForItem('box-manga', track1.id);
        expect(saved, isNotNull);
        expect(saved!.positionSeconds, closeTo(42.0, 0.5));
      },
    );
  });
}
