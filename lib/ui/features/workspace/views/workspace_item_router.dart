import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/vault_models.dart';
import '../../../core/app_dependencies.dart';
import '../../audio_player/views/audio_player_view.dart';
import '../../box_settings/views/box_settings_view.dart';
import '../../file_viewer/views/file_viewer_view.dart';
import '../../manga_reader/views/manga_reader_view.dart';
import '../../media_gallery/views/media_gallery_view.dart';
import '../../photo_viewer/views/photo_viewer_view.dart';
import '../../settings/views/settings_view.dart';
import '../../video_player/views/video_player_view.dart';

/// Opens the Settings route as a pushed page.
void openWorkspaceSettingsRoute(
  BuildContext context,
  AppDependencies dependencies,
) {
  Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => SettingsView(
        preferencesRepository: dependencies.preferencesRepository,
        vaultRepository: dependencies.vaultRepository,
      ),
    ),
  );
}

/// Opens Box Settings for [box].
void openWorkspaceBoxSettingsRoute(
  BuildContext context,
  AppDependencies dependencies,
  BoxSummary box,
) {
  Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => BoxSettingsView(
        vaultRepository: dependencies.vaultRepository,
        box: box,
      ),
    ),
  );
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
  required AppDependencies dependencies,
  required BoxSummary box,
  required VaultItem item,
  required List<VaultItem> siblings,
}) async {
  final repo = dependencies.vaultRepository;
  final prefs = dependencies.preferencesRepository;
  final audioController = dependencies.audioPlaybackController;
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
              vaultRepository: repo,
              boxId: box.id,
              items: mediaSiblings,
              initialIndex: idx < 0 ? 0 : idx,
              platformBridge: dependencies.platformBridge,
              onBeforeVideoPlayback: audioController.pauseForVideoPlayback,
            ),
          ),
        );
      } else if (item.isPhoto) {
        final photos = siblings.where((i) => i.isPhoto).toList();
        final idx = photos.indexWhere((p) => p.id == item.id);
        await Navigator.of(context).push<bool>(
          _buildMediaViewerRoute<bool>(
            (_) => PhotoViewerView(
              vaultRepository: repo,
              boxId: box.id,
              photos: photos,
              initialIndex: idx < 0 ? 0 : idx,
              platformBridge: dependencies.platformBridge,
            ),
          ),
        );
      } else {
        final videos = siblings.where((i) => i.isVideo).toList();
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => VideoPlayerView(
              vaultRepository: repo,
              boxId: box.id,
              item: item,
              siblingVideos: videos,
              onBeforeNativePlayback: audioController.pauseForVideoPlayback,
            ),
          ),
        );
      }
    case VaultItemKind.audio:
      final audioSiblings = siblings.where((i) => i.isAudio).toList();
      final queue = audioSiblings.isEmpty ? [item] : audioSiblings;
      final idx = queue.indexWhere((i) => i.id == item.id);
      unawaited(
        audioController.playQueue(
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
            vaultRepository: repo,
            preferencesRepository: prefs,
            platformBridge: dependencies.platformBridge,
            audioController: audioController,
            siblingAudioItems: queue,
            boxId: box.id,
            item: item,
          ),
        ),
      );
    case VaultItemKind.comic:
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => MangaReaderView(
            vaultRepository: repo,
            preferencesRepository: prefs,
            boxId: box.id,
            item: item,
            platformBridge: dependencies.platformBridge,
          ),
        ),
      );
    case VaultItemKind.file:
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => FileViewerView(
            vaultRepository: repo,
            boxId: box.id,
            item: item,
          ),
        ),
      );
    case VaultItemKind.folder:
      await repo.shareItems(boxId: box.id, itemIds: [item.id]);
  }
}

/// Reopens the full audio player route for the currently playing queue entry.
void reopenWorkspaceAudioPlayer(
  BuildContext context,
  AppDependencies dependencies,
) {
  final entry = dependencies.audioPlaybackController.state.currentEntry;
  if (entry == null || !context.mounted) return;
  final queue = dependencies.audioPlaybackController.state.queue
      .map((e) => e.item)
      .toList(growable: false);
  Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => AudioPlayerView(
        vaultRepository: dependencies.vaultRepository,
        preferencesRepository: dependencies.preferencesRepository,
        platformBridge: dependencies.platformBridge,
        audioController: dependencies.audioPlaybackController,
        siblingAudioItems: queue,
        boxId: entry.boxId,
        item: entry.item,
      ),
    ),
  );
}
