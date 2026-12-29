import 'package:dart_mappable/dart_mappable.dart';
import 'package:flutter/foundation.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';

import '../../../app/i18n/strings.g.dart';
import '../../../core/media/trickplay_pack.dart';
import '../../../core/models/vault_models.dart';

part 'video_player_model.mapper.dart';

/// Value-equality family argument for [VideoPlayerController].
@immutable
final class VideoPlayerArgs {
  const VideoPlayerArgs({
    required this.boxId,
    required this.item,
    this.enableNativePlayback,
  });

  final String boxId;
  final VaultItem item;
  final bool? enableNativePlayback;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VideoPlayerArgs &&
          other.boxId == boxId &&
          other.item.id == item.id &&
          other.enableNativePlayback == enableNativePlayback;

  @override
  int get hashCode => Object.hash(boxId, item.id, enableNativePlayback);
}

@MappableClass(
  generateMethods:
      GenerateMethods.copy | GenerateMethods.equals | GenerateMethods.stringify,
)
class VideoAudioTrackOption with VideoAudioTrackOptionMappable {
  const VideoAudioTrackOption({required this.id, required this.label});

  final String id;
  final String label;
}

/// Coarse video player state; high-frequency playback position lives in
/// `MediaTransportBinding.positionSecondsListenable`.
@MappableClass(
  generateMethods:
      GenerateMethods.copy | GenerateMethods.equals | GenerateMethods.stringify,
)
class VideoPlayerState with VideoPlayerStateMappable {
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
    return t.mediaPlayback.clips.abRange(range: c.formattedRange());
  }
}
