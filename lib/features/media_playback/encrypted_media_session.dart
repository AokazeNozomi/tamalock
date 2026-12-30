import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:media_kit/media_kit.dart';

import '../../core/models/vault_models.dart';
import '../../platform/encrypted_media_server.dart';
import '../../platform/tamalock_platform_bridge.dart';
import 'media_clip_store.dart';

/// Shared media session and transport binding consolidating native `media_kit`
/// lifecycle, isolated high-frequency [positionSecondsListenable], stream
/// subscriptions, simulated headless ticking, periodic progress persistence,
/// A–B looping, and OS Now Playing / Remote Command integration for both
/// [AudioPlaybackController] and [VideoPlayerController].
class EncryptedMediaSession {
  EncryptedMediaSession({
    this.platformBridge,
    this.progressInterval = const Duration(seconds: 5),
    this.simTickInterval = const Duration(milliseconds: 100),
    this.loopCooldown = const Duration(milliseconds: 350),
  });

  final TamalockPlatformBridge? platformBridge;
  final Duration progressInterval;
  final Duration simTickInterval;
  final Duration loopCooldown;

  final ValueNotifier<double> _positionSeconds = ValueNotifier<double>(0.0);
  Player? _player;
  EncryptedMediaLoopbackServer? _mediaServer;
  final List<StreamSubscription<dynamic>> _subs = [];
  Timer? _simTimer;
  Timer? _progressPersistTimer;
  bool _loopSeekInFlight = false;
  DateTime? _lastLoopSeekAt;

  ValueListenable<double> get positionSecondsListenable => _positionSeconds;
  double get positionSeconds => _positionSeconds.value;
  set positionSeconds(double value) => _positionSeconds.value = value;

  Player? get player => _player;
  EncryptedMediaLoopbackServer? get mediaServer => _mediaServer;
  bool get hasNativePlayer => _player != null;

  void addSubscription(StreamSubscription<dynamic> sub) => _subs.add(sub);

  Future<({Player player, EncryptedMediaLoopbackServer server})?> startNative({
    required EncryptedMediaSource source,
    required String boxId,
    required VaultItem item,
    required PlayerConfiguration configuration,
    required bool Function() isCancelled,
    void Function(Player player)? beforeAttach,
  }) async {
    Player? player;
    EncryptedMediaLoopbackServer? server;
    try {
      player = Player(configuration: configuration);
      beforeAttach?.call(player);
      server = await EncryptedMediaLoopbackServer.start(
        source: source,
        boxId: boxId,
        mediaItem: item,
      );
      if (isCancelled()) {
        await teardownPlayerHandle(stop: player.stop, dispose: player.dispose);
        await server.close();
        return null;
      }
      _player = player;
      _mediaServer = server;
      return (player: player, server: server);
    } catch (_) {
      // Never clear _player/_mediaServer here: a newer generation may already
      // own those fields while this older startup failed.
      if (player != null) {
        await teardownPlayerHandle(stop: player.stop, dispose: player.dispose);
      }
      if (server != null) {
        await server.close().catchError((_) {});
      }
      rethrow;
    }
  }

  void bindPlayerStreams(
    Player player, {
    required void Function(bool playing) onPlaying,
    required void Function(double seconds) onPosition,
    required void Function(double seconds) onDuration,
    required VoidCallback onCompleted,
    void Function(Tracks tracks)? onTracks,
  }) {
    addSubscription(
      player.stream.playing.listen((playing) => onPlaying(playing)),
    );
    addSubscription(
      player.stream.position.listen(
        (pos) => onPosition(pos.inMilliseconds / 1000.0),
      ),
    );
    addSubscription(
      player.stream.duration.listen(
        (dur) => onDuration(dur.inMilliseconds / 1000.0),
      ),
    );
    addSubscription(
      player.stream.completed.listen((done) {
        if (done) onCompleted();
      }),
    );
    if (onTracks != null) {
      addSubscription(player.stream.tracks.listen(onTracks));
    }
  }

  void startProgressTimer(VoidCallback onTick) {
    _progressPersistTimer?.cancel();
    _progressPersistTimer = Timer.periodic(progressInterval, (_) => onTick());
  }

  void cancelProgressTimer() {
    _progressPersistTimer?.cancel();
    _progressPersistTimer = null;
  }

