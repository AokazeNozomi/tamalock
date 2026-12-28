import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:media_kit/media_kit.dart';

import '../../core/crypto/pq_crypto.dart';
import '../../data/repositories/preferences_repository.dart';
import '../../data/repositories/vault_repository.dart';
import '../../data/services/apple_platform_bridge.dart';
import '../../domain/models/vault_models.dart';
import '../../services/encrypted_media_server.dart';
import 'media_clip_store.dart';

enum AudioRepeatMode { off, all, one }

@immutable
class AudioQueueEntry {
  const AudioQueueEntry({
    required this.boxId,
    required this.item,
  });

  final String boxId;
  final VaultItem item;
}

@immutable
class VaultAudioPlaybackState {
  const VaultAudioPlaybackState({
    this.queue = const [],
    this.currentIndex = -1,
    this.isLoading = false,
    this.isPlaying = false,
    this.muted = false,
    this.positionSeconds = 0.0,
    this.durationSeconds = 0.0,
    this.playbackRate = 1.0,
    this.repeatMode = AudioRepeatMode.off,
    this.shuffleEnabled = false,
    this.sleepTimerRemainingSeconds,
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

  final List<AudioQueueEntry> queue;
  final int currentIndex;
  final bool isLoading;
  final bool isPlaying;
  final bool muted;
  final double positionSeconds;
  final double durationSeconds;
  final double playbackRate;
  final AudioRepeatMode repeatMode;
  final bool shuffleEnabled;
  final int? sleepTimerRemainingSeconds;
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

  AudioQueueEntry? get currentEntry =>
      (currentIndex >= 0 && currentIndex < queue.length)
      ? queue[currentIndex]
      : null;
  bool get hasActiveTrack => currentEntry != null;
  bool get hasNext =>
      repeatMode == AudioRepeatMode.all || currentIndex < queue.length - 1;
  bool get hasPrevious =>
      repeatMode == AudioRepeatMode.all || currentIndex > 0;
  double get progress => durationSeconds <= 0
      ? 0.0
      : (positionSeconds / durationSeconds).clamp(0.0, 1.0);

  String get title {
    final item = currentEntry?.item;
    if (item == null) return '';
    final metaTitle = item.exif['title'] as String?;
    return (metaTitle != null && metaTitle.trim().isNotEmpty)
        ? metaTitle.trim()
        : item.displayTitle;
  }

  String? get artist => currentEntry?.item.exif['artist'] as String?;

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

  VaultAudioPlaybackState copyWith({
    List<AudioQueueEntry>? queue,
    int? currentIndex,
    bool? isLoading,
    bool? isPlaying,
    bool? muted,
    double? positionSeconds,
    double? durationSeconds,
    double? playbackRate,
    AudioRepeatMode? repeatMode,
    bool? shuffleEnabled,
    int? sleepTimerRemainingSeconds,
    bool clearSleepTimer = false,
    Uint8List? artworkBytes,
    bool clearArtwork = false,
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
    return VaultAudioPlaybackState(
      queue: queue ?? this.queue,
      currentIndex: currentIndex ?? this.currentIndex,
      isLoading: isLoading ?? this.isLoading,
      isPlaying: isPlaying ?? this.isPlaying,
      muted: muted ?? this.muted,
      positionSeconds: positionSeconds ?? this.positionSeconds,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      playbackRate: playbackRate ?? this.playbackRate,
      repeatMode: repeatMode ?? this.repeatMode,
      shuffleEnabled: shuffleEnabled ?? this.shuffleEnabled,
      sleepTimerRemainingSeconds: clearSleepTimer
          ? null
          : (sleepTimerRemainingSeconds ?? this.sleepTimerRemainingSeconds),
      artworkBytes: clearArtwork ? null : (artworkBytes ?? this.artworkBytes),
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

/// App-scoped audio playback controller supporting folder queues, repeat,
/// shuffle, sleep timer, persistent CRDT resume positions, floating
/// mini-player state, instant lock-time teardown via [LockVaultUseCase], and
/// automatic pause whenever a video starts native playback.
class VaultAudioPlaybackController extends ChangeNotifier {
  VaultAudioPlaybackController({
    required this.vaultRepository,
    required this.preferencesRepository,
    this.platformBridge,
    this.enableNativePlayback = true,
  }) {
    vaultRepository.addListener(_onVaultChanged);
    preferencesRepository.addListener(_syncNowPlaying);
  }

  static const List<double> speedPresets = [0.75, 1.0, 1.25, 1.5, 2.0];

  final VaultRepository vaultRepository;
  final PreferencesRepository preferencesRepository;
  final ApplePlatformBridge? platformBridge;
  final bool enableNativePlayback;

  VaultAudioPlaybackState _state = const VaultAudioPlaybackState();
  VaultAudioPlaybackState get state => _state;

  final ValueNotifier<double> _positionSecondsNotifier = ValueNotifier<double>(
    0.0,
  );
  ValueListenable<double> get positionSecondsListenable =>
      _positionSecondsNotifier;

  Player? _player;
  EncryptedMediaLoopbackServer? _mediaServer;
  final List<StreamSubscription<dynamic>> _subs = [];
  Timer? _simTimer;
  Timer? _progressPersistTimer;
  Timer? _sleepTimer;
  int _loadGeneration = 0;
  int _lastBoxMetadataRevision = -1;
  bool _verifyingActiveTrack = false;
  bool _disposed = false;
  bool _loopSeekInFlight = false;
  DateTime? _lastLoopSeekAt;

  MediaClipAndTranscriptHelper? _clipHelperForCurrent() {
    final entry = _state.currentEntry;
    if (entry == null) return null;
    return MediaClipAndTranscriptHelper(
      vaultRepository: vaultRepository,
      boxId: entry.boxId,
      itemId: entry.item.id,
    );
  }

  Future<void> playQueue({
    required String boxId,
    required List<VaultItem> items,
    required int initialIndex,
    bool autoPlay = true,
  }) async {
    if (items.isEmpty) return;
    if (vaultRepository.findBox(boxId)?.isUnlocked != true) return;
    final entries = [for (final item in items) AudioQueueEntry(boxId: boxId, item: item)];
    final clampedIndex = initialIndex.clamp(0, entries.length - 1);
    _state = _state.copyWith(
      queue: List<AudioQueueEntry>.unmodifiable(entries),
      currentIndex: clampedIndex,
    );
    _lastBoxMetadataRevision = vaultRepository.metadataRevision(boxId);
    await _loadCurrentTrack(autoPlay: autoPlay);
  }

  Future<void> playTrackAtIndex(int index, {bool autoPlay = true}) async {
    if (index < 0 || index >= _state.queue.length) return;
    await _persistProgressNow();
    _state = _state.copyWith(currentIndex: index);
    await _loadCurrentTrack(autoPlay: autoPlay);
  }

  Future<void> _loadCurrentTrack({required bool autoPlay}) async {
    final entry = _state.currentEntry;
    if (entry == null) return;
    final myGen = ++_loadGeneration;
    _teardownActiveStream();

    final saved =
        vaultRepository.mediaProgressForItem(entry.boxId, entry.item.id) ??
        entry.item.mediaProgress;
    final resumeSeconds =
        (saved != null && saved.positionSeconds > 5.0 && saved.fraction < 0.95)
        ? saved.positionSeconds
        : 0.0;

    _zeroizeArtwork();
    _state = _state.copyWith(
      isLoading: true,
      isPlaying: false,
      positionSeconds: resumeSeconds,
      durationSeconds: entry.item.durationSeconds ?? 240.0,
      playbackRate: saved?.playbackRate.clamp(0.75, 2.0) ?? _state.playbackRate,
      waveformBars: _extractWaveform(entry.item),
      clearArtwork: true,
      clearError: true,
      clearPrimaryTrack: true,
      clearSecondaryTrack: true,
      cues: const [],
      clips: const [],
      clearSelectedClip: true,
      clearPendingMarkStart: true,
    );
    _positionSecondsNotifier.value = resumeSeconds;
    _safeNotify();

    Uint8List? pendingThumb;
    try {
      pendingThumb = entry.item.hasThumbnail
          ? await vaultRepository.loadThumbnail(entry.boxId, entry.item.id)
          : null;
      if (_disposed || myGen != _loadGeneration) {
        return;
      }

      _loadClipsAndTracks(initialSelect: true);
      await _reloadMergedCues();
      if (_disposed || myGen != _loadGeneration) {
        return;
      }

      final previousArtwork = _state.artworkBytes;
      if (previousArtwork != null && !identical(previousArtwork, pendingThumb)) {
        PqCrypto.zeroize(previousArtwork);
      }
      _state = _state.copyWith(artworkBytes: pendingThumb);
      pendingThumb = null;

      final plaintextSize = await vaultRepository.readItemPlaintextSize(
        boxId: entry.boxId,
        itemId: entry.item.id,
      );
      if (_disposed || myGen != _loadGeneration) return;

      if (enableNativePlayback && plaintextSize > 0) {
        Player? player;
        EncryptedMediaLoopbackServer? server;
        try {
          player = Player(
            configuration: const PlayerConfiguration(title: 'Tamalock'),
          );
          server = await EncryptedMediaLoopbackServer.start(
            vaultRepository: vaultRepository,
            boxId: entry.boxId,
            videoItem: entry.item,
          );
          if (_disposed || myGen != _loadGeneration) {
            await player.dispose();
            await server.close();
            return;
          }
          _player = player;
          _mediaServer = server;
          _bindPlayerStreams(player);
          await player.open(Media(server.videoUri.toString()), play: autoPlay);
          if (_disposed || myGen != _loadGeneration) {
            _teardownActiveStream();
            return;
          }
          if ((_state.playbackRate - 1.0).abs() > 0.01) {
            await player.setRate(_state.playbackRate);
          }
          if (resumeSeconds > 0) {
            await player.seek(
              Duration(milliseconds: (resumeSeconds * 1000).round()),
            );
          }
          if (_state.muted) {
            await player.setVolume(0.0);
          }
        } catch (_) {
          await player?.dispose();
          await server?.close();
          _player = null;
          _mediaServer = null;
        }
      }

      if (_disposed || myGen != _loadGeneration) return;
      _bindRemoteCommands();
      _state = _state.copyWith(
        isLoading: false,
        isPlaying: _player != null ? _state.isPlaying : autoPlay,
      );
      if (_player == null && autoPlay) {
        _startSimulatedTicker();
      }
      _startProgressTimer();
      _syncNowPlaying();
      _safeNotify();
    } catch (e) {
      if (_disposed || myGen != _loadGeneration) return;
      _state = _state.copyWith(
        isLoading: false,
        errorMessage: VaultErrorFormatter.format(e),
      );
      _safeNotify();
    } finally {
      if (pendingThumb != null) {
        PqCrypto.zeroize(pendingThumb);
      }
    }
  }

  static List<double> _extractWaveform(VaultItem item) {
    final raw = item.exif['waveform'];
    if (raw is List && raw.isNotEmpty) {
      return [
        for (final v in raw) ((v as num).toDouble()).clamp(0.14, 1.0),
      ];
    }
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

  void _bindPlayerStreams(Player player) {
    _subs.add(
      player.stream.playing.listen((playing) {
        if (_disposed) return;
        _state = _state.copyWith(isPlaying: playing);
        if (!playing) unawaited(_persistProgressNow());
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
    _subs.add(
      player.stream.completed.listen((done) {
        if (_disposed || !done) return;
        unawaited(_handleTrackCompleted());
      }),
    );
  }

  Future<void> _handleTrackCompleted() async {
    await _persistProgressNow(completed: true);
    if (_state.repeatMode == AudioRepeatMode.one) {
      await seekToSeconds(0.0);
      if (_player != null) {
        await _player!.play();
      } else {
        _state = _state.copyWith(isPlaying: true);
        _startSimulatedTicker();
        _syncNowPlaying();
        _safeNotify();
      }
      return;
    }
    if (_state.hasNext || _state.shuffleEnabled) {
      await skipNext();
    } else {
      _state = _state.copyWith(isPlaying: false);
      _safeNotify();
    }
  }

  void _bindRemoteCommands() {
    platformBridge?.setRemoteCommandHandler((cmd, args) async {
      if (_disposed || !_state.hasActiveTrack) return;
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
        case 'next':
          await skipNext();
        case 'previous':
          await skipPrevious();
        case 'seek':
          final secs = (args['positionSeconds'] as num?)?.toDouble();
          if (secs != null) await seekToSeconds(secs);
      }
    });
  }

  void _startProgressTimer() {
    _progressPersistTimer?.cancel();
    _progressPersistTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_disposed || !_state.isPlaying) return;
      unawaited(_persistProgressNow());
    });
  }

  Future<void> _persistProgressNow({bool completed = false}) async {
    final entry = _state.currentEntry;
    if (_disposed || entry == null || _state.durationSeconds <= 0) return;
    if (vaultRepository.findBox(entry.boxId)?.isUnlocked != true) return;
    final posSec = completed ? 0.0 : _state.positionSeconds;
    try {
      await vaultRepository.updateMediaProgress(
        boxId: entry.boxId,
        itemId: entry.item.id,
        positionMilliseconds: (posSec * 1000).round(),
        durationMilliseconds: (_state.durationSeconds * 1000).round(),
        playbackRate: _state.playbackRate,
        primarySubtitleId: _state.primaryTrackId,
        secondarySubtitleId: _state.secondaryTrackId,
      );
    } catch (_) {}
  }

  Future<void> togglePlay() async {
    if (!_state.hasActiveTrack) return;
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
      unawaited(_persistProgressNow());
    }
    _syncNowPlaying();
    _safeNotify();
  }

  void pauseForVideoPlayback() {
    if (!_state.isPlaying) return;
    _simTimer?.cancel();
    _state = _state.copyWith(isPlaying: false);
    unawaited(_player?.pause());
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
        _simTimer?.cancel();
        _positionSecondsNotifier.value = _state.durationSeconds;
        _state = _state.copyWith(positionSeconds: _state.durationSeconds);
        unawaited(_handleTrackCompleted());
      } else {
        _state = _state.copyWith(positionSeconds: next);
        _positionSecondsNotifier.value = next;
        _enforceLoopIfNeeded(next);
      }
    });
  }

  Future<void> skipNext() async {
    if (_state.queue.isEmpty) return;
    if (_state.shuffleEnabled && _state.queue.length > 1) {
      final rng = math.Random();
      var nextIdx = _state.currentIndex;
      while (nextIdx == _state.currentIndex) {
        nextIdx = rng.nextInt(_state.queue.length);
      }
      await playTrackAtIndex(nextIdx);
      return;
    }
    if (_state.currentIndex + 1 < _state.queue.length) {
      await playTrackAtIndex(_state.currentIndex + 1);
    } else if (_state.repeatMode == AudioRepeatMode.all) {
      await playTrackAtIndex(0);
    }
  }

  Future<void> skipPrevious() async {
    if (_state.positionSeconds > 3.0) {
      await seekToSeconds(0.0);
      return;
    }
    if (_state.currentIndex - 1 >= 0) {
      await playTrackAtIndex(_state.currentIndex - 1);
    } else if (_state.repeatMode == AudioRepeatMode.all &&
        _state.queue.isNotEmpty) {
      await playTrackAtIndex(_state.queue.length - 1);
    }
  }

  void cycleRepeatMode() {
    final next = switch (_state.repeatMode) {
      AudioRepeatMode.off => AudioRepeatMode.all,
      AudioRepeatMode.all => AudioRepeatMode.one,
      AudioRepeatMode.one => AudioRepeatMode.off,
    };
    _state = _state.copyWith(repeatMode: next);
    _safeNotify();
  }

  void toggleShuffle() {
    _state = _state.copyWith(shuffleEnabled: !_state.shuffleEnabled);
    _safeNotify();
  }

  void setSleepTimerMinutes(int? minutes) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    if (minutes == null || minutes <= 0) {
      _state = _state.copyWith(clearSleepTimer: true);
      _safeNotify();
      return;
    }
    _state = _state.copyWith(sleepTimerRemainingSeconds: minutes * 60);
    _safeNotify();
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final left = (_state.sleepTimerRemainingSeconds ?? 0) - 1;
      if (left <= 0) {
        _sleepTimer?.cancel();
        _sleepTimer = null;
        _state = _state.copyWith(clearSleepTimer: true);
        if (_state.isPlaying) {
          pauseForVideoPlayback();
        } else {
          _safeNotify();
        }
      } else {
        _state = _state.copyWith(sleepTimerRemainingSeconds: left);
        _safeNotify();
      }
    });
  }

  Future<void> seekToFraction(double fraction) =>
      seekToSeconds(fraction.clamp(0.0, 1.0) * _state.durationSeconds);

  Future<void> seekToSeconds(double seconds) async {
    final clamped = seconds
        .clamp(0.0, math.max(0.0, _state.durationSeconds))
        .toDouble();
    _state = _state.copyWith(positionSeconds: clamped);
    _positionSecondsNotifier.value = clamped;
    _safeNotify();
    await _player?.seek(Duration(milliseconds: (clamped * 1000).round()));
    unawaited(_persistProgressNow());
    _syncNowPlaying();
  }

  Future<void> skipBy(double deltaSeconds) =>
      seekToSeconds(_state.positionSeconds + deltaSeconds);

  Future<void> toggleMute() async {
    final next = !_state.muted;
    _state = _state.copyWith(muted: next);
    _safeNotify();
    await _player?.setVolume(next ? 0.0 : 100.0);
  }

  Future<void> setPlaybackRate(double rate) async {
    final clamped = rate.clamp(0.5, 2.0).toDouble();
    _state = _state.copyWith(playbackRate: clamped);
    _safeNotify();
    await _player?.setRate(clamped);
    _syncNowPlaying();
  }

  Future<void> cyclePlaybackRate() async {
    final idx = speedPresets.indexWhere(
      (r) => (r - _state.playbackRate).abs() < 0.05,
    );
    final next = speedPresets[(idx + 1) % speedPresets.length];
    await setPlaybackRate(next);
  }

  void _loadClipsAndTracks({bool initialSelect = false}) {
    final entry = _state.currentEntry;
    final helper = _clipHelperForCurrent();
    if (entry == null || helper == null) return;
    final clips = helper.loadClips();
    final rawTracks = vaultRepository.subtitleTracksForItem(
      entry.boxId,
      entry.item.id,
    );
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
      if (tracks.length >= 2) secondary = tracks[1].id;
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
    final entry = _state.currentEntry;
    final helper = _clipHelperForCurrent();
    final pId = _state.primaryTrackId;
    if (entry == null || helper == null || pId == null) {
      _state = _state.copyWith(cues: const []);
      _safeNotify();
      return;
    }
    final myGen = _loadGeneration;
    final merged = await helper.mergeDualVaultTracks(
      primarySubId: pId,
      secondarySubId: _state.secondaryTrackId,
      idPrefix: 'cue',
      fallbackFilename: 'track.lrc',
    );
    if (_disposed ||
        myGen != _loadGeneration ||
        vaultRepository.findBox(entry.boxId)?.isUnlocked != true) {
      return;
    }
    _state = _state.copyWith(cues: merged);
    _safeNotify();
  }

  Future<void> selectPrimaryTrack(String? trackId) async {
    if (trackId == null) {
      _state = _state.copyWith(
        clearPrimaryTrack: true,
        clearSecondaryTrack: true,
      );
    } else {
      _state = _state.copyWith(
        primaryTrackId: trackId,
        clearSecondaryTrack: _state.secondaryTrackId == trackId,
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
    final entry = _state.currentEntry;
    if (entry == null ||
        vaultRepository.findBox(entry.boxId)?.isUnlocked != true) {
      return;
    }
    final myGen = _loadGeneration;
    final track = await vaultRepository.importSubtitleForItem(
      boxId: entry.boxId,
      itemId: entry.item.id,
    );
    if (track == null ||
        _disposed ||
        myGen != _loadGeneration ||
        vaultRepository.findBox(entry.boxId)?.isUnlocked != true) {
      return;
    }
    _loadClipsAndTracks();
    await selectPrimaryTrack(track.subId);
  }

  Future<void> markPointClip({String? label}) async {
    final entry = _state.currentEntry;
    final helper = _clipHelperForCurrent();
    if (entry == null ||
        helper == null ||
        vaultRepository.findBox(entry.boxId)?.isUnlocked != true) {
      return;
    }
    final myGen = _loadGeneration;
    final createdId = await helper.markPointClip(
      positionSeconds: _state.positionSeconds,
      label: label,
    );
    if (_disposed ||
        myGen != _loadGeneration ||
        vaultRepository.findBox(entry.boxId)?.isUnlocked != true) {
      return;
    }
    _loadClipsAndTracks();
    _state = _state.copyWith(
      selectedClipId: createdId,
      clearPendingMarkStart: true,
    );
    _safeNotify();
  }

  Future<void> toggleMarkRangeClip() async {
    final entry = _state.currentEntry;
    final helper = _clipHelperForCurrent();
    if (entry == null ||
        helper == null ||
        vaultRepository.findBox(entry.boxId)?.isUnlocked != true) {
      return;
    }
    final pending = _state.pendingMarkStartSeconds;
    if (pending == null) {
      _state = _state.copyWith(pendingMarkStartSeconds: _state.positionSeconds);
      _safeNotify();
      return;
    }
    final myGen = _loadGeneration;
    final createdId = await helper.createRangeClip(
      startSeconds: pending,
      endSeconds: _state.positionSeconds,
      existingClipCount: _state.clips.length,
    );
    if (_disposed ||
        myGen != _loadGeneration ||
        vaultRepository.findBox(entry.boxId)?.isUnlocked != true) {
      return;
    }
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
    final entry = _state.currentEntry;
    final helper = _clipHelperForCurrent();
    if (entry == null ||
        helper == null ||
        !clip.isRange ||
        vaultRepository.findBox(entry.boxId)?.isUnlocked != true) {
      return;
    }
    final myGen = _loadGeneration;
    final nextLoop = await helper.toggleLoopClip(clip);
    if (_disposed ||
        myGen != _loadGeneration ||
        vaultRepository.findBox(entry.boxId)?.isUnlocked != true) {
      return;
    }
    _loadClipsAndTracks();
    _state = _state.copyWith(selectedClipId: clip.id);
    _safeNotify();
    if (nextLoop) await seekToSeconds(clip.startSeconds);
  }

  Future<void> deleteClip(MediaClipBookmark clip) async {
    final entry = _state.currentEntry;
    final helper = _clipHelperForCurrent();
    if (entry == null ||
        helper == null ||
        vaultRepository.findBox(entry.boxId)?.isUnlocked != true) {
      return;
    }
    final myGen = _loadGeneration;
    await helper.deleteClip(clip);
    if (_disposed ||
        myGen != _loadGeneration ||
        vaultRepository.findBox(entry.boxId)?.isUnlocked != true) {
      return;
    }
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

  void stopForBox(String boxId) {
    if (_state.currentEntry?.boxId != boxId) return;
    stopAll();
  }

  void _zeroizeArtwork() {
    final artwork = _state.artworkBytes;
    if (artwork != null) {
      PqCrypto.zeroize(artwork);
    }
  }

  void stopAll() {
    _loadGeneration++;
    _teardownActiveStream();
    _sleepTimer?.cancel();
    _sleepTimer = null;
    platformBridge?.setRemoteCommandHandler(null);
    platformBridge?.clearNowPlaying();
    _zeroizeArtwork();
    _positionSecondsNotifier.value = 0.0;
    _state = const VaultAudioPlaybackState();
    _safeNotify();
  }

  void _teardownActiveStream() {
    _simTimer?.cancel();
    _progressPersistTimer?.cancel();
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

  void _syncNowPlaying() {
    final entry = _state.currentEntry;
    if (_disposed || entry == null || platformBridge == null) return;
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

  void _onVaultChanged() {
    final entry = _state.currentEntry;
    if (entry == null) return;
    if (vaultRepository.findBox(entry.boxId)?.isUnlocked != true) {
      stopAll();
      return;
    }
    final rev = vaultRepository.metadataRevision(entry.boxId);
    if (rev != _lastBoxMetadataRevision) {
      _lastBoxMetadataRevision = rev;
      unawaited(_verifyActiveTrackExists(entry, _loadGeneration));
    }
  }

  Future<void> _verifyActiveTrackExists(
    AudioQueueEntry entry,
    int myGen,
  ) async {
    if (_verifyingActiveTrack) return;
    _verifyingActiveTrack = true;
    try {
      final folderItems = await vaultRepository.listItems(
        boxId: entry.boxId,
        parentFolderId: entry.item.parentFolderId,
      );
      if (_disposed ||
          myGen != _loadGeneration ||
          vaultRepository.findBox(entry.boxId)?.isUnlocked != true) {
        return;
      }
      if (folderItems.any((i) => i.id == entry.item.id)) return;

      // Item may have been moved to another folder rather than deleted.
      final hits = await vaultRepository.searchBox(
        boxId: entry.boxId,
        query: entry.item.name,
      );
      if (_disposed ||
          myGen != _loadGeneration ||
          vaultRepository.findBox(entry.boxId)?.isUnlocked != true) {
        return;
      }
      if (hits.any((h) => h.item.id == entry.item.id)) return;

      try {
        final size = await vaultRepository.readItemPlaintextSize(
          boxId: entry.boxId,
          itemId: entry.item.id,
        );
        if (size > 0) return;
      } catch (_) {
        // Missing in backing vault store -> proceed to stop/advance.
      }
      if (_disposed ||
          myGen != _loadGeneration ||
          vaultRepository.findBox(entry.boxId)?.isUnlocked != true) {
        return;
      }
      final removedIdx = _state.currentIndex;
      if (_state.queue.length <= 1) {
        stopAll();
        return;
      }
      final remaining = List<AudioQueueEntry>.from(_state.queue)
        ..removeAt(removedIdx);
      final nextIdx = removedIdx >= remaining.length ? 0 : removedIdx;
      _state = _state.copyWith(
        queue: List<AudioQueueEntry>.unmodifiable(remaining),
        currentIndex: nextIdx,
      );
      await _loadCurrentTrack(autoPlay: _state.isPlaying);
    } catch (_) {
      // Transient list/search error should not spuriously kill active audio.
    } finally {
      _verifyingActiveTrack = false;
    }
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    vaultRepository.removeListener(_onVaultChanged);
    preferencesRepository.removeListener(_syncNowPlaying);
    stopAll();
    _positionSecondsNotifier.dispose();
    super.dispose();
  }
}
