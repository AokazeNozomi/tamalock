import 'dart:convert';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/vault_repository.dart';
import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import '../../../core/vault_lockout_guard.dart';
import '../view_models/file_viewer_view_model.dart';

/// Strictly offline HTML `WidgetFactory` blocking all remote (`http`/`https`),
/// `file:`, and `asset:` image/CSS/media fetches synchronously with zero
/// network requests while allowing inline `data:image/...` and `data:image/svg+xml`.
class OfflineVaultHtmlWidgetFactory extends WidgetFactory {
  OfflineVaultHtmlWidgetFactory({this.onBlockedExternalMedia});

  final ValueChanged<String>? onBlockedExternalMedia;

  @override
  ImageProvider? imageProviderFromNetwork(String url) {
    onBlockedExternalMedia?.call(url);
    return null;
  }

  @override
  ImageProvider? imageProviderFromFileUri(String url) {
    onBlockedExternalMedia?.call(url);
    return null;
  }

  @override
  ImageProvider? imageProviderFromAsset(String url) {
    onBlockedExternalMedia?.call(url);
    return null;
  }

  @override
  Widget? buildImageWidget(BuildTree tree, ImageSource src) {
    final lower = src.url.trim().toLowerCase();
    if (lower.startsWith('data:image/svg+xml')) {
      final rawBytes = bytesFromDataUri(src.url);
      if (rawBytes != null && rawBytes.isNotEmpty) {
        final sanitized = sanitizeOfflineSvg(
          utf8.decode(rawBytes, allowMalformed: true),
        );
        return SvgPicture.memory(
          Uint8List.fromList(utf8.encode(sanitized)),
          fit: BoxFit.contain,
        );
      }
      return _BlockedMediaBadge(label: 'Invalid inline SVG');
    }
    if (lower.startsWith('data:image/')) {
      return super.buildImageWidget(tree, src);
    }

    onBlockedExternalMedia?.call(src.url);
    return const _BlockedMediaBadge(label: 'External media blocked');
  }
}

/// Strips active tags (`<script>`, `<iframe>`, `<object>`, `<embed>`, `<link>`,
/// `<meta>`, `<video>`, `<audio>`) and remote CSS `@import` / `url(...)` rules
/// so decrypted vault documents render strictly offline.
String sanitizeOfflineHtml(String rawHtml) {
  var html = rawHtml;
  const blockedTags = [
    'script',
    'iframe',
    'object',
    'embed',
    'video',
    'audio',
    'noscript',
  ];
  for (final tag in blockedTags) {
    html = html.replaceAll(
      RegExp(
        '<$tag\\b[^>]*>[\\s\\S]*?<\\/$tag\\s*>',
        caseSensitive: false,
      ),
      '',
    );
    html = html.replaceAll(
      RegExp('<$tag\\b[^>]*\\/?>', caseSensitive: false),
      '',
    );
  }
  html = html.replaceAll(
    RegExp('<(?:link|meta|base)\\b[^>]*\\/?>', caseSensitive: false),
    '',
  );
  html = html.replaceAll(
    RegExp('@import\\b[^;]*;?', caseSensitive: false),
    '',
  );
  html = html.replaceAll(
    RegExp(
      'url\\(\\s*["\']?\\s*(?:https?:|//|file:|ftp:)[^)]*\\)',
      caseSensitive: false,
    ),
    'none',
  );
  return html;
}

/// Strips `<script>`, foreignObject, and external `href` / `xlink:href` /
/// CSS `url(...)` references from SVG markup before rendering in memory.
String sanitizeOfflineSvg(String rawSvg) {
  var svg = rawSvg;
  svg = svg.replaceAll(
    RegExp('<script\\b[^>]*>[\\s\\S]*?<\\/script\\s*>', caseSensitive: false),
    '',
  );
  svg = svg.replaceAll(
    RegExp(
      '<foreignObject\\b[^>]*>[\\s\\S]*?<\\/foreignObject\\s*>',
      caseSensitive: false,
    ),
    '',
  );
  svg = svg.replaceAll(
    RegExp(
      '(?:xlink:)?href\\s*=\\s*["\']\\s*(?:https?:|//|file:|ftp:)[^"\']*["\']',
      caseSensitive: false,
    ),
    '',
  );
  svg = svg.replaceAll(
    RegExp(
      'url\\(\\s*["\']?\\s*(?:https?:|//|file:|ftp:)[^)]*\\)',
      caseSensitive: false,
    ),
    'none',
  );
  return svg;
}

