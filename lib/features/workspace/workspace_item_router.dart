import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../media_playback/audio_player/audio_playback_controller.dart';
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

WorkspaceNavigation _requireNav(BuildContext context) {
  final nav = WorkspaceNavigationScope.maybeOf(context);
  if (nav == null) {
    throw StateError(
      'WorkspaceNavigationScope is missing above WorkspaceView.',
    );
  }
  return nav;
}

/// Opens the Settings route idempotently.
void openWorkspaceSettingsRoute(BuildContext context) {
  _requireNav(context).openSettings(context);
}

/// Removes a pushed `SettingsRoute` when promoting back to wide embedded mode.
void removeWorkspaceSettingsRouteIfPresent(BuildContext context) {
  WorkspaceNavigationScope.maybeOf(context)?.removeSettingsIfPresent(context);
}

/// Opens Box Settings for [box].
void openWorkspaceBoxSettingsRoute(BuildContext context, BoxSummary box) {
  _requireNav(context).openBoxSettings(context, box);
}

/// Dispatches [item] to the matching viewer/player route (using
/// `MediaGalleryView` when photos and videos are mixed together in [siblings]).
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
      final nav = _requireNav(context);
      final mediaSiblings = siblings
          .where((i) => i.isPhoto || i.isVideo)
          .toList(growable: false);
      final hasPhotos = mediaSiblings.any((i) => i.isPhoto);
      final hasVideos = mediaSiblings.any((i) => i.isVideo);
      if (hasPhotos && hasVideos) {
        final idx = mediaSiblings.indexWhere((i) => i.id == item.id);
        final initialIndex = idx < 0 ? 0 : idx;
        await nav.openMediaGallery(
          context,
          boxId: box.id,
          items: mediaSiblings,
          initialIndex: initialIndex,
        );
      } else if (item.isPhoto) {
        final photos = siblings.where((i) => i.isPhoto).toList();
        final idx = photos.indexWhere((p) => p.id == item.id);
        final initialIndex = idx < 0 ? 0 : idx;
        await nav.openPhotoViewer(
          context,
          boxId: box.id,
          photos: photos,
          initialIndex: initialIndex,
        );
      } else {
        final videos = siblings.where((i) => i.isVideo).toList();
        await nav.openVideoPlayer(
          context,
          boxId: box.id,
          item: item,
          siblingVideos: videos,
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
      await _requireNav(context).openAudioPlayer(
        context,
        boxId: box.id,
        item: item,
        siblingAudioItems: queue,
      );
    case VaultItemKind.comic:
      await _requireNav(context)
          .openMangaReader(context, boxId: box.id, item: item);
    case VaultItemKind.file:
      await _requireNav(context)
          .openFileViewer(context, boxId: box.id, item: item);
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
  unawaited(
    _requireNav(context).openAudioPlayer(
      context,
      boxId: entry.boxId,
      item: entry.item,
      siblingAudioItems: queue,
    ),
  );
}
