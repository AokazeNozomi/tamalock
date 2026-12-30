import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/features/media_playback/video_player/mpv_track_bridge.dart';
import 'package:tamalock/platform/encrypted_media_server.dart';

import '../fakes/test_vault_harness.dart';

final class _FakePlayerState extends Fake implements PlayerState {
  _FakePlayerState(this._tracks);

  Tracks _tracks;

  @override
  Tracks get tracks => _tracks;

  set tracks(Tracks value) => _tracks = value;
}

final class _FakePlayerStream extends Fake implements PlayerStream {
  _FakePlayerStream(this._tracksController);

  final StreamController<Tracks> _tracksController;

  @override
  Stream<Tracks> get tracks => _tracksController.stream;
}

final class _FakeNativePlayer extends Fake implements NativePlayer {
  _FakeNativePlayer({required this.onCommand, required this.onSetProperty});

  final Future<void> Function(List<String> args) onCommand;
  final Future<void> Function(String key, String value) onSetProperty;

  @override
  Future<void> command(
    List<String> command, {
    bool waitForInitialization = true,
  }) => onCommand(command);

  @override
  Future<void> setProperty(
    String property,
    String value, {
    bool waitForInitialization = true,
  }) => onSetProperty(property, value);
}

final class _FakePlayer extends Fake implements Player {
  _FakePlayer({
    required this.onCommand,
    required this.onSetProperty,
    List<SubtitleTrack> initialSubtitles = const [],
  }) : _tracksController = StreamController<Tracks>.broadcast() {
    _state = _FakePlayerState(Tracks(subtitle: initialSubtitles));
    _stream = _FakePlayerStream(_tracksController);
    _platform = _FakeNativePlayer(
      onCommand: onCommand,
      onSetProperty: onSetProperty,
    );
  }

  final Future<void> Function(List<String> args) onCommand;
  final Future<void> Function(String key, String value) onSetProperty;
  final StreamController<Tracks> _tracksController;
  late final _FakePlayerState _state;
  late final _FakePlayerStream _stream;
  late final _FakeNativePlayer _platform;
  final List<SubtitleTrack> setSubtitleTrackCalls = [];

  @override
  PlatformPlayer? get platform => _platform;

  @override
  PlayerState get state => _state;

  @override
  PlayerStream get stream => _stream;

  void emitSubtitles(List<SubtitleTrack> subtitles) {
    final next = Tracks(subtitle: subtitles);
    _state.tracks = next;
    _tracksController.add(next);
  }

  void setSubtitlesSilently(List<SubtitleTrack> subtitles) {
    _state.tracks = Tracks(subtitle: subtitles);
  }

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {
    setSubtitleTrackCalls.add(track);
  }

  Future<void> close() => _tracksController.close();
}

