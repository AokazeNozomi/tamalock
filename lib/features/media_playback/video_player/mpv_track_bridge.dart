import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:media_kit/media_kit.dart';

import '../../../i18n/strings.g.dart';
import '../../../core/models/vault_models.dart';
import '../../../platform/encrypted_media_server.dart';
import '../../vault/vault_media_data_service.dart';
import 'video_player_model.dart';

/// Tracks embedded and encrypted vault subtitle/audio tracks and synchronizes
/// dual subtitles over the zero-disk RAM loopback server with `libmpv`.
final class MpvTrackBridge {
  MpvTrackBridge({
    required this.mediaService,
    required this.boxId,
    required this.itemId,
    required this.getMediaServer,
    required this.getPlayer,
    required this.isActive,
    required this.isCaptionGenCurrent,
    required this.onTracksUpdated,
    this.vaultSubtitleLoadTimeout = const Duration(milliseconds: 1500),
  });

  final VaultMediaDataService mediaService;
  final String boxId;
  final String itemId;
  final EncryptedMediaLoopbackServer? Function() getMediaServer;
  final Player? Function() getPlayer;
  final bool Function() isActive;
  final bool Function(int gen) isCaptionGenCurrent;
  final VoidCallback onTracksUpdated;
  final Duration vaultSubtitleLoadTimeout;

  List<SubtitleTrack> _embeddedSubtitles = const [];
  List<AudioTrack> _embeddedAudioTracks = const [];
  final Map<String, String> _loadedVaultSidBySubId = {};
  final Set<String> _loadedVaultSids = {};
  final Map<String, Future<String?>> _inFlightVaultSubLoads = {};
  Future<void> _vaultSubLoadTail = Future<void>.value();
  int _resetEpoch = 0;
  String? _appliedAudioTrackId;
  bool _appliedInitialEmbeddedSub = false;

  set appliedAudioTrackId(String? value) => _appliedAudioTrackId = value;

  AudioTrack? findEmbeddedAudioTrack(String trackId) =>
      _embeddedAudioTracks.where((t) => t.id == trackId).firstOrNull;

  List<CaptionTrackOption> buildSubtitleOptions() {
    final vaultTracks = mediaService.subtitleTracksForItem(boxId, itemId);
    return [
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
  }

  List<VideoAudioTrackOption> buildAudioOptions() => [
    for (final a in _embeddedAudioTracks)
      VideoAudioTrackOption(
        id: a.id,
        label:
            a.title ??
            a.language ??
            t.mediaPlayback.video.embeddedAudioFallback(id: a.id),
      ),
  ];

  void onTracksChanged(
    Player player,
    Tracks tracks, {
    required String? selectedAudioTrackId,
    required String? primaryTrackId,
    required String? secondaryTrackId,
    required int captionGeneration,
  }) {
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
    onTracksUpdated();
    if (selectedAudioTrackId != null &&
        selectedAudioTrackId != _appliedAudioTrackId) {
      final match = findEmbeddedAudioTrack(selectedAudioTrackId);
      if (match != null) {
        _appliedAudioTrackId = selectedAudioTrackId;
        unawaited(player.setAudioTrack(match).catchError((_) {}));
      }
    }
    final wantsEmbeddedSub =
        (primaryTrackId?.startsWith('embedded:') ?? false) ||
        (secondaryTrackId?.startsWith('embedded:') ?? false);
    if (wantsEmbeddedSub &&
        !_appliedInitialEmbeddedSub &&
        _embeddedSubtitles.isNotEmpty) {
      _appliedInitialEmbeddedSub = true;
      unawaited(
        applyDualSubtitles(
          primaryTrackId: primaryTrackId,
          secondaryTrackId: secondaryTrackId,
          generation: captionGeneration,
        ),
      );
    }
  }

  Future<void> applyDualSubtitles({
    required String? primaryTrackId,
    required String? secondaryTrackId,
    required int generation,
  }) async {
    final player = getPlayer();
    if (player == null) return;
    if (primaryTrackId == null) {
      await player.setSubtitleTrack(SubtitleTrack.no());
      if (!isCaptionGenCurrent(generation)) return;
      await setMpvProperty(player, 'secondary-sid', 'no');
      return;
    }
    await activatePrimary(player, primaryTrackId, generation: generation);
    if (!isCaptionGenCurrent(generation)) return;
    if (secondaryTrackId == null) {
      await setMpvProperty(player, 'secondary-sid', 'no');
    } else if (secondaryTrackId.startsWith('embedded:')) {
      await setMpvProperty(
        player,
        'secondary-sid',
        secondaryTrackId.substring(9),
      );
    } else if (secondaryTrackId.startsWith('vault:')) {
      final sid = await ensureVaultSubtitleLoaded(
        player,
        secondaryTrackId.substring(6),
      );
      if (!isCaptionGenCurrent(generation)) return;
      await setMpvProperty(player, 'secondary-sid', sid ?? 'no');
    }
  }

  Future<void> activatePrimary(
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
      final sid = await ensureVaultSubtitleLoaded(player, trackId.substring(6));
      if (!isCaptionGenCurrent(generation)) return;
      await setMpvProperty(player, 'sid', sid ?? 'no');
    }
  }

