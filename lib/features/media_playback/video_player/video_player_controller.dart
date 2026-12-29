import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../app/error_formatter.dart';
import '../../../app/i18n/strings.g.dart';
import '../../../core/crypto/pq_crypto.dart';
import '../../../core/media/trickplay_pack.dart';
import '../../../core/models/vault_models.dart';
import '../../../platform/trickplay_sprite_generator.dart';
import '../../vault/box_catalog_controller.dart';
import '../../vault/vault_items_service.dart';
import '../../vault/vault_media_data_service.dart';
import '../audio_player/audio_playback_controller.dart';
import '../media_clip_store.dart';
import '../media_playback_providers.dart';
import '../media_transport_binding.dart';
import 'video_player_model.dart';

part 'video_player_controller.g.dart';

/// Encrypted Riverpod Video Player controller backed by [MediaTransportBinding],
/// [MediaClipStore], and [VaultMediaDataService].
@riverpod
class VideoPlayerController extends _$VideoPlayerController {
  static const List<double> speedPresets = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  late MediaTransportBinding _transport;
  late MediaClipStore _clipStore;
  late VaultMediaDataService _mediaService;
  VideoController? _videoController;
  List<SubtitleTrack> _embeddedSubtitles = const [];
  List<AudioTrack> _embeddedAudioTracks = const [];
  final Map<String, String> _loadedVaultSidBySubId = {};
  final Set<String> _loadedVaultSids = {};
  final Map<String, Future<String?>> _inFlightVaultSubLoads = {};
  int _captionGeneration = 0;
  double? _lastPersistedPositionSeconds;
  bool _boxLockedOut = false;
  bool _deleted = false;
  bool _hasRealDuration = false;
  bool _trickplayStarted = false;
  String? _appliedAudioTrackId;
  bool _appliedInitialEmbeddedSub = false;
  double _lastPlaybackRate = 1.0;
  String? _lastAudioTrackId;
  String? _lastPrimarySubtitleId;
  String? _lastSecondarySubtitleId;
  Uint8List? _activeThumbnail;
  TrickplayPack? _activeTrickplay;

  VideoController? get videoController => _videoController;
  ValueListenable<double> get positionSecondsListenable =>
      _transport.positionSecondsListenable;
  bool get isBoxLockedOut => _boxLockedOut;

  @override
  VideoPlayerState build(VideoPlayerArgs args) {
    final catalog = ref.read(boxCatalogControllerProvider.notifier);
    _mediaService = ref.read(vaultMediaDataServiceProvider);
    _clipStore = MediaClipStore(
      mediaService: _mediaService,
      boxId: args.boxId,
      itemId: args.item.id,
    );
    _transport = MediaTransportBinding();

    final lockSub = catalog.onBoxLocking.listen((lockedBoxId) {
      if (lockedBoxId == null || lockedBoxId == args.boxId) {
        _lockOut();
      }
    });

    ref.listen<bool>(
      boxCatalogControllerProvider.select((s) => s.isUnlocked(args.boxId)),
      (_, unlocked) {
        if (!unlocked) _lockOut();
      },
    );

    final mediaService = _mediaService;
    final boxId = args.boxId;
    final itemId = args.item.id;
    ref.onDispose(() {
      unawaited(lockSub.cancel());
      if (!_boxLockedOut && !_deleted && _transport.positionSeconds > 0) {
        final dur = _lastDurationSeconds;
        if (dur > 0 && mediaService.isBoxUnlocked(boxId)) {
          unawaited(
            mediaService
                .updateMediaProgress(
                  boxId: boxId,
                  itemId: itemId,
                  positionMilliseconds: (_transport.positionSeconds * 1000)
                      .round(),
                  durationMilliseconds: (dur * 1000).round(),
                  playbackRate: _lastPlaybackRate,
                  audioTrackId: _lastAudioTrackId,
                  primarySubtitleId: _lastPrimarySubtitleId,
                  secondarySubtitleId: _lastSecondarySubtitleId,
                )
                .catchError((_) {}),
          );
        }
      }
      _zeroizeBuffers();
      _videoController = null;
      _transport.dispose();
    });

    _hasRealDuration =
        args.item.durationSeconds != null && args.item.durationSeconds! > 0;
    _lastDurationSeconds = _hasRealDuration
        ? args.item.durationSeconds!
        : 185.0;
    Future.microtask(_init);
    return VideoPlayerState(
      title: args.item.displayTitle,
      durationSeconds: _lastDurationSeconds,
    );
  }

