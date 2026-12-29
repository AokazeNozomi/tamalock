import 'dart:async';
import 'dart:math' as math;

import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'audio_playback_controller.dart';

part 'audio_sleep_timer_controller.g.dart';

/// Wall-clock sleep timer storing the target deadline (`DateTime?`, `null` = off)
/// backed by a single one-shot [Timer] so there are zero per-second Riverpod
/// rebuilds and zero drift across OS sleep.
@Riverpod(keepAlive: true)
class AudioSleepTimerController extends _$AudioSleepTimerController {
  Timer? _timer;

  @override
  DateTime? build() {
    ref.onDispose(() {
      _timer?.cancel();
      _timer = null;
    });
    return null;
  }

  /// Remaining whole seconds rounded up (`null` when inactive).
  int? get remainingSeconds {
    final deadline = state;
    if (deadline == null) return null;
    final remainingMs = deadline.difference(DateTime.now()).inMilliseconds;
    return math.max(0, (remainingMs / 1000).ceil());
  }

  void setMinutes(int? minutes) {
    _timer?.cancel();
    _timer = null;
    if (minutes == null || minutes <= 0) {
      state = null;
      return;
    }
    final duration = Duration(minutes: minutes);
    state = DateTime.now().add(duration);
    _timer = Timer(duration, _onExpired);
  }

  void _onExpired() {
    _timer = null;
    if (!ref.mounted) return;
    state = null;
    ref.read(audioPlaybackControllerProvider.notifier).pause();
  }

  void clear() {
    _timer?.cancel();
    _timer = null;
    if (ref.mounted && state != null) {
      state = null;
    }
  }
}
