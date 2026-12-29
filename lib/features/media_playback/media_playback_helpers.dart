import 'package:liquid_glass_media/liquid_glass_media.dart';

import '../../core/models/vault_models.dart';
import '../vault/vault_media_data_service.dart';

/// Resolves the initial resume position in seconds for saved media progress,
/// restarting from `0.0` when near the start (`<= 5s`) or near completion
/// (`>= 95%`).
double resolveResumeSeconds(MediaPlaybackProgress? saved) =>
    (saved != null && saved.positionSeconds > 5.0 && saved.fraction < 0.95)
    ? saved.positionSeconds
    : 0.0;

/// Clamps playback speed into the supported `[0.5, 2.0]` range.
double clampPlaybackRate(double rate) => rate.clamp(0.5, 2.0).toDouble();

/// Computes updated `(primary, secondary)` caption track IDs when selecting a
/// new primary track (clearing secondary when primary is cleared or matches).
({String? primary, String? secondary}) selectPrimaryTrackIds({
  required String? trackId,
  required String? currentSecondary,
}) {
  if (trackId == null) {
    return (primary: null, secondary: null);
  }
  return (
    primary: trackId,
    secondary: currentSecondary == trackId ? null : currentSecondary,
  );
}

/// Computes the updated secondary caption track ID, clearing it when `null` or
/// identical to the active primary track.
String? selectSecondaryTrackId({
  required String? trackId,
  required String? currentPrimary,
}) {
  if (trackId == null || trackId == currentPrimary) {
    return null;
  }
  return trackId;
}

/// Retains [selectedClipId] only if it still exists in [clips].
String? retainSelectedClipId(
  String? selectedClipId,
  List<MediaClipBookmark> clips,
) => selectedClipId != null && clips.any((c) => c.id == selectedClipId)
    ? selectedClipId
    : null;

/// Safely persists encrypted playback progress when the box is unlocked and
/// duration is positive, swallowing post-lock or transient storage errors.
Future<void> persistMediaProgress({
  required VaultMediaDataService mediaService,
  required String boxId,
  required String itemId,
  required double positionSeconds,
  required double durationSeconds,
  required double playbackRate,
  String? audioTrackId,
  String? primarySubtitleId,
  String? secondarySubtitleId,
  bool completed = false,
}) async {
  if (durationSeconds <= 0 || !mediaService.isBoxUnlocked(boxId)) return;
  final effectivePosition = completed ? 0.0 : positionSeconds;
  try {
    await mediaService.updateMediaProgress(
      boxId: boxId,
      itemId: itemId,
      positionMilliseconds: (effectivePosition * 1000).round(),
      durationMilliseconds: (durationSeconds * 1000).round(),
      playbackRate: playbackRate,
      audioTrackId: audioTrackId,
      primarySubtitleId: primarySubtitleId,
      secondarySubtitleId: secondarySubtitleId,
    );
  } catch (_) {}
}

/// Steps through [presets] relative to [currentRate], wrapping when [wrap] is
/// `true` or clamping to `[0, presets.length - 1]` otherwise.
double stepSpeedPreset(
  List<double> presets,
  double currentRate, {
  int delta = 1,
  bool wrap = false,
}) {
  if (presets.isEmpty) return currentRate;
  final idx = presets.indexWhere((r) => (r - currentRate).abs() < 0.05);
  if (wrap) {
    final nextIdx = (idx + delta) % presets.length;
    return presets[nextIdx < 0 ? nextIdx + presets.length : nextIdx];
  }
  final defaultIdx = presets.indexOf(1.0);
  final base = idx < 0 ? (defaultIdx >= 0 ? defaultIdx : 0) : idx;
  final nextIdx = (base + delta).clamp(0, presets.length - 1);
  return presets[nextIdx];
}