  double _lastDurationSeconds = 185.0;

  void _syncProgressSnapshot(VideoPlayerState s) {
    _lastPlaybackRate = s.playbackRate;
    _lastAudioTrackId = s.selectedAudioTrackId;
    _lastPrimarySubtitleId = s.primaryTrackId;
    _lastSecondarySubtitleId = s.secondaryTrackId;
  }

  void _zeroizeBuffers() {
    final thumb = _activeThumbnail;
    _activeThumbnail = null;
    if (thumb != null) {
      try {
        PaintingBinding.instance.imageCache.evict(MemoryImage(thumb));
      } catch (_) {}
      PqCrypto.zeroize(thumb);
    }
    final pack = _activeTrickplay;
    _activeTrickplay = null;
    pack?.zeroize();
  }

  void _lockOut() {
    if (_boxLockedOut) return;
    _boxLockedOut = true;
    _teardownPlayback();
    _zeroizeBuffers();
    _embeddedSubtitles = const [];
    _embeddedAudioTracks = const [];
    _loadedVaultSidBySubId.clear();
    _loadedVaultSids.clear();
    _inFlightVaultSubLoads.clear();
    _captionGeneration++;
    _transport.positionSeconds = 0.0;
    if (ref.mounted) {
      state = const VideoPlayerState(
        title: '',
        isInitializing: false,
        isPlaying: false,
      );
    }
  }

  Future<void> _init() async {
    if (!ref.mounted || _boxLockedOut) return;
    final boxId = args.boxId;
    final item = args.item;
    final bool enableNative =
        args.enableNativePlayback ??
        ref.read(nativeMediaPlaybackEnabledProvider);
    try {
      final thumb = item.hasThumbnail
          ? await _mediaService.loadThumbnail(boxId, item.id)
          : null;
      if (!ref.mounted || _boxLockedOut) {
        if (thumb != null) PqCrypto.zeroize(thumb);
        return;
      }

      TrickplayPack? trickplay;
      Uint8List? rawPack;
      try {
        rawPack = await _mediaService.loadTrickplay(boxId, item.id);
        if (rawPack != null && rawPack.isNotEmpty) {
          trickplay = TrickplayPack.decode(rawPack);
          rawPack = null;
        }
      } catch (_) {
        if (rawPack != null) PqCrypto.zeroize(rawPack);
      }
      if (!ref.mounted || _boxLockedOut) {
        if (thumb != null) PqCrypto.zeroize(thumb);
        trickplay?.zeroize();
        return;
      }

      _activeThumbnail = thumb;
      _activeTrickplay = trickplay;

      final savedProgress =
          _mediaService.mediaProgressForItem(boxId, item.id) ??
          item.mediaProgress;
      final resumeSeconds =
          (savedProgress != null &&
              savedProgress.positionSeconds > 5.0 &&
              savedProgress.fraction < 0.95)
          ? savedProgress.positionSeconds
          : 0.0;

      state = state.copyWith(
        thumbnailBytes: thumb,
        trickplayPack: trickplay,
        playbackRate: savedProgress?.playbackRate.clamp(0.5, 2.0) ?? 1.0,
        primaryTrackId: savedProgress?.primarySubtitleId,
        secondaryTrackId: savedProgress?.secondarySubtitleId,
        selectedAudioTrackId: savedProgress?.audioTrackId,
      );
      _syncProgressSnapshot(state);
      _transport.positionSeconds = resumeSeconds;
      _refreshClipsAndTracks(autoSelectFirst: true);
      _syncProgressSnapshot(state);
      await _reloadTranscriptCues();
      if (!ref.mounted || _boxLockedOut) return;

      final plaintextSize = await _mediaService.readItemPlaintextSize(
        boxId: boxId,
        itemId: item.id,
      );
      if (!ref.mounted || _boxLockedOut) return;

      if (plaintextSize > 0) {
        ref.read(audioPlaybackControllerProvider.notifier).pause();
      }
      if (enableNative && plaintextSize > 0) {
        final started = await _transport.startNative(
          source: _mediaService,
          boxId: boxId,
          item: item,
          configuration: PlayerConfiguration(
            libass: true,
            title: t.app.appName,
          ),
          isCancelled: () => !ref.mounted || _boxLockedOut,
        );
        if (started != null) {
          final player = started.player;
          final server = started.server;
          _videoController = VideoController(player);
          _bindPlayerStreams(player);
          try {
            await player.open(Media(server.videoUri.toString()), play: true);
            if (!ref.mounted || _boxLockedOut) {
              _transport.teardownIfCurrent(player: player, server: server);
              return;
            }
            if ((state.playbackRate - 1.0).abs() > 0.01) {
              await player.setRate(state.playbackRate);
            }
            if (resumeSeconds > 0) {
              await player.seek(
                Duration(milliseconds: (resumeSeconds * 1000).round()),
              );
            }
            await _applyDualSubtitlesToMpv();
            _maybeStartTrickplayGeneration();
          } catch (e) {
            _transport.teardownIfCurrent(player: player, server: server);
            if (!ref.mounted || _boxLockedOut) return;
            state = state.copyWith(
              isInitializing: false,
              isPlaying: false,
              errorMessage: VaultErrorFormatter.format(e),
            );
            return;
          }
        }
      }

      if (!ref.mounted || _boxLockedOut) return;
      state = state.copyWith(isInitializing: false, errorMessage: null);
      _transport.startProgressTimer(() {
        if (!ref.mounted || _boxLockedOut) return;
        if (state.isPlaying) unawaited(_persistProgressNow());
      });
    } catch (e) {
      if (!ref.mounted || _boxLockedOut) return;
      state = state.copyWith(
        isInitializing: false,
        errorMessage: VaultErrorFormatter.format(e),
      );
    }
  }

