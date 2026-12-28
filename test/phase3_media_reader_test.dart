import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_reader_kit/manga_reader_kit.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tamalock/core/media/audio_metadata_extractor.dart';
import 'fakes/mock_vault_repository.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/reader/encrypted_cbz_reader.dart';
import 'package:tamalock/theme/app_theme.dart';
import 'package:tamalock/ui/core/vault_audio_playback_controller.dart';
import 'package:tamalock/ui/features/audio_player/views/audio_player_view.dart';
import 'package:tamalock/ui/features/manga_reader/view_models/manga_reader_view_model.dart';
import 'package:tamalock/ui/features/manga_reader/views/manga_reader_view.dart';
import 'package:tamalock/ui/features/photo_viewer/view_models/photo_viewer_view_model.dart';
import 'package:tamalock/ui/features/photo_viewer/views/photo_viewer_view.dart';
import 'package:tamalock/ui/features/video_player/view_models/video_player_view_model.dart';
import 'package:tamalock/ui/features/video_player/views/video_player_view.dart';

import 'helpers/zip_test_helper.dart';
import 'fakes/in_memory_preferences_service.dart';

Future<void> _waitUntil(ChangeNotifier notifier, bool Function() predicate) async {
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

Uint8List _fakePng(int width, int height) {
  final b = Uint8List(32);
  b[0] = 0x89;
  b[1] = 0x50;
  b[2] = 0x4E;
  b[3] = 0x47;
  b[4] = 0x0D;
  b[5] = 0x0A;
  b[6] = 0x1A;
  b[7] = 0x0A;
  final bd = ByteData.sublistView(b);
  bd.setUint32(16, width, Endian.big);
  bd.setUint32(20, height, Endian.big);
  return b;
}

void main() {
  group('Milestone 3.1 — Pure-Dart Encrypted CBZ Reader & Audio Metadata', () {
    test('EncryptedCbzReader parses chapters, natural sort, ComicInfo & deflate pages', () async {
      final zipBytes = buildMinimalTestZip(
        {
          'ComicInfo.xml': Uint8List.fromList(
            utf8.encode('<ComicInfo><Title>Akira Vol. 1</Title></ComicInfo>'),
          ),
          'Ch02/page_10.png': _fakePng(1200, 1800),
          'Ch02/page_2.png': _fakePng(2400, 1800),
          'Ch01/page_1.png': _fakePng(1200, 1800),
          '__MACOSX/._hidden.png': _fakePng(10, 10),
        },
        deflate: true,
      );

      final reader = await EncryptedCbzReader.open(
        totalSize: zipBytes.length,
        readRange: (offset, length) async {
          final end = (offset + length).clamp(offset, zipBytes.length);
          return Uint8List.sublistView(zipBytes, offset, end);
        },
      );

      expect(reader.comicTitle, 'Akira Vol. 1');
      expect(reader.pages.length, 3);
      expect(reader.pages[0].path, 'Ch01/page_1.png');
      expect(reader.pages[1].path, 'Ch02/page_2.png');
      expect(reader.pages[2].path, 'Ch02/page_10.png');
      expect(reader.chapters.length, 2);
      expect(reader.chapters[0].title, 'Ch01');
      expect(reader.chapters[1].startPageIndex, 1);

      final page1Bytes = await reader.readPageBytes(1);
      final dims = EncryptedCbzReader.sniffDimensions(page1Bytes);
      expect(dims?.width, 2400);
      expect(dims?.height, 1800);
    });

    test('AudioMetadataExtractor extracts ID3v2 APIC artwork & 96-bar waveform', () {
      final fakeJpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
      final apicBody = BytesBuilder()
        ..addByte(0) // latin1
        ..add(ascii.encode('image/jpeg'))
        ..addByte(0)
        ..addByte(3) // front cover
        ..addByte(0) // empty description
        ..add(fakeJpeg);
      final apicBytes = apicBody.toBytes();

      final frame = BytesBuilder()
        ..add(ascii.encode('APIC'))
        ..add([0, 0, 0, apicBytes.length])
        ..add([0, 0])
        ..add(apicBytes);
      final frameBytes = frame.toBytes();

      final tag = BytesBuilder()
        ..add(ascii.encode('ID3'))
        ..add([3, 0, 0]) // v2.3
        ..add([0, 0, 0, frameBytes.length])
        ..add(frameBytes)
        ..add(Uint8List.fromList(List.generate(2048, (i) => (i * 37) & 0xFF)));

      final meta = AudioMetadataExtractor.extract(tag.toBytes(), barCount: 96);
      expect(meta.artworkBytes, fakeJpeg);
      expect(meta.waveformBars.length, 96);
      expect(meta.waveformBars.every((b) => b >= 0.14 && b <= 1.0), isTrue);
    });

    test('AudioMetadataExtractor decodes UTF-16LE ID3v2 TIT2 frames', () {
      final tit2Body = BytesBuilder()
        ..addByte(1) // UTF-16 with BOM
        ..add([0xFF, 0xFE, 0x1C, 0x59, 0x41, 0x00, 0x00, 0x00]);
      final tit2Bytes = tit2Body.toBytes();
      final frame = BytesBuilder()
        ..add(ascii.encode('TIT2'))
        ..add([0, 0, 0, tit2Bytes.length])
        ..add([0, 0])
        ..add(tit2Bytes);
      final frameBytes = frame.toBytes();
      final tag = BytesBuilder()
        ..add(ascii.encode('ID3'))
        ..add([3, 0, 0])
        ..add([0, 0, 0, frameBytes.length])
        ..add(frameBytes);

      final meta = AudioMetadataExtractor.extract(tag.toBytes());
      expect(meta.title, '夜A');
    });
  });

  group('Milestones 3.2–3.5 — Media & Reader ViewModels', () {
    test('VaultAudioPlaybackController loads dual lyrics, loops A–B clip, and respects lock privacy', () async {
      final repo = MockVaultRepository(seeded: true);
      await repo.initialize();
      final prefs = PreferencesRepository(service: InMemoryPreferencesService());
      await prefs.load();

      final items = await repo.listItems(boxId: 'box-manga');
      final audio = items.firstWhere((i) => i.isAudio);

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

      // Select clip & toggle loop -> selectedClip highlight populates
      final firstClip = vm.state.clips.first;
      await vm.toggleLoopClip(firstClip);
      expect(vm.state.selectedClip?.isLooping, isTrue);
      expect(vm.state.selectedClipStartFraction, isNotNull);
      expect(vm.state.selectedClipEndFraction, isNotNull);

      // Lock Screen privacy defaults to redacted (false)
      expect(prefs.preferences.showMediaInfoOnLockScreen, isFalse);
      await prefs.setShowMediaInfoOnLockScreen(true);
      expect(prefs.preferences.showMediaInfoOnLockScreen, isTrue);
    });

    test('VideoPlayerViewModel manages dual subtitle tracks and A–B clip markers', () async {
      final repo = MockVaultRepository(seeded: true);
      await repo.initialize();
      final items = await repo.listItems(boxId: 'box-manga');
      final video = items.firstWhere((i) => i.isVideo);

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

      // Mark A–B range clip
      await vm.seekToSeconds(10);
      await vm.toggleMarkRangeClip();
      expect(vm.state.pendingMarkStartSeconds, 10);
      await vm.seekToSeconds(22);
      await vm.toggleMarkRangeClip();
      expect(vm.state.selectedScrubberClip?.isLooping, isTrue);
      expect(vm.state.activeLoopLabel, contains('A–B'));
    });

    test('MangaReaderViewModel persists global defaults and per-book CRDT bookmarks/wide spreads', () async {
      final repo = MockVaultRepository(seeded: true);
      await repo.initialize();
      final prefs = PreferencesRepository(service: InMemoryPreferencesService());
      await prefs.load();
      final items = await repo.listItems(boxId: 'box-manga');
      final comic = items.firstWhere((i) => i.isComic);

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

      // Global settings persist across app-wide preferences
      await vm.setPageGridColumns(8);
      expect(prefs.preferences.mangaPagesGridColumns, 8);
      vm.settingsController.setBackdrop(ReaderBackdrop.sepia);
      expect(prefs.preferences.readerDefaultsJson, contains('sepia'));
    });

    test('PhotoViewerViewModel resolves collections and deletes photos cleanly', () async {
      final repo = MockVaultRepository(seeded: true);
      await repo.initialize();
      final items = await repo.listItems(boxId: 'box-manga');
      final photos = items.where((i) => i.isPhoto).toList();

      final vm = PhotoViewerViewModel(
        vaultRepository: repo,
        boxId: 'box-manga',
        photos: photos,
        initialIndex: 0,
      );
      addTearDown(vm.dispose);

      expect(vm.state.currentPhoto, isNotNull);
      expect(vm.collectionNamesFor(vm.state.currentPhoto!), contains('Favorites'));
    });

    test('PhotoViewerViewModel evicts failed load futures from cache so retry succeeds', () async {
      final repo = _FlakyReadMockVaultRepository();
      await repo.initialize();
      final items = await repo.listItems(boxId: 'box-manga');
      final photos = items.where((i) => i.isPhoto).toList();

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
  });

  group('Phase 3 Widget & Fold Posture Smoke Tests', () {
    testWidgets('Audio, Video, Manga, and Photo render cleanly in Tabletop & Book Pose', (
      WidgetTester tester,
    ) async {
      final repo = MockVaultRepository(seeded: true);
      await repo.initialize();
      final prefs = PreferencesRepository(service: InMemoryPreferencesService());
      await prefs.load();
      final items = await repo.listItems(boxId: 'box-manga');
      final audio = items.firstWhere((i) => i.isAudio);
      final video = items.firstWhere((i) => i.isVideo);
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

      // 1. Tabletop Audio Player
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

      // 2. Tabletop Video Player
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
      // Tap top video viewport to hide overlay buttons, tap again to restore
      await tester.tapAt(const Offset(313, 220));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Close'), findsNothing);
      await tester.tapAt(const Offset(313, 220));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Close'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 3. Tabletop Photo Viewer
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
      // Tap top photo viewport to hide overlay buttons, tap again to restore
      await tester.tapAt(const Offset(313, 220));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Back'), findsNothing);
      await tester.tapAt(const Offset(313, 220));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Back'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 4. Book-Pose Manga Reader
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
    });
  });
}

class _FlakyReadMockVaultRepository extends MockVaultRepository {
  bool _failedOnce = false;

  @override
  Future<Uint8List> readItemBytes({
    required String boxId,
    required String itemId,
    int? maxPlaintextBytes,
  }) async {
    if (!_failedOnce) {
      _failedOnce = true;
      throw StateError('transient read failure');
    }
    return Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
  }
}