class _BlockedMediaBadge extends StatelessWidget {
  const _BlockedMediaBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colors.trackFill,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.wifi_off_rounded,
            size: 13,
            color: colors.labelSecondary,
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: colors.labelSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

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
    final next = await showGlassTextPromptDialog(
      context: context,
      title: 'Rename File',
      placeholder: item.name,
      initialValue: item.name,
      confirmLabel: 'Rename',
    );
    if (next != null && next.trim().isNotEmpty) {
      await _vm.renameCurrent(next);
    }
  }

  Future<void> _confirmDelete() async {
    final item = _vm.state.item;
    final ok = await showGlassAlertConfirmation(
      context: context,
      title: 'Delete File?',
      message: '"${item.name}" will be permanently removed from this box.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    await _vm.deleteCurrent();
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<bool> _handleLinkTap(String url) async {
    final trimmed = url.trim();
    if (trimmed.startsWith('#')) return true;
    final ok = await showGlassAlertConfirmation(
      context: context,
      title: 'External Link',
      message: 'This file is offline. Confirm you want to leave Tamalock to inspect:\n$trimmed',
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
          ): () => _vm.setFindVisible(true),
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
                icon: Icon(
                  Icons.drive_file_rename_outline_rounded,
                  size: 16,
                  color: fg,
                ),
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

class _FileViewerBody extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final mode = state.showRaw ? FileViewerMode.plainText : state.mode;

    switch (mode) {
      case FileViewerMode.markdown:
        final html = sanitizeOfflineHtml(
          md.markdownToHtml(
            state.textContent ?? '',
            extensionSet: md.ExtensionSet.gitHubWeb,
          ),
        );
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, topPadding, 20, bottomPadding),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 780),
              child: HtmlWidget(
                html,
                factoryBuilder: () => OfflineVaultHtmlWidgetFactory(
                  onBlockedExternalMedia: onBlockedExternalMedia,
                ),
                customWidgetBuilder: _buildInlineSvgWidget,
                onTapUrl: onTapUrl,
                textStyle: TextStyle(
                  fontSize: 15.5,
                  height: 1.55,
                  color: colors.labelPrimary,
                ),
              ),
            ),
          ),
        );

      case FileViewerMode.html:
        final html = sanitizeOfflineHtml(state.textContent ?? '');
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, topPadding, 20, bottomPadding),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 840),
              child: HtmlWidget(
                html,
                factoryBuilder: () => OfflineVaultHtmlWidgetFactory(
                  onBlockedExternalMedia: onBlockedExternalMedia,
                ),
                customWidgetBuilder: _buildInlineSvgWidget,
                onTapUrl: onTapUrl,
                textStyle: TextStyle(
                  fontSize: 15,
                  height: 1.5,
                  color: colors.labelPrimary,
                ),
              ),
            ),
          ),
        );

      case FileViewerMode.svg:
        final rawText =
            state.textContent ??
            (state.rawBytes != null
                ? utf8.decode(state.rawBytes!, allowMalformed: true)
                : '');
        final sanitized = sanitizeOfflineSvg(rawText);
        final svgBytes = Uint8List.fromList(utf8.encode(sanitized));
        return Padding(
          padding: EdgeInsets.fromLTRB(16, topPadding, 16, bottomPadding),
          child: _SvgCanvas(
            backdrop: state.svgBackdrop,
            zoomController: svgZoomController,
            svgBytes: svgBytes,
          ),
        );

      case FileViewerMode.csv:
        if (state.csvRows.isEmpty) {
          return _CodeTextView(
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
        return _CsvTableView(
          rows: state.csvRows,
          topPadding: topPadding,
          bottomPadding: bottomPadding,
        );

      case FileViewerMode.json:
      case FileViewerMode.plainText:
        return _CodeTextView(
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
              emblem: GlassIcon.document(size: 36, color: colors.labelSecondary),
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

  Widget? _buildInlineSvgWidget(dynamic element) {
    if (element.localName?.toLowerCase() != 'svg') return null;
    final sanitized = sanitizeOfflineSvg(element.outerHtml as String);
    return SvgPicture.memory(
      Uint8List.fromList(utf8.encode(sanitized)),
      fit: BoxFit.contain,
    );
  }
}

class _SvgCanvas extends StatelessWidget {
  const _SvgCanvas({
    required this.backdrop,
    required this.zoomController,
    required this.svgBytes,
  });

  final SvgBackdropStyle backdrop;
  final ZoomableMediaViewportController zoomController;
  final Uint8List svgBytes;

  @override
  Widget build(BuildContext context) {
    final bg = switch (backdrop) {
      SvgBackdropStyle.dark => const Color(0xFF101218),
      SvgBackdropStyle.light => const Color(0xFFF6F7F9),
      SvgBackdropStyle.checkerboard => const Color(0xFFE5E7EC),
    };
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(18),
      child: DecoratedBox(
        decoration: BoxDecoration(color: bg),
        child: CustomPaint(
          painter: backdrop == SvgBackdropStyle.checkerboard
              ? const _CheckerboardPainter()
              : null,
          child: ZoomableMediaViewport(
            controller: zoomController,
            minScale: 0.5,
            maxScale: 8.0,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: SvgPicture.memory(svgBytes, fit: BoxFit.contain),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CheckerboardPainter extends CustomPainter {
  const _CheckerboardPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const cell = 14.0;
    final paint = Paint()..color = const Color(0x14000000);
    for (var y = 0.0; y < size.height; y += cell) {
      final row = (y / cell).floor();
      for (var x = (row.isEven ? 0.0 : cell); x < size.width; x += cell * 2) {
        canvas.drawRect(Rect.fromLTWH(x, y, cell, cell), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _CsvTableView extends StatelessWidget {
  const _CsvTableView({
    required this.rows,
    required this.topPadding,
    required this.bottomPadding,
  });

  final List<List<String>> rows;
  final double topPadding;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final header = rows.first;
    final bodyRows = rows.skip(1).toList(growable: false);
    final colCount = header.length;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, topPadding, 16, bottomPadding),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingTextStyle: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: colors.labelPrimary,
          ),
          dataTextStyle: TextStyle(
            fontSize: 13,
            color: colors.labelPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          columns: [for (final h in header) DataColumn(label: Text(h))],
          rows: [
            for (final r in bodyRows)
              DataRow(
                cells: [
                  for (var c = 0; c < colCount; c++)
                    DataCell(Text(c < r.length ? r[c] : '')),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _CodeTextView extends StatelessWidget {
  const _CodeTextView({
    required this.text,
    required this.wordWrap,
    required this.query,
    required this.activeMatchOffset,
    required this.topPadding,
    required this.bottomPadding,
  });

  final String text;
  final bool wordWrap;
  final String query;
  final int? activeMatchOffset;
  final double topPadding;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final baseStyle = TextStyle(
      fontFamily: 'monospace',
      fontSize: 13.5,
      height: 1.5,
      color: colors.labelPrimary,
    );

    final trimmed = query.trim();
    final content = trimmed.isEmpty
        ? SelectableText(text, style: baseStyle)
        : SelectableText.rich(
            _buildHighlightedSpan(
              text: text,
              query: trimmed,
              activeOffset: activeMatchOffset,
              baseStyle: baseStyle,
            ),
          );

    final padded = Padding(
      padding: EdgeInsets.fromLTRB(18, topPadding, 18, bottomPadding),
      child: content,
    );

    return SingleChildScrollView(
      child: wordWrap
          ? padded
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: padded,
            ),
    );
  }

  TextSpan _buildHighlightedSpan({
    required String text,
    required String query,
    required int? activeOffset,
    required TextStyle baseStyle,
  }) {
    final lowerText = text.toLowerCase();
    final lowerQuery = query.toLowerCase();
    final spans = <InlineSpan>[];
    var cursor = 0;
    var hits = 0;
    while (cursor < text.length && hits < 500) {
      final hit = lowerText.indexOf(lowerQuery, cursor);
      if (hit < 0) {
        spans.add(TextSpan(text: text.substring(cursor)));
        break;
      }
      if (hit > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, hit)));
      }
      final isActive = hit == activeOffset;
      spans.add(
        TextSpan(
          text: text.substring(hit, hit + query.length),
          style: baseStyle.copyWith(
            backgroundColor: isActive
                ? AppTheme.accentBlue.withValues(alpha: 0.45)
                : AppTheme.accentBlue.withValues(alpha: 0.2),
            fontWeight: isActive ? FontWeight.w700 : null,
          ),
        ),
      );
      cursor = hit + query.length;
      hits++;
    }
    if (cursor >= text.length && spans.isEmpty) {
      spans.add(TextSpan(text: text));
    }
    return TextSpan(style: baseStyle, children: spans);
  }
}
