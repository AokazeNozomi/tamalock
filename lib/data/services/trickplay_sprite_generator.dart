import 'dart:async';
import 'dart:typed_data';

import 'package:media_kit/media_kit.dart';

import '../../core/crypto/pq_crypto.dart';
import '../../core/media/trickplay_pack.dart';
import '../../domain/models/vault_models.dart';
import '../../domain/repositories/vault_repository.dart';
import 'encrypted_media_server.dart';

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
    final frames = <Uint8List>[];
    Uint8List? encoded;
    var returnedPack = false;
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
        if (shot == null || shot.isEmpty) continue;
        if (isCancelled() ||
            vaultRepository.findBox(boxId)?.isUnlocked != true ||
            shot.length > _maxFrameBytes) {
          PqCrypto.zeroize(shot);
          if (isCancelled() ||
              vaultRepository.findBox(boxId)?.isUnlocked != true) {
            return null;
          }
          continue;
        }
        frames.add(shot);
      }

      if (frames.isEmpty || isCancelled()) return null;
      encoded = TrickplayPack.encode(frames);
      await vaultRepository.saveTrickplay(
        boxId: boxId,
        itemId: item.id,
        trickplayBytes: encoded,
      );
      if (isCancelled() ||
          vaultRepository.findBox(boxId)?.isUnlocked != true) {
        return null;
      }
      final pack = TrickplayPack.decode(encoded);
      returnedPack = true;
      return pack;
    } catch (_) {
      return null;
    } finally {
      for (final frame in frames) {
        PqCrypto.zeroize(frame);
      }
      frames.clear();
      if (!returnedPack && encoded != null) {
        PqCrypto.zeroize(encoded);
      }
      try {
        await player?.stop();
        await player?.dispose();
      } catch (_) {}
    }
  }
}
