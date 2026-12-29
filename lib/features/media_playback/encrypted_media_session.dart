import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:media_kit/media_kit.dart';

import '../../core/models/vault_models.dart';
import '../../platform/encrypted_media_server.dart';
import 'media_clip_store.dart';

/// Cohesive media session plumbing shared by [AudioPlaybackController] and
/// [VideoPlayerController] via [MediaTransportBinding].
class EncryptedMediaSession {
  EncryptedMediaSession({
    this.progressInterval = const Duration(seconds: 5),
    this.simTickInterval = const Duration(milliseconds: 100),
    this.loopCooldown = const Duration(milliseconds: 350),
  });

  final Duration progressInterval;
  final Duration simTickInterval;
  final Duration loopCooldown;

  Player? _player;
  EncryptedMediaLoopbackServer? _mediaServer;
  final List<StreamSubscription<dynamic>> _subs = [];
  Timer? _simTimer;
  Timer? _progressPersistTimer;
  bool _loopSeekInFlight = false;
  DateTime? _lastLoopSeekAt;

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
        videoItem: item,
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
