import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Action presented when tapping and holding a single manga page.
@immutable
class PageContextAction {
  const PageContextAction({
    required this.label,
    required this.onSelected,
    this.icon,
    this.destructive = false,
  });

  final String label;
  final VoidCallback onSelected;
  final Widget? icon;
  final bool destructive;
}

/// Optional native context-menu plug-in builder.
typedef PageContextMenuBuilder =
    Widget Function(
      BuildContext context,
      int pageIndex,
      List<PageContextAction> actions,
      Widget child,
    );

/// Wraps a single manga page so tapping and holding lifts ONLY that page —
/// never the whole double spread — and surfaces page actions via
/// `showGlassConfirmationDialog` (or native `UIContextMenuInteraction`).
class MangaPageContextMenuHost extends StatelessWidget {
  const MangaPageContextMenuHost({
    super.key,
    required this.pageIndex,
    required this.isDoublePageMode,
    required this.isBookmarked,
    required this.isWideSpread,
    required this.child,
    this.onToggleBookmark,
    this.onToggleWideSpread,
    this.onExportPage,
    this.extraActions = const [],
    this.nativeBuilder,
  });

  final int pageIndex;
  final bool isDoublePageMode;
  final bool isBookmarked;
  final bool isWideSpread;
  final Widget child;
  final VoidCallback? onToggleBookmark;
  final VoidCallback? onToggleWideSpread;
  final VoidCallback? onExportPage;
  final List<PageContextAction> extraActions;
  final PageContextMenuBuilder? nativeBuilder;

  List<PageContextAction> _buildActions(Color fg) {
    return [
      if (onToggleBookmark != null)
        PageContextAction(
          label: isBookmarked ? 'Remove Bookmark' : 'Bookmark Page',
          icon: GlassIcon.bookmark(size: 16, filled: isBookmarked, color: fg),
          onSelected: onToggleBookmark!,
        ),
      if (isDoublePageMode && onToggleWideSpread != null)
        PageContextAction(
          label: isWideSpread ? 'Unset Wide Spread' : 'Set as Wide Spread',
          icon: GlassIcon.doublePage(size: 16, color: fg),
          onSelected: onToggleWideSpread!,
        ),
      if (onExportPage != null)
        PageContextAction(
          label: 'Export Page',
          icon: GlassIcon.share(size: 16, color: fg),
          onSelected: onExportPage!,
        ),
      ...extraActions,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF1C1C1E);
    final actions = _buildActions(fg);
    if (actions.isEmpty) return child;

    if (nativeBuilder != null) {
      return nativeBuilder!(context, pageIndex, actions, child);
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: () => showGlassConfirmationDialog(
        context: context,
        title: 'Page ${pageIndex + 1}',
        actions: [
          for (final a in actions)
            GlassConfirmationDialogAction(
              label: a.label,
              icon: a.icon,
              isDestructive: a.destructive,
              onPressed: a.onSelected,
            ),
        ],
      ),
      child: child,
    );
  }
}
