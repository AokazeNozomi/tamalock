import 'package:flutter/foundation.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:media_kit/media_kit.dart';

import '../../core/models/vault_models.dart';
import '../../platform/encrypted_media_server.dart';
import '../../platform/tamalock_platform_bridge.dart';
import 'encrypted_media_session.dart';

/// Shared media transport binding consolidating [EncryptedMediaSession],
/// isolated high-frequency [positionSecondsListenable], stream subscriptions,
/// simulated headless ticking, periodic progress persistence, A–B looping, and
/// OS Now Playing / Remote Command integration for both Audio and Video.
final class MediaTransportBinding {
  MediaTransportBinding({this.platformBridge});

  final TamalockPlatformBridge? platformBridge;
  final EncryptedMediaSession _session = EncryptedMediaSession();
  final ValueNotifier<double> _positionSeconds = ValueNotifier<double>(0.0);

  ValueListenable<double> get positionSecondsListenable => _positionSeconds;
  double get positionSeconds => _positionSeconds.value;
  set positionSeconds(double value) => _positionSeconds.value = value;

  Player? get player => _session.player;
  EncryptedMediaLoopbackServer? get mediaServer => _session.mediaServer;
  bool get hasNativePlayer => _session.hasNativePlayer;

  Future<({Player player, EncryptedMediaLoopbackServer server})?> startNative({
    required EncryptedMediaSource source,
    required String boxId,
    required VaultItem item,
    required PlayerConfiguration configuration,
    required bool Function() isCancelled,
    void Function(Player player)? beforeAttach,
  }) => _session.startNative(
    source: source,
    boxId: boxId,
    item: item,
    configuration: configuration,
    isCancelled: isCancelled,
    beforeAttach: beforeAttach,
  );

  void bindPlayerStreams(
    Player player, {
    required void Function(bool playing) onPlaying,
    required void Function(double seconds) onPosition,
    required void Function(double seconds) onDuration,
    required VoidCallback onCompleted,
    void Function(Tracks tracks)? onTracks,
  }) {
    _session.addSubscription(
      player.stream.playing.listen((playing) => onPlaying(playing)),
    );
    _session.addSubscription(
      player.stream.position.listen(
        (pos) => onPosition(pos.inMilliseconds / 1000.0),
      ),
    );
    _session.addSubscription(
      player.stream.duration.listen(
        (dur) => onDuration(dur.inMilliseconds / 1000.0),
      ),
    );
    _session.addSubscription(
      player.stream.completed.listen((done) {
        if (done) onCompleted();
      }),
    );
    if (onTracks != null) {
      _session.addSubscription(player.stream.tracks.listen(onTracks));
    }
  }

  void startProgressTimer(VoidCallback onTick) =>
      _session.startProgressTimer(onTick);

  void startSimulatedTicker(VoidCallback onTick) =>
      _session.startSimulatedTicker(onTick);

  void cancelSimulatedTicker() => _session.cancelSimulatedTicker();

  void enforceLoopIfNeeded({
    required MediaClipBookmark? selectedClip,
    required double currentSeconds,
    required Future<void> Function(double targetSeconds) seekToSeconds,
  }) => _session.enforceLoopIfNeeded(
    selectedClip: selectedClip,
    currentSeconds: currentSeconds,
    seekToSeconds: seekToSeconds,
  );

  Future<void> seek(double seconds) async {
    _positionSeconds.value = seconds;
    await _session.player?.seek(
      Duration(milliseconds: (seconds * 1000).round()),
    );
  }

  Future<void> setVolume(double volume) async {
    await _session.player?.setVolume(volume);
  }

  Future<void> setRate(double rate) async {
    await _session.player?.setRate(rate);
  }

  Future<void> playOrPause() async {
    await _session.player?.playOrPause();
  }

  Future<void> play() async {
    await _session.player?.play();
  }

  Future<void> pause() async {
    await _session.player?.pause();
  }

  void bindRemoteCommands(
    Future<void> Function(String command, Map<dynamic, dynamic> args) handler,
  ) {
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

  void teardownIfCurrent({
    Player? player,
    EncryptedMediaLoopbackServer? server,
    bool stopBeforeDispose = true,
  }) => _session.teardownIfCurrent(
    player: player,
    server: server,
    stopBeforeDispose: stopBeforeDispose,
  );

  void teardown({bool stopBeforeDispose = true}) {
    _session.teardown(stopBeforeDispose: stopBeforeDispose);
  }

  void dispose() {
    teardown(stopBeforeDispose: false);
    _positionSeconds.dispose();
  }
}
