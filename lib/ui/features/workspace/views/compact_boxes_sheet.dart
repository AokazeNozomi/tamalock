import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';

/// Reusable Boxes switcher content (boxes list + live search + upward-morphing
/// `newKey` menu) hosted inside [GlassPopover] (morphed directly from the bottom
/// box selector pill).
class CompactBoxesPopoverContent extends StatefulWidget {
  const CompactBoxesPopoverContent({
    super.key,
    required this.boxes,
    required this.selectedBoxId,
    required this.unlockedCount,
    required this.onSelectBox,
    required this.onOpenBoxSettings,
    required this.onCreateBox,
    required this.onOpenExisting,
    required this.onLockAll,
  });

  final List<BoxSummary> boxes;
  final String? selectedBoxId;
  final int unlockedCount;
  final ValueChanged<BoxSummary> onSelectBox;
  final ValueChanged<BoxSummary> onOpenBoxSettings;
  final VoidCallback onCreateBox;
  final VoidCallback onOpenExisting;
  final VoidCallback onLockAll;

  @override
  State<CompactBoxesPopoverContent> createState() =>
      _CompactBoxesPopoverContentState();
}

class _CompactBoxesPopoverContentState
    extends State<CompactBoxesPopoverContent> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);
    final labelSecondary = isDark
        ? AppTheme.labelSecondary
        : const Color(0xFF6E6E73);
    final selectedFill = isDark
        ? const Color(0x28FFFFFF)
        : const Color(0x16000000);
    final trackFill = isDark
        ? const Color(0x12FFFFFF)
        : const Color(0x0A000000);

    final filtered = _query.trim().isEmpty
        ? widget.boxes
        : widget.boxes
              .where(
                (b) => b.name.toLowerCase().contains(
                  _query.trim().toLowerCase(),
                ),
              )
              .toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Boxes',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
            color: labelPrimary,
          ),
        ),
        const SizedBox(height: 14),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 280),
          child: ListView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: filtered.length,
            itemBuilder: (ctx, idx) {
              final box = filtered[idx];
              final selected = box.id == widget.selectedBoxId;
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Semantics(
                  button: true,
                  selected: selected,
                  label: box.name,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => widget.onSelectBox(box),
                    onLongPress: () => widget.onOpenBoxSettings(box),
                    child: Container(
                      height: 48,
                      padding: const EdgeInsets.only(left: 16, right: 10),
                      decoration: BoxDecoration(
                        color: selected ? selectedFill : trackFill,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Row(
                        children: [
                          box.isUnlocked
                              ? GlassIcon.lockOpen(
                                  size: 17,
                                  color: labelPrimary,
                                )
                              : GlassIcon.lockClosed(
                                  size: 17,
                                  color: labelSecondary,
                                ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              box.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: selected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: labelPrimary,
                              ),
                            ),
                          ),
                          if (box.isUnlocked && box.itemCount != null)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Text(
                                '${box.itemCount}',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: labelSecondary,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          Semantics(
                            button: true,
                            label: '${box.name} settings',
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => widget.onOpenBoxSettings(box),
                              child: SizedBox(
                                width: 30,
                                height: 30,
                                child: Center(
                                  child: GlassIcon.ellipsis(
                                    size: 15,
                                    color: labelSecondary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: GlassTextField(
                controller: _searchCtrl,
                placeholder: 'Search Boxes',
                height: 44,
                shape: const LiquidRoundedSuperellipse(borderRadius: 22),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                prefixIcon: GlassIcon.search(size: 16, color: labelSecondary),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            const SizedBox(width: 10),
            GlassMenu(
              menuWidth: 214,
              menuBorderRadius: 26,
              quality: GlassQuality.premium,
              useRootOverlay: true,
              triggerBuilder: (_, toggle) => GlassIconButton(
                size: 44,
                semanticLabel: 'Box actions',
                surfaceStyle: GlassSurfaceStyle.solid,
                icon: GlassIcon.newKey(size: 18, color: labelPrimary),
                onPressed: toggle,
              ),
              items: [
                GlassMenuItem(
                  title: 'New Box',
                  icon: GlassIcon.newKey(size: 17, color: labelPrimary),
                  onTap: widget.onCreateBox,
                ),
                GlassMenuItem(
                  title: 'Open Existing…',
                  icon: GlassIcon.folder(size: 16, color: labelPrimary),
                  onTap: widget.onOpenExisting,
                ),
                if (widget.unlockedCount > 0)
                  GlassMenuItem(
                    title: 'Lock All (${widget.unlockedCount})',
                    icon: GlassIcon.solidLock(size: 15, color: labelPrimary),
                    onTap: widget.onLockAll,
                  ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
