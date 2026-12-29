import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../box_settings/box_settings_view.dart';
import '../file_viewer/file_viewer_view.dart';
import '../manga_reader/manga_reader_view.dart';
import '../media_gallery/media_gallery_view.dart';
import '../media_playback/audio_player/audio_playback_controller.dart';
import '../media_playback/audio_player/audio_player_view.dart';
import '../media_playback/video_player/video_player_view.dart';
import '../photo_viewer/photo_viewer_view.dart';
import '../settings/settings_view.dart';
import '../vault/vault_items_service.dart';

/// Opens the Settings route as a pushed page.
void openWorkspaceSettingsRoute(BuildContext context) {
  Navigator.of(context)
      .push<void>(MaterialPageRoute(builder: (_) => const SettingsView()));
}

/// Opens Box Settings for [box].
void openWorkspaceBoxSettingsRoute(BuildContext context, BoxSummary box) {
  Navigator.of(context)
      .push<bool>(MaterialPageRoute(builder: (_) => BoxSettingsView(box: box)));
}

PageRoute<T> _buildMediaViewerRoute<T>(WidgetBuilder builder) {
  return PageRouteBuilder<T>(
    opaque: false,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 300),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (context, animation, secondaryAnimation) => builder(context),
    transitionsBuilder: (context, animation, secondaryAnimation, child) =>
        child,
  );
}

/// Dispatches [item] to the matching viewer/player route (using
/// [MediaGalleryView] when photos and videos are mixed together in [siblings]).
Future<void> openWorkspaceVaultItem({
  required BuildContext context,
  required WidgetRef ref,
  required BoxSummary box,
  required VaultItem item,
  required List<VaultItem> siblings,
}) async {
  switch (item.kind) {
    case VaultItemKind.photo:
    case VaultItemKind.video:
      final mediaSiblings = siblings
          .where((i) => i.isPhoto || i.isVideo)
          .toList(growable: false);
      final hasPhotos = mediaSiblings.any((i) => i.isPhoto);
      final hasVideos = mediaSiblings.any((i) => i.isVideo);
      if (hasPhotos && hasVideos) {
        final idx = mediaSiblings.indexWhere((i) => i.id == item.id);
        await Navigator.of(context).push<bool>(
          _buildMediaViewerRoute<bool>(
            (_) => MediaGalleryView(
              boxId: box.id,
              items: mediaSiblings,
              initialIndex: idx < 0 ? 0 : idx,
            ),
          ),
        );
      } else if (item.isPhoto) {
        final photos = siblings.where((i) => i.isPhoto).toList();
        final idx = photos.indexWhere((p) => p.id == item.id);
        await Navigator.of(context).push<bool>(
          _buildMediaViewerRoute<bool>(
            (_) => PhotoViewerView(
              boxId: box.id,
              photos: photos,
              initialIndex: idx < 0 ? 0 : idx,
            ),
          ),
        );
      } else {
        final videos = siblings.where((i) => i.isVideo).toList();
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => VideoPlayerView(
              boxId: box.id,
              item: item,
              siblingVideos: videos,
            ),
          ),
        );
      }
    case VaultItemKind.audio:
      final audioSiblings = siblings.where((i) => i.isAudio).toList();
      final queue = audioSiblings.isEmpty ? [item] : audioSiblings;
      final idx = queue.indexWhere((i) => i.id == item.id);
      unawaited(
        ref
            .read(audioPlaybackControllerProvider.notifier)
            .playQueue(
              boxId: box.id,
              items: queue,
              initialIndex: idx < 0 ? 0 : idx,
              autoPlay: true,
            ),
      );
      if (!context.mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => AudioPlayerView(
            boxId: box.id,
            item: item,
            siblingAudioItems: queue,
          ),
        ),
      );
    case VaultItemKind.comic:
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => MangaReaderView(boxId: box.id, item: item),
        ),
      );
    case VaultItemKind.file:
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => FileViewerView(boxId: box.id, item: item),
        ),
      );
    case VaultItemKind.folder:
      await ref
          .read(vaultItemsServiceProvider)
          .shareItems(boxId: box.id, itemIds: [item.id]);
  }
}

/// Reopens the full audio player route for the currently playing queue entry.
void reopenWorkspaceAudioPlayer(BuildContext context, WidgetRef ref) {
  final audioState = ref.read(audioPlaybackControllerProvider);
  final entry = audioState.currentEntry;
  if (entry == null || !context.mounted) return;
  final queue = audioState.queue.map((e) => e.item).toList(growable: false);
  Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => AudioPlayerView(
        boxId: entry.boxId,
        item: entry.item,
        siblingAudioItems: queue,
      ),
    ),
  );
}
