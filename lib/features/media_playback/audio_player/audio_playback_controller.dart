import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:media_kit/media_kit.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../app/error_formatter.dart';
import '../../../app/i18n/strings.g.dart';
import '../../../core/crypto/pq_crypto.dart';
import '../../../core/models/vault_models.dart';
import '../../settings/preferences_controller.dart';
import '../../vault/box_catalog_controller.dart';
import '../../vault/vault_items_service.dart';
import '../../vault/vault_media_data_service.dart';
import '../../vault/vault_providers.dart';
import '../media_clip_store.dart';
import '../media_playback_providers.dart';
import '../media_transport_binding.dart';
import 'audio_playback_model.dart';
import 'audio_sleep_timer_controller.dart';

part 'audio_playback_controller.g.dart';

/// App-scoped Riverpod audio playback controller using [MediaTransportBinding]
/// and [MediaClipStore] with isolated high-frequency position updates and
/// isolated sleep-timer countdown ticks.
@Riverpod(keepAlive: true)
class AudioPlaybackController extends _$AudioPlaybackController {
  static const List<double> speedPresets = [0.75, 1.0, 1.25, 1.5, 2.0];

  late MediaTransportBinding _transport;
  int _loadGeneration = 0;
  int _captionGeneration = 0;
  ({String boxId, String itemId})? _pendingTarget;
  int _lastBoxMetadataRevision = -1;
  bool _verifyingActiveTrack = false;
  bool _disposing = false;

  bool isActiveOrPending(String boxId, String itemId) {
    final pending = _pendingTarget;
    if (pending != null && pending.boxId == boxId && pending.itemId == itemId) {
      return true;
    }
    final current = ref.mounted ? state.currentEntry : null;
    return current != null &&
        current.boxId == boxId &&
        current.item.id == itemId;
  }

  ValueListenable<double> get positionSecondsListenable =>
      _transport.positionSecondsListenable;

  double get currentPositionSeconds => _transport.positionSeconds;

  @override
  AudioPlaybackState build() {
    final bridge = ref.read(platformBridgeProvider);
    final catalog = ref.read(boxCatalogControllerProvider.notifier);
    _transport = MediaTransportBinding(platformBridge: bridge);

    final lockSub = catalog.onBoxLocking.listen((lockedBoxId) {
      if (lockedBoxId == null) {
        stopAll();
      } else {
        stopForBox(lockedBoxId);
      }
    });

    ref.listen<bool>(
      preferencesControllerProvider.select((p) => p.showMediaInfoOnLockScreen),
      (_, _) => _syncNowPlaying(),
    );

    ref.listen<Map<String, int>>(
      boxCatalogControllerProvider.select((s) => s.metadataRevisions),
      (_, _) => _onMetadataRevisionsChanged(),
    );

    ref.onDispose(() {
      _disposing = true;
      unawaited(lockSub.cancel());
      _stopAllInternal(clearSleepTimer: false, immediateZeroize: true);
      _transport.dispose();
    });

    return const AudioPlaybackState();
  }

  MediaClipStore? _clipStoreForCurrent() {
    final entry = state.currentEntry;
    if (entry == null) return null;
    return MediaClipStore(
      mediaService: ref.read(vaultMediaDataServiceProvider),
      boxId: entry.boxId,
      itemId: entry.item.id,
    );
  }

  bool _isBoxUnlocked(String boxId) =>
      ref.read(boxCatalogControllerProvider).isUnlocked(boxId);

  Future<void> playQueue({
    required String boxId,
    required List<VaultItem> items,
    required int initialIndex,
    bool autoPlay = true,
  }) async {
    if (items.isEmpty || !_isBoxUnlocked(boxId)) return;
    final clampedIndex = initialIndex.clamp(0, items.length - 1);
    final myGen = ++_loadGeneration;
    _pendingTarget = (boxId: boxId, itemId: items[clampedIndex].id);
    if (state.currentEntry != null) {
      await _persistProgressNow();
    }
    if (!ref.mounted || myGen != _loadGeneration || !_isBoxUnlocked(boxId)) {
      if (myGen == _loadGeneration) _pendingTarget = null;
      return;
    }
    final entries = [
      for (final item in items) AudioQueueEntry(boxId: boxId, item: item),
    ];
    state = state.copyWith(
      queue: List<AudioQueueEntry>.unmodifiable(entries),
      currentIndex: clampedIndex,
    );
    _lastBoxMetadataRevision = ref
        .read(boxCatalogControllerProvider)
        .metadataRevision(boxId);
    await _loadCurrentTrack(autoPlay: autoPlay, generation: myGen);
  }

