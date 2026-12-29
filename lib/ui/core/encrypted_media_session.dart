import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:media_kit/media_kit.dart';

import '../../data/services/encrypted_media_server.dart';
import '../../domain/models/vault_models.dart';
import '../../domain/repositories/vault_repository.dart';
import 'media_clip_store.dart';

/// Cohesive media session plumbing shared by [VaultAudioPlaybackController] and
/// [VideoPlayerViewModel]:
/// - `EncryptedMediaLoopbackServer` + `Player` lifecycle startup/teardown
/// - Stream subscription tracking
/// - Simulated headless 100 ms ticker fallback when native playback is absent
/// - 5 s periodic progress persistence timer
/// - A–B loop seek cooldown guard (`350 ms`) preventing rapid seek feedback loops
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

  /// Starts a [Player] and [EncryptedMediaLoopbackServer] pair atomically,
  /// tearing both down if [isCancelled] flips true during async startup or on
  /// failure.
  Future<({Player player, EncryptedMediaLoopbackServer server})?> startNative({
    required VaultRepository vaultRepository,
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
        vaultRepository: vaultRepository,
        boxId: boxId,
        videoItem: item,
      );
      if (isCancelled()) {
        await player.dispose();
        await server.close();
        return null;
      }
      _player = player;
      _mediaServer = server;
      return (player: player, server: server);
    } catch (_) {
      await player?.dispose();
      await server?.close();
      _player = null;
      _mediaServer = null;
      return null;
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

  /// Guards A–B loop wrap-around seeking with an in-flight flag and [loopCooldown]
  /// window so position streams do not re-trigger overlapping seeks.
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
    if (MediaClipAndTranscriptHelper.shouldLoopBack(
      selectedClip,
      currentSeconds,
    )) {
      _loopSeekInFlight = true;
      _lastLoopSeekAt = now;
      unawaited(
        seekToSeconds(selectedClip!.startSeconds).whenComplete(() {
          _loopSeekInFlight = false;
        }),
      );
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

  /// Stops and unconditionally disposes a player handle even when [stop]
  /// throws synchronously or rejects asynchronously.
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
