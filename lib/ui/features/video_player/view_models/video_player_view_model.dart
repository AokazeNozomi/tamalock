import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../../core/crypto/pq_crypto.dart';
import '../../../../core/media/trickplay_pack.dart';
import '../../../../data/repositories/vault_repository.dart';
import '../../../../domain/models/vault_models.dart';
import '../../../../services/encrypted_media_server.dart';
import '../../../../services/trickplay_sprite_generator.dart';
import '../../../core/media_clip_store.dart';

@immutable
class VideoAudioTrackOption {
  const VideoAudioTrackOption({
    required this.id,
    required this.label,
  });

  final String id;
  final String label;
}

@immutable
class VideoPlayerState {
  const VideoPlayerState({
    required this.title,
    this.isInitializing = true,
    this.isPlaying = false,
    this.muted = false,
    this.volume = 100.0,
    this.playbackRate = 1.0,
    this.isHoldingFastForward = false,
    this.fitCover = false,
    this.showHud = true,
    this.isScrubbing = false,
    this.scrubProgress = 0.0,
    this.positionSeconds = 0.0,
    this.durationSeconds = 0.0,
    this.thumbnailBytes,
    this.trickplayPack,
    this.audioTracks = const [],
    this.selectedAudioTrackId,
    this.tracks = const [],
    this.primaryTrackId,
    this.secondaryTrackId,
    this.transcriptCues = const [],
    this.clips = const [],
    this.selectedClipId,
    this.pendingMarkStartSeconds,
    this.errorMessage,
  });

  final String title;
  final bool isInitializing;
  final bool isPlaying;
  final bool muted;
  final double volume;
  final double playbackRate;
  final bool isHoldingFastForward;
  final bool fitCover;
  final bool showHud;
  final bool isScrubbing;
  final double scrubProgress;
  final double positionSeconds;
  final double durationSeconds;
  final Uint8List? thumbnailBytes;
  final TrickplayPack? trickplayPack;
  final List<VideoAudioTrackOption> audioTracks;
  final String? selectedAudioTrackId;
  final List<CaptionTrackOption> tracks;
  final String? primaryTrackId;
  final String? secondaryTrackId;
  final List<MediaTranscriptCue> transcriptCues;
  final List<MediaClipBookmark> clips;
  final String? selectedClipId;
  final double? pendingMarkStartSeconds;
  final String? errorMessage;

  double get playbackProgress => durationSeconds <= 0
      ? 0.0
      : (positionSeconds / durationSeconds).clamp(0.0, 1.0);

  double get effectiveProgress =>
      isScrubbing ? scrubProgress : playbackProgress;

  MediaClipBookmark? get selectedClip {
    if (selectedClipId == null) return null;
    for (final c in clips) {
      if (c.id == selectedClipId) return c;
    }
    return null;
  }

  LiquidGlassVideoClipMarker? get selectedScrubberClip {
    final c = selectedClip;
    if (c == null || durationSeconds <= 0) return null;
    return LiquidGlassVideoClipMarker(
      startFraction: (c.startSeconds / durationSeconds).clamp(0.0, 1.0),
      endFraction: c.endSeconds == null
          ? null
          : (c.endSeconds! / durationSeconds).clamp(0.0, 1.0),
      isLooping: c.isLooping,
    );
  }

  String? get activeLoopLabel {
    final c = selectedClip;
    if (c == null || !c.isLooping || !c.isRange) return null;
    return 'A–B ${c.formattedRange()}';
  }