  Future<void> playTrackAtIndex(int index, {bool autoPlay = true}) async {
    if (index < 0 || index >= state.queue.length) return;
    final target = state.queue[index];
    if (!_isBoxUnlocked(target.boxId)) return;
    final myGen = ++_loadGeneration;
    _pendingTarget = (boxId: target.boxId, itemId: target.item.id);
    await _persistProgressNow();
    if (!ref.mounted ||
        myGen != _loadGeneration ||
        index >= state.queue.length ||
        state.queue[index].boxId != target.boxId ||
        state.queue[index].item.id != target.item.id ||
        !_isBoxUnlocked(target.boxId)) {
      if (myGen == _loadGeneration) _pendingTarget = null;
      return;
    }
    state = state.copyWith(currentIndex: index);
    await _loadCurrentTrack(autoPlay: autoPlay, generation: myGen);
  }

  Future<void> _loadCurrentTrack({
    required bool autoPlay,
    int? generation,
  }) async {
    final myGen = generation ?? ++_loadGeneration;
    _captionGeneration++;
    _pendingTarget = null;
    final entry = state.currentEntry;
    if (entry == null || !ref.mounted) return;
    final mediaService = ref.read(vaultMediaDataServiceProvider);
    final enableNative = ref.read(nativeMediaPlaybackEnabledProvider);
    _transport.teardown();

    final saved =
        mediaService.mediaProgressForItem(entry.boxId, entry.item.id) ??
        entry.item.mediaProgress;
    final resumeSeconds =
        (saved != null && saved.positionSeconds > 5.0 && saved.fraction < 0.95)
        ? saved.positionSeconds
        : 0.0;

    _scheduleArtworkZeroize(state.artworkBytes);
    state = state.copyWith(
      isLoading: true,
      isPlaying: false,
      durationSeconds: entry.item.durationSeconds ?? 240.0,
      playbackRate: saved?.playbackRate.clamp(0.5, 2.0) ?? state.playbackRate,
      waveformBars: _extractWaveform(entry.item),
      artworkBytes: null,
      errorMessage: null,
      primaryTrackId: saved?.primarySubtitleId,
      secondaryTrackId: saved?.secondarySubtitleId,
      cues: const [],
      clips: const [],
      selectedClipId: null,
      pendingMarkStartSeconds: null,
    );
    _transport.positionSeconds = resumeSeconds;

    Uint8List? pendingThumb;
    try {
      pendingThumb = entry.item.hasThumbnail
          ? await mediaService.loadThumbnail(entry.boxId, entry.item.id)
          : null;
      if (!ref.mounted || myGen != _loadGeneration) return;

      _loadClipsAndTracks(initialSelect: true);
      await _reloadMergedCues();
      if (!ref.mounted || myGen != _loadGeneration) return;

      final previousArtwork = state.artworkBytes;
      state = state.copyWith(artworkBytes: pendingThumb);
      final toZeroize = pendingThumb;
      pendingThumb = null;
      if (previousArtwork != null && !identical(previousArtwork, toZeroize)) {
        _scheduleArtworkZeroize(previousArtwork);
      }

      final plaintextSize = await mediaService.readItemPlaintextSize(
        boxId: entry.boxId,
        itemId: entry.item.id,
      );
      if (!ref.mounted || myGen != _loadGeneration) return;

      if (enableNative && plaintextSize > 0) {
        final started = await _transport.startNative(
          source: mediaService,
          boxId: entry.boxId,
          item: entry.item,
          configuration: PlayerConfiguration(title: t.app.appName),
          isCancelled: () => !ref.mounted || myGen != _loadGeneration,
        );
        if (started != null) {
          final player = started.player;
          final server = started.server;
          _bindPlayerStreams(player);
          try {
            await player.open(
              Media(server.videoUri.toString()),
              play: autoPlay,
            );
            if (!ref.mounted || myGen != _loadGeneration) {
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
            if (state.muted) {
              await player.setVolume(0.0);
            }
          } catch (e) {
            _transport.teardownIfCurrent(player: player, server: server);
            if (!ref.mounted || myGen != _loadGeneration) return;
            state = state.copyWith(
              isLoading: false,
              isPlaying: false,
              errorMessage: VaultErrorFormatter.format(e),
            );
            return;
          }
        } else if (!ref.mounted || myGen != _loadGeneration) {
          return;
        }
      }

      if (!ref.mounted || myGen != _loadGeneration) return;
      _bindRemoteCommands();
      final useSimulatedTicker = !enableNative && autoPlay;
      state = state.copyWith(
        isLoading: false,
        isPlaying: _transport.hasNativePlayer
            ? state.isPlaying
            : useSimulatedTicker,
      );
      if (useSimulatedTicker) {
        _startSimulatedTicker();
      }
      _startProgressTimer();
      _syncNowPlaying();
    } catch (e) {
      if (!ref.mounted || myGen != _loadGeneration) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: VaultErrorFormatter.format(e),
      );
    } finally {
      if (pendingThumb != null) {
        PqCrypto.zeroize(pendingThumb);
      }
    }
  }

