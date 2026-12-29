import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../../app/i18n/strings.g.dart';
import '../../app/theme.dart';
import '../vault/vault_item_action_dialogs.dart';
import 'photo_viewer_model.dart';

/// Cohesive callback bundle shared by [FlatPhotoLayout], [FoldSplitPhotoLayout],
/// and [PhotoTopHudBar].
@immutable
class PhotoViewerActions {
  const PhotoViewerActions({
    required this.onBack,
    required this.onShare,
    required this.onRename,
    required this.onMove,
    required this.onCollections,
    required this.onRotate,
    required this.onToggleSlideshow,
    required this.onDelete,
    required this.onPrevious,
    required this.onNext,
    required this.onLasso,
    required this.onLiveText,
  });

  final VoidCallback onBack;
  final VoidCallback onShare;
  final VoidCallback onRename;
  final VoidCallback onMove;
  final VoidCallback onCollections;
  final VoidCallback onRotate;
  final VoidCallback onToggleSlideshow;
  final VoidCallback onDelete;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onLasso;
  final VoidCallback onLiveText;
}

/// Cohesive layout data bundle shared by [FlatPhotoLayout] and
/// [FoldSplitPhotoLayout].
@immutable
class PhotoViewerLayoutData {
  const PhotoViewerLayoutData({
    required this.topSafe,
    required this.bottomSafe,
    required this.state,
    required this.current,
    required this.collectionNames,
    required this.displayIndex,
    required this.displayTotal,
    required this.hasPrevious,
    required this.hasNext,
    required this.pager,
    required this.showLasso,
    required this.showLiveText,
    required this.lassoActive,
    required this.liveTextActive,
  });

  final double topSafe;
  final double bottomSafe;
  final PhotoViewerState state;
  final VaultItem current;
  final List<String> collectionNames;
  final int displayIndex;
  final int displayTotal;
  final bool hasPrevious;
  final bool hasNext;
  final Widget pager;
  final bool showLasso;
  final bool showLiveText;
  final bool lassoActive;
  final bool liveTextActive;

  bool get showVisionControl =>
      (showLasso || showLiveText) &&
      (state.showChrome || lassoActive || liveTextActive);
}

/// Full-bleed flat photo viewer layout with floating top chrome, borderless
/// index counter (zero filmstrip), and detection-gated Vision action control.
class FlatPhotoLayout extends StatelessWidget {
  const FlatPhotoLayout({super.key, required this.data, required this.actions});

  final PhotoViewerLayoutData data;
  final PhotoViewerActions actions;