  VideoPlayerState copyWith({
    String? title,
    bool? isInitializing,
    bool? isPlaying,
    bool? muted,
    double? volume,
    double? playbackRate,
    bool? isHoldingFastForward,
    bool? fitCover,
    bool? showHud,
    bool? isScrubbing,
    double? scrubProgress,
    double? positionSeconds,
    double? durationSeconds,
    Uint8List? thumbnailBytes,
    TrickplayPack? trickplayPack,
    List<VideoAudioTrackOption>? audioTracks,
    String? selectedAudioTrackId,
    bool clearSelectedAudioTrack = false,
    List<CaptionTrackOption>? tracks,
    String? primaryTrackId,
    bool clearPrimaryTrack = false,
    String? secondaryTrackId,
    bool clearSecondaryTrack = false,
    List<MediaTranscriptCue>? transcriptCues,
    List<MediaClipBookmark>? clips,
    String? selectedClipId,
    bool clearSelectedClip = false,
    double? pendingMarkStartSeconds,
    bool clearPendingMarkStart = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return VideoPlayerState(
      title: title ?? this.title,
      isInitializing: isInitializing ?? this.isInitializing,
      isPlaying: isPlaying ?? this.isPlaying,
      muted: muted ?? this.muted,
      volume: volume ?? this.volume,
      playbackRate: playbackRate ?? this.playbackRate,
      isHoldingFastForward: isHoldingFastForward ?? this.isHoldingFastForward,
      fitCover: fitCover ?? this.fitCover,
      showHud: showHud ?? this.showHud,
      isScrubbing: isScrubbing ?? this.isScrubbing,
      scrubProgress: scrubProgress ?? this.scrubProgress,
      positionSeconds: positionSeconds ?? this.positionSeconds,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      thumbnailBytes: thumbnailBytes ?? this.thumbnailBytes,
      trickplayPack: trickplayPack ?? this.trickplayPack,
      audioTracks: audioTracks ?? this.audioTracks,
      selectedAudioTrackId: clearSelectedAudioTrack
          ? null
          : (selectedAudioTrackId ?? this.selectedAudioTrackId),
      tracks: tracks ?? this.tracks,
      primaryTrackId: clearPrimaryTrack
          ? null
          : (primaryTrackId ?? this.primaryTrackId),
      secondaryTrackId: clearSecondaryTrack
          ? null
          : (secondaryTrackId ?? this.secondaryTrackId),
      transcriptCues: transcriptCues ?? this.transcriptCues,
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

/// ViewModel for the encrypted Liquid Glass Video Player:
/// - Streams decrypted byte ranges strictly in RAM via [EncryptedMediaLoopbackServer]
/// - Runs `media_kit` (`libmpv` + `libass`) with dual subtitle tracks, audio
///   track selection, playback speed (`0.5×–2.0×`), temporary `2×` hold, and
///   aspect Fit/Fill toggling
/// - Loads/generates persisted encrypted `TMTP` trickplay packs
/// - Persists CRDT [MediaPlaybackProgress] resume positions (auto-resume >5s/<95%)
/// - Manages CRDT [VaultClipBookmark]s with A–B looping.
class VideoPlayerViewModel extends ChangeNotifier {
  VideoPlayerViewModel({
    required this.vaultRepository,
    required this.boxId,
    required this.item,
    this.enableNativePlayback = true,
    this.onBeforeNativePlayback,
  }) : _clipHelper = MediaClipAndTranscriptHelper(
         vaultRepository: vaultRepository,
         boxId: boxId,
         itemId: item.id,
       ),
       _state = VideoPlayerState(
         title: item.displayTitle,
         durationSeconds: item.durationSeconds ?? 185.0,
       ) {
    vaultRepository.addListener(_onVaultChanged);
    _init();
  }

  static const List<double> speedPresets = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  final VaultRepository vaultRepository;
  final String boxId;
  final VaultItem item;
  final bool enableNativePlayback;
  final VoidCallback? onBeforeNativePlayback;
  final MediaClipAndTranscriptHelper _clipHelper;

  VideoPlayerState _state;
  VideoPlayerState get state => _state;

  Player? _player;
  VideoController? _videoController;
  EncryptedMediaLoopbackServer? _mediaServer;
  final List<StreamSubscription<dynamic>> _subs = [];
  List<SubtitleTrack> _embeddedSubtitles = const [];
  List<AudioTrack> _embeddedAudioTracks = const [];
  final Map<String, String> _loadedVaultSidBySubId = {};
  final ValueNotifier<double> _positionSecondsNotifier = ValueNotifier<double>(
    0.0,
  );
  Timer? _simTimer;
  Timer? _progressPersistTimer;
  double? _lastPersistedPositionSeconds;
  bool _loopSeekInFlight = false;
  DateTime? _lastLoopSeekAt;
  bool _disposed = false;
  bool _boxLockedOut = false;

  VideoController? get videoController => _videoController;
  ValueListenable<double> get positionSecondsListenable =>
      _positionSecondsNotifier;
  bool get isBoxLockedOut => _boxLockedOut;

  void _zeroizeMediaBuffers() {
    final thumb = _state.thumbnailBytes;
    if (thumb != null) PqCrypto.zeroize(thumb);
    _state.trickplayPack?.zeroize();
  }

  Future<void> _init() async {
    try {
      final thumb = item.hasThumbnail
          ? await vaultRepository.loadThumbnail(boxId, item.id)
          : null;
      if (_disposed || _boxLockedOut) {
        if (thumb != null) PqCrypto.zeroize(thumb);
        return;
      }

      TrickplayPack? trickplay;
      Uint8List? rawPack;
      try {
        rawPack = await vaultRepository.loadTrickplay(boxId, item.id);
        if (rawPack != null && rawPack.isNotEmpty) {
          trickplay = TrickplayPack.decode(rawPack);
          rawPack = null;
        }
      } catch (_) {
        if (rawPack != null) PqCrypto.zeroize(rawPack);
      }
      if (_disposed || _boxLockedOut) {
        if (thumb != null) PqCrypto.zeroize(thumb);
        trickplay?.zeroize();
        return;
      }

      final savedProgress =
          vaultRepository.mediaProgressForItem(boxId, item.id) ??
          item.mediaProgress;
      final resumeSeconds =
          (savedProgress != null &&
              savedProgress.positionSeconds > 5.0 &&
              savedProgress.fraction < 0.95)
          ? savedProgress.positionSeconds
          : 0.0;

      _state = _state.copyWith(
        thumbnailBytes: thumb,
        trickplayPack: trickplay,
        positionSeconds: resumeSeconds,
        playbackRate: savedProgress?.playbackRate.clamp(0.5, 2.0) ?? 1.0,
        primaryTrackId: savedProgress?.primarySubtitleId,
        secondaryTrackId: savedProgress?.secondarySubtitleId,
        selectedAudioTrackId: savedProgress?.audioTrackId,
      );
      _positionSecondsNotifier.value = resumeSeconds;
      _refreshClipsAndTracks(autoSelectFirst: true);
      await _reloadTranscriptCues();
      if (_disposed || _boxLockedOut) return;

      final plaintextSize = await vaultRepository.readItemPlaintextSize(
        boxId: boxId,
        itemId: item.id,
      );
      if (_disposed || _boxLockedOut) return;

      if (enableNativePlayback && plaintextSize > 0) {
        onBeforeNativePlayback?.call();
        Player? player;
        EncryptedMediaLoopbackServer? server;
        try {
          player = Player(
            configuration: const PlayerConfiguration(
              libass: true,
              title: 'Tamalock',
            ),
          );
          final controller = VideoController(player);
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
          _videoController = controller;
          _mediaServer = server;
          _bindPlayerStreams(player);
          await player.open(Media(server.videoUri.toString()), play: true);
          if (_disposed || _boxLockedOut) {
            _teardownPlayback();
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
          await _applyDualSubtitlesToMpv();
          if (trickplay == null && !item.hasTrickplay) {
            unawaited(
              TrickplaySpriteGenerator.generateAndPersist(
                vaultRepository: vaultRepository,
                boxId: boxId,
                item: item,
                mediaServer: server,
                durationSeconds: _state.durationSeconds,
                isCancelled: () => _disposed || _boxLockedOut,
              ).then((generated) {
                if (generated == null) return;
                if (!_disposed && !_boxLockedOut) {
                  _state.trickplayPack?.zeroize();
                  _state = _state.copyWith(trickplayPack: generated);
                  _safeNotify();
                } else {
                  generated.zeroize();
                }
              }),
            );
          }
        } catch (_) {
          await player?.dispose();
          await server?.close();
          _player = null;
          _videoController = null;
          _mediaServer = null;
        }
      }

      if (_disposed || _boxLockedOut) return;
      _state = _state.copyWith(isInitializing: false, clearError: true);
      _startProgressPersistenceTimer();
      _safeNotify();
    } catch (e) {
      if (_disposed || _boxLockedOut) return;
      _state = _state.copyWith(
        isInitializing: false,
        errorMessage: VaultErrorFormatter.format(e),
      );
      _safeNotify();
    }
  }

  void _startProgressPersistenceTimer() {
    _progressPersistTimer?.cancel();
    _progressPersistTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_disposed || _boxLockedOut) return;
      if (_state.isPlaying) {
        unawaited(_persistProgressNow());
      }
    });
  }

  Future<void> _persistProgressNow({bool completed = false}) async {
    if (_disposed || _boxLockedOut || _state.durationSeconds <= 0) return;
    final posSec = completed ? 0.0 : _state.positionSeconds;
    if (!completed &&
        _lastPersistedPositionSeconds != null &&
        (posSec - _lastPersistedPositionSeconds!).abs() < 1.0) {
      return;
    }
    _lastPersistedPositionSeconds = posSec;
    try {
      await vaultRepository.updateMediaProgress(
        boxId: boxId,
        itemId: item.id,
        positionMilliseconds: (posSec * 1000).round(),
        durationMilliseconds: (_state.durationSeconds * 1000).round(),
        playbackRate: _state.playbackRate,
        audioTrackId: _state.selectedAudioTrackId,
        primarySubtitleId: _state.primaryTrackId,
        secondarySubtitleId: _state.secondaryTrackId,
      );
    } catch (_) {}
  }

  void _bindPlayerStreams(Player player) {
    _subs.add(
      player.stream.playing.listen((playing) {
        if (_disposed) return;
        _state = _state.copyWith(isPlaying: playing);
        if (!playing) unawaited(_persistProgressNow());
        _safeNotify();
      }),
    );
    _subs.add(
      player.stream.position.listen((pos) {
        if (_disposed || _state.isScrubbing) return;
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
          _safeNotify();
        }
      }),
    );
    _subs.add(
      player.stream.completed.listen((done) {
        if (_disposed || !done) return;
        unawaited(_persistProgressNow(completed: true));
      }),
    );
    _subs.add(
      player.stream.tracks.listen((tracks) {
        if (_disposed) return;
        _embeddedSubtitles = tracks.subtitle
            .where((t) => t.id != 'auto' && t.id != 'no')
            .toList();
        _embeddedAudioTracks = tracks.audio
            .where((t) => t.id != 'auto' && t.id != 'no')
            .toList();
        _refreshClipsAndTracks();
        _safeNotify();
      }),
    );
  }

  void _refreshClipsAndTracks({bool autoSelectFirst = false}) {
    final clips = _clipHelper.loadClips();

    final vaultTracks = vaultRepository.subtitleTracksForItem(boxId, item.id);
    final options = <CaptionTrackOption>[
      for (final t in _embeddedSubtitles)
        CaptionTrackOption(
          id: 'embedded:${t.id}',
          label: t.title ?? t.language ?? 'Track ${t.id}',
          formatBadge: 'EMB',
        ),
      for (final v in vaultTracks)
        CaptionTrackOption(
          id: 'vault:${v.subId}',
          label: v.label,
          formatBadge: v.format.toUpperCase(),
        ),
    ];

    final audioOptions = <VideoAudioTrackOption>[
      for (final a in _embeddedAudioTracks)
        VideoAudioTrackOption(
          id: a.id,
          label: a.title ?? a.language ?? 'Audio ${a.id}',
        ),
    ];

    var primary = _state.primaryTrackId;
    var secondary = _state.secondaryTrackId;
    if (autoSelectFirst && primary == null && options.isNotEmpty) {
      primary = options.first.id;
    }

    final keepSelected =
        _state.selectedClipId != null &&
        clips.any((c) => c.id == _state.selectedClipId);

    _state = _state.copyWith(
      clips: clips,
      tracks: options,
      audioTracks: audioOptions,
      primaryTrackId: primary,
      clearPrimaryTrack: primary == null,
      secondaryTrackId: secondary,
      clearSecondaryTrack: secondary == null,
      clearSelectedClip: !keepSelected,
    );
  }

  Future<void> _reloadTranscriptCues() async {
    final pId = _state.primaryTrackId;
    if (pId == null || !pId.startsWith('vault:')) {
      _state = _state.copyWith(transcriptCues: const []);
      _safeNotify();
      return;
    }
    final sId = _state.secondaryTrackId;
    final merged = await _clipHelper.mergeDualVaultTracks(
      primarySubId: pId.substring(6),
      secondarySubId: (sId != null && sId.startsWith('vault:'))
          ? sId.substring(6)
          : null,
      idPrefix: 'vcue',
      fallbackFilename: 'track.srt',
    );
    if (_disposed || _boxLockedOut) return;
    _state = _state.copyWith(transcriptCues: merged);
    _safeNotify();
  }

  Future<void> _applyDualSubtitlesToMpv() async {
    final player = _player;
    if (player == null) return;

    final primary = _state.primaryTrackId;
    final secondary = _state.secondaryTrackId;

    if (primary == null) {
      await player.setSubtitleTrack(SubtitleTrack.no());
      await _setMpvProperty(player, 'secondary-sid', 'no');
      return;
    }

    await _activatePrimaryOnMpv(player, primary);

    if (secondary == null) {
      await _setMpvProperty(player, 'secondary-sid', 'no');
    } else if (secondary.startsWith('embedded:')) {
      await _setMpvProperty(player, 'secondary-sid', secondary.substring(9));
    } else if (secondary.startsWith('vault:')) {
      final sid = await _ensureVaultSubtitleLoadedOnMpv(
        player,
        secondary.substring(6),
      );
      if (sid != null) {
        await _setMpvProperty(player, 'secondary-sid', sid);
      }
    }
  }

  Future<void> _activatePrimaryOnMpv(Player player, String trackId) async {
    if (trackId.startsWith('embedded:')) {
      final rawId = trackId.substring(9);
      final match = _embeddedSubtitles.where((t) => t.id == rawId).firstOrNull;
      if (match != null) {
        await player.setSubtitleTrack(match);
      }
      return;
    }
    if (trackId.startsWith('vault:')) {
      final subId = trackId.substring(6);
      final bytes = await vaultRepository.readSubtitleBytes(
        boxId: boxId,
        subId: subId,
      );
      try {
        if (_disposed || _boxLockedOut || bytes.isEmpty) return;
        final track = vaultRepository
            .subtitleTracksForItem(boxId, item.id)
            .where((t) => t.subId == subId)
            .firstOrNull;
        await player.setSubtitleTrack(
          SubtitleTrack.data(
            utf8.decode(bytes, allowMalformed: true),
            title: track?.label ?? 'Subtitles',
            language: track?.languageCode,
          ),
        );
      } finally {
        PqCrypto.zeroize(bytes);
      }
    }
  }

  Future<String?> _ensureVaultSubtitleLoadedOnMpv(
    Player player,
    String subId,
  ) async {
    final existing = _loadedVaultSidBySubId[subId];
    if (existing != null) return existing;
    final server = _mediaServer;
    final track = vaultRepository
        .subtitleTracksForItem(boxId, item.id)
        .where((t) => t.subId == subId)
        .firstOrNull;
    if (server == null || track == null) return null;

    final subItem = VaultItem(
      id: subId,
      parentFolderId: null,
      kind: VaultItemKind.file,
      name: '${track.label}.${track.format}',
      mimeType: 'text/plain',
      sizeBytes: 0,
      createdAt: DateTime.now(),
      hasThumbnail: false,
      attachedToItemId: item.id,
    );
    final uri = server.subtitleUri(subItem).toString();
    try {
      final platform = player.platform;
      if (platform is NativePlayer) {
        final beforeSubs = player.state.tracks.subtitle;
        final beforeIds = beforeSubs.map((t) => t.id).toSet();
        final beforeCount = beforeSubs.length;
        final nextTracksFuture = player.stream.tracks
            .firstWhere(
              (tracks) =>
                  tracks.subtitle.length > beforeCount ||
                  tracks.subtitle.any(
                    (t) =>
                        t.id != 'auto' &&
                        t.id != 'no' &&
                        !beforeIds.contains(t.id),
                  ),
            )
            .timeout(const Duration(milliseconds: 1500));

        await platform.command(['sub-add', uri, 'auto', track.label]);

        List<SubtitleTrack> updatedSubs;
        try {
          updatedSubs = (await nextTracksFuture).subtitle;
        } on TimeoutException {
          updatedSubs = player.state.tracks.subtitle;
        }
        final added =
            updatedSubs
                .where(
                  (t) =>
                      t.id != 'auto' &&
                      t.id != 'no' &&
                      !beforeIds.contains(t.id),
                )
                .lastOrNull ??
            updatedSubs.lastOrNull;
        if (added != null && added.id != 'auto' && added.id != 'no') {
          _loadedVaultSidBySubId[subId] = added.id;
          return added.id;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> _setMpvProperty(Player player, String key, String value) async {
    try {
      final platform = player.platform;
      if (platform is NativePlayer) {
        await platform.setProperty(key, value);
      }
    } catch (_) {}
  }

  void toggleHud() {
    _state = _state.copyWith(showHud: !_state.showHud);
    _safeNotify();
  }

  void setHudVisible(bool visible) {
    if (_state.showHud == visible) return;
    _state = _state.copyWith(showHud: visible);
    _safeNotify();
  }

  void toggleAspectFit() {
    _state = _state.copyWith(fitCover: !_state.fitCover);
    _safeNotify();
  }

  Future<void> setPlaybackRate(double rate) async {
    final clamped = rate.clamp(0.5, 2.0);
    _state = _state.copyWith(playbackRate: clamped);
    _safeNotify();
    if (!_state.isHoldingFastForward) {
      await _player?.setRate(clamped);
    }
    unawaited(_persistProgressNow());
  }

  Future<void> stepPlaybackRate(int delta) async {
    final currentIndex = speedPresets.indexWhere(
      (r) => (r - _state.playbackRate).abs() < 0.05,
    );
    final base = currentIndex < 0 ? 2 : currentIndex;
    final nextIndex = (base + delta).clamp(0, speedPresets.length - 1);
    await setPlaybackRate(speedPresets[nextIndex]);
  }

  Future<void> setHoldFastForward(bool holding) async {
    if (_state.isHoldingFastForward == holding) return;
    _state = _state.copyWith(isHoldingFastForward: holding);
    _safeNotify();
    await _player?.setRate(holding ? 2.0 : _state.playbackRate);
  }

  Future<void> selectAudioTrack(String trackId) async {
    final match = _embeddedAudioTracks
        .where((t) => t.id == trackId)
        .firstOrNull;
    if (match == null) return;
    _state = _state.copyWith(selectedAudioTrackId: trackId);
    _safeNotify();
    await _player?.setAudioTrack(match);
    unawaited(_persistProgressNow());
  }

  Future<void> setVolume(double volume) async {
    final clamped = volume.clamp(0.0, 100.0);
    _state = _state.copyWith(volume: clamped, muted: clamped <= 0.1);
    _safeNotify();
    await _player?.setVolume(clamped);
  }

  Future<void> adjustVolume(double delta) => setVolume(_state.volume + delta);

  Future<void> togglePlay() async {
    if (_boxLockedOut) return;
    if (_player != null) {
      await _player!.playOrPause();
      return;
    }
    final nextPlaying = !_state.isPlaying;
    _state = _state.copyWith(isPlaying: nextPlaying);
    if (nextPlaying) {
      _simTimer?.cancel();
      _simTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (_disposed || !_state.isPlaying) {
          _simTimer?.cancel();
          return;
        }
        final speed = _state.isHoldingFastForward ? 2.0 : _state.playbackRate;
        final next = _state.positionSeconds + 0.1 * speed;
        if (_state.durationSeconds > 0 && next >= _state.durationSeconds) {
          _state = _state.copyWith(
            positionSeconds: _state.durationSeconds,
            isPlaying: false,
          );
          _positionSecondsNotifier.value = _state.durationSeconds;
          _simTimer?.cancel();
          unawaited(_persistProgressNow(completed: true));
          _safeNotify();
        } else {
          _state = _state.copyWith(positionSeconds: next);
          _positionSecondsNotifier.value = next;
          _enforceLoopIfNeeded(next);
        }
      });
    } else {
      _simTimer?.cancel();
      unawaited(_persistProgressNow());
    }
    _safeNotify();
  }

  Future<void> toggleMute() async {
    final next = !_state.muted;
    _state = _state.copyWith(muted: next);
    _safeNotify();
    await _player?.setVolume(next ? 0.0 : _state.volume);
  }

  void onScrubChanged(double progress) {
    final p = progress.clamp(0.0, 1.0);
    final pos = p * _state.durationSeconds;
    _state = _state.copyWith(scrubProgress: p, positionSeconds: pos);
    _positionSecondsNotifier.value = pos;
    _safeNotify();
  }

  Future<void> onScrubbingChanged(bool scrubbing) async {
    _state = _state.copyWith(isScrubbing: scrubbing);
    _safeNotify();
    if (!scrubbing) {
      await seekToSeconds(_state.scrubProgress * _state.durationSeconds);
    }
  }

  Future<void> seekToSeconds(double seconds) async {
    final clamped = seconds
        .clamp(0.0, math.max(0.0, _state.durationSeconds))
        .toDouble();
    _state = _state.copyWith(positionSeconds: clamped);
    _positionSecondsNotifier.value = clamped;
    _safeNotify();
    await _player?.seek(Duration(milliseconds: (clamped * 1000).round()));
    unawaited(_persistProgressNow());
  }

  Future<void> skipBy(double deltaSeconds) =>
      seekToSeconds(_state.positionSeconds + deltaSeconds);

  Future<bool> exportCurrent() =>
      vaultRepository.shareItems(boxId: boxId, itemIds: [item.id]);

  Future<void> deleteCurrent() =>
      vaultRepository.deleteItem(boxId: boxId, itemId: item.id);

  Future<void> selectPrimaryTrack(String? trackId) async {
    if (_disposed || _boxLockedOut) return;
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
    await _applyDualSubtitlesToMpv();
    if (_disposed || _boxLockedOut) return;
    await _reloadTranscriptCues();
  }

  Future<void> toggleSecondaryTrack(String? trackId) async {
    if (_disposed || _boxLockedOut) return;
    if (trackId == null || trackId == _state.primaryTrackId) {
      _state = _state.copyWith(clearSecondaryTrack: true);
    } else {
      _state = _state.copyWith(secondaryTrackId: trackId);
    }
    await _applyDualSubtitlesToMpv();
    if (_disposed || _boxLockedOut) return;
    await _reloadTranscriptCues();
  }

  Future<void> importSubtitle() async {
    if (_disposed || _boxLockedOut) return;
    final track = await vaultRepository.importSubtitleForItem(
      boxId: boxId,
      itemId: item.id,
    );
    if (track == null || _disposed || _boxLockedOut) return;
    _refreshClipsAndTracks();
    await selectPrimaryTrack('vault:${track.subId}');
  }

  Future<void> markPointClip({String? label}) async {
    if (_disposed || _boxLockedOut) return;
    final createdId = await _clipHelper.markPointClip(
      positionSeconds: _state.positionSeconds,
      label: label,
    );
    if (_disposed || _boxLockedOut) return;
    _refreshClipsAndTracks();
    _state = _state.copyWith(
      selectedClipId: createdId,
      clearPendingMarkStart: true,
    );
    _safeNotify();
  }

  Future<void> toggleMarkRangeClip() async {
    if (_disposed || _boxLockedOut) return;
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
    if (_disposed || _boxLockedOut) return;
    _refreshClipsAndTracks();
    _state = _state.copyWith(
      selectedClipId: createdId,
      clearPendingMarkStart: true,
    );
    _safeNotify();
  }

  Future<void> selectClip(MediaClipBookmark clip) async {
    if (_disposed || _boxLockedOut) return;
    _state = _state.copyWith(selectedClipId: clip.id);
    _safeNotify();
    await seekToSeconds(clip.startSeconds);
  }

  Future<void> toggleLoopClip(MediaClipBookmark clip) async {
    if (_disposed || _boxLockedOut || !clip.isRange) return;
    final nextLoop = await _clipHelper.toggleLoopClip(clip);
    if (_disposed || _boxLockedOut) return;
    _refreshClipsAndTracks();
    _state = _state.copyWith(selectedClipId: clip.id);
    _safeNotify();
    if (nextLoop) await seekToSeconds(clip.startSeconds);
  }

  Future<void> deleteClip(MediaClipBookmark clip) async {
    if (_disposed || _boxLockedOut) return;
    await _clipHelper.deleteClip(clip);
    if (_disposed || _boxLockedOut) return;
    _refreshClipsAndTracks();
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

  void _teardownPlayback() {
    _simTimer?.cancel();
    _progressPersistTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _videoController = null;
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
      _zeroizeMediaBuffers();
      _embeddedSubtitles = const [];
      _embeddedAudioTracks = const [];
      _loadedVaultSidBySubId.clear();
      _positionSecondsNotifier.value = 0.0;
      _state = const VideoPlayerState(
        title: '',
        isInitializing: false,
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
    unawaited(_persistProgressNow());
    _disposed = true;
    _simTimer?.cancel();
    _progressPersistTimer?.cancel();
    vaultRepository.removeListener(_onVaultChanged);
    for (final s in _subs) {
      s.cancel();
    }
    _zeroizeMediaBuffers();
    _player?.dispose();
    _mediaServer?.close();
    _positionSecondsNotifier.dispose();
    super.dispose();
  }
}