  static List<double> _extractWaveform(VaultItem item) {
    final raw = item.exif['waveform'];
    if (raw is List && raw.isNotEmpty) {
      return [for (final v in raw) ((v as num).toDouble()).clamp(0.14, 1.0)];
    }
    return const <double>[];
  }

  void _bindPlayerStreams(Player player) {
    _transport.bindPlayerStreams(
      player,
      onPlaying: (playing) {
        if (!ref.mounted) return;
        state = state.copyWith(isPlaying: playing);
        if (!playing) unawaited(_persistProgressNow());
        _syncNowPlaying();
      },
      onPosition: (secs) {
        if (!ref.mounted) return;
        _transport.positionSeconds = secs;
        _enforceLoopIfNeeded(secs);
      },
      onDuration: (secs) {
        if (!ref.mounted || secs <= 0) return;
        state = state.copyWith(durationSeconds: secs);
        _syncNowPlaying();
      },
      onCompleted: () {
        if (!ref.mounted) return;
        unawaited(_handleTrackCompleted());
      },
    );
  }

  Future<void> _handleTrackCompleted() async {
    await _persistProgressNow(completed: true);
    if (!ref.mounted) return;
    if (state.repeatMode == AudioRepeatMode.one) {
      await seekToSeconds(0.0);
      if (!ref.mounted) return;
      if (_transport.player != null) {
        await _transport.play();
      } else {
        state = state.copyWith(isPlaying: true);
        _startSimulatedTicker();
        _syncNowPlaying();
      }
      return;
    }
    if (state.hasNext || state.shuffleEnabled) {
      await skipNext();
    } else {
      state = state.copyWith(isPlaying: false);
    }
  }

