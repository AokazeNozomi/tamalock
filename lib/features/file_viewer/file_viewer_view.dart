import 'dart:convert';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:html/dom.dart' as dom;
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/crypto/pq_crypto.dart';
import '../../core/media/offline_document_sanitizer.dart';
import '../../core/models/vault_models.dart';
import '../../app/i18n/strings.g.dart';
import '../../app/theme.dart';
import '../vault/vault_item_action_dialogs.dart';
import 'file_viewer_controller.dart';
import 'file_viewer_model.dart';
import 'file_viewer_renderers.dart';
import 'offline_html_widget_factory.dart';

export 'offline_html_widget_factory.dart';

/// Encrypted RAM-only offline document & code viewer supporting Markdown
/// (GitHub Flavored), HTML (offline-only), SVG (zoomable with selectable
/// backdrop), JSON (pretty-printed), CSV/TSV tables, plain text/code with
/// in-document Find, and a clean metadata + Export fallback for binaries.
@RoutePage(name: 'FileViewerRoute')
class FileViewerView extends ConsumerStatefulWidget {
  const FileViewerView({
    super.key,
    required this.boxId,
    required this.item,
    this.onBlockedExternalMedia,
  });

  final String boxId;
  final VaultItem item;
  final ValueChanged<String>? onBlockedExternalMedia;

  @override
  ConsumerState<FileViewerView> createState() => _FileViewerViewState();
}

class _FileViewerViewState extends ConsumerState<FileViewerView> {
  final TextEditingController _findController = TextEditingController();
  final ZoomableMediaViewportController _svgZoomController =
      ZoomableMediaViewportController();

  FileViewerArgs get _args =>
      FileViewerArgs(boxId: widget.boxId, item: widget.item);

