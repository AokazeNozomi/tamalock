import 'dart:typed_data';

import 'package:dart_mappable/dart_mappable.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';

import '../../../core/models/vault_models.dart';

part 'audio_playback_model.mapper.dart';

enum AudioRepeatMode { off, all, one }

@MappableClass(
  generateMethods:
      GenerateMethods.copy | GenerateMethods.equals | GenerateMethods.stringify,
)
class AudioQueueEntry with AudioQueueEntryMappable {
  const AudioQueueEntry({required this.boxId, required this.item});

  final String boxId;
  final VaultItem item;
}

/// Coarse audio playback state deliberately excluding high-frequency
/// `positionSeconds` (owned by `EncryptedMediaSession.positionSecondsListenable`)
/// and 1-second `sleepTimerRemainingSeconds` (owned by
/// `AudioSleepTimerController`) so workspace/mini-player watchers never rebuild
/// on ticks.
@MappableClass(
  generateMethods:
      GenerateMethods.copy | GenerateMethods.equals | GenerateMethods.stringify,
)
class AudioPlaybackState with AudioPlaybackStateMappable {
  const AudioPlaybackState({
    this.queue = const [],
    this.currentIndex = -1,
    this.isLoading = false,
    this.isPlaying = false,
    this.muted = false,
    this.durationSeconds = 0.0,
    this.playbackRate = 1.0,
    this.repeatMode = AudioRepeatMode.off,
    this.shuffleEnabled = false,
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
  final double durationSeconds;
  final double playbackRate;
  final AudioRepeatMode repeatMode;
  final bool shuffleEnabled;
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
      repeatMode == AudioRepeatMode.all ||
      (shuffleEnabled && queue.length > 1) ||
      currentIndex < queue.length - 1;

  bool get hasPrevious => repeatMode == AudioRepeatMode.all || currentIndex > 0;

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
}