  Future<String?> ensureVaultSubtitleLoaded(Player player, String subId) {
    final existing = _loadedVaultSidBySubId[subId];
    if (existing != null) return Future<String?>.value(existing);
    final inflight = _inFlightVaultSubLoads[subId];
    if (inflight != null) return inflight;

    final future = loadVaultSubtitle(player, subId);
    _inFlightVaultSubLoads[subId] = future;
    future.whenComplete(() {
      if (identical(_inFlightVaultSubLoads[subId], future)) {
        _inFlightVaultSubLoads.remove(subId);
      }
    });
    return future;
  }

  Future<String?> loadVaultSubtitle(Player player, String subId) {
    final epoch = _resetEpoch;
    final previous = _vaultSubLoadTail;
    final completer = Completer<void>();
    _vaultSubLoadTail = completer.future;

    Future<String?> run() async {
      try {
        await previous;
        if (_resetEpoch != epoch || !isActive()) return null;
        final cached = _loadedVaultSidBySubId[subId];
        if (cached != null) return cached;
        return await _loadVaultSubtitleSerialized(player, subId, epoch: epoch);
      } finally {
        if (!completer.isCompleted) {
          completer.complete();
        }
      }
    }

    return run();
  }

  Future<String?> _loadVaultSubtitleSerialized(
    Player player,
    String subId, {
    required int epoch,
  }) async {
    if (_resetEpoch != epoch || !isActive()) return null;
    final server = getMediaServer();
    final track = mediaService
        .subtitleTracksForItem(boxId, itemId)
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
      attachedToItemId: itemId,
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
            .timeout(vaultSubtitleLoadTimeout);
        nextTracksFuture.ignore();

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
        if (added != null && _resetEpoch == epoch && isActive()) {
          _loadedVaultSidBySubId[subId] = added.id;
          _loadedVaultSids.add(added.id);
          final filtered = _embeddedSubtitles
              .where((t) => !_loadedVaultSids.contains(t.id))
              .toList();
          if (filtered.length != _embeddedSubtitles.length) {
            _embeddedSubtitles = filtered;
            onTracksUpdated();
          }
          return added.id;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> setMpvProperty(Player player, String key, String value) async {
    try {
      final platform = player.platform;
      if (platform is NativePlayer) {
        await platform.setProperty(key, value);
      }
    } catch (_) {}
  }

  void reset() {
    _resetEpoch++;
    _embeddedSubtitles = const [];
    _embeddedAudioTracks = const [];
    _loadedVaultSidBySubId.clear();
    _loadedVaultSids.clear();
    _inFlightVaultSubLoads.clear();
    _appliedAudioTrackId = null;
    _appliedInitialEmbeddedSub = false;
  }
}