  void startSimulatedTicker(VoidCallback onTick) {
    _simTimer?.cancel();
    _simTimer = Timer.periodic(simTickInterval, (_) => onTick());
  }

  void cancelSimulatedTicker() {
    _simTimer?.cancel();
    _simTimer = null;
  }

  void enforceLoopIfNeeded({
    required MediaClipBookmark? selectedClip,
    required double currentSeconds,
    required Future<void> Function(double targetSeconds) seekToSeconds,
  }) {
    if (_loopSeekInFlight) return;
    final lastAt = _lastLoopSeekAt;
    final now = DateTime.now();
    if (lastAt != null && now.difference(lastAt) < loopCooldown) {
      return;
    }
    if (MediaClipStore.shouldLoopBack(selectedClip, currentSeconds)) {
      _loopSeekInFlight = true;
      _lastLoopSeekAt = now;
      unawaited(
        seekToSeconds(selectedClip!.startSeconds).whenComplete(() {
          _loopSeekInFlight = false;
        }),
      );
    }
  }

  Future<void> seek(double seconds) async {
    _positionSeconds.value = seconds;
    await _player?.seek(Duration(milliseconds: (seconds * 1000).round()));
  }

  Future<void> setVolume(double volume) async {
    await _player?.setVolume(volume);
  }

  Future<void> setRate(double rate) async {
    await _player?.setRate(rate);
  }

  Future<void> playOrPause() async {
    await _player?.playOrPause();
  }

  Future<void> play() async {
    await _player?.play();
  }

  Future<void> pause() async {
    await _player?.pause();
  }

  void bindRemoteCommands(RemoteCommandHandler handler) {
    platformBridge?.setRemoteCommandHandler(handler);
  }

  void unbindRemoteCommands() {
    platformBridge?.setRemoteCommandHandler(null);
  }

  void syncNowPlaying({
    required String title,
    String? artist,
    required double durationSeconds,
    required bool isPlaying,
    required double playbackRate,
    Uint8List? artworkBytes,
  }) {
    platformBridge?.updateNowPlaying(
      title: title,
      artist: artist,
      durationSeconds: durationSeconds,
      positionSeconds: _positionSeconds.value,
      isPlaying: isPlaying,
      playbackRate: playbackRate,
      artworkBytes: artworkBytes,
    );
  }

  void clearNowPlaying() {
    platformBridge?.clearNowPlaying();
  }

  /// Tears down only when [player] or [server] still owns this session so an
  /// older failed/cancelled load cannot kill a newer generation's playback.
  void teardownIfCurrent({
    Player? player,
    EncryptedMediaLoopbackServer? server,
    bool stopBeforeDispose = true,
  }) {
    final matchesCurrent =
        (player != null && identical(_player, player)) ||
        (server != null && identical(_mediaServer, server));
    if (matchesCurrent) {
      teardown(stopBeforeDispose: stopBeforeDispose);
      return;
    }
    if (player != null) {
      unawaited(
        teardownPlayerHandle(
          stop: player.stop,
          dispose: player.dispose,
          stopBeforeDispose: stopBeforeDispose,
        ),
      );
    }
    if (server != null) {
      unawaited(server.close().catchError((_) {}));
    }
  }

  void teardown({bool stopBeforeDispose = true}) {
    cancelSimulatedTicker();
    cancelProgressTimer();
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    final player = _player;
    _player = null;
    if (player != null) {
      teardownPlayerHandle(
        stop: player.stop,
        dispose: player.dispose,
        stopBeforeDispose: stopBeforeDispose,
      );
    }
    final server = _mediaServer;
    _mediaServer = null;
    if (server != null) {
      unawaited(server.close().catchError((_) {}));
    }
  }

  void dispose() {
    teardown(stopBeforeDispose: false);
    _positionSeconds.dispose();
  }

  @visibleForTesting
  static Future<void> teardownPlayerHandle({
    required Future<void> Function() stop,
    required Future<void> Function() dispose,
    bool stopBeforeDispose = true,
  }) async {
    try {
      if (stopBeforeDispose) {
        try {
          await Future<void>.sync(stop);
        } catch (_) {}
      }
    } finally {
      try {
        await Future<void>.sync(dispose);
      } catch (_) {}
    }
  }
}
