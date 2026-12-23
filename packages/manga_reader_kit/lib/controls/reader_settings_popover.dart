import 'package:material_ui/material_ui.dart';

import '../layout/spread_layout_engine.dart';
import '../src/reader_settings/reader_settings_chrome.dart';
import '../src/reader_settings/reader_settings_tabs.dart';
import 'reader_settings_controller.dart';

/// Single-Crystal Apple iOS 26 / iPadOS 26 Liquid Glass Reader Settings popover
/// body hosted inside `GlassPopover` (`popoverWidth: 316`, `popoverBorderRadius: 34`).
class ReaderSettingsPopoverContent extends StatefulWidget {
  const ReaderSettingsPopoverContent({
    super.key,
    required this.direction,
    required this.layoutMode,
    required this.pillarbox,
    required this.separateCover,
    required this.splitWidePages,
    required this.backdrop,
    required this.pageFilter,
    required this.cropBorders,
    required this.pageTurn,
    required this.tapZonePreset,
    required this.invertTapZones,
    required this.alwaysShowPageNumber,
    required this.onDirectionChanged,
    required this.onLayoutModeChanged,
    required this.onPillarboxChanged,
    required this.onSeparateCoverChanged,
    required this.onSplitWidePagesChanged,
    required this.onBackdropChanged,
    required this.onPageFilterChanged,
    required this.onCropBordersChanged,
    required this.onPageTurnChanged,
    required this.onTapZonePresetChanged,
    required this.onInvertTapZonesChanged,
    required this.onAlwaysShowPageNumberChanged,
    this.initialTabIndex = 0,
    this.onTabChanged,
  });

  final ReadingDirection direction;
  final PageLayoutMode layoutMode;
  final ReaderPillarbox pillarbox;
  final bool separateCover;
  final bool splitWidePages;
  final ReaderBackdrop backdrop;
  final ReaderPageFilter pageFilter;
  final bool cropBorders;
  final ReaderPageTurn pageTurn;
  final ReaderTapZonePreset tapZonePreset;
  final bool invertTapZones;
  final bool alwaysShowPageNumber;

  final ValueChanged<ReadingDirection> onDirectionChanged;
  final ValueChanged<PageLayoutMode> onLayoutModeChanged;
  final ValueChanged<ReaderPillarbox> onPillarboxChanged;
  final ValueChanged<bool> onSeparateCoverChanged;
  final ValueChanged<bool> onSplitWidePagesChanged;
  final ValueChanged<ReaderBackdrop> onBackdropChanged;
  final ValueChanged<ReaderPageFilter> onPageFilterChanged;
  final ValueChanged<bool> onCropBordersChanged;
  final ValueChanged<ReaderPageTurn> onPageTurnChanged;
  final ValueChanged<ReaderTapZonePreset> onTapZonePresetChanged;
  final ValueChanged<bool> onInvertTapZonesChanged;
  final ValueChanged<bool> onAlwaysShowPageNumberChanged;

  final int initialTabIndex;
  final ValueChanged<int>? onTabChanged;

  /// Zero-boilerplate controlled wrapper bound directly to a
  /// [ReaderSettingsController].
  static Widget controlled({
    Key? key,
    required ReaderSettingsController controller,
    int initialTabIndex = 0,
    ValueChanged<int>? onTabChanged,
  }) {
    return ValueListenableBuilder<ReaderSettings>(
      key: key,
      valueListenable: controller,
      builder: (_, s, _) => ReaderSettingsPopoverContent(
        direction: s.direction,
        layoutMode: s.layoutMode,
        pillarbox: s.pillarbox,
        separateCover: s.separateCover,
        splitWidePages: s.splitWidePages,
        backdrop: s.backdrop,
        pageFilter: s.pageFilter,
        cropBorders: s.cropBorders,
        pageTurn: s.pageTurn,
        tapZonePreset: s.tapZonePreset,
        invertTapZones: s.invertTapZones,
        alwaysShowPageNumber: s.alwaysShowPageNumber,
        onDirectionChanged: controller.setDirection,
        onLayoutModeChanged: controller.setLayoutMode,
        onPillarboxChanged: controller.setPillarbox,
        onSeparateCoverChanged: controller.setSeparateCover,
        onSplitWidePagesChanged: controller.setSplitWidePages,
        onBackdropChanged: controller.setBackdrop,
        onPageFilterChanged: controller.setPageFilter,
        onCropBordersChanged: controller.setCropBorders,
        onPageTurnChanged: controller.setPageTurn,
        onTapZonePresetChanged: controller.setTapZonePreset,
        onInvertTapZonesChanged: controller.setInvertTapZones,
        onAlwaysShowPageNumberChanged: controller.setAlwaysShowPageNumber,
        initialTabIndex: initialTabIndex,
        onTabChanged: onTabChanged,
      ),
    );
  }

  @override
  State<ReaderSettingsPopoverContent> createState() =>
      _ReaderSettingsPopoverContentState();
}

class _ReaderSettingsPopoverContentState
    extends State<ReaderSettingsPopoverContent> {
  late int _tabIndex;

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTabIndex.clamp(0, 2);
  }

  void _selectTab(int idx) {
    if (idx == _tabIndex) return;
    setState(() => _tabIndex = idx);
    widget.onTabChanged?.call(idx);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReaderSettingsTabHeader(
            selectedIndex: _tabIndex,
            onSelected: _selectTab,
          ),
          const SizedBox(height: 16),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: switch (_tabIndex) {
              0 => ReaderReadingTab(
                direction: widget.direction,
                layoutMode: widget.layoutMode,
                pillarbox: widget.pillarbox,
                separateCover: widget.separateCover,
                splitWidePages: widget.splitWidePages,
                onDirectionChanged: widget.onDirectionChanged,
                onLayoutModeChanged: widget.onLayoutModeChanged,
                onPillarboxChanged: widget.onPillarboxChanged,
                onSeparateCoverChanged: widget.onSeparateCoverChanged,
                onSplitWidePagesChanged: widget.onSplitWidePagesChanged,
              ),
              1 => ReaderDisplayTab(
                backdrop: widget.backdrop,
                pageFilter: widget.pageFilter,
                cropBorders: widget.cropBorders,
                onBackdropChanged: widget.onBackdropChanged,
                onPageFilterChanged: widget.onPageFilterChanged,
                onCropBordersChanged: widget.onCropBordersChanged,
              ),
              _ => ReaderControlsTab(
                direction: widget.direction,
                pageTurn: widget.pageTurn,
                tapZonePreset: widget.tapZonePreset,
                invertTapZones: widget.invertTapZones,
                alwaysShowPageNumber: widget.alwaysShowPageNumber,
                onPageTurnChanged: widget.onPageTurnChanged,
                onTapZonePresetChanged: widget.onTapZonePresetChanged,
                onInvertTapZonesChanged: widget.onInvertTapZonesChanged,
                onAlwaysShowPageNumberChanged:
                    widget.onAlwaysShowPageNumberChanged,
              ),
            },
          ),
        ],
      ),
    );
  }
}
