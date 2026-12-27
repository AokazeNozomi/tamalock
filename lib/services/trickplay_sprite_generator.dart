import 'dart:async';
import 'dart:typed_data';

import 'package:media_kit/media_kit.dart';

import '../core/media/trickplay_pack.dart';
import '../data/repositories/vault_repository.dart';
import '../domain/models/vault_models.dart';
import '../services/encrypted_media_server.dart';

/// Asynchronously generates and encrypts a bounded `TMTP` video trickplay
/// frame pack (`thumbs/<itemId>.tpt`) strictly in RAM over
/// [EncryptedMediaLoopbackServer] using a muted secondary `media_kit` player.
///
/// Zero plaintext files are ever written to disk, and generation aborts
/// immediately if [isCancelled] returns `true` (e.g., box lock or viewer close).
abstract final class TrickplaySpriteGenerator {
  static const int defaultFrameCount = 24;
  static const int _maxFrameBytes = 256 * 1024; // 256 KiB safety cap per frame

  static Future<TrickplayPack?> generateAndPersist({
    required VaultRepository vaultRepository,
    required String boxId,
    required VaultItem item,
    required EncryptedMediaLoopbackServer mediaServer,
    required double durationSeconds,
    required bool Function() isCancelled,
    int frameCount = defaultFrameCount,
  }) async {
    if (durationSeconds <= 1.0 || isCancelled()) return null;
    final targetCount = frameCount.clamp(4, TrickplayPack.maxFrames);
    Player? player;
    try {
      player = Player(
        configuration: const PlayerConfiguration(
          title: 'Tamalock Trickplay',
          muted: true,
        ),
      );
      await player.setVolume(0.0);
      await player.open(
        Media(mediaServer.videoUri.toString()),
        play: false,
      );
      if (isCancelled()) return null;

      final frames = <Uint8List>[];
      for (var i = 0; i < targetCount; i++) {
        if (isCancelled() ||
            vaultRepository.findBox(boxId)?.isUnlocked != true) {
          return null;
        }
        final fraction = targetCount == 1 ? 0.0 : i / (targetCount - 1);
        final targetMs = (fraction * durationSeconds * 1000).round();
        await player.seek(Duration(milliseconds: targetMs));
        await Future<void>.delayed(const Duration(milliseconds: 120));
        if (isCancelled()) return null;

        final shot = await player.screenshot(
          format: 'image/jpeg',
          includeLibassSubtitles: false,
        );
        if (shot != null && shot.isNotEmpty && shot.length <= _maxFrameBytes) {
          frames.add(shot);
        }
      }

      if (frames.isEmpty || isCancelled()) return null;
      final encoded = TrickplayPack.encode(frames);
      await vaultRepository.saveTrickplay(
        boxId: boxId,
        itemId: item.id,
        trickplayBytes: encoded,
      );
      return TrickplayPack.decode(encoded);
    } catch (_) {
      return null;
    } finally {
      try {
        await player?.stop();
        await player?.dispose();
      } catch (_) {}
    }
  }
}
