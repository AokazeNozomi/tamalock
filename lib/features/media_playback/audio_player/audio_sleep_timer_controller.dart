import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'audio_playback_controller.dart';

part 'audio_sleep_timer_controller.g.dart';

/// Isolated 1-second sleep timer countdown (`null` = off) so ticks never
/// mutate [AudioPlaybackState] or rebuild the workspace mini-player.
@Riverpod(keepAlive: true)
class AudioSleepTimerController extends _$AudioSleepTimerController {
  Timer? _timer;

  @override
  int? build() {
    ref.onDispose(() {
      _timer?.cancel();
      _timer = null;
    });
    return null;
  }

  void setMinutes(int? minutes) {
    _timer?.cancel();
    _timer = null;
    if (minutes == null || minutes <= 0) {
      state = null;
      return;
    }
    state = minutes * 60;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!ref.mounted) {
        _timer?.cancel();
        _timer = null;
        return;
      }
      final left = (state ?? 0) - 1;
      if (left <= 0) {
        _timer?.cancel();
        _timer = null;
        state = null;
        ref
            .read(audioPlaybackControllerProvider.notifier)
            .pauseForVideoPlayback();
      } else {
        state = left;
      }
    });
  }

  void clear() {
    _timer?.cancel();
    _timer = null;
    if (ref.mounted && state != null) {
      state = null;
    }
  }
}
