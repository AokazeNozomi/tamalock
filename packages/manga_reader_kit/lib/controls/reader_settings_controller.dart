import 'package:flutter/foundation.dart';

import '../layout/spread_layout_engine.dart';

/// Immutable snapshot of all Manga / Comic Reader preferences.
///
/// Designed for clean persistence (`toJson` / `fromJson`) and reactive state
/// management (`ReaderSettingsController`, Riverpod, Bloc, Provider).
@immutable
class ReaderSettings {
  const ReaderSettings({
    this.direction = ReadingDirection.rtl,
    this.layoutMode = PageLayoutMode.auto,
    this.pillarbox = ReaderPillarbox.off,
    this.separateCover = true,
    this.splitWidePages = false,
    this.backdrop = ReaderBackdrop.pureBlack,
    this.pageFilter = ReaderPageFilter.off,
    this.cropBorders = false,
    this.pageTurn = ReaderPageTurn.slide,
    this.tapZonePreset = ReaderTapZonePreset.standard,
    this.invertTapZones = false,
    this.alwaysShowPageNumber = false,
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

  ReaderSettings copyWith({
    ReadingDirection? direction,
    PageLayoutMode? layoutMode,
    ReaderPillarbox? pillarbox,
    bool? separateCover,
    bool? splitWidePages,
    ReaderBackdrop? backdrop,
    ReaderPageFilter? pageFilter,
    bool? cropBorders,
    ReaderPageTurn? pageTurn,
    ReaderTapZonePreset? tapZonePreset,
    bool? invertTapZones,
    bool? alwaysShowPageNumber,
  }) {
    return ReaderSettings(
      direction: direction ?? this.direction,
      layoutMode: layoutMode ?? this.layoutMode,
      pillarbox: pillarbox ?? this.pillarbox,
      separateCover: separateCover ?? this.separateCover,
      splitWidePages: splitWidePages ?? this.splitWidePages,
      backdrop: backdrop ?? this.backdrop,
      pageFilter: pageFilter ?? this.pageFilter,
      cropBorders: cropBorders ?? this.cropBorders,
      pageTurn: pageTurn ?? this.pageTurn,
      tapZonePreset: tapZonePreset ?? this.tapZonePreset,
      invertTapZones: invertTapZones ?? this.invertTapZones,
      alwaysShowPageNumber: alwaysShowPageNumber ?? this.alwaysShowPageNumber,
    );
  }

  Map<String, Object?> toJson() => {
    'direction': direction.wireValue,
    'layoutMode': layoutMode.wireValue,
    'pillarbox': pillarbox.name,
    'separateCover': separateCover,
    'splitWidePages': splitWidePages,
    'backdrop': backdrop.name,
    'pageFilter': pageFilter.name,
    'cropBorders': cropBorders,
    'pageTurn': pageTurn.name,
    'tapZonePreset': tapZonePreset.name,
    'invertTapZones': invertTapZones,
    'alwaysShowPageNumber': alwaysShowPageNumber,
  };

  factory ReaderSettings.fromJson(Map<String, Object?> json) {
    T enumByName<T extends Enum>(List<T> values, Object? raw, T fallback) {
      if (raw is String) {
        for (final v in values) {
          if (v.name == raw) return v;
        }
      }
      return fallback;
    }

    return ReaderSettings(
      direction: json['direction'] is String
          ? ReadingDirection.fromWire(json['direction']! as String)
          : ReadingDirection.rtl,
      layoutMode: json['layoutMode'] is String
          ? PageLayoutMode.fromWire(json['layoutMode']! as String)
          : PageLayoutMode.auto,
      pillarbox: enumByName(
        ReaderPillarbox.values,
        json['pillarbox'],
        ReaderPillarbox.off,
      ),
      separateCover: json['separateCover'] as bool? ?? true,
      splitWidePages: json['splitWidePages'] as bool? ?? false,
      backdrop: enumByName(
        ReaderBackdrop.values,
        json['backdrop'],
        ReaderBackdrop.pureBlack,
      ),
      pageFilter: enumByName(
        ReaderPageFilter.values,
        json['pageFilter'],
        ReaderPageFilter.off,
      ),
      cropBorders: json['cropBorders'] as bool? ?? false,
      pageTurn: enumByName(
        ReaderPageTurn.values,
        json['pageTurn'],
        ReaderPageTurn.slide,
      ),
      tapZonePreset: enumByName(
        ReaderTapZonePreset.values,
        json['tapZonePreset'],
        ReaderTapZonePreset.standard,
      ),
      invertTapZones: json['invertTapZones'] as bool? ?? false,
      alwaysShowPageNumber: json['alwaysShowPageNumber'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ReaderSettings &&
      other.direction == direction &&
      other.layoutMode == layoutMode &&
      other.pillarbox == pillarbox &&
      other.separateCover == separateCover &&
      other.splitWidePages == splitWidePages &&
      other.backdrop == backdrop &&
      other.pageFilter == pageFilter &&
      other.cropBorders == cropBorders &&
      other.pageTurn == pageTurn &&
      other.tapZonePreset == tapZonePreset &&
      other.invertTapZones == invertTapZones &&
      other.alwaysShowPageNumber == alwaysShowPageNumber;

  @override
  int get hashCode => Object.hash(
    direction,
    layoutMode,
    pillarbox,
    separateCover,
    splitWidePages,
    backdrop,
    pageFilter,
    cropBorders,
    pageTurn,
    tapZonePreset,
    invertTapZones,
    alwaysShowPageNumber,
  );
}

/// Reactive [ValueNotifier] controller for driving [AdaptiveMangaReader] and
/// [ReaderSettingsPopoverContent] externally (e.g. persisting app-wide or
/// per-series settings in Tamalock or a Manga App).
class ReaderSettingsController extends ValueNotifier<ReaderSettings> {
  ReaderSettingsController([super.value = const ReaderSettings()]);

  void update(ReaderSettings Function(ReaderSettings current) transform) {
    value = transform(value);
  }

  void setDirection(ReadingDirection v) => value = value.copyWith(direction: v);
  void setLayoutMode(PageLayoutMode v) => value = value.copyWith(layoutMode: v);
  void setPillarbox(ReaderPillarbox v) => value = value.copyWith(pillarbox: v);
  void setSeparateCover(bool v) => value = value.copyWith(separateCover: v);
  void setSplitWidePages(bool v) => value = value.copyWith(splitWidePages: v);
  void setBackdrop(ReaderBackdrop v) => value = value.copyWith(backdrop: v);
  void setPageFilter(ReaderPageFilter v) =>
      value = value.copyWith(pageFilter: v);
  void setCropBorders(bool v) => value = value.copyWith(cropBorders: v);
  void setPageTurn(ReaderPageTurn v) => value = value.copyWith(pageTurn: v);
  void setTapZonePreset(ReaderTapZonePreset v) =>
      value = value.copyWith(tapZonePreset: v);
  void setInvertTapZones(bool v) => value = value.copyWith(invertTapZones: v);
  void setAlwaysShowPageNumber(bool v) =>
      value = value.copyWith(alwaysShowPageNumber: v);

  void reset() => value = const ReaderSettings();
}