  void _maybeStartTrickplayGeneration() {
    if (_trickplayStarted ||
        !_hasRealDuration ||
        _activeTrickplay != null ||
        args.item.hasTrickplay ||
        _boxLockedOut) {
      return;
    }
    final server = _transport.mediaServer;
    if (server == null) return;
    _trickplayStarted = true;
    final boxId = args.boxId;
    final item = args.item;
    unawaited(
      TrickplaySpriteGenerator.generateAndPersist(
        isBoxUnlocked: () => _mediaService.isBoxUnlocked(boxId),
        saveTrickplay: (bytes) => _mediaService.saveTrickplay(
          boxId: boxId,
          itemId: item.id,
          trickplayBytes: bytes,
        ),
        mediaServer: server,
        durationSeconds: _lastDurationSeconds,
        isCancelled: () => !ref.mounted || _boxLockedOut || _deleted,
      ).then((generated) {
        if (generated == null) return;
        if (ref.mounted && !_boxLockedOut && !_deleted) {
          _activeTrickplay?.zeroize();
          _activeTrickplay = generated;
          state = state.copyWith(trickplayPack: generated);
        } else {
          generated.zeroize();
        }
      }),
    );
  }

  Future<void> _persistProgressNow({
    bool completed = false,
    bool force = false,
  }) async {
    if (!ref.mounted ||
        _boxLockedOut ||
        _deleted ||
        state.durationSeconds <= 0) {
      return;
    }
    final posSec = completed ? 0.0 : _transport.positionSeconds;
    if (!completed &&
        !force &&
        _lastPersistedPositionSeconds != null &&
        (posSec - _lastPersistedPositionSeconds!).abs() < 1.0) {
      return;
    }
    _lastPersistedPositionSeconds = posSec;
    _syncProgressSnapshot(state);
    try {
      await _mediaService.updateMediaProgress(
        boxId: args.boxId,
        itemId: args.item.id,
        positionMilliseconds: (posSec * 1000).round(),
        durationMilliseconds: (state.durationSeconds * 1000).round(),
        playbackRate: state.playbackRate,
        audioTrackId: state.selectedAudioTrackId,
        primarySubtitleId: state.primaryTrackId,
        secondarySubtitleId: state.secondaryTrackId,
      );
    } catch (_) {}
  }

