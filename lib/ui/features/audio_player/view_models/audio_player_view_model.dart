import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:media_kit/media_kit.dart';

import '../../../../data/repositories/preferences_repository.dart';
import '../../../../data/repositories/vault_repository.dart';
import '../../../../data/services/apple_platform_bridge.dart';
import '../../../../domain/models/vault_models.dart';
import '../../../../services/encrypted_media_server.dart';
import '../../../core/media_clip_store.dart';

@immutable
class AudioPlayerState {
  const AudioPlayerState({
    required this.title,
    this.artist,
    this.isLoading = true,
    this.isPlaying = false,
    this.muted = false,
    this.positionSeconds = 0.0,
    this.durationSeconds = 0.0,
    this.playbackRate = 1.0,
    this.artworkBytes,
    this.waveformBars = const [],
    this.tracks = const [],
    this.primaryTrackId,
    this.secondaryTrackId,
    this.cues = const [],
    this.clips = const [],
    this.selectedClipId,
    this.pendingMarkStartSeconds,
    this.errorMessage,
  });

  final String title;
  final String? artist;
  final bool isLoading;
  final bool isPlaying;
  final bool muted;
  final double positionSeconds;
  final double durationSeconds;
  final double playbackRate;
  final Uint8List? artworkBytes;
  final List<double> waveformBars;
  final List<CaptionTrackOption> tracks;
  final String? primaryTrackId;
  final String? secondaryTrackId;
  final List<MediaTranscriptCue> cues;
  final List<MediaClipBookmark> clips;
  final String? selectedClipId;
  final double? pendingMarkStartSeconds;
  final String? errorMessage;

  double get progress => durationSeconds <= 0
      ? 0.0
      : (positionSeconds / durationSeconds).clamp(0.0, 1.0);

  MediaClipBookmark? get selectedClip {
    if (selectedClipId == null) return null;
    for (final c in clips) {
      if (c.id == selectedClipId) return c;
    }
    return null;
  }

  double? get selectedClipStartFraction {
    final c = selectedClip;
    if (c == null || durationSeconds <= 0) return null;
    return (c.startSeconds / durationSeconds).clamp(0.0, 1.0);
  }

  double? get selectedClipEndFraction {
    final c = selectedClip;
    if (c == null || c.endSeconds == null || durationSeconds <= 0) return null;
    return (c.endSeconds! / durationSeconds).clamp(0.0, 1.0);
  }

