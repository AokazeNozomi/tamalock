import 'dart:convert';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/crypto/pq_crypto.dart';
import '../../../../core/documents/offline_document_sanitizer.dart';
import '../../../../core/models/vault_models.dart';
import '../../../../domain/repositories/vault_repository.dart';
import '../../../../theme/app_theme.dart';
import '../../../core/vault_item_action_dialogs.dart';
import '../../../core/vault_lockout_guard.dart';
import '../view_models/file_viewer_view_model.dart';
import 'file_viewer_renderers.dart';
import 'offline_html_widget_factory.dart';

export 'offline_html_widget_factory.dart';

/// Encrypted RAM-only offline document & code viewer supporting Markdown
/// (GitHub Flavored), HTML (offline-only), SVG (zoomable with selectable
/// backdrop), JSON (pretty-printed), CSV/TSV tables, plain text/code with
/// in-document Find, and a clean metadata + Export fallback for binaries.
class FileViewerView extends StatefulWidget {
  const FileViewerView({
    super.key,
    required this.vaultRepository,
    required this.boxId,
    required this.item,
    this.onBlockedExternalMedia,
  });

  final VaultRepository vaultRepository;
  final String boxId;
  final VaultItem item;
  final ValueChanged<String>? onBlockedExternalMedia;

  @override
  State<FileViewerView> createState() => _FileViewerViewState();
}

class _FileViewerViewState extends State<FileViewerView> {
  late FileViewerViewModel _vm;
  final TextEditingController _findController = TextEditingController();
  final ZoomableMediaViewportController _svgZoomController =
      ZoomableMediaViewportController();

  @override
  void initState() {
    super.initState();
    _vm = FileViewerViewModel(
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      item: widget.item,
    );
  }