  void _bindPlayerStreams(Player player) {
    _transport.bindPlayerStreams(
      player,
      onPlaying: (playing) {
        if (!ref.mounted) return;
        state = state.copyWith(isPlaying: playing);
        if (!playing) unawaited(_persistProgressNow());
      },
      onPosition: (secs) {
        if (!ref.mounted || state.isScrubbing) return;
        _transport.positionSeconds = secs;
        _enforceLoopIfNeeded(secs);
      },
      onDuration: (secs) {
        if (!ref.mounted || secs <= 0) return;
        _hasRealDuration = true;
        _lastDurationSeconds = secs;
        state = state.copyWith(durationSeconds: secs);
        _maybeStartTrickplayGeneration();
      },
      onCompleted: () {
        if (!ref.mounted) return;
        unawaited(_persistProgressNow(completed: true));
      },
      onTracks: (tracks) {
        if (!ref.mounted) return;
        _embeddedSubtitles = tracks.subtitle
            .where(
              (t) =>
                  t.id != 'auto' &&
                  t.id != 'no' &&
                  !_loadedVaultSids.contains(t.id),
            )
            .toList();
        _embeddedAudioTracks = tracks.audio
            .where((t) => t.id != 'auto' && t.id != 'no')
            .toList();
        _refreshClipsAndTracks();
        final desiredAudio = state.selectedAudioTrackId;
        if (desiredAudio != null && desiredAudio != _appliedAudioTrackId) {
          final match = _embeddedAudioTracks
              .where((a) => a.id == desiredAudio)
              .firstOrNull;
          if (match != null) {
            _appliedAudioTrackId = desiredAudio;
            unawaited(player.setAudioTrack(match).catchError((_) {}));
          }
        }
        final wantsEmbeddedSub =
            (state.primaryTrackId?.startsWith('embedded:') ?? false) ||
            (state.secondaryTrackId?.startsWith('embedded:') ?? false);
        if (wantsEmbeddedSub &&
            !_appliedInitialEmbeddedSub &&
            _embeddedSubtitles.isNotEmpty) {
          _appliedInitialEmbeddedSub = true;
          unawaited(_applyDualSubtitlesToMpv());
        }
      },
    );
  }

  void _refreshClipsAndTracks({bool autoSelectFirst = false}) {
    final clips = _clipStore.loadClips();
    final vaultTracks = _mediaService.subtitleTracksForItem(
      args.boxId,
      args.item.id,
    );
    final options = <CaptionTrackOption>[
      for (final sub in _embeddedSubtitles)
        CaptionTrackOption(
          id: 'embedded:${sub.id}',
          label:
              sub.title ??
              sub.language ??
              t.mediaPlayback.video.embeddedTrackFallback(id: sub.id),
          formatBadge: t.mediaPlayback.video.embeddedBadge,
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
          label:
              a.title ??
              a.language ??
              t.mediaPlayback.video.embeddedAudioFallback(id: a.id),
        ),
    ];

    var primary = state.primaryTrackId;
    if (autoSelectFirst && primary == null && options.isNotEmpty) {
      primary = options.first.id;
    }

    final keepSelected =
        state.selectedClipId != null &&
        clips.any((c) => c.id == state.selectedClipId);

    state = state.copyWith(
      clips: clips,
      tracks: options,
      audioTracks: audioOptions,
      primaryTrackId: primary,
      selectedClipId: keepSelected ? state.selectedClipId : null,
    );
  }

  bool _isCaptionGenCurrent(int gen) =>
      ref.mounted && !_boxLockedOut && gen == _captionGeneration;

  Future<void> _reloadTranscriptCues({int? generation}) async {
    final myGen = generation ?? _captionGeneration;
    final pId = state.primaryTrackId;
    if (pId == null || !pId.startsWith('vault:')) {
      if (_isCaptionGenCurrent(myGen)) {
        state = state.copyWith(transcriptCues: const []);
      }
      return;
    }
    final sId = state.secondaryTrackId;
    final merged = await _clipStore.mergeDualVaultTracks(
      primarySubId: pId.substring(6),
      secondarySubId: (sId != null && sId.startsWith('vault:'))
          ? sId.substring(6)
          : null,
      idPrefix: 'vcue',
      fallbackFilename: 'track.srt',
    );
    if (!_isCaptionGenCurrent(myGen)) return;
    state = state.copyWith(transcriptCues: merged);
  }