final class _FakeMediaLoopbackServer extends Fake
    implements EncryptedMediaLoopbackServer {
  @override
  Uri subtitleUri(VaultItem subtitleItem) =>
      Uri.parse('http://127.0.0.1:43210/subtitle/tok/${subtitleItem.id}.srt');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<
    ({TestVaultEnv env, String boxId, String itemId, String sub1, String sub2})
  >
  setupTwoSubtitles() async {
    final env = createTestVaultEnv();
    final seeded = await seedTestVault(env);
    final s1 = await env.media.attachSubtitleBytes(
      boxId: seeded.primaryBox.id,
      itemId: seeded.video.id,
      subtitleBytes: Uint8List.fromList(
        utf8.encode('1\n00:00:01,000 --> 00:00:02,000\nOne\n'),
      ),
      label: 'EN',
      languageCode: 'en',
      format: 'srt',
    );
    final s2 = await env.media.attachSubtitleBytes(
      boxId: seeded.primaryBox.id,
      itemId: seeded.video.id,
      subtitleBytes: Uint8List.fromList(
        utf8.encode('1\n00:00:01,000 --> 00:00:02,000\nTwo\n'),
      ),
      label: 'JA',
      languageCode: 'ja',
      format: 'srt',
    );
    return (
      env: env,
      boxId: seeded.primaryBox.id,
      itemId: seeded.video.id,
      sub1: s1!.subId,
      sub2: s2!.subId,
    );
  }

  group('MpvTrackBridge', () {
    test(
      'serializes concurrent distinct subId loads without racing track IDs',
      () async {
        final ctx = await setupTwoSubtitles();
        final server = _FakeMediaLoopbackServer();
        final firstSubAddEntered = Completer<void>();
        final releaseFirstSubAdd = Completer<void>();
        final commandOrder = <String>[];
        var concurrentSubAdds = 0;
        var maxConcurrentSubAdds = 0;
        var nextSid = 10;
        late _FakePlayer player;

        player = _FakePlayer(
          onCommand: (args) async {
            if (args.first == 'sub-add') {
              concurrentSubAdds++;
              if (concurrentSubAdds > maxConcurrentSubAdds) {
                maxConcurrentSubAdds = concurrentSubAdds;
              }
              final label = args[3];
              commandOrder.add('start:$label');
              if (commandOrder.length == 1) {
                firstSubAddEntered.complete();
                await releaseFirstSubAdd.future;
              }
              final assigned = (nextSid++).toString();
              final updated = [
                ...player.state.tracks.subtitle,
                SubtitleTrack(assigned, label, null),
              ];
              player.emitSubtitles(updated);
              commandOrder.add('end:$label');
              concurrentSubAdds--;
            }
          },
          onSetProperty: (_, _) async {},
        );
        addTearDown(player.close);

        final bridge = MpvTrackBridge(
          mediaService: ctx.env.media,
          boxId: ctx.boxId,
          itemId: ctx.itemId,
          getMediaServer: () => server,
          getPlayer: () => player,
          isActive: () => true,
          isCaptionGenCurrent: (_) => true,
          onTracksUpdated: () {},
        );

        final f1 = bridge.ensureVaultSubtitleLoaded(player, ctx.sub1);
        await firstSubAddEntered.future;
        final f2 = bridge.ensureVaultSubtitleLoaded(player, ctx.sub2);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          commandOrder,
          equals(['start:EN']),
          reason: 'second sub-add must wait for the first to complete',
        );
        releaseFirstSubAdd.complete();

        final results = await Future.wait([f1, f2]);
        expect(maxConcurrentSubAdds, 1);
        expect(results[0], '10');
        expect(results[1], '11');
      },
    );

    test('deduplicates concurrent loads for identical subId', () async {
      final ctx = await setupTwoSubtitles();
      final server = _FakeMediaLoopbackServer();
      var subAddCount = 0;
      late _FakePlayer player;

      player = _FakePlayer(
        onCommand: (args) async {
          if (args.first == 'sub-add') {
            subAddCount++;
            player.emitSubtitles([
              ...player.state.tracks.subtitle,
              const SubtitleTrack('10', 'EN', null),
            ]);
          }
        },
        onSetProperty: (_, _) async {},
      );
      addTearDown(player.close);

      final bridge = MpvTrackBridge(
        mediaService: ctx.env.media,
        boxId: ctx.boxId,
        itemId: ctx.itemId,
        getMediaServer: () => server,
        getPlayer: () => player,
        isActive: () => true,
        isCaptionGenCurrent: (_) => true,
        onTracksUpdated: () {},
      );

      final results = await Future.wait([
        bridge.ensureVaultSubtitleLoaded(player, ctx.sub1),
        bridge.ensureVaultSubtitleLoaded(player, ctx.sub1),
      ]);
      expect(subAddCount, 1);
      expect(results, equals(['10', '10']));
    });

    test('applyDualSubtitles resets secondary-sid to no when vault load returns null', () async {
      final ctx = await setupTwoSubtitles();
      final server = _FakeMediaLoopbackServer();
      final props = <String, String>{};
      var nextSid = 10;
      late _FakePlayer player;

      player = _FakePlayer(
        onCommand: (args) async {
          if (args.first == 'sub-add') {
            final assigned = (nextSid++).toString();
            player.emitSubtitles([
              ...player.state.tracks.subtitle,
              SubtitleTrack(assigned, args[3], null),
            ]);
          }
        },
        onSetProperty: (key, value) async {
          props[key] = value;
        },
      );
      addTearDown(player.close);

      final bridge = MpvTrackBridge(
        mediaService: ctx.env.media,
        boxId: ctx.boxId,
        itemId: ctx.itemId,
        getMediaServer: () => server,
        getPlayer: () => player,
        isActive: () => true,
        isCaptionGenCurrent: (_) => true,
        onTracksUpdated: () {},
      );

      await bridge.applyDualSubtitles(
        primaryTrackId: 'vault:${ctx.sub1}',
        secondaryTrackId: 'vault:${ctx.sub2}',
        generation: 1,
      );
      expect(props['sid'], '10');
      expect(props['secondary-sid'], '11');

      await bridge.applyDualSubtitles(
        primaryTrackId: 'vault:${ctx.sub1}',
        secondaryTrackId: 'vault:missing_id',
        generation: 2,
      );
      expect(props['secondary-sid'], 'no');
    });

    test(
      'drops cached mutation and skips queued sub-add when inactive or reset',
      () async {
        final ctx = await setupTwoSubtitles();
        final server = _FakeMediaLoopbackServer();
        final entered = Completer<void>();
        final release = Completer<void>();
        var subAddCount = 0;
        var active = true;
        late _FakePlayer player;

        player = _FakePlayer(
          onCommand: (args) async {
            if (args.first == 'sub-add') {
              subAddCount++;
              if (subAddCount == 1) {
                entered.complete();
                await release.future;
              }
              player.emitSubtitles([
                ...player.state.tracks.subtitle,
                SubtitleTrack((9 + subAddCount).toString(), args[3], null),
              ]);
            }
          },
          onSetProperty: (_, _) async {},
        );
        addTearDown(player.close);

        final bridge = MpvTrackBridge(
          mediaService: ctx.env.media,
          boxId: ctx.boxId,
          itemId: ctx.itemId,
          getMediaServer: () => server,
          getPlayer: () => player,
          isActive: () => active,
          isCaptionGenCurrent: (_) => active,
          onTracksUpdated: () {},
        );

        // Lock invalidation while sub1 is mid-command and sub2 is queued.
        final f1 = bridge.ensureVaultSubtitleLoaded(player, ctx.sub1);
        await entered.future;
        final f2 = bridge.ensureVaultSubtitleLoaded(player, ctx.sub2);
        active = false;
        release.complete();
        expect(await f1, isNull);
        expect(await f2, isNull);
        expect(subAddCount, 1);

        // Post-reset load while active succeeds cleanly.
        bridge.reset();
        active = true;
        final postResetSid = await bridge.ensureVaultSubtitleLoaded(
          player,
          ctx.sub1,
        );
        expect(postResetSid, isNotNull);
        expect(subAddCount, 2);

        // Reset invalidation while in-flight also discards stale mutation.
        final entered2 = Completer<void>();
        final release2 = Completer<void>();
        var resetTestCalls = 0;
        late _FakePlayer player2;
        player2 = _FakePlayer(
          onCommand: (args) async {
            if (args.first == 'sub-add') {
              resetTestCalls++;
              if (resetTestCalls == 1) {
                entered2.complete();
                await release2.future;
              }
              player2.emitSubtitles([
                ...player2.state.tracks.subtitle,
                SubtitleTrack((19 + resetTestCalls).toString(), args[3], null),
              ]);
            }
          },
          onSetProperty: (_, _) async {},
        );
        addTearDown(player2.close);
        final bridge2 = MpvTrackBridge(
          mediaService: ctx.env.media,
          boxId: ctx.boxId,
          itemId: ctx.itemId,
          getMediaServer: () => server,
          getPlayer: () => player2,
          isActive: () => true,
          isCaptionGenCurrent: (_) => true,
          onTracksUpdated: () {},
        );
        final rf1 = bridge2.ensureVaultSubtitleLoaded(player2, ctx.sub1);
        await entered2.future;
        final rf2 = bridge2.ensureVaultSubtitleLoaded(player2, ctx.sub2);
        bridge2.reset();
        release2.complete();
        expect(await rf1, isNull);
        expect(await rf2, isNull);
        expect(resetTestCalls, 1);
      },
    );

    test(
      'filters loaded vault SIDs out of embedded subtitle options',
      () async {
        final ctx = await setupTwoSubtitles();
        final server = _FakeMediaLoopbackServer();
        late _FakePlayer player;

        player = _FakePlayer(
          onCommand: (args) async {
            if (args.first == 'sub-add') {
              player.emitSubtitles([
                ...player.state.tracks.subtitle,
                const SubtitleTrack('10', 'EN', null),
              ]);
            }
          },
          onSetProperty: (_, _) async {},
        );
        addTearDown(player.close);

        final bridge = MpvTrackBridge(
          mediaService: ctx.env.media,
          boxId: ctx.boxId,
          itemId: ctx.itemId,
          getMediaServer: () => server,
          getPlayer: () => player,
          isActive: () => true,
          isCaptionGenCurrent: (_) => true,
          onTracksUpdated: () {},
        );

        final sid = await bridge.ensureVaultSubtitleLoaded(player, ctx.sub1);
        expect(sid, '10');

        bridge.onTracksChanged(
          player,
          const Tracks(
            subtitle: [
              SubtitleTrack('1', 'Embedded EN', 'en'),
              SubtitleTrack('10', 'EN', null),
            ],
          ),
          selectedAudioTrackId: null,
          primaryTrackId: null,
          secondaryTrackId: null,
          captionGeneration: 1,
        );

        final ids = bridge.buildSubtitleOptions().map((o) => o.id).toList();
        expect(ids, contains('embedded:1'));
        expect(ids, contains('vault:${ctx.sub1}'));
        expect(ids, isNot(contains('embedded:10')));
      },
    );

    test('falls back to player.state.tracks on timeout and ignores stream timeout error on command failure', () async {
      final ctx = await setupTwoSubtitles();
      final server = _FakeMediaLoopbackServer();

      // (a) Silent state.tracks update without emitting on stream.tracks.
      late _FakePlayer silentPlayer;
      silentPlayer = _FakePlayer(
        onCommand: (args) async {
          if (args.first == 'sub-add') {
            silentPlayer.setSubtitlesSilently([
              ...silentPlayer.state.tracks.subtitle,
              const SubtitleTrack('42', 'EN', null),
            ]);
          }
        },
        onSetProperty: (_, _) async {},
      );
      addTearDown(silentPlayer.close);

      final silentBridge = MpvTrackBridge(
        mediaService: ctx.env.media,
        boxId: ctx.boxId,
        itemId: ctx.itemId,
        getMediaServer: () => server,
        getPlayer: () => silentPlayer,
        isActive: () => true,
        isCaptionGenCurrent: (_) => true,
        onTracksUpdated: () {},
        vaultSubtitleLoadTimeout: const Duration(milliseconds: 25),
      );
      final fallbackSid = await silentBridge.ensureVaultSubtitleLoaded(
        silentPlayer,
        ctx.sub1,
      );
      expect(fallbackSid, '42');

      // (b) Command failure while waiting must not leak unhandled timeout error.
      final failingPlayer = _FakePlayer(
        onCommand: (args) async {
          if (args.first == 'sub-add') {
            throw StateError('sub-add failed');
          }
        },
        onSetProperty: (_, _) async {},
      );
      addTearDown(failingPlayer.close);

      final failingBridge = MpvTrackBridge(
        mediaService: ctx.env.media,
        boxId: ctx.boxId,
        itemId: ctx.itemId,
        getMediaServer: () => server,
        getPlayer: () => failingPlayer,
        isActive: () => true,
        isCaptionGenCurrent: (_) => true,
        onTracksUpdated: () {},
        vaultSubtitleLoadTimeout: const Duration(milliseconds: 25),
      );

      final zoneErrors = <Object>[];
      String? failedSid;
      final done = Completer<void>();
      unawaited(
        runZonedGuarded<Future<void>>(
          () async {
            try {
              failedSid = await failingBridge.ensureVaultSubtitleLoaded(
                failingPlayer,
                ctx.sub1,
              );
              await Future<void>.delayed(const Duration(milliseconds: 50));
            } finally {
              if (!done.isCompleted) done.complete();
            }
          },
          (error, _) {
            zoneErrors.add(error);
          },
        ),
      );
      await done.future;

      expect(failedSid, isNull);
      expect(zoneErrors, isEmpty);
    });
  });
}