  AudioPlayerState copyWith({
    String? title,
    String? artist,
    bool? isLoading,
    bool? isPlaying,
    bool? muted,
    double? positionSeconds,
    double? durationSeconds,
    double? playbackRate,
    Uint8List? artworkBytes,
    List<double>? waveformBars,
    List<CaptionTrackOption>? tracks,
    String? primaryTrackId,
    bool clearPrimaryTrack = false,
    String? secondaryTrackId,
    bool clearSecondaryTrack = false,
    List<MediaTranscriptCue>? cues,
    List<MediaClipBookmark>? clips,
    String? selectedClipId,
    bool clearSelectedClip = false,
    double? pendingMarkStartSeconds,
    bool clearPendingMarkStart = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return AudioPlayerState(
      title: title ?? this.title,
      artist: artist ?? this.artist,
      isLoading: isLoading ?? this.isLoading,
      isPlaying: isPlaying ?? this.isPlaying,
      muted: muted ?? this.muted,
      positionSeconds: positionSeconds ?? this.positionSeconds,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      playbackRate: playbackRate ?? this.playbackRate,
      artworkBytes: artworkBytes ?? this.artworkBytes,
      waveformBars: waveformBars ?? this.waveformBars,
      tracks: tracks ?? this.tracks,
      primaryTrackId: clearPrimaryTrack
          ? null
          : (primaryTrackId ?? this.primaryTrackId),
      secondaryTrackId: clearSecondaryTrack
          ? null
          : (secondaryTrackId ?? this.secondaryTrackId),
      cues: cues ?? this.cues,
      clips: clips ?? this.clips,
      selectedClipId: clearSelectedClip
          ? null
          : (selectedClipId ?? this.selectedClipId),
      pendingMarkStartSeconds: clearPendingMarkStart
          ? null
          : (pendingMarkStartSeconds ?? this.pendingMarkStartSeconds),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// ViewModel for the encrypted Liquid Glass Studio Audio Player:
/// - Streams decrypted audio strictly in RAM via [EncryptedMediaLoopbackServer]
/// - Merges dual synced subtitle/lyric tracks (`①` Primary + `②` Secondary)
/// - Persists CRDT [VaultClipBookmark]s with `<100ms` A–B looping
/// - Updates Apple `MPNowPlayingInfoCenter` (redacted `"Tamalock Audio"` by
///   default unless `showMediaInfoOnLockScreen` is enabled) and wipes cleanly
///   when the parent box locks.
class AudioPlayerViewModel extends ChangeNotifier {
  AudioPlayerViewModel({
    required this.vaultRepository,
    required this.preferencesRepository,
    required this.boxId,
    required this.item,
    this.platformBridge,
    this.enableNativePlayback = true,
  }) : _clipHelper = MediaClipAndTranscriptHelper(
         vaultRepository: vaultRepository,
         boxId: boxId,
         itemId: item.id,
       ),
       _state = AudioPlayerState(
         title: _displayTitle(item),
         artist: item.exif['artist'] as String?,
         durationSeconds: item.durationSeconds ?? 240.0,
         waveformBars: _extractWaveform(item),
       ) {
    vaultRepository.addListener(_onVaultChanged);
    preferencesRepository.addListener(_syncNowPlaying);
    _init();
  }

  final VaultRepository vaultRepository;
  final PreferencesRepository preferencesRepository;
  final String boxId;
  final VaultItem item;
  final ApplePlatformBridge? platformBridge;
  final bool enableNativePlayback;
  final MediaClipAndTranscriptHelper _clipHelper;

  static const List<double> speedPresets = [0.75, 1.0, 1.25, 1.5, 2.0];

  AudioPlayerState _state;
  AudioPlayerState get state => _state;

  Player? _player;
  EncryptedMediaLoopbackServer? _mediaServer;
  final List<StreamSubscription<dynamic>> _subs = [];
  final ValueNotifier<double> _positionSecondsNotifier = ValueNotifier<double>(
    0.0,
  );
  Timer? _simTimer;
  bool _loopSeekInFlight = false;
  DateTime? _lastLoopSeekAt;
  bool _disposed = false;
  bool _boxLockedOut = false;

  ValueListenable<double> get positionSecondsListenable =>
      _positionSecondsNotifier;
  bool get isBoxLockedOut => _boxLockedOut;

  static String _displayTitle(VaultItem item) {
    final metaTitle = item.exif['title'] as String?;
    if (metaTitle != null && metaTitle.trim().isNotEmpty) {
      return metaTitle.trim();
    }
    return item.displayTitle;
  }

  static List<double> _extractWaveform(VaultItem item) {
    final raw = item.exif['waveform'];
    if (raw is List && raw.isNotEmpty) {
      return [
        for (final v in raw) ((v as num).toDouble()).clamp(0.14, 1.0),
      ];
    }
    // Deterministic subtle acoustic envelope fallback when metadata has no peaks.
    final seed = item.id.hashCode.abs();
    return List<double>.generate(64, (i) {
      final t = i / 64.0;
      final wave =
          0.32 +
          0.26 * math.sin(t * math.pi * 5.0 + (seed % 7)) +
          0.18 * math.cos(t * math.pi * 13.0 + (seed % 11)).abs();
      return wave.clamp(0.16, 0.96);
    });
  }

  Future<void> _init() async {
    try {
      final thumb = item.hasThumbnail
          ? await vaultRepository.loadThumbnail(boxId, item.id)
          : null;
      if (_disposed || _boxLockedOut) return;

      _loadClipsAndTracks(initialSelect: true);
      await _reloadMergedCues();
      if (_disposed || _boxLockedOut) return;

      _state = _state.copyWith(artworkBytes: thumb);

      final plaintextSize = await vaultRepository.readItemPlaintextSize(
        boxId: boxId,
        itemId: item.id,
      );
      if (_disposed || _boxLockedOut) return;

      if (enableNativePlayback && plaintextSize > 0) {
        Player? player;
        EncryptedMediaLoopbackServer? server;
        try {
          player = Player(
            configuration: const PlayerConfiguration(title: 'Tamalock'),
          );
          server = await EncryptedMediaLoopbackServer.start(
            vaultRepository: vaultRepository,
            boxId: boxId,
            videoItem: item,
          );
          if (_disposed || _boxLockedOut) {
            await player.dispose();
            await server.close();
            return;
          }
          _player = player;
          _mediaServer = server;
          _bindPlayerStreams(player);
          await player.open(
            Media(server.videoUri.toString()),
            play: false,
          );
          if (_disposed || _boxLockedOut) {
            _teardownPlayback();
            return;
          }
        } catch (_) {
          // Headless / test environment without libmpv: fall back to timer playback.
          await player?.dispose();
          await server?.close();
          _player = null;
          _mediaServer = null;
        }
      }

      if (_disposed || _boxLockedOut) return;
      _bindRemoteCommands();
      _state = _state.copyWith(isLoading: false, clearError: true);
      _syncNowPlaying();
      _safeNotify();
    } catch (e) {
      _state = _state.copyWith(
        isLoading: false,
        errorMessage: VaultErrorFormatter.format(e),
      );
      _safeNotify();
    }
  }

  void _bindPlayerStreams(Player player) {
    _subs.add(
      player.stream.playing.listen((playing) {
        if (_disposed) return;
        _state = _state.copyWith(isPlaying: playing);
        _syncNowPlaying();
        _safeNotify();
      }),
    );
    _subs.add(
      player.stream.position.listen((pos) {
        if (_disposed) return;
        final secs = pos.inMilliseconds / 1000.0;
        _state = _state.copyWith(positionSeconds: secs);
        _positionSecondsNotifier.value = secs;
        _enforceLoopIfNeeded(secs);
      }),
    );
    _subs.add(
      player.stream.duration.listen((dur) {
        if (_disposed) return;
        final secs = dur.inMilliseconds / 1000.0;
        if (secs > 0) {
          _state = _state.copyWith(durationSeconds: secs);
          _syncNowPlaying();
          _safeNotify();
        }
      }),
    );
  }

  void _bindRemoteCommands() {
    platformBridge?.setRemoteCommandHandler((cmd, args) async {
      if (_disposed || _boxLockedOut) return;
      switch (cmd) {
        case 'play':
          if (!_state.isPlaying) await togglePlay();
        case 'pause':
          if (_state.isPlaying) await togglePlay();
        case 'toggle':
          await togglePlay();
        case 'skipBackward':
          await skipBy(-10);
        case 'skipForward':
          await skipBy(10);
        case 'seek':
          final secs = (args['positionSeconds'] as num?)?.toDouble();
          if (secs != null) await seekToSeconds(secs);
      }
    });
  }

  void _loadClipsAndTracks({bool initialSelect = false}) {
    final clips = _clipHelper.loadClips();

    final rawTracks = vaultRepository.subtitleTracksForItem(boxId, item.id);
    final tracks = [
      for (final t in rawTracks)
        CaptionTrackOption(
          id: t.subId,
          label: t.label,
          formatBadge: t.format.toUpperCase(),
        ),
    ];

    var primary = _state.primaryTrackId;
    var secondary = _state.secondaryTrackId;
    if (initialSelect && primary == null && tracks.isNotEmpty) {
      primary = tracks.first.id;
      if (tracks.length >= 2) {
        secondary = tracks[1].id;
      }
    }

    final keepSelected =
        _state.selectedClipId != null &&
        clips.any((c) => c.id == _state.selectedClipId);

    _state = _state.copyWith(
      clips: clips,
      tracks: tracks,
      primaryTrackId: primary,
      clearPrimaryTrack: primary == null,
      secondaryTrackId: secondary,
      clearSecondaryTrack: secondary == null,
      clearSelectedClip: !keepSelected,
    );
  }

  Future<void> _reloadMergedCues() async {
    final pId = _state.primaryTrackId;
    final sId = _state.secondaryTrackId;
    if (pId == null) {
      _state = _state.copyWith(cues: const []);
      _safeNotify();
      return;
    }

    final merged = await _clipHelper.mergeDualVaultTracks(
      primarySubId: pId,
      secondarySubId: sId,
      idPrefix: 'cue',
      fallbackFilename: 'track.lrc',
    );
    if (_disposed || _boxLockedOut) return;

    _state = _state.copyWith(cues: merged);
    _safeNotify();
  }

  Future<void> togglePlay() async {
    if (_boxLockedOut) return;
    if (_player != null) {
      await _player!.playOrPause();
      return;
    }
    final nextPlaying = !_state.isPlaying;
    _state = _state.copyWith(isPlaying: nextPlaying);
    if (nextPlaying) {
      _startSimulatedTicker();
    } else {
      _simTimer?.cancel();
    }
    _syncNowPlaying();
    _safeNotify();
  }

  void _startSimulatedTicker() {
    _simTimer?.cancel();
    _simTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (_disposed || !_state.isPlaying) {
        _simTimer?.cancel();
        return;
      }
      final next = _state.positionSeconds + 0.1 * _state.playbackRate;
      if (_state.durationSeconds > 0 && next >= _state.durationSeconds) {
        _state = _state.copyWith(
          positionSeconds: _state.durationSeconds,
          isPlaying: false,
        );
        _positionSecondsNotifier.value = _state.durationSeconds;
        _simTimer?.cancel();
        _safeNotify();
      } else {
        _state = _state.copyWith(positionSeconds: next);
        _positionSecondsNotifier.value = next;
        _enforceLoopIfNeeded(next);
      }
    });
  }

  Future<void> seekToFraction(double fraction) async {
    final target = (fraction.clamp(0.0, 1.0) * _state.durationSeconds);
    await seekToSeconds(target);
  }

  Future<void> seekToSeconds(double seconds) async {
    final clamped =
        seconds.clamp(0.0, math.max(0.0, _state.durationSeconds)).toDouble();
    _state = _state.copyWith(positionSeconds: clamped);
    _positionSecondsNotifier.value = clamped;
    _safeNotify();
    if (_player != null) {
      await _player!.seek(Duration(milliseconds: (clamped * 1000).round()));
    }
    _syncNowPlaying();
  }

  Future<void> skipBy(double deltaSeconds) =>
      seekToSeconds(_state.positionSeconds + deltaSeconds);

  Future<void> toggleMute() async {
    final next = !_state.muted;
    _state = _state.copyWith(muted: next);
    _safeNotify();
    if (_player != null) {
      await _player!.setVolume(next ? 0.0 : 100.0);
    }
  }

  Future<void> cyclePlaybackRate() async {
    final idx = speedPresets.indexWhere(
      (r) => (r - _state.playbackRate).abs() < 0.05,
    );
    final next = speedPresets[(idx + 1) % speedPresets.length];
    _state = _state.copyWith(playbackRate: next);
    _safeNotify();
    if (_player != null) {
      await _player!.setRate(next);
    }
    _syncNowPlaying();
  }

  Future<void> selectPrimaryTrack(String? trackId) async {
    if (trackId == null) {
      _state = _state.copyWith(
        clearPrimaryTrack: true,
        clearSecondaryTrack: true,
      );
    } else {
      final clearSec = _state.secondaryTrackId == trackId;
      _state = _state.copyWith(
        primaryTrackId: trackId,
        clearSecondaryTrack: clearSec,
      );
    }
    await _reloadMergedCues();
  }

  Future<void> toggleSecondaryTrack(String? trackId) async {
    if (trackId == null || trackId == _state.primaryTrackId) {
      _state = _state.copyWith(clearSecondaryTrack: true);
    } else {
      _state = _state.copyWith(secondaryTrackId: trackId);
    }
    await _reloadMergedCues();
  }

  Future<void> importSubtitle() async {
    final track = await vaultRepository.importSubtitleForItem(
      boxId: boxId,
      itemId: item.id,
    );
    if (track == null || _disposed) return;
    _loadClipsAndTracks();
    await selectPrimaryTrack(track.subId);
  }

  Future<void> markPointClip({String? label}) async {
    final createdId = await _clipHelper.markPointClip(
      positionSeconds: _state.positionSeconds,
      label: label,
    );
    if (_disposed) return;
    _loadClipsAndTracks();
    _state = _state.copyWith(
      selectedClipId: createdId,
      clearPendingMarkStart: true,
    );
    _safeNotify();
  }

  Future<void> toggleMarkRangeClip() async {
    final pending = _state.pendingMarkStartSeconds;
    if (pending == null) {
      _state = _state.copyWith(pendingMarkStartSeconds: _state.positionSeconds);
      _safeNotify();
      return;
    }
    final createdId = await _clipHelper.createRangeClip(
      startSeconds: pending,
      endSeconds: _state.positionSeconds,
      existingClipCount: _state.clips.length,
    );
    if (_disposed) return;
    _loadClipsAndTracks();
    _state = _state.copyWith(
      selectedClipId: createdId,
      clearPendingMarkStart: true,
    );
    _safeNotify();
  }

  Future<void> selectClip(MediaClipBookmark clip) async {
    _state = _state.copyWith(selectedClipId: clip.id);
    _safeNotify();
    await seekToSeconds(clip.startSeconds);
  }

  Future<void> toggleLoopClip(MediaClipBookmark clip) async {
    if (!clip.isRange) return;
    final nextLoop = await _clipHelper.toggleLoopClip(clip);
    if (_disposed) return;
    _loadClipsAndTracks();
    _state = _state.copyWith(selectedClipId: clip.id);
    _safeNotify();
    if (nextLoop) {
      await seekToSeconds(clip.startSeconds);
    }
  }

  Future<void> deleteClip(MediaClipBookmark clip) async {
    await _clipHelper.deleteClip(clip);
    if (_disposed) return;
    _loadClipsAndTracks();
    _safeNotify();
  }

  void _enforceLoopIfNeeded(double currentSeconds) {
    if (_loopSeekInFlight) return;
    final lastAt = _lastLoopSeekAt;
    final now = DateTime.now();
    if (lastAt != null &&
        now.difference(lastAt) < const Duration(milliseconds: 350)) {
      return;
    }
    final clip = _state.selectedClip;
    if (MediaClipAndTranscriptHelper.shouldLoopBack(clip, currentSeconds)) {
      _loopSeekInFlight = true;
      _lastLoopSeekAt = now;
      unawaited(
        seekToSeconds(clip!.startSeconds).whenComplete(() {
          _loopSeekInFlight = false;
        }),
      );
    }
  }

  void _syncNowPlaying() {
    if (_disposed || _boxLockedOut || platformBridge == null) return;
    final showReal =
        preferencesRepository.preferences.showMediaInfoOnLockScreen;
    platformBridge!.updateNowPlaying(
      title: showReal ? _state.title : 'Tamalock Audio',
      artist: showReal ? _state.artist : 'Encrypted Vault',
      durationSeconds: _state.durationSeconds,
      positionSeconds: _state.positionSeconds,
      isPlaying: _state.isPlaying,
      playbackRate: _state.playbackRate,
      artworkBytes: showReal ? _state.artworkBytes : null,
    );
  }

  void _teardownPlayback() {
    _simTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    final player = _player;
    _player = null;
    if (player != null) {
      unawaited(player.stop().then((_) => player.dispose()).catchError((_) {}));
    }
    final server = _mediaServer;
    _mediaServer = null;
    if (server != null) {
      unawaited(server.close().catchError((_) {}));
    }
  }

  void _onVaultChanged() {
    if (_disposed) return;
    final box = vaultRepository.findBox(boxId);
    if (box == null || !box.isUnlocked) {
      _boxLockedOut = true;
      _teardownPlayback();
      platformBridge?.setRemoteCommandHandler(null);
      platformBridge?.clearNowPlaying();
      _positionSecondsNotifier.value = 0.0;
      _state = const AudioPlayerState(
        title: '',
        isLoading: false,
        isPlaying: false,
      );
      _safeNotify();
    }
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _simTimer?.cancel();
    vaultRepository.removeListener(_onVaultChanged);
    preferencesRepository.removeListener(_syncNowPlaying);
    platformBridge?.setRemoteCommandHandler(null);
    platformBridge?.clearNowPlaying();
    for (final s in _subs) {
      s.cancel();
    }
    _player?.dispose();
    _mediaServer?.close();
    _positionSecondsNotifier.dispose();
    super.dispose();
  }
}