  Future<void> _applyDualSubtitlesToMpv({int? generation}) async {
    final myGen = generation ?? _captionGeneration;
    final player = _transport.player;
    if (player == null) return;
    final primary = state.primaryTrackId;
    final secondary = state.secondaryTrackId;
    if (primary == null) {
      await player.setSubtitleTrack(SubtitleTrack.no());
      if (!_isCaptionGenCurrent(myGen)) return;
      await _setMpvProperty(player, 'secondary-sid', 'no');
      return;
    }
    await _activatePrimaryOnMpv(player, primary, generation: myGen);
    if (!_isCaptionGenCurrent(myGen)) return;
    if (secondary == null) {
      await _setMpvProperty(player, 'secondary-sid', 'no');
    } else if (secondary.startsWith('embedded:')) {
      await _setMpvProperty(player, 'secondary-sid', secondary.substring(9));
    } else if (secondary.startsWith('vault:')) {
      final sid = await _ensureVaultSubtitleLoadedOnMpv(
        player,
        secondary.substring(6),
      );
      if (!_isCaptionGenCurrent(myGen)) return;
      if (sid != null) {
        await _setMpvProperty(player, 'secondary-sid', sid);
      }
    }
  }

  Future<void> _activatePrimaryOnMpv(
    Player player,
    String trackId, {
    required int generation,
  }) async {
    if (trackId.startsWith('embedded:')) {
      final rawId = trackId.substring(9);
      final match = _embeddedSubtitles.where((t) => t.id == rawId).firstOrNull;
      if (match != null) {
        await player.setSubtitleTrack(match);
      }
      return;
    }
    if (trackId.startsWith('vault:')) {
      // Stream vault subtitles strictly over the RAM loopback server so
      // media_kit never writes plaintext SubtitleTrack.data temp files to disk.
      final sid = await _ensureVaultSubtitleLoadedOnMpv(
        player,
        trackId.substring(6),
      );
      if (!_isCaptionGenCurrent(generation)) return;
      await _setMpvProperty(player, 'sid', sid ?? 'no');
    }
  }

  Future<String?> _ensureVaultSubtitleLoadedOnMpv(Player player, String subId) {
    final existing = _loadedVaultSidBySubId[subId];
    if (existing != null) return Future<String?>.value(existing);
    final inflight = _inFlightVaultSubLoads[subId];
    if (inflight != null) return inflight;

    final future = _loadVaultSubtitleOnMpv(player, subId);
    _inFlightVaultSubLoads[subId] = future;
    future.whenComplete(() {
      if (identical(_inFlightVaultSubLoads[subId], future)) {
        _inFlightVaultSubLoads.remove(subId);
      }
    });
    return future;
  }