  @override
  Widget build(BuildContext context) {
    return BackdropGroup(
      child: Stack(
        fit: StackFit.expand,
        children: [
          data.pager,
          Positioned(
            top: data.topSafe + 10,
            left: 16,
            right: 16,
            child: GlassMaterialize(
              visible: data.state.showChrome,
              scaleFrom: 1.04,
              maintainState: false,
              child: PhotoTopHudBar(
                current: data.current,
                collectionNames: data.collectionNames,
                isSharing: data.state.isSharing,
                isSlideshowPlaying: data.state.isSlideshowPlaying,
                actions: actions,
              ),
            ),
          ),
          // Quiet borderless index counter (strictly zero filmstrip).
          if (data.state.showChrome && data.displayTotal > 1)
            Positioned(
              left: 0,
              right: 0,
              bottom: data.bottomSafe + 22,
              child: IgnorePointer(
                child: Center(
                  child: Text(
                    context.t.app.common.indexCounter(
                      current: data.displayIndex + 1,
                      total: data.displayTotal,
                    ),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xD8FFFFFF),
                      fontFeatures: [FontFeature.tabularFigures()],
                      shadows: [
                        Shadow(color: Color(0xAA000000), blurRadius: 8),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            right: 16,
            bottom: data.bottomSafe + 18,
            child: GlassMaterialize(
              visible: data.showVisionControl,
              scaleFrom: 1.04,
              maintainState: false,
              child: VisionActionControl(
                clear: true,
                showLasso: data.showLasso,
                showLiveText: data.showLiveText,
                lassoActive: data.lassoActive,
                liveTextActive: data.liveTextActive,
                onToggleLasso: actions.onLasso,
                onToggleLiveText: actions.onLiveText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Foldable Tabletop / Book Pose split photo viewer layout with EXIF &
/// Collections inspector deck and prev/next navigation bar.
class FoldSplitPhotoLayout extends StatelessWidget {
  const FoldSplitPhotoLayout({
    super.key,
    required this.fold,
    required this.data,
    required this.actions,
  });

  final FoldPostureGeometry fold;
  final PhotoViewerLayoutData data;
  final PhotoViewerActions actions;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final labelPrimary = colors.labelPrimary;
    final labelSecondary = colors.labelSecondary;
    final labelTertiary = colors.labelTertiary;
    final valueStyle = TextStyle(fontSize: 14.5, color: labelSecondary);
    final exifRows = extractPhotoExifRows(data.current.exif, context.t);

    return HingeSplitDeckLayout(
      postureOverride: fold,
      primaryPane: Stack(
        fit: StackFit.expand,
        children: [
          data.pager,
          Positioned(
            top: data.topSafe + 8,
            left: 14,
            right: 14,
            child: GlassMaterialize(
              visible: data.state.showChrome,
              scaleFrom: 1.04,
              maintainState: false,
              child: PhotoTopHudBar(
                current: data.current,
                collectionNames: data.collectionNames,
                isSharing: data.state.isSharing,
                isSlideshowPlaying: data.state.isSlideshowPlaying,
                actions: actions,
              ),
            ),
          ),
          Positioned(
            right: 14,
            bottom: fold.isTabletop ? 12 : data.bottomSafe + 16,
            child: GlassMaterialize(
              visible: data.showVisionControl,
              scaleFrom: 1.04,
              maintainState: false,
              child: VisionActionControl(
                clear: true,
                showLasso: data.showLasso,
                showLiveText: data.showLiveText,
                lassoActive: data.lassoActive,
                liveTextActive: data.liveTextActive,
                onToggleLasso: actions.onLasso,
                onToggleLiveText: actions.onLiveText,
              ),
            ),
          ),
        ],
      ),
      secondaryDeck: ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            fold.isBookHalfOpened ? data.topSafe + 14 : 12,
            16,
            data.bottomSafe + 12,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      GlassGroupedSection(
                        margin: EdgeInsets.zero,
                        header: Text(context.t.photoViewer.detailsHeader),
                        children: [
                          GlassListTile(
                            title: Text(context.t.app.common.name),
                            trailing: Text(
                              data.current.name,
                              style: valueStyle,
                            ),
                          ),
                          if (data.current.width != null &&
                              data.current.height != null)
                            GlassListTile(
                              title: Text(context.t.app.common.dimensions),
                              trailing: Text(
                                context.t.app.common.dimensionsFormat(
                                  width: data.current.width!,
                                  height: data.current.height!,
                                ),
                                style: valueStyle,
                              ),
                            ),
                          GlassListTile(
                            title: Text(context.t.app.common.size),
                            trailing: Text(
                              data.current.formattedSize,
                              style: valueStyle,
                            ),
                          ),
                          GlassListTile(
                            title: Text(context.t.app.common.format),
                            trailing: Text(
                              data.current.extension.isEmpty
                                  ? context.t.photoViewer.photoFallbackFormat
                                  : data.current.extension,
                              style: valueStyle,
                            ),
                          ),
                          for (final (label, value) in exifRows)
                            GlassListTile(
                              title: Text(label),
                              trailing: Text(value, style: valueStyle),
                            ),
                        ],
                      ),
                      if (data.collectionNames.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        GlassGroupedSection(
                          margin: EdgeInsets.zero,
                          header: Text(context.t.photoViewer.collectionsHeader),
                          children: [
                            for (final name in data.collectionNames)
                              GlassListTile(title: Text(name)),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              GlassLayer(
                role: GlassSurfaceRole.chrome,
                child: Row(
                  children: [
                    GlassIconButton(
                      size: 44,
                      semanticLabel: context.t.photoViewer.previous,
                      icon: GlassIcon.chevronLeft(
                        size: 17,
                        color: data.hasPrevious ? labelPrimary : labelTertiary,
                      ),
                      onPressed: data.hasPrevious ? actions.onPrevious : null,
                    ),
                    Expanded(
                      child: Center(
                        child: Text(
                          context.t.app.common.indexCounter(
                            current: data.displayIndex + 1,
                            total: data.displayTotal,
                          ),
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: labelSecondary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                    GlassIconButton(
                      size: 44,
                      semanticLabel: context.t.photoViewer.next,
                      icon: Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: data.hasNext ? labelPrimary : labelTertiary,
                      ),
                      onPressed: data.hasNext ? actions.onNext : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Top floating Liquid Glass HUD bar for the photo viewer.
class PhotoTopHudBar extends StatelessWidget {
  const PhotoTopHudBar({
    super.key,
    required this.current,
    required this.collectionNames,
    required this.isSharing,
    required this.isSlideshowPlaying,
    required this.actions,
  });

  final VaultItem current;
  final List<String> collectionNames;
  final bool isSharing;
  final bool isSlideshowPlaying;
  final PhotoViewerActions actions;

  @override
  Widget build(BuildContext context) {
    final labelPrimary = GlassTheme.colorsOf(context).labelPrimary;

    return GlassLayer(
      role: GlassSurfaceRole.chrome,
      blendAmount: 24.0,
      useBackdropGroup: true,
      child: Row(
        children: [
          GlassIconButton(
            semanticLabel: context.t.app.common.back,
            icon: GlassIcon.chevronLeft(size: 18, color: Colors.white),
            onPressed: actions.onBack,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: GlassTitlePill(
                title: current.name,
                semanticLabel: context.t.photoViewer.detailsLabel(
                  name: current.name,
                ),
                clear: true,
                popoverWidth: 276,
                popoverBorderRadius: 26,
                popoverBuilder: (_, _) => PhotoInfoPopoverBody(
                  item: current,
                  collectionNames: collectionNames,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          GlassButtonGroup(
            borderRadius: 22,
            iconSize: 18,
            itemPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 11,
            ),
            items: [
              GlassButtonGroupItem(
                label: context.t.app.common.share,
                enabled: !isSharing,
                icon: GlassIcon.share(size: 17, color: Colors.white),
                onPressed: isSharing ? null : actions.onShare,
              ),
              GlassButtonGroupItem(
                label: context.t.app.common.delete,
                icon: GlassIcon.trash(size: 17, color: AppTheme.destructive),
                onPressed: actions.onDelete,
              ),
            ],
          ),
          const SizedBox(width: 6),
          GlassMenu(
            menuWidth: 214,
            menuBorderRadius: 30,
            menuAlignment: GlassMenuAlignment.bottomRight,
            useRootOverlay: true,
            triggerBuilder: (_, toggle) => GlassIconButton(
              semanticLabel: context.t.photoViewer.actions,
              icon: GlassIcon.ellipsis(size: 17, color: Colors.white),
              onPressed: toggle,
            ),
            items: [
              GlassMenuItem(
                title: context.t.photoViewer.rotate90,
                icon: Icon(
                  Icons.rotate_right_rounded,
                  size: 16,
                  color: labelPrimary,
                ),
                onTap: actions.onRotate,
              ),
              GlassMenuItem(
                title: isSlideshowPlaying
                    ? context.t.photoViewer.stopSlideshow
                    : context.t.photoViewer.slideshow,
                icon: Icon(
                  isSlideshowPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  size: 16,
                  color: labelPrimary,
                ),
                onTap: actions.onToggleSlideshow,
              ),
              GlassMenuItem(
                title: context.t.app.common.renameEllipsis,
                icon: Icon(kVaultRenameIcon, size: 16, color: labelPrimary),
                onTap: actions.onRename,
              ),
              GlassMenuItem(
                title: context.t.photoViewer.moveToFolderEllipsis,
                icon: GlassIcon.folder(size: 15, color: labelPrimary),
                onTap: actions.onMove,
              ),
              GlassMenuItem(
                title: context.t.photoViewer.collectionsEllipsis,
                icon: GlassIcon.library(size: 15, color: labelPrimary),
                onTap: actions.onCollections,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Extracts ordered `(label, value)` EXIF display rows for photo metadata.
List<(String, String)> extractPhotoExifRows(
  Map<String, dynamic> exif,
  Translations t,
) {
  final rows = <(String, String)>[];
  void addIfPresent(String key, String label) {
    final value = exif[key];
    if (value != null && value.toString().trim().isNotEmpty) {
      rows.add((label, value.toString().trim()));
    }
  }

  addIfPresent('dateTaken', t.photoViewer.exif.date);
  addIfPresent('camera', t.photoViewer.exif.camera);
  addIfPresent('lens', t.photoViewer.exif.lens);
  addIfPresent('aperture', t.photoViewer.exif.aperture);
  addIfPresent('shutterSpeed', t.photoViewer.exif.shutter);
  addIfPresent('iso', t.photoViewer.exif.iso);
  return rows;
}

/// Popover metadata body anchored from [PhotoTopHudBar]'s title pill.
class PhotoInfoPopoverBody extends StatelessWidget {
  const PhotoInfoPopoverBody({
    super.key,
    required this.item,
    required this.collectionNames,
  });

  final VaultItem item;
  final List<String> collectionNames;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final exifRows = extractPhotoExifRows(item.exif, context.t);
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: colors.labelPrimary,
            ),
          ),
          const SizedBox(height: 8),
          if (item.width != null && item.height != null)
            _PopoverMetaRow(
              label: context.t.app.common.dimensions,
              value: context.t.app.common.dimensionsFormat(
                width: item.width!,
                height: item.height!,
              ),
            ),
          _PopoverMetaRow(
            label: context.t.app.common.size,
            value: item.formattedSize,
          ),
          _PopoverMetaRow(
            label: context.t.app.common.format,
            value: item.extension.isEmpty
                ? context.t.photoViewer.photoFallbackFormat
                : item.extension,
          ),
          for (final (label, value) in exifRows)
            _PopoverMetaRow(label: label, value: value),
          if (collectionNames.isNotEmpty)
            _PopoverMetaRow(
              label: context.t.app.common.collections,
              value: collectionNames.join(context.t.photoViewer.listSeparator),
            ),
        ],
      ),
    );
  }
}

class _PopoverMetaRow extends StatelessWidget {
  const _PopoverMetaRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 12.5, color: colors.labelSecondary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: colors.labelPrimary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
