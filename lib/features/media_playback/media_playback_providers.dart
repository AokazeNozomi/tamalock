import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'media_playback_providers.g.dart';

/// Global override switch enabling headless tests to run audio/video playback
/// controllers without initializing native `libmpv` binaries.
@Riverpod(keepAlive: true)
bool nativeMediaPlaybackEnabled(Ref ref) => true;
