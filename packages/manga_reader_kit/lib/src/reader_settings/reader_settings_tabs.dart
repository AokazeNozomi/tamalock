import 'package:material_ui/material_ui.dart';

import '../../layout/spread_layout_engine.dart';
import 'reader_settings_chrome.dart';
import 'reader_settings_painters.dart';

/// Reading tab of [ReaderSettingsPopoverContent]: Direction, Page Layout,
/// Pillarbox, Separate Cover, and Split Wide Pages.
class ReaderReadingTab extends StatelessWidget {
  const ReaderReadingTab({
    super.key,
    required this.direction,
    required this.layoutMode,
    required this.pillarbox,
    required this.separateCover,
    required this.splitWidePages,
    required this.onDirectionChanged,
    required this.onLayoutModeChanged,
    required this.onPillarboxChanged,
    required this.onSeparateCoverChanged,
    required this.onSplitWidePagesChanged,
  });

  final ReadingDirection direction;
  final PageLayoutMode layoutMode;
  final ReaderPillarbox pillarbox;
  final bool separateCover;
  final bool splitWidePages;
  final ValueChanged<ReadingDirection> onDirectionChanged;
  final ValueChanged<PageLayoutMode> onLayoutModeChanged;
  final ValueChanged<ReaderPillarbox> onPillarboxChanged;
  final ValueChanged<bool> onSeparateCoverChanged;
  final ValueChanged<bool> onSplitWidePagesChanged;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fgActive = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF1C1C1E);
    final fgIdle = isDark ? const Color(0xFF9898A0) : const Color(0xFF6E6E73);
    final isScroll = direction == ReadingDirection.vertical;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ReaderSettingsQuietLabel('Direction'),
        const SizedBox(height: 7),
        ReaderCapsuleSelector(
          height: 38,
          radius: 19,
          count: 3,
          selectedIndex: direction.index,
          accessibilityLabels: const [
            'Right to Left',
            'Left to Right',
            'Vertical Scroll',
          ],
          onSelected: (i) => onDirectionChanged(ReadingDirection.values[i]),
          itemBuilder: (i, selected) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 18,
                height: 14,
                child: CustomPaint(
                  painter: SfDirectionIconPainter(
                    mode: i,
                    color: selected ? fgActive : fgIdle,
                  ),
                ),
              ),
              const SizedBox(width: 5.5),
              Flexible(
                child: Text(
                  const ['RTL', 'LTR', 'Scroll'][i],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    letterSpacing: -0.15,
                    color: selected ? fgActive : fgIdle,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        ReaderSettingsQuietRow(
          label: 'Page Layout',
          enabled: !isScroll,
          trailing: SizedBox(
            width: 156,
            child: ReaderCapsuleSelector(
              height: 36,
              radius: 18,
              count: 3,
              selectedIndex: layoutMode.index,
              accessibilityLabels: const [
                'Auto Page Layout',
                'Double Page',
                'Single Page',
              ],
              onSelected: (i) => onLayoutModeChanged(PageLayoutMode.values[i]),
              itemBuilder: (i, selected) {
                if (i == 0) {
                  return Text(
                    'Auto',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      letterSpacing: -0.15,
                      color: selected ? fgActive : fgIdle,
                    ),
                  );
                }
                return SizedBox(
                  width: i == 1 ? 20 : 14,
                  height: 15,
                  child: CustomPaint(
                    painter: SfPageLayoutIconPainter(
                      isDouble: i == 1,
                      color: selected ? fgActive : fgIdle,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 10),
        ReaderSettingsQuietRow(
          label: 'Pillarbox',
          enabled: isScroll,
          trailing: SizedBox(
            width: 178,
            child: ReaderCapsuleSelector(
              height: 36,
              radius: 18,
              count: 3,
              selectedIndex: pillarbox.index,
              accessibilityLabels: const [
                'Pillarbox Off',
                'Pillarbox 15%',
                'Pillarbox 30%',
              ],
              onSelected: (i) => onPillarboxChanged(ReaderPillarbox.values[i]),
              itemBuilder: (i, selected) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 12,
                    height: 11,
                    child: CustomPaint(
                      painter: PillarboxVisualAidPainter(
                        level: i,
                        color: selected ? fgActive : fgIdle,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      ReaderPillarbox.values[i].label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: selected ? fgActive : fgIdle,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        ReaderSettingsSwitchRow(
          label: 'Separate Cover',
          value: separateCover,
          enabled: !isScroll,
          onChanged: onSeparateCoverChanged,
        ),
        ReaderSettingsSwitchRow(
          label: 'Split Wide Pages',
          value: splitWidePages,
          onChanged: onSplitWidePagesChanged,
        ),
      ],
    );
  }
}

/// Display tab of [ReaderSettingsPopoverContent]: Backdrop, Page Filter, and
/// Crop Borders.
class ReaderDisplayTab extends StatelessWidget {
  const ReaderDisplayTab({
    super.key,
    required this.backdrop,
    required this.pageFilter,
    required this.cropBorders,
    required this.onBackdropChanged,
    required this.onPageFilterChanged,
    required this.onCropBordersChanged,
  });

  final ReaderBackdrop backdrop;
  final ReaderPageFilter pageFilter;
  final bool cropBorders;
  final ValueChanged<ReaderBackdrop> onBackdropChanged;
  final ValueChanged<ReaderPageFilter> onPageFilterChanged;
  final ValueChanged<bool> onCropBordersChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ReaderSettingsQuietLabel('Backdrop'),
        const SizedBox(height: 7),
        ReaderBackdropSwatchBar(
          selected: backdrop,
          onSelected: onBackdropChanged,
        ),
        const SizedBox(height: 14),
        ReaderSettingsQuietLabel(
          'Page Filter',
          trailingValue: pageFilter.label,
        ),
        const SizedBox(height: 7),
        ReaderFilterSwatchBar(
          selected: pageFilter,
          onSelected: onPageFilterChanged,
        ),
        const SizedBox(height: 12),
        ReaderSettingsSwitchRow(
          label: 'Crop Borders',
          value: cropBorders,
          onChanged: onCropBordersChanged,
        ),
      ],
    );
  }
}

/// Controls tab of [ReaderSettingsPopoverContent]: Page Turn, Tap Zones,
/// Invert Tap Zones, and Always Show Page #.
class ReaderControlsTab extends StatelessWidget {
  const ReaderControlsTab({
    super.key,
    required this.direction,
    required this.pageTurn,
    required this.tapZonePreset,
    required this.invertTapZones,
    required this.alwaysShowPageNumber,
    required this.onPageTurnChanged,
    required this.onTapZonePresetChanged,
    required this.onInvertTapZonesChanged,
    required this.onAlwaysShowPageNumberChanged,
  });

  final ReadingDirection direction;
  final ReaderPageTurn pageTurn;
  final ReaderTapZonePreset tapZonePreset;
  final bool invertTapZones;
  final bool alwaysShowPageNumber;
  final ValueChanged<ReaderPageTurn> onPageTurnChanged;
  final ValueChanged<ReaderTapZonePreset> onTapZonePresetChanged;
  final ValueChanged<bool> onInvertTapZonesChanged;
  final ValueChanged<bool> onAlwaysShowPageNumberChanged;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fgActive = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF1C1C1E);
    final fgIdle = isDark ? const Color(0xFF9898A0) : const Color(0xFF6E6E73);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ReaderSettingsQuietLabel('Page Turn'),
        const SizedBox(height: 7),
        ReaderCapsuleSelector(
          height: 38,
          radius: 19,
          count: 3,
          selectedIndex: pageTurn.index,
          accessibilityLabels: const ['Slide', 'Fade', 'Instant'],
          onSelected: (i) => onPageTurnChanged(ReaderPageTurn.values[i]),
          itemBuilder: (i, selected) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 16,
                height: 15,
                child: CustomPaint(
                  painter: SfPageTurnIconPainter(
                    mode: i,
                    color: selected ? fgActive : fgIdle,
                  ),
                ),
              ),
              const SizedBox(width: 5.5),
              Flexible(
                child: Text(
                  ReaderPageTurn.values[i].label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    letterSpacing: -0.15,
                    color: selected ? fgActive : fgIdle,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const ReaderSettingsQuietLabel('Tap Zones'),
        const SizedBox(height: 7),
        ReaderCapsuleSelector(
          height: 50,
          radius: 22,
          count: 4,
          selectedIndex: tapZonePreset.index,
          accessibilityLabels: const [
            'Default tap zones',
            'L-Shaped tap zones',
            'Edge tap zones',
            'Tap zones off',
          ],
          onSelected: (i) =>
              onTapZonePresetChanged(ReaderTapZonePreset.values[i]),
          itemBuilder: (i, selected) => SizedBox(
            width: 38,
            height: 30,
            child: CustomPaint(
              painter: TapZoneSchematicPainter(
                preset: i,
                selected: selected,
                mirrored: (direction == ReadingDirection.ltr) ^ invertTapZones,
                isDark: Theme.of(context).brightness == Brightness.dark,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        ReaderSettingsSwitchRow(
          label: 'Invert Tap Zones',
          value: invertTapZones,
          onChanged: onInvertTapZonesChanged,
        ),
        ReaderSettingsSwitchRow(
          label: 'Always Show Page #',
          value: alwaysShowPageNumber,
          onChanged: onAlwaysShowPageNumberChanged,
        ),
      ],
    );
  }
}