  Future<String?> _loadVaultSubtitleOnMpv(Player player, String subId) async {
    final server = _transport.mediaServer;
    final track = _mediaService
        .subtitleTracksForItem(args.boxId, args.item.id)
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
      attachedToItemId: args.item.id,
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

        // 'cached' registers the RAM loopback track without hijacking sid.
        await platform.command(['sub-add', uri, 'cached', track.label]);

        List<SubtitleTrack> updatedSubs;
        try {
          updatedSubs = (await nextTracksFuture).subtitle;
        } on TimeoutException {
          updatedSubs = player.state.tracks.subtitle;
        }
        final added = updatedSubs
            .where(
              (t) =>
                  t.id != 'auto' && t.id != 'no' && !beforeIds.contains(t.id),
            )
            .lastOrNull;
        if (added != null && ref.mounted && !_boxLockedOut) {
          _loadedVaultSidBySubId[subId] = added.id;
          _loadedVaultSids.add(added.id);
          final filtered = _embeddedSubtitles
              .where((t) => !_loadedVaultSids.contains(t.id))
              .toList();
          if (filtered.length != _embeddedSubtitles.length) {
            _embeddedSubtitles = filtered;
            _refreshClipsAndTracks();
          }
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
    state = state.copyWith(showHud: !state.showHud);
  }

  void setHudVisible(bool visible) {
    if (state.showHud == visible) return;
    state = state.copyWith(showHud: visible);
  }

  void toggleAspectFit() {
    state = state.copyWith(fitCover: !state.fitCover);
  }

  Future<void> setPlaybackRate(double rate) async {
    final clamped = rate.clamp(0.5, 2.0);
    state = state.copyWith(playbackRate: clamped);
    _syncProgressSnapshot(state);
    if (!state.isHoldingFastForward) {
      await _transport.setRate(clamped);
    }
    unawaited(_persistProgressNow(force: true));
  }

  Future<void> stepPlaybackRate(int delta) async {
    final currentIndex = speedPresets.indexWhere(
      (r) => (r - state.playbackRate).abs() < 0.05,
    );
    final base = currentIndex < 0 ? 2 : currentIndex;
    final nextIndex = (base + delta).clamp(0, speedPresets.length - 1);
    await setPlaybackRate(speedPresets[nextIndex]);
  }

  Future<void> setHoldFastForward(bool holding) async {
    if (state.isHoldingFastForward == holding) return;
    state = state.copyWith(isHoldingFastForward: holding);
    await _transport.setRate(holding ? 2.0 : state.playbackRate);
  }

  Future<void> selectAudioTrack(String trackId) async {
    final match = _embeddedAudioTracks
        .where((t) => t.id == trackId)
        .firstOrNull;
    if (match == null) return;
    _appliedAudioTrackId = trackId;
    state = state.copyWith(selectedAudioTrackId: trackId);
    _syncProgressSnapshot(state);
    await _transport.player?.setAudioTrack(match);
    unawaited(_persistProgressNow(force: true));
  }

  Future<void> setVolume(double volume) async {
    final clamped = volume.clamp(0.0, 100.0);
    state = state.copyWith(volume: clamped, muted: clamped <= 0.1);
    await _transport.setVolume(clamped);
  }

  Future<void> adjustVolume(double delta) => setVolume(state.volume + delta);

  Future<void> togglePlay() async {
    if (!ref.mounted || _boxLockedOut) return;
    if (_transport.player != null) {
      await _transport.playOrPause();
      return;
    }
    final bool enableNative =
        args.enableNativePlayback ??
        ref.read(nativeMediaPlaybackEnabledProvider);
    if (enableNative) {
      // Never start the headless test ticker in production when native playback failed.
      return;
    }
    final nextPlaying = !state.isPlaying;
    state = state.copyWith(isPlaying: nextPlaying);
    if (nextPlaying) {
      _transport.startSimulatedTicker(() {
        if (!ref.mounted || !state.isPlaying) {
          _transport.cancelSimulatedTicker();
          return;
        }
        final speed = state.isHoldingFastForward ? 2.0 : state.playbackRate;
        final next = _transport.positionSeconds + 0.1 * speed;
        if (state.durationSeconds > 0 && next >= state.durationSeconds) {
          _transport.positionSeconds = state.durationSeconds;
          state = state.copyWith(isPlaying: false);
          _transport.cancelSimulatedTicker();
          unawaited(_persistProgressNow(completed: true));
        } else {
          _transport.positionSeconds = next;
          _enforceLoopIfNeeded(next);
        }
      });
    } else {
      _transport.cancelSimulatedTicker();
      unawaited(_persistProgressNow());
    }
  }

  Future<void> toggleMute() async {
    final next = !state.muted;
    state = state.copyWith(muted: next);
    await _transport.setVolume(next ? 0.0 : state.volume);
  }

  void onScrubChanged(double progress) {
    final p = progress.clamp(0.0, 1.0);
    _transport.positionSeconds = p * state.durationSeconds;
    state = state.copyWith(scrubProgress: p);
  }

  Future<void> onScrubbingChanged(bool scrubbing) async {
    state = state.copyWith(isScrubbing: scrubbing);
    if (!scrubbing) {
      await seekToSeconds(state.scrubProgress * state.durationSeconds);
    }
  }

  Future<void> seekToSeconds(double seconds, {bool persist = true}) async {
    final clamped = seconds
        .clamp(0.0, math.max(0.0, state.durationSeconds))
        .toDouble();
    await _transport.seek(clamped);
    if (persist) {
      unawaited(_persistProgressNow());
    }
  }

  Future<void> skipBy(double deltaSeconds) =>
      seekToSeconds(_transport.positionSeconds + deltaSeconds);

  Future<bool> exportCurrent() => ref
      .read(vaultItemsServiceProvider)
      .shareItems(boxId: args.boxId, itemIds: [args.item.id]);

  Future<void> deleteCurrent() async {
    _deleted = true;
    await ref
        .read(vaultItemsServiceProvider)
        .deleteItem(boxId: args.boxId, itemId: args.item.id);
  }

  Future<void> selectPrimaryTrack(String? trackId) async {
    if (!ref.mounted || _boxLockedOut) return;
    final myGen = ++_captionGeneration;
    if (trackId == null) {
      state = state.copyWith(primaryTrackId: null, secondaryTrackId: null);
    } else {
      state = state.copyWith(
        primaryTrackId: trackId,
        secondaryTrackId: state.secondaryTrackId == trackId
            ? null
            : state.secondaryTrackId,
      );
    }
    _syncProgressSnapshot(state);
    unawaited(_persistProgressNow(force: true));
    await _applyDualSubtitlesToMpv(generation: myGen);
    if (!_isCaptionGenCurrent(myGen)) return;
    await _reloadTranscriptCues(generation: myGen);
  }

  Future<void> toggleSecondaryTrack(String? trackId) async {
    if (!ref.mounted || _boxLockedOut) return;
    final myGen = ++_captionGeneration;
    if (trackId == null || trackId == state.primaryTrackId) {
      state = state.copyWith(secondaryTrackId: null);
    } else {
      state = state.copyWith(secondaryTrackId: trackId);
    }
    _syncProgressSnapshot(state);
    unawaited(_persistProgressNow(force: true));
    await _applyDualSubtitlesToMpv(generation: myGen);
    if (!_isCaptionGenCurrent(myGen)) return;
    await _reloadTranscriptCues(generation: myGen);
  }

  Future<void> importSubtitle() async {
    if (!ref.mounted || _boxLockedOut) return;
    final track = await _mediaService.importSubtitleForItem(
      boxId: args.boxId,
      itemId: args.item.id,
    );
    if (track == null || !ref.mounted || _boxLockedOut) return;
    _refreshClipsAndTracks();
    await selectPrimaryTrack('vault:${track.subId}');
  }

  Future<void> markPointClip({String? label}) async {
    if (!ref.mounted || _boxLockedOut) return;
    final createdId = await _clipStore.markPointClip(
      positionSeconds: _transport.positionSeconds,
      label: label,
    );
    if (!ref.mounted || _boxLockedOut) return;
    _refreshClipsAndTracks();
    state = state.copyWith(
      selectedClipId: createdId,
      pendingMarkStartSeconds: null,
    );
  }

  Future<void> toggleMarkRangeClip() async {
    if (!ref.mounted || _boxLockedOut) return;
    final pending = state.pendingMarkStartSeconds;
    if (pending == null) {
      state = state.copyWith(
        pendingMarkStartSeconds: _transport.positionSeconds,
      );
      return;
    }
    final createdId = await _clipStore.createRangeClip(
      startSeconds: pending,
      endSeconds: _transport.positionSeconds,
      existingClipCount: state.clips.length,
    );
    if (!ref.mounted || _boxLockedOut) return;
    _refreshClipsAndTracks();
    state = state.copyWith(
      selectedClipId: createdId,
      pendingMarkStartSeconds: null,
    );
  }

  Future<void> selectClip(MediaClipBookmark clip) async {
    if (!ref.mounted || _boxLockedOut) return;
    state = state.copyWith(selectedClipId: clip.id);
    await seekToSeconds(clip.startSeconds);
  }

  Future<void> toggleLoopClip(MediaClipBookmark clip) async {
    if (!ref.mounted || _boxLockedOut || !clip.isRange) return;
    final nextLoop = await _clipStore.toggleLoopClip(clip);
    if (!ref.mounted || _boxLockedOut) return;
    _refreshClipsAndTracks();
    state = state.copyWith(selectedClipId: clip.id);
    if (nextLoop) await seekToSeconds(clip.startSeconds);
  }

  Future<void> deleteClip(MediaClipBookmark clip) async {
    if (!ref.mounted || _boxLockedOut) return;
    await _clipStore.deleteClip(clip);
    if (!ref.mounted || _boxLockedOut) return;
    _refreshClipsAndTracks();
  }

  void _enforceLoopIfNeeded(double currentSeconds) {
    _transport.enforceLoopIfNeeded(
      selectedClip: state.selectedClip,
      currentSeconds: currentSeconds,
      seekToSeconds: seekToSeconds,
    );
  }

  void _teardownPlayback() {
    _videoController = null;
    _transport.teardown();
  }
}