  void _bindRemoteCommands() {
    _transport.bindRemoteCommands((cmd, args) async {
      if (!ref.mounted || !state.hasActiveTrack) return;
      switch (cmd) {
        case 'play':
          if (!state.isPlaying) await togglePlay();
        case 'pause':
          if (state.isPlaying) await togglePlay();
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
    _transport.startProgressTimer(() {
      if (!ref.mounted || !state.isPlaying) return;
      unawaited(_persistProgressNow());
    });
  }

  Future<void> _persistProgressNow({bool completed = false}) async {
    if (!ref.mounted) return;
    final entry = state.currentEntry;
    if (entry == null || state.durationSeconds <= 0) return;
    if (!_isBoxUnlocked(entry.boxId)) return;
    final posSec = completed ? 0.0 : _transport.positionSeconds;
    try {
      await ref
          .read(vaultMediaDataServiceProvider)
          .updateMediaProgress(
            boxId: entry.boxId,
            itemId: entry.item.id,
            positionMilliseconds: (posSec * 1000).round(),
            durationMilliseconds: (state.durationSeconds * 1000).round(),
            playbackRate: state.playbackRate,
            primarySubtitleId: state.primaryTrackId,
            secondarySubtitleId: state.secondaryTrackId,
          );
    } catch (_) {}
  }

  Future<void> togglePlay() async {
    if (!ref.mounted || !state.hasActiveTrack) return;
    if (_transport.player != null) {
      await _transport.playOrPause();
      return;
    }
    final nextPlaying = !state.isPlaying;
    state = state.copyWith(isPlaying: nextPlaying);
    if (nextPlaying) {
      _startSimulatedTicker();
    } else {
      _transport.cancelSimulatedTicker();
      unawaited(_persistProgressNow());
    }
    _syncNowPlaying();
  }

  void pause() {
    if (!ref.mounted || !state.isPlaying) return;
    _transport.cancelSimulatedTicker();
    state = state.copyWith(isPlaying: false);
    if (_transport.hasNativePlayer) {
      unawaited(_transport.pause());
    } else {
      unawaited(_persistProgressNow());
    }
    _syncNowPlaying();
  }

  void _startSimulatedTicker() {
    _transport.startSimulatedTicker(() {
      if (!ref.mounted || !state.isPlaying) {
        _transport.cancelSimulatedTicker();
        return;
      }
      final next = _transport.positionSeconds + 0.1 * state.playbackRate;
      if (state.durationSeconds > 0 && next >= state.durationSeconds) {
        _transport.cancelSimulatedTicker();
        _transport.positionSeconds = state.durationSeconds;
        unawaited(_handleTrackCompleted());
      } else {
        _transport.positionSeconds = next;
        _enforceLoopIfNeeded(next);
      }
    });
  }

  Future<void> skipNext() async {
    if (state.queue.isEmpty) return;
    if (state.shuffleEnabled && state.queue.length > 1) {
      final rng = math.Random();
      var nextIdx = state.currentIndex;
      while (nextIdx == state.currentIndex) {
        nextIdx = rng.nextInt(state.queue.length);
      }
      await playTrackAtIndex(nextIdx);
      return;
    }
    if (state.currentIndex + 1 < state.queue.length) {
      await playTrackAtIndex(state.currentIndex + 1);
    } else if (state.repeatMode == AudioRepeatMode.all) {
      await playTrackAtIndex(0);
    }
  }

  Future<void> skipPrevious() async {
    if (_transport.positionSeconds > 3.0) {
      await seekToSeconds(0.0);
      return;
    }
    if (state.currentIndex - 1 >= 0) {
      await playTrackAtIndex(state.currentIndex - 1);
    } else if (state.repeatMode == AudioRepeatMode.all &&
        state.queue.isNotEmpty) {
      await playTrackAtIndex(state.queue.length - 1);
    }
  }

  void cycleRepeatMode() {
    final next = switch (state.repeatMode) {
      AudioRepeatMode.off => AudioRepeatMode.all,
      AudioRepeatMode.all => AudioRepeatMode.one,
      AudioRepeatMode.one => AudioRepeatMode.off,
    };
    state = state.copyWith(repeatMode: next);
  }

  void toggleShuffle() {
    state = state.copyWith(shuffleEnabled: !state.shuffleEnabled);
  }

  void setSleepTimerMinutes(int? minutes) {
    ref.read(audioSleepTimerControllerProvider.notifier).setMinutes(minutes);
  }

  Future<void> seekToFraction(double fraction) =>
      seekToSeconds(fraction.clamp(0.0, 1.0) * state.durationSeconds);

  Future<void> seekToSeconds(double seconds) async {
    final clamped = seconds
        .clamp(0.0, math.max(0.0, state.durationSeconds))
        .toDouble();
    await _transport.seek(clamped);
    unawaited(_persistProgressNow());
    _syncNowPlaying();
  }

  Future<void> skipBy(double deltaSeconds) =>
      seekToSeconds(_transport.positionSeconds + deltaSeconds);

  Future<void> toggleMute() async {
    final next = !state.muted;
    state = state.copyWith(muted: next);
    await _transport.setVolume(next ? 0.0 : 100.0);
  }

  Future<void> setPlaybackRate(double rate) async {
    final clamped = rate.clamp(0.5, 2.0).toDouble();
    state = state.copyWith(playbackRate: clamped);
    await _transport.setRate(clamped);
    _syncNowPlaying();
  }

  Future<void> cyclePlaybackRate() async {
    final idx = speedPresets.indexWhere(
      (r) => (r - state.playbackRate).abs() < 0.05,
    );
    final next = speedPresets[(idx + 1) % speedPresets.length];
    await setPlaybackRate(next);
  }

  void _loadClipsAndTracks({bool initialSelect = false}) {
    final entry = state.currentEntry;
    final store = _clipStoreForCurrent();
    if (entry == null || store == null) return;
    final clips = store.loadClips();
    final rawTracks = ref
        .read(vaultMediaDataServiceProvider)
        .subtitleTracksForItem(entry.boxId, entry.item.id);
    final tracks = [
      for (final t in rawTracks)
        CaptionTrackOption(
          id: t.subId,
          label: t.label,
          formatBadge: t.format.toUpperCase(),
        ),
    ];
    var primary = state.primaryTrackId;
    var secondary = state.secondaryTrackId;
    if (initialSelect && primary == null && tracks.isNotEmpty) {
      primary = tracks.first.id;
      if (tracks.length >= 2) secondary = tracks[1].id;
    }
    final keepSelected =
        state.selectedClipId != null &&
        clips.any((c) => c.id == state.selectedClipId);

    state = state.copyWith(
      clips: clips,
      tracks: tracks,
      primaryTrackId: primary,
      secondaryTrackId: secondary,
      selectedClipId: keepSelected ? state.selectedClipId : null,
    );
  }

  Future<void> _reloadMergedCues() async {
    final entry = state.currentEntry;
    final store = _clipStoreForCurrent();
    final pId = state.primaryTrackId;
    if (entry == null || store == null || pId == null) {
      state = state.copyWith(cues: const []);
      return;
    }
    final myGen = _loadGeneration;
    final captionGen = _captionGeneration;
    final merged = await store.mergeDualVaultTracks(
      primarySubId: pId,
      secondarySubId: state.secondaryTrackId,
      idPrefix: 'cue',
      fallbackFilename: 'track.lrc',
    );
    if (!ref.mounted ||
        myGen != _loadGeneration ||
        captionGen != _captionGeneration ||
        !_isBoxUnlocked(entry.boxId)) {
      return;
    }
    state = state.copyWith(cues: merged);
  }

  Future<void> selectPrimaryTrack(String? trackId) async {
    _captionGeneration++;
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
    await _reloadMergedCues();
  }

  Future<void> toggleSecondaryTrack(String? trackId) async {
    _captionGeneration++;
    if (trackId == null || trackId == state.primaryTrackId) {
      state = state.copyWith(secondaryTrackId: null);
    } else {
      state = state.copyWith(secondaryTrackId: trackId);
    }
    await _reloadMergedCues();
  }

  Future<void> importSubtitle() async {
    final entry = state.currentEntry;
    if (entry == null || !_isBoxUnlocked(entry.boxId)) return;
    final myGen = _loadGeneration;
    final track = await ref
        .read(vaultMediaDataServiceProvider)
        .importSubtitleForItem(boxId: entry.boxId, itemId: entry.item.id);
    if (track == null ||
        !ref.mounted ||
        myGen != _loadGeneration ||
        !_isBoxUnlocked(entry.boxId)) {
      return;
    }
    _loadClipsAndTracks();
    await selectPrimaryTrack(track.subId);
  }

  Future<void> markPointClip({String? label}) async {
    final entry = state.currentEntry;
    final store = _clipStoreForCurrent();
    if (entry == null || store == null || !_isBoxUnlocked(entry.boxId)) return;
    final myGen = _loadGeneration;
    final createdId = await store.markPointClip(
      positionSeconds: _transport.positionSeconds,
      label: label,
    );
    if (!ref.mounted ||
        myGen != _loadGeneration ||
        !_isBoxUnlocked(entry.boxId)) {
      return;
    }
    _loadClipsAndTracks();
    state = state.copyWith(
      selectedClipId: createdId,
      pendingMarkStartSeconds: null,
    );
  }

  Future<void> toggleMarkRangeClip() async {
    final entry = state.currentEntry;
    final store = _clipStoreForCurrent();
    if (entry == null || store == null || !_isBoxUnlocked(entry.boxId)) return;
    final pending = state.pendingMarkStartSeconds;
    if (pending == null) {
      state = state.copyWith(
        pendingMarkStartSeconds: _transport.positionSeconds,
      );
      return;
    }
    final myGen = _loadGeneration;
    final createdId = await store.createRangeClip(
      startSeconds: pending,
      endSeconds: _transport.positionSeconds,
      existingClipCount: state.clips.length,
    );
    if (!ref.mounted ||
        myGen != _loadGeneration ||
        !_isBoxUnlocked(entry.boxId)) {
      return;
    }
    _loadClipsAndTracks();
    state = state.copyWith(
      selectedClipId: createdId,
      pendingMarkStartSeconds: null,
    );
  }

  Future<void> selectClip(MediaClipBookmark clip) async {
    state = state.copyWith(selectedClipId: clip.id);
    await seekToSeconds(clip.startSeconds);
  }

  Future<void> toggleLoopClip(MediaClipBookmark clip) async {
    final entry = state.currentEntry;
    final store = _clipStoreForCurrent();
    if (entry == null ||
        store == null ||
        !clip.isRange ||
        !_isBoxUnlocked(entry.boxId)) {
      return;
    }
    final myGen = _loadGeneration;
    final nextLoop = await store.toggleLoopClip(clip);
    if (!ref.mounted ||
        myGen != _loadGeneration ||
        !_isBoxUnlocked(entry.boxId)) {
      return;
    }
    _loadClipsAndTracks();
    state = state.copyWith(selectedClipId: clip.id);
    if (nextLoop) await seekToSeconds(clip.startSeconds);
  }

  Future<void> deleteClip(MediaClipBookmark clip) async {
    final entry = state.currentEntry;
    final store = _clipStoreForCurrent();
    if (entry == null || store == null || !_isBoxUnlocked(entry.boxId)) return;
    final myGen = _loadGeneration;
    await store.deleteClip(clip);
    if (!ref.mounted ||
        myGen != _loadGeneration ||
        !_isBoxUnlocked(entry.boxId)) {
      return;
    }
    _loadClipsAndTracks();
  }

  void _enforceLoopIfNeeded(double currentSeconds) {
    _transport.enforceLoopIfNeeded(
      selectedClip: state.selectedClip,
      currentSeconds: currentSeconds,
      seekToSeconds: seekToSeconds,
    );
  }

  void stopForBox(String boxId) {
    if (!ref.mounted) return;
    if (state.currentEntry?.boxId == boxId) {
      stopAll();
      return;
    }
    if (_pendingTarget?.boxId == boxId) {
      _loadGeneration++;
      _captionGeneration++;
      _pendingTarget = null;
    }
  }

  void _scheduleArtworkZeroize(Uint8List? artwork, {bool immediate = false}) {
    if (artwork == null) return;
    if (immediate) {
      try {
        PaintingBinding.instance.imageCache.evict(MemoryImage(artwork));
      } catch (_) {}
      PqCrypto.zeroize(artwork);
      return;
    }
    try {
      PaintingBinding.instance.imageCache.evict(MemoryImage(artwork));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        PqCrypto.zeroize(artwork);
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    } catch (_) {
      PqCrypto.zeroize(artwork);
    }
  }

  void stopAll() =>
      _stopAllInternal(clearSleepTimer: true, immediateZeroize: _disposing);

  void _stopAllInternal({
    required bool clearSleepTimer,
    required bool immediateZeroize,
  }) {
    _loadGeneration++;
    _captionGeneration++;
    _pendingTarget = null;
    _transport.teardown();
    _transport.unbindRemoteCommands();
    _transport.clearNowPlaying();
    if (clearSleepTimer && ref.mounted) {
      ref.read(audioSleepTimerControllerProvider.notifier).clear();
    }
    final oldArtwork = ref.mounted ? state.artworkBytes : null;
    _transport.positionSeconds = 0.0;
    if (ref.mounted) {
      state = const AudioPlaybackState();
    }
    _scheduleArtworkZeroize(oldArtwork, immediate: immediateZeroize);
  }

  void _syncNowPlaying() {
    if (!ref.mounted) return;
    final entry = state.currentEntry;
    if (entry == null) return;
    final showReal = ref
        .read(preferencesControllerProvider)
        .showMediaInfoOnLockScreen;
    _transport.syncNowPlaying(
      title: showReal ? state.title : t.mediaPlayback.nowPlaying.privacyTitle,
      artist: showReal
          ? state.artist
          : t.mediaPlayback.nowPlaying.privacyArtist,
      durationSeconds: state.durationSeconds,
      isPlaying: state.isPlaying,
      playbackRate: state.playbackRate,
      artworkBytes: showReal ? state.artworkBytes : null,
    );
  }

  void _onMetadataRevisionsChanged() {
    final entry = state.currentEntry;
    if (entry == null) return;
    if (!_isBoxUnlocked(entry.boxId)) {
      stopAll();
      return;
    }
    final rev = ref
        .read(boxCatalogControllerProvider)
        .metadataRevision(entry.boxId);
    if (rev != _lastBoxMetadataRevision) {
      _lastBoxMetadataRevision = rev;
      unawaited(_verifyActiveTrackExists(entry, _loadGeneration));
    }
  }

  bool _recheckActiveTrackAfterVerify = false;

  Future<void> _verifyActiveTrackExists(
    AudioQueueEntry entry,
    int myGen,
  ) async {
    if (_verifyingActiveTrack) {
      _recheckActiveTrackAfterVerify = true;
      return;
    }
    _verifyingActiveTrack = true;
    try {
      do {
        _recheckActiveTrackAfterVerify = false;
        if (!ref.mounted ||
            myGen != _loadGeneration ||
            !_isBoxUnlocked(entry.boxId)) {
          return;
        }
        final itemsService = ref.read(vaultItemsServiceProvider);
        final currentQueue = state.queue;
        final surviving = <AudioQueueEntry>[
          for (final q in currentQueue)
            if (q.boxId != entry.boxId ||
                itemsService.findItem(q.boxId, q.item.id) != null)
              q,
        ];
        if (surviving.length == currentQueue.length) {
          continue;
        }
        if (surviving.isEmpty) {
          stopAll();
          return;
        }
        final activeRemoved = !surviving.any(
          (q) => q.boxId == entry.boxId && q.item.id == entry.item.id,
        );
        if (!activeRemoved) {
          final nextIndex = surviving.indexWhere(
            (q) => q.boxId == entry.boxId && q.item.id == entry.item.id,
          );
          state = state.copyWith(
            queue: List<AudioQueueEntry>.unmodifiable(surviving),
            currentIndex: nextIndex >= 0 ? nextIndex : 0,
          );
          continue;
        }
        final nextIdx = state.currentIndex >= surviving.length
            ? 0
            : state.currentIndex;
        state = state.copyWith(
          queue: List<AudioQueueEntry>.unmodifiable(surviving),
          currentIndex: nextIdx,
        );
        await _loadCurrentTrack(autoPlay: state.isPlaying);
        return;
      } while (_recheckActiveTrackAfterVerify &&
          ref.mounted &&
          myGen == _loadGeneration);
    } catch (_) {
      // Transient list/search error should not spuriously kill active audio.
    } finally {
      _verifyingActiveTrack = false;
    }
  }
}
