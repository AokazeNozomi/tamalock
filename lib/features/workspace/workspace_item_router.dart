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
import '../photo_viewer/media_viewer_backdrop.dart';
import '../photo_viewer/photo_viewer_view.dart';
import '../settings/settings_view.dart';
import '../vault/vault_items_service.dart';

/// Abstraction allowing `lib/app/` to supply typed `auto_route` navigation to
/// `WorkspaceView` without creating an upward import from `lib/features/` into
/// `lib/app/`.
abstract interface class WorkspaceNavigation {
  void openSettings(BuildContext context);

  void removeSettingsIfPresent(BuildContext context);

  void openBoxSettings(BuildContext context, BoxSummary box);

  Future<void> openMediaGallery(
    BuildContext context, {
    required String boxId,
    required List<VaultItem> items,
    required int initialIndex,
  });

  Future<void> openPhotoViewer(
    BuildContext context, {
    required String boxId,
    required List<VaultItem> photos,
    required int initialIndex,
  });

  Future<void> openVideoPlayer(
    BuildContext context, {
    required String boxId,
    required VaultItem item,
    required List<VaultItem> siblingVideos,
  });

  Future<void> openAudioPlayer(
    BuildContext context, {
    required String boxId,
    required VaultItem item,
    required List<VaultItem> siblingAudioItems,
  });

  Future<void> openMangaReader(
    BuildContext context, {
    required String boxId,
    required VaultItem item,
  });

  Future<void> openFileViewer(
    BuildContext context, {
    required String boxId,
    required VaultItem item,
  });
}

/// Inherited scope mounted by `TamalockMaterialShell` so `WorkspaceView`
/// dispatches typed `auto_route` routes without importing `lib/app/`.
class WorkspaceNavigationScope extends InheritedWidget {
  const WorkspaceNavigationScope({
    super.key,
    required this.navigation,
    required super.child,
  });

  final WorkspaceNavigation navigation;

  static WorkspaceNavigation? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<WorkspaceNavigationScope>()
        ?.navigation;
  }

  @override
  bool updateShouldNotify(covariant WorkspaceNavigationScope oldWidget) =>
      oldWidget.navigation != navigation;
}

PageRoute<T> _buildFallbackMediaViewerRoute<T>(WidgetBuilder builder) {
  return PageRouteBuilder<T>(
    opaque: false,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 300),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (context, animation, secondaryAnimation) => builder(context),
    transitionsBuilder: buildMediaViewerRouteTransition,
  );
}

/// Opens the Settings route idempotently.
void openWorkspaceSettingsRoute(BuildContext context) {
  final nav = WorkspaceNavigationScope.maybeOf(context);
  if (nav != null) {
    nav.openSettings(context);
    return;
  }
  Navigator.of(context)
      .push<void>(MaterialPageRoute(builder: (_) => const SettingsView()));
}

/// Removes a pushed `SettingsRoute` when promoting back to wide embedded mode.
void removeWorkspaceSettingsRouteIfPresent(BuildContext context) {
  WorkspaceNavigationScope.maybeOf(context)?.removeSettingsIfPresent(context);
}

/// Opens Box Settings for [box].
void openWorkspaceBoxSettingsRoute(BuildContext context, BoxSummary box) {
  final nav = WorkspaceNavigationScope.maybeOf(context);
  if (nav != null) {
    nav.openBoxSettings(context, box);
    return;
  }
  Navigator.of(context)
      .push<bool>(MaterialPageRoute(builder: (_) => BoxSettingsView(box: box)));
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
  final nav = WorkspaceNavigationScope.maybeOf(context);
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
        final initialIndex = idx < 0 ? 0 : idx;
        if (nav != null) {
          await nav.openMediaGallery(
            context,
            boxId: box.id,
            items: mediaSiblings,
            initialIndex: initialIndex,
          );
          return;
        }
        await Navigator.of(context).push<bool>(
          _buildFallbackMediaViewerRoute<bool>(
            (_) => MediaGalleryView(
              boxId: box.id,
              items: mediaSiblings,
              initialIndex: initialIndex,
            ),
          ),
        );
      } else if (item.isPhoto) {
        final photos = siblings.where((i) => i.isPhoto).toList();
        final idx = photos.indexWhere((p) => p.id == item.id);
        final initialIndex = idx < 0 ? 0 : idx;
        if (nav != null) {
          await nav.openPhotoViewer(
            context,
            boxId: box.id,
            photos: photos,
            initialIndex: initialIndex,
          );
          return;
        }
        await Navigator.of(context).push<bool>(
          _buildFallbackMediaViewerRoute<bool>(
            (_) => PhotoViewerView(
              boxId: box.id,
              photos: photos,
              initialIndex: initialIndex,
            ),
          ),
        );
      } else {
        final videos = siblings.where((i) => i.isVideo).toList();
        if (nav != null) {
          await nav.openVideoPlayer(
            context,
            boxId: box.id,
            item: item,
            siblingVideos: videos,
          );
          return;
        }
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
      if (nav != null) {
        await nav.openAudioPlayer(
          context,
          boxId: box.id,
          item: item,
          siblingAudioItems: queue,
        );
        return;
      }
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
      if (nav != null) {
        await nav.openMangaReader(context, boxId: box.id, item: item);
        return;
      }
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => MangaReaderView(boxId: box.id, item: item),
        ),
      );
    case VaultItemKind.file:
      if (nav != null) {
        await nav.openFileViewer(context, boxId: box.id, item: item);
        return;
      }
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
  final nav = WorkspaceNavigationScope.maybeOf(context);
  if (nav != null) {
    unawaited(
      nav.openAudioPlayer(
        context,
        boxId: entry.boxId,
        item: entry.item,
        siblingAudioItems: queue,
      ),
    );
    return;
  }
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