  @override
  void didUpdateWidget(covariant FileViewerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boxId != widget.boxId ||
        oldWidget.item.id != widget.item.id ||
        oldWidget.vaultRepository != widget.vaultRepository) {
      _vm.dispose();
      _vm = FileViewerViewModel(
        vaultRepository: widget.vaultRepository,
        boxId: widget.boxId,
        item: widget.item,
      );
      _findController.clear();
    }
  }

  @override
  void dispose() {
    _findController.dispose();
    _svgZoomController.dispose();
    _vm.dispose();
    super.dispose();
  }

  Future<void> _promptRename() async {
    final item = _vm.state.item;
    final next = await showVaultRenameDialog(
      context: context,
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      title: 'Rename File',
      currentName: item.name,
    );
    if (next != null && next.trim().isNotEmpty) {
      await _vm.renameCurrent(next);
    }
  }

  Future<void> _confirmDelete() async {
    final item = _vm.state.item;
    final ok = await showVaultDeleteDialog(
      context: context,
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      title: 'Delete File?',
      message: '"${item.name}" will be permanently removed from this box.',
    );
    if (!ok || !mounted) return;
    await _vm.deleteCurrent();
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<bool> _handleLinkTap(String url) async {
    final trimmed = url.trim();
    if (trimmed.startsWith('#')) return true;
    final ok = await showBoxAlertConfirmation(
      context: context,
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      title: 'External Link',
      message:
          'This file is offline. Confirm you want to leave Tamalock to inspect:\n$trimmed',
      confirmLabel: 'Copy URL',
    );
    if (ok == true) {
      await Clipboard.setData(ClipboardData(text: trimmed));
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final topSafe = AppTheme.topChromeSafeInset(context);
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final isApple =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.iOS);
    final colors = GlassTheme.colorsOf(context);

    return VaultLockoutGuard(
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      child: CallbackShortcuts(
        bindings: {
          SingleActivator(
            LogicalKeyboardKey.keyF,
            meta: isApple,
            control: !isApple,
          ): () =>
              _vm.setFindVisible(true),
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (_vm.state.findVisible) {
              _findController.clear();
              _vm.setFindVisible(false);
            } else {
              Navigator.of(context).maybePop();
            }
          },
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            body: ListenableBuilder(
              listenable: _vm,
              builder: (ctx, _) {
                final s = _vm.state;
                final topBarOffset = topSafe + (s.findVisible ? 114.0 : 66.0);

                return BackdropGroup(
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
                            onExport: _vm.exportCurrent,
                            onBlockedExternalMedia:
                                widget.onBlockedExternalMedia,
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
                                _vm.setFindVisible(!s.findVisible);
                              },
                              onToggleRaw: _vm.toggleRaw,
                              onToggleWordWrap: _vm.toggleWordWrap,
                              onSetSvgBackdrop: _vm.setSvgBackdrop,
                              onExport: _vm.exportCurrent,
                              onRename: _promptRename,
                              onDelete: _confirmDelete,
                            ),
                            if (s.findVisible) ...[
                              const SizedBox(height: 8),
                              _FileFindBar(
                                controller: _findController,
                                matchCount: s.matchOffsets.length,
                                activeIndex: s.activeMatchIndex,
                                onChanged: _vm.updateFindQuery,
                                onPrevious: _vm.previousMatch,
                                onNext: _vm.nextMatch,
                                onClose: () {
                                  _findController.clear();
                                  _vm.setFindVisible(false);
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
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
    final canFind =
        state.mode != FileViewerMode.binaryFallback &&
        (state.mode != FileViewerMode.svg || state.showRaw);

    return GlassLayer(
      role: GlassSurfaceRole.chrome,
      blendAmount: 22.0,
      useBackdropGroup: true,
      child: Row(
        children: [
          GlassIconButton(
            semanticLabel: 'Back',
            icon: GlassIcon.chevronLeft(size: 18, color: fg),
            onPressed: onBack,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: GlassTitlePill(
                title: state.item.name,
                semanticLabel: '${state.item.name} info',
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
                        '${state.item.formattedSize} · ${state.item.extension.isEmpty ? 'FILE' : state.item.extension}',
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
                  state.showRaw ? 'Preview' : 'Raw',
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
              semanticLabel: 'Find in File',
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
                label: 'Export',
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
              semanticLabel: 'File Options',
              icon: GlassIcon.ellipsis(size: 17, color: fg),
              onPressed: toggle,
            ),
            items: [
              if (state.mode == FileViewerMode.svg && !state.showRaw) ...[
                const GlassMenuSectionHeader(title: 'Backdrop'),
                for (final bg in SvgBackdropStyle.values)
                  GlassMenuItem(
                    title: bg.label,
                    isSelected: state.svgBackdrop == bg,
                    onTap: () => onSetSvgBackdrop(bg),
                  ),
              ],
              if (state.mode == FileViewerMode.plainText ||
                  state.mode == FileViewerMode.json ||
                  state.showRaw)
                GlassMenuItem(
                  title: state.wordWrap ? 'Disable Word Wrap' : 'Word Wrap',
                  onTap: onToggleWordWrap,
                ),
              GlassMenuItem(
                title: 'Rename…',
                icon: Icon(kVaultRenameIcon, size: 16, color: fg),
                onTap: onRename,
              ),
              GlassMenuItem(
                title: 'Delete',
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
        : (matchCount == 0 ? '0' : '${activeIndex + 1} / $matchCount');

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
                  hintText: 'Find in file…',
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
              semanticLabel: 'Previous Match',
              icon: Icon(
                Icons.keyboard_arrow_up_rounded,
                size: 18,
                color: colors.labelPrimary,
              ),
              onPressed: matchCount > 0 ? onPrevious : null,
            ),
            GlassIconButton(
              size: 30,
              semanticLabel: 'Next Match',
              icon: Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: colors.labelPrimary,
              ),
              onPressed: matchCount > 0 ? onNext : null,
            ),
            GlassIconButton(
              size: 30,
              semanticLabel: 'Close Find',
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
        final svgBytes = state.sanitizedSvgBytes ?? Uint8List(0);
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
                  ? '${state.item.formattedSize} exceeds the 16 MiB in-RAM preview limit.'
                  : '${state.item.formattedSize} · ${state.item.mimeType}',
              action: GlassButton(
                label: 'Export…',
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

  // `element` is `dom.Element` from transitive `package:html` via `flutter_widget_from_html_core`.
  Widget? _buildInlineSvgWidget(dynamic element) {
    // ignore: avoid_dynamic_calls
    if (element.localName?.toLowerCase() != 'svg') return null;
    // ignore: avoid_dynamic_calls
    final sanitized = sanitizeOfflineSvg(element.outerHtml as String);
    final cached = _inlineSvgCache.putIfAbsent(
      sanitized,
      () => Uint8List.fromList(utf8.encode(sanitized)),
    );
    return SvgPicture.memory(cached, fit: BoxFit.contain);
  }
}
