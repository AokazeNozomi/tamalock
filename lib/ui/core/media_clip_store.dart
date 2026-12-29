import 'dart:convert';
import 'dart:math' as math;

import 'package:liquid_glass_media/liquid_glass_media.dart';

import '../../core/crypto/pq_crypto.dart';
import '../../domain/repositories/vault_repository.dart';
import '../../core/media/subtitle_parser.dart';

/// Shared media clip bookmark & dual-track transcript helper used by both
/// [VaultAudioPlaybackController] and [VideoPlayerViewModel] to eliminate
/// duplicated CRDT clip CRUD, A–B range marking, and dual-subtitle cue merging
/// logic.
class MediaClipAndTranscriptHelper {
  const MediaClipAndTranscriptHelper({
    required this.vaultRepository,
    required this.boxId,
    required this.itemId,
  });

  final VaultRepository vaultRepository;
  final String boxId;
  final String itemId;

  List<MediaClipBookmark> loadClips() {
    final rawClips = vaultRepository.clipBookmarksForItem(boxId, itemId);
    return [
      for (final c in rawClips)
        MediaClipBookmark(
          id: c.id,
          title: c.label,
          startSeconds: c.startSeconds,
          endSeconds: c.endSeconds,
          isLooping: c.isLooping,
        ),
    ];
  }

  Future<String> markPointClip({
    required double positionSeconds,
    String? label,
  }) async {
    final created = await vaultRepository.upsertClipBookmark(
      boxId: boxId,
      itemId: itemId,
      startMs: (positionSeconds * 1000).round(),
      label: label ?? 'Mark ${MediaTimeFormat.format(positionSeconds.round())}',
    );
    return created.id;
  }

  Future<String> createRangeClip({
    required double startSeconds,
    required double endSeconds,
    required int existingClipCount,
  }) async {
    final a = math.min(startSeconds, endSeconds);
    final b = math.max(startSeconds, endSeconds);
    final endMs = (b - a) >= 0.5 ? (b * 1000).round() : null;
    final created = await vaultRepository.upsertClipBookmark(
      boxId: boxId,
      itemId: itemId,
      startMs: (a * 1000).round(),
      endMs: endMs,
      label: 'Clip ${existingClipCount + 1}',
      isLooping: endMs != null,
    );
    return created.id;
  }

  Future<bool> toggleLoopClip(MediaClipBookmark clip) async {
    if (!clip.isRange) return false;
    final nextLoop = !clip.isLooping;
    await vaultRepository.upsertClipBookmark(
      boxId: boxId,
      itemId: itemId,
      clipId: clip.id,
      startMs: (clip.startSeconds * 1000).round(),
      endMs: (clip.endSeconds! * 1000).round(),
      label: clip.title,
      isLooping: nextLoop,
    );
    return nextLoop;
  }

  Future<void> deleteClip(MediaClipBookmark clip) {
    return vaultRepository.deleteClipBookmark(
      boxId: boxId,
      itemId: itemId,
      clipId: clip.id,
    );
  }

  Future<List<SubtitleCue>> parseVaultTrack(
    String subId, {
    String fallbackFilename = 'track.srt',
  }) async {
    final track = vaultRepository
        .subtitleTracksForItem(boxId, itemId)
        .where((t) => t.subId == subId)
        .firstOrNull;
    final bytes = await vaultRepository.readSubtitleBytes(
      boxId: boxId,
      subId: subId,
    );
    try {
      if (bytes.isEmpty) return const [];
      final text = utf8.decode(bytes, allowMalformed: true);
      return SubtitleParser.parse(
        text,
        filename: track != null
            ? '${track.label}.${track.format}'
            : fallbackFilename,
      );
    } finally {
      PqCrypto.zeroize(bytes);
    }
  }

  Future<List<MediaTranscriptCue>> mergeDualVaultTracks({
    required String primarySubId,
    String? secondarySubId,
    String idPrefix = 'cue',
    String fallbackFilename = 'track.srt',
  }) async {
    final primaryRaw = await parseVaultTrack(
      primarySubId,
      fallbackFilename: fallbackFilename,
    );
    final secondaryRaw = secondarySubId != null
        ? await parseVaultTrack(
            secondarySubId,
            fallbackFilename: fallbackFilename,
          )
        : const <SubtitleCue>[];

    // O(N + M) sorted two-pointer merge instead of O(N*M) nested scan.
    final merged = <MediaTranscriptCue>[];
    var secIdx = 0;
    for (var i = 0; i < primaryRaw.length; i++) {
      final p = primaryRaw[i];
      final pStart = p.start.inMilliseconds / 1000.0;
      final pEnd = p.end.inMilliseconds / 1000.0;
      String? secText;
      if (secondaryRaw.isNotEmpty) {
        final mid = (pStart + pEnd) / 2.0;
        while (secIdx < secondaryRaw.length &&
            (secondaryRaw[secIdx].end.inMilliseconds / 1000.0) < mid) {
          secIdx++;
        }
        var probe = secIdx;
        while (probe < secondaryRaw.length) {
          final s = secondaryRaw[probe];
          final sStart = s.start.inMilliseconds / 1000.0;
          final sEnd = s.end.inMilliseconds / 1000.0;
          if (sStart > mid) break;
          if (mid >= sStart && mid <= sEnd) {
            secText = s.plainText;
            break;
          }
          probe++;
        }
      }
      merged.add(
        MediaTranscriptCue(
          id: '$idPrefix-$i',
          startSeconds: pStart,
          endSeconds: pEnd,
          primaryText: p.plainText,
          secondaryText: secText,
        ),
      );
    }
    return merged;
  }

  static bool shouldLoopBack(
    MediaClipBookmark? selectedClip,
    double currentSeconds,
  ) {
    if (selectedClip == null ||
        !selectedClip.isLooping ||
        !selectedClip.isRange) {
      return false;
    }
    return currentSeconds >= selectedClip.endSeconds!;
  }
}