  @override
  void didUpdateWidget(covariant FileViewerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boxId != widget.boxId ||
        oldWidget.item.id != widget.item.id) {
      _findController.clear();
    }
  }

  @override
  void dispose() {
    _findController.dispose();
    _svgZoomController.dispose();
    super.dispose();
  }

  Future<void> _promptRename(FileViewerState s) async {
    final next = await showVaultRenameDialog(
      context: context,
      boxId: widget.boxId,
      title: context.t.fileViewer.renameTitle,
      currentName: s.item.name,
    );
    if (!mounted) return;
    if (next != null && next.trim().isNotEmpty) {
      await runVaultActionWithFeedback(
        context,
        () => ref
            .read(fileViewerControllerProvider(_args).notifier)
            .renameCurrent(next),
      );
    }
  }

  Future<void> _confirmDelete(FileViewerState s) async {
    final ok = await showVaultDeleteDialog(
      context: context,
      boxId: widget.boxId,
      title: context.t.fileViewer.deleteTitle,
      message: context.t.fileViewer.deleteMessage(name: s.item.name),
    );
    if (!ok || !mounted) return;
    var deleted = false;
    await runVaultActionWithFeedback(context, () async {
      await ref
          .read(fileViewerControllerProvider(_args).notifier)
          .deleteCurrent();
      deleted = true;
    });
    if (deleted && mounted) Navigator.of(context).pop(true);
  }

  Future<bool> _handleLinkTap(String url) async {
    final trimmed = url.trim();
    if (trimmed.startsWith('#')) return true;
    final ok = await showBoxAlertConfirmation(
      context: context,
      boxId: widget.boxId,
      title: context.t.fileViewer.externalLink.title,
      message: context.t.fileViewer.externalLink.message(url: trimmed),
      confirmLabel: context.t.fileViewer.externalLink.copyUrl,
    );
    if (ok == true) {
      await Clipboard.setData(ClipboardData(text: trimmed));
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final args = _args;
    final s = ref.watch(fileViewerControllerProvider(args));
    final controller = ref.read(fileViewerControllerProvider(args).notifier);
    final topSafe = AppTheme.topChromeSafeInset(context);
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final topBarOffset = topSafe + (s.findVisible ? 114.0 : 66.0);
    final isApple =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.iOS);
    final colors = GlassTheme.colorsOf(context);

    return CallbackShortcuts(
      bindings: {
        SingleActivator(
          LogicalKeyboardKey.keyF,
          meta: isApple,
          control: !isApple,
        ): () {
          if (s.supportsFind) controller.setFindVisible(true);
        },
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (s.findVisible) {
            _findController.clear();
            controller.setFindVisible(false);
          } else {
            Navigator.of(context).maybePop();
          }
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          body: BackdropGroup(
            child: Stack(
              fit: StackFit.expand,
              children: [
                const StudioAdaptiveBackdrop(),
                if (s.isLoading)
                  Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.labelSecondary,
                    ),
                  )
                else if (s.errorMessage != null)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        s.errorMessage!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppTheme.destructive,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  )
                else
                  GlassScrollEdgeEffect(
                    fadeTop: true,
                    topFadeHeight: topSafe + 68,
                    child: _FileViewerBody(
                      state: s,
                      topPadding: topBarOffset,
                      bottomPadding: bottomSafe + 24,
                      svgZoomController: _svgZoomController,
                      onTapUrl: _handleLinkTap,
                      onExport: () => runVaultActionWithFeedback(
                        context,
                        controller.exportCurrent,
                      ),
                      onBlockedExternalMedia: widget.onBlockedExternalMedia,
                    ),
                  ),
                Positioned(
                  top: topSafe + 10,
                  left: 14,
                  right: 14,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _FileViewerTopBar(
                        state: s,
                        onBack: () => Navigator.of(context).maybePop(),
                        onToggleFind: () {
                          if (s.findVisible) _findController.clear();
                          controller.setFindVisible(!s.findVisible);
                        },
                        onToggleRaw: controller.toggleRaw,
                        onToggleWordWrap: controller.toggleWordWrap,
                        onSetSvgBackdrop: controller.setSvgBackdrop,
                        onExport: () => runVaultActionWithFeedback(
                          context,
                          controller.exportCurrent,
                        ),
                        onRename: () => _promptRename(s),
                        onDelete: () => _confirmDelete(s),
                      ),
                      if (s.findVisible) ...[
                        const SizedBox(height: 8),
                        _FileFindBar(
                          controller: _findController,
                          matchCount: s.matchOffsets.length,
                          activeIndex: s.activeMatchIndex,
                          onChanged: controller.updateFindQuery,
                          onPrevious: controller.previousMatch,
                          onNext: controller.nextMatch,
                          onClose: () {
                            _findController.clear();
                            controller.setFindVisible(false);
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FileViewerTopBar extends StatelessWidget {
  const _FileViewerTopBar({
    required this.state,
    required this.onBack,
    required this.onToggleFind,
    required this.onToggleRaw,
    required this.onToggleWordWrap,
    required this.onSetSvgBackdrop,
    required this.onExport,
    required this.onRename,
    required this.onDelete,
  });

  final FileViewerState state;
  final VoidCallback onBack;
  final VoidCallback onToggleFind;
  final VoidCallback onToggleRaw;
  final VoidCallback onToggleWordWrap;
  final ValueChanged<SvgBackdropStyle> onSetSvgBackdrop;
  final VoidCallback onExport;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final fg = colors.labelPrimary;
    final canFind = state.supportsFind;

    return GlassLayer(
      role: GlassSurfaceRole.chrome,
      blendAmount: 22.0,
      useBackdropGroup: true,
      child: Row(
        children: [
          GlassIconButton(
            semanticLabel: context.t.app.common.back,
            icon: GlassIcon.chevronLeft(size: 18, color: fg),
            onPressed: onBack,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: GlassTitlePill(
                title: state.item.name,
                semanticLabel: context.t.fileViewer.infoLabel(
                  name: state.item.name,
                ),
                popoverWidth: 248,
                popoverBorderRadius: 24,
                popoverBuilder: (_, _) => Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        state.item.name,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: fg,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        context.t.fileViewer.metaSummary(
                          size: state.item.formattedSize,
                          ext: state.item.extension.isEmpty
                              ? context.t.fileViewer.fileFallbackFormat
                              : state.item.extension,
                        ),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colors.labelSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (state.supportsRawToggle) ...[
            const SizedBox(width: 6),
            GlassButton.custom(
              height: 40,
              shape: const LiquidRoundedSuperellipse(borderRadius: 20),
              onTap: onToggleRaw,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  state.showRaw
                      ? context.t.fileViewer.preview
                      : context.t.fileViewer.raw,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
            ),
          ],
          if (canFind) ...[
            const SizedBox(width: 6),
            GlassIconButton(
              semanticLabel: context.t.fileViewer.findInFile,
              icon: GlassIcon.search(
                size: 16,
                color: state.findVisible ? AppTheme.accentBlue : fg,
              ),
              onPressed: onToggleFind,
            ),
          ],
          const SizedBox(width: 6),
          GlassButtonGroup(
            borderRadius: 22,
            iconSize: 18,
            itemPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 11,
            ),
            items: [
              GlassButtonGroupItem(
                label: context.t.app.common.export,
                icon: GlassIcon.share(size: 16, color: fg),
                onPressed: onExport,
              ),
            ],
          ),
          const SizedBox(width: 6),
          GlassMenu(
            menuWidth: 210,
            menuBorderRadius: 28,
            menuAlignment: GlassMenuAlignment.bottomRight,
            useRootOverlay: true,
            triggerBuilder: (_, toggle) => GlassIconButton(
              semanticLabel: context.t.fileViewer.fileOptions,
              icon: GlassIcon.ellipsis(size: 17, color: fg),
              onPressed: toggle,
            ),
            items: [
              if (state.mode == FileViewerMode.svg && !state.showRaw) ...[
                GlassMenuSectionHeader(
                  title: context.t.fileViewer.backdrop.header,
                ),
                for (final bg in SvgBackdropStyle.values)
                  GlassMenuItem(
                    title: bg.localizedLabel(context.t),
                    isSelected: state.svgBackdrop == bg,
                    onTap: () => onSetSvgBackdrop(bg),
                  ),
              ],
              if (state.mode == FileViewerMode.plainText ||
                  state.mode == FileViewerMode.json ||
                  state.showRaw)
                GlassMenuItem(
                  title: state.wordWrap
                      ? context.t.fileViewer.disableWordWrap
                      : context.t.fileViewer.wordWrap,
                  onTap: onToggleWordWrap,
                ),
              GlassMenuItem(
                title: context.t.app.common.renameEllipsis,
                icon: Icon(kVaultRenameIcon, size: 16, color: fg),
                onTap: onRename,
              ),
              GlassMenuItem(
                title: context.t.app.common.delete,
                icon: GlassIcon.trash(size: 15, color: AppTheme.destructive),
                isDestructive: true,
                onTap: onDelete,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FileFindBar extends StatelessWidget {
  const _FileFindBar({
    required this.controller,
    required this.matchCount,
    required this.activeIndex,
    required this.onChanged,
    required this.onPrevious,
    required this.onNext,
    required this.onClose,
  });

  final TextEditingController controller;
  final int matchCount;
  final int activeIndex;
  final ValueChanged<String> onChanged;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final counter = controller.text.trim().isEmpty
        ? ''
        : (matchCount == 0
              ? context.t.fileViewer.matchZero
              : context.t.app.common.indexCounter(
                  current: activeIndex + 1,
                  total: matchCount,
                ));

    return GlassContainer(
      shape: const LiquidRoundedSuperellipse(borderRadius: 22),
      useOwnLayer: true,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: InheritedGlassSurfaceStyle(
        surfaceStyle: GlassSurfaceStyle.solid,
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                autofocus: true,
                onChanged: onChanged,
                style: TextStyle(fontSize: 14, color: colors.labelPrimary),
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: context.t.fileViewer.findInFileHint,
                  hintStyle: TextStyle(color: colors.labelSecondary),
                ),
              ),
            ),
            if (counter.isNotEmpty) ...[
              Text(
                counter,
                style: TextStyle(
                  fontSize: 12,
                  color: colors.labelSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 6),
            ],
            GlassIconButton(
              size: 30,
              semanticLabel: context.t.fileViewer.previousMatch,
              icon: Icon(
                Icons.keyboard_arrow_up_rounded,
                size: 18,
                color: colors.labelPrimary,
              ),
              onPressed: matchCount > 0 ? onPrevious : null,
            ),
            GlassIconButton(
              size: 30,
              semanticLabel: context.t.fileViewer.nextMatch,
              icon: Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: colors.labelPrimary,
              ),
              onPressed: matchCount > 0 ? onNext : null,
            ),
            GlassIconButton(
              size: 30,
              semanticLabel: context.t.fileViewer.closeFind,
              icon: GlassIcon.close(size: 14, color: colors.labelSecondary),
              onPressed: onClose,
            ),
          ],
        ),
      ),
    );
  }
}

class _FileViewerBody extends StatefulWidget {
  const _FileViewerBody({
    required this.state,
    required this.topPadding,
    required this.bottomPadding,
    required this.svgZoomController,
    required this.onTapUrl,
    required this.onExport,
    this.onBlockedExternalMedia,
  });

  final FileViewerState state;
  final double topPadding;
  final double bottomPadding;
  final ZoomableMediaViewportController svgZoomController;
  final Future<bool> Function(String url) onTapUrl;
  final VoidCallback onExport;
  final ValueChanged<String>? onBlockedExternalMedia;

  @override
  State<_FileViewerBody> createState() => _FileViewerBodyState();
}

class _FileViewerBodyState extends State<_FileViewerBody> {
  final Map<String, Uint8List> _inlineSvgCache = {};

  void _zeroizeInlineSvgCache() {
    for (final buf in _inlineSvgCache.values) {
      PqCrypto.zeroize(buf);
    }
    _inlineSvgCache.clear();
  }

  @override
  void didUpdateWidget(covariant _FileViewerBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.item.id != widget.state.item.id ||
        oldWidget.state.renderedHtml != widget.state.renderedHtml) {
      _zeroizeInlineSvgCache();
    }
  }

  @override
  void dispose() {
    _zeroizeInlineSvgCache();
    super.dispose();
  }

  Uint8List _cacheInlineSvgBytes(String sanitized) => _inlineSvgCache
      .putIfAbsent(sanitized, () => Uint8List.fromList(utf8.encode(sanitized)));

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final topPadding = widget.topPadding;
    final bottomPadding = widget.bottomPadding;
    final svgZoomController = widget.svgZoomController;
    final onTapUrl = widget.onTapUrl;
    final onExport = widget.onExport;
    final onBlockedExternalMedia = widget.onBlockedExternalMedia;
    final colors = GlassTheme.colorsOf(context);
    final mode = state.showRaw ? FileViewerMode.plainText : state.mode;

    switch (mode) {
      case FileViewerMode.markdown:
      case FileViewerMode.html:
        final html = state.renderedHtml ?? '';
        final isMarkdown = mode == FileViewerMode.markdown;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, topPadding, 20, bottomPadding),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: isMarkdown ? 780 : 840),
              child: HtmlWidget(
                html,
                factoryBuilder: () => OfflineVaultHtmlWidgetFactory(
                  onBlockedExternalMedia: onBlockedExternalMedia,
                  cacheInlineSvgBytes: _cacheInlineSvgBytes,
                ),
                customWidgetBuilder: _buildInlineSvgWidget,
                onTapUrl: onTapUrl,
                textStyle: TextStyle(
                  fontSize: isMarkdown ? 15.5 : 15,
                  height: isMarkdown ? 1.55 : 1.5,
                  color: colors.labelPrimary,
                ),
              ),
            ),
          ),
        );

      case FileViewerMode.svg:
        final svgBytes = state.sanitizedSvgBytes;
        if (svgBytes == null || svgBytes.isEmpty) {
          return Center(
            child: Padding(
              padding: EdgeInsets.fromLTRB(28, topPadding, 28, bottomPadding),
              child: GlassEmptyState(
                emblem: GlassIcon.document(
                  size: 36,
                  color: colors.labelSecondary,
                ),
                title: state.item.name,
                subtitle: context.t.fileViewer.invalidInlineSvg,
              ),
            ),
          );
        }
        return Padding(
          padding: EdgeInsets.fromLTRB(16, topPadding, 16, bottomPadding),
          child: FileViewerSvgCanvas(
            backdrop: state.svgBackdrop,
            zoomController: svgZoomController,
            svgBytes: svgBytes,
          ),
        );

      case FileViewerMode.csv:
        if (state.csvRows.isEmpty) {
          return FileViewerCodeTextView(
            text: state.textContent ?? '',
            wordWrap: state.wordWrap,
            query: state.findQuery,
            activeMatchOffset: state.matchOffsets.isNotEmpty
                ? state.matchOffsets[state.activeMatchIndex]
                : null,
            topPadding: topPadding,
            bottomPadding: bottomPadding,
          );
        }
        return FileViewerCsvTableView(
          rows: state.csvRows,
          topPadding: topPadding,
          bottomPadding: bottomPadding,
        );

      case FileViewerMode.json:
      case FileViewerMode.plainText:
        return FileViewerCodeTextView(
          text: state.textContent ?? '',
          wordWrap: state.wordWrap,
          query: state.findQuery,
          activeMatchOffset: state.matchOffsets.isNotEmpty
              ? state.matchOffsets[state.activeMatchIndex]
              : null,
          topPadding: topPadding,
          bottomPadding: bottomPadding,
        );

      case FileViewerMode.binaryFallback:
        return Center(
          child: Padding(
            padding: EdgeInsets.fromLTRB(28, topPadding, 28, bottomPadding),
            child: GlassEmptyState(
              emblem: GlassIcon.document(
                size: 36,
                color: colors.labelSecondary,
              ),
              title: state.item.name,
              subtitle: state.exceedsPreviewLimit
                  ? context.t.fileViewer.exceedsPreviewLimit(
                      size: state.item.formattedSize,
                    )
                  : context.t.fileViewer.metaSummary(
                      size: state.item.formattedSize,
                      ext: state.item.mimeType,
                    ),
              action: GlassButton(
                label: context.t.app.common.exportEllipsis,
                icon: GlassIcon.share(size: 16, color: Colors.white),
                style: GlassButtonStyle.prominent,
                height: 44,
                shape: const LiquidRoundedSuperellipse(borderRadius: 22),
                onTap: onExport,
              ),
            ),
          ),
        );
    }
  }

  Widget? _buildInlineSvgWidget(dom.Element element) {
    if (element.localName?.toLowerCase() != 'svg') return null;
    final sanitized = sanitizeOfflineSvg(element.outerHtml);
    if (sanitized.trim().isEmpty) return null;
    final cached = _cacheInlineSvgBytes(sanitized);
    return SvgPicture.memory(cached, fit: BoxFit.contain);
  }
}
