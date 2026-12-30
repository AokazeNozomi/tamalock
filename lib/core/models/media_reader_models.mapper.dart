// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'media_reader_models.dart';

class ComicReadingProgressMapper extends ClassMapperBase<ComicReadingProgress> {
  ComicReadingProgressMapper._();

  static ComicReadingProgressMapper? _instance;
  static ComicReadingProgressMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ComicReadingProgressMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'ComicReadingProgress';

  static int _$pageIndex(ComicReadingProgress v) => v.pageIndex;
  static const Field<ComicReadingProgress, int> _f$pageIndex = Field(
    'pageIndex',
    _$pageIndex,
  );
  static int _$totalPages(ComicReadingProgress v) => v.totalPages;
  static const Field<ComicReadingProgress, int> _f$totalPages = Field(
    'totalPages',
    _$totalPages,
  );
  static String _$readingDirection(ComicReadingProgress v) =>
      v.readingDirection;
  static const Field<ComicReadingProgress, String> _f$readingDirection = Field(
    'readingDirection',
    _$readingDirection,
    opt: true,
    def: 'rtl',
  );
  static String _$layoutMode(ComicReadingProgress v) => v.layoutMode;
  static const Field<ComicReadingProgress, String> _f$layoutMode = Field(
    'layoutMode',
    _$layoutMode,
    opt: true,
    def: 'auto',
  );
  static bool _$offsetFirstPage(ComicReadingProgress v) => v.offsetFirstPage;
  static const Field<ComicReadingProgress, bool> _f$offsetFirstPage = Field(
    'offsetFirstPage',
    _$offsetFirstPage,
    opt: true,
    def: true,
  );

  @override
  final MappableFields<ComicReadingProgress> fields = const {
    #pageIndex: _f$pageIndex,
    #totalPages: _f$totalPages,
    #readingDirection: _f$readingDirection,
    #layoutMode: _f$layoutMode,
    #offsetFirstPage: _f$offsetFirstPage,
  };

  static ComicReadingProgress _instantiate(DecodingData data) {
    return ComicReadingProgress(
      pageIndex: data.dec(_f$pageIndex),
      totalPages: data.dec(_f$totalPages),
      readingDirection: data.dec(_f$readingDirection),
      layoutMode: data.dec(_f$layoutMode),
      offsetFirstPage: data.dec(_f$offsetFirstPage),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static ComicReadingProgress fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ComicReadingProgress>(map);
  }

  static ComicReadingProgress fromJson(String json) {
    return ensureInitialized().decodeJson<ComicReadingProgress>(json);
  }
}

mixin ComicReadingProgressMappable {
  String toJson() {
    return ComicReadingProgressMapper.ensureInitialized()
        .encodeJson<ComicReadingProgress>(this as ComicReadingProgress);
  }

  Map<String, dynamic> toMap() {
    return ComicReadingProgressMapper.ensureInitialized()
        .encodeMap<ComicReadingProgress>(this as ComicReadingProgress);
  }

  ComicReadingProgressCopyWith<
    ComicReadingProgress,
    ComicReadingProgress,
    ComicReadingProgress
  >
  get copyWith =>
      _ComicReadingProgressCopyWithImpl<
        ComicReadingProgress,
        ComicReadingProgress
      >(this as ComicReadingProgress, $identity, $identity);
  @override
  String toString() {
    return ComicReadingProgressMapper.ensureInitialized().stringifyValue(
      this as ComicReadingProgress,
    );
  }

  @override
  bool operator ==(Object other) {
    return ComicReadingProgressMapper.ensureInitialized().equalsValue(
      this as ComicReadingProgress,
      other,
    );
  }

  @override
  int get hashCode {
    return ComicReadingProgressMapper.ensureInitialized().hashValue(
      this as ComicReadingProgress,
    );
  }
}

extension ComicReadingProgressValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ComicReadingProgress, $Out> {
  ComicReadingProgressCopyWith<$R, ComicReadingProgress, $Out>
  get $asComicReadingProgress => $base.as(
    (v, t, t2) => _ComicReadingProgressCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class ComicReadingProgressCopyWith<
  $R,
  $In extends ComicReadingProgress,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    int? pageIndex,
    int? totalPages,
    String? readingDirection,
    String? layoutMode,
    bool? offsetFirstPage,
  });
  ComicReadingProgressCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ComicReadingProgressCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ComicReadingProgress, $Out>
    implements ComicReadingProgressCopyWith<$R, ComicReadingProgress, $Out> {
  _ComicReadingProgressCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ComicReadingProgress> $mapper =
      ComicReadingProgressMapper.ensureInitialized();
  @override
  $R call({
    int? pageIndex,
    int? totalPages,
    String? readingDirection,
    String? layoutMode,
    bool? offsetFirstPage,
  }) => $apply(
    FieldCopyWithData({
      if (pageIndex != null) #pageIndex: pageIndex,
      if (totalPages != null) #totalPages: totalPages,
      if (readingDirection != null) #readingDirection: readingDirection,
      if (layoutMode != null) #layoutMode: layoutMode,
      if (offsetFirstPage != null) #offsetFirstPage: offsetFirstPage,
    }),
  );
  @override
  ComicReadingProgress $make(CopyWithData data) => ComicReadingProgress(
    pageIndex: data.get(#pageIndex, or: $value.pageIndex),
    totalPages: data.get(#totalPages, or: $value.totalPages),
    readingDirection: data.get(#readingDirection, or: $value.readingDirection),
    layoutMode: data.get(#layoutMode, or: $value.layoutMode),
    offsetFirstPage: data.get(#offsetFirstPage, or: $value.offsetFirstPage),
  );

  @override
  ComicReadingProgressCopyWith<$R2, ComicReadingProgress, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _ComicReadingProgressCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class MediaPlaybackProgressMapper
    extends ClassMapperBase<MediaPlaybackProgress> {
  MediaPlaybackProgressMapper._();

  static MediaPlaybackProgressMapper? _instance;
  static MediaPlaybackProgressMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = MediaPlaybackProgressMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'MediaPlaybackProgress';

  static int _$positionMilliseconds(MediaPlaybackProgress v) =>
      v.positionMilliseconds;
  static const Field<MediaPlaybackProgress, int> _f$positionMilliseconds =
      Field('positionMilliseconds', _$positionMilliseconds);
  static int _$durationMilliseconds(MediaPlaybackProgress v) =>
      v.durationMilliseconds;
  static const Field<MediaPlaybackProgress, int> _f$durationMilliseconds =
      Field('durationMilliseconds', _$durationMilliseconds);
  static double _$playbackRate(MediaPlaybackProgress v) => v.playbackRate;
  static const Field<MediaPlaybackProgress, double> _f$playbackRate = Field(
    'playbackRate',
    _$playbackRate,
    opt: true,
    def: 1.0,
  );
  static String? _$audioTrackId(MediaPlaybackProgress v) => v.audioTrackId;
  static const Field<MediaPlaybackProgress, String> _f$audioTrackId = Field(
    'audioTrackId',
    _$audioTrackId,
    opt: true,
  );
  static String? _$primarySubtitleId(MediaPlaybackProgress v) =>
      v.primarySubtitleId;
  static const Field<MediaPlaybackProgress, String> _f$primarySubtitleId =
      Field('primarySubtitleId', _$primarySubtitleId, opt: true);
  static String? _$secondarySubtitleId(MediaPlaybackProgress v) =>
      v.secondarySubtitleId;
  static const Field<MediaPlaybackProgress, String> _f$secondarySubtitleId =
      Field('secondarySubtitleId', _$secondarySubtitleId, opt: true);
  static int _$lastOpenedAtMilliseconds(MediaPlaybackProgress v) =>
      v.lastOpenedAtMilliseconds;
  static const Field<MediaPlaybackProgress, int> _f$lastOpenedAtMilliseconds =
      Field('lastOpenedAtMilliseconds', _$lastOpenedAtMilliseconds);

  @override
  final MappableFields<MediaPlaybackProgress> fields = const {
    #positionMilliseconds: _f$positionMilliseconds,
    #durationMilliseconds: _f$durationMilliseconds,
    #playbackRate: _f$playbackRate,
    #audioTrackId: _f$audioTrackId,
    #primarySubtitleId: _f$primarySubtitleId,
    #secondarySubtitleId: _f$secondarySubtitleId,
    #lastOpenedAtMilliseconds: _f$lastOpenedAtMilliseconds,
  };

  static MediaPlaybackProgress _instantiate(DecodingData data) {
    return MediaPlaybackProgress(
      positionMilliseconds: data.dec(_f$positionMilliseconds),
      durationMilliseconds: data.dec(_f$durationMilliseconds),
      playbackRate: data.dec(_f$playbackRate),
      audioTrackId: data.dec(_f$audioTrackId),
      primarySubtitleId: data.dec(_f$primarySubtitleId),
      secondarySubtitleId: data.dec(_f$secondarySubtitleId),
      lastOpenedAtMilliseconds: data.dec(_f$lastOpenedAtMilliseconds),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static MediaPlaybackProgress fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<MediaPlaybackProgress>(map);
  }

  static MediaPlaybackProgress fromJson(String json) {
    return ensureInitialized().decodeJson<MediaPlaybackProgress>(json);
  }
}

mixin MediaPlaybackProgressMappable {
  String toJson() {
    return MediaPlaybackProgressMapper.ensureInitialized()
        .encodeJson<MediaPlaybackProgress>(this as MediaPlaybackProgress);
  }

  Map<String, dynamic> toMap() {
    return MediaPlaybackProgressMapper.ensureInitialized()
        .encodeMap<MediaPlaybackProgress>(this as MediaPlaybackProgress);
  }

  MediaPlaybackProgressCopyWith<
    MediaPlaybackProgress,
    MediaPlaybackProgress,
    MediaPlaybackProgress
  >
  get copyWith =>
      _MediaPlaybackProgressCopyWithImpl<
        MediaPlaybackProgress,
        MediaPlaybackProgress
      >(this as MediaPlaybackProgress, $identity, $identity);
  @override
  String toString() {
    return MediaPlaybackProgressMapper.ensureInitialized().stringifyValue(
      this as MediaPlaybackProgress,
    );
  }

  @override
  bool operator ==(Object other) {
    return MediaPlaybackProgressMapper.ensureInitialized().equalsValue(
      this as MediaPlaybackProgress,
      other,
    );
  }

  @override
  int get hashCode {
    return MediaPlaybackProgressMapper.ensureInitialized().hashValue(
      this as MediaPlaybackProgress,
    );
  }
}

extension MediaPlaybackProgressValueCopy<$R, $Out>
    on ObjectCopyWith<$R, MediaPlaybackProgress, $Out> {
  MediaPlaybackProgressCopyWith<$R, MediaPlaybackProgress, $Out>
  get $asMediaPlaybackProgress => $base.as(
    (v, t, t2) => _MediaPlaybackProgressCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class MediaPlaybackProgressCopyWith<
  $R,
  $In extends MediaPlaybackProgress,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    int? positionMilliseconds,
    int? durationMilliseconds,
    double? playbackRate,
    String? audioTrackId,
    String? primarySubtitleId,
    String? secondarySubtitleId,
    int? lastOpenedAtMilliseconds,
  });
  MediaPlaybackProgressCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _MediaPlaybackProgressCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, MediaPlaybackProgress, $Out>
    implements MediaPlaybackProgressCopyWith<$R, MediaPlaybackProgress, $Out> {
  _MediaPlaybackProgressCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<MediaPlaybackProgress> $mapper =
      MediaPlaybackProgressMapper.ensureInitialized();
  @override
  $R call({
    int? positionMilliseconds,
    int? durationMilliseconds,
    double? playbackRate,
    Object? audioTrackId = $none,
    Object? primarySubtitleId = $none,
    Object? secondarySubtitleId = $none,
    int? lastOpenedAtMilliseconds,
  }) => $apply(
    FieldCopyWithData({
      if (positionMilliseconds != null)
        #positionMilliseconds: positionMilliseconds,
      if (durationMilliseconds != null)
        #durationMilliseconds: durationMilliseconds,
      if (playbackRate != null) #playbackRate: playbackRate,
      if (audioTrackId != $none) #audioTrackId: audioTrackId,
      if (primarySubtitleId != $none) #primarySubtitleId: primarySubtitleId,
      if (secondarySubtitleId != $none)
        #secondarySubtitleId: secondarySubtitleId,
      if (lastOpenedAtMilliseconds != null)
        #lastOpenedAtMilliseconds: lastOpenedAtMilliseconds,
    }),
  );
  @override
  MediaPlaybackProgress $make(CopyWithData data) => MediaPlaybackProgress(
    positionMilliseconds: data.get(
      #positionMilliseconds,
      or: $value.positionMilliseconds,
    ),
    durationMilliseconds: data.get(
      #durationMilliseconds,
      or: $value.durationMilliseconds,
    ),
    playbackRate: data.get(#playbackRate, or: $value.playbackRate),
    audioTrackId: data.get(#audioTrackId, or: $value.audioTrackId),
    primarySubtitleId: data.get(
      #primarySubtitleId,
      or: $value.primarySubtitleId,
    ),
    secondarySubtitleId: data.get(
      #secondarySubtitleId,
      or: $value.secondarySubtitleId,
    ),
    lastOpenedAtMilliseconds: data.get(
      #lastOpenedAtMilliseconds,
      or: $value.lastOpenedAtMilliseconds,
    ),
  );

  @override
  MediaPlaybackProgressCopyWith<$R2, MediaPlaybackProgress, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _MediaPlaybackProgressCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class ComicPageEntryMapper extends ClassMapperBase<ComicPageEntry> {
  ComicPageEntryMapper._();

  static ComicPageEntryMapper? _instance;
  static ComicPageEntryMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ComicPageEntryMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'ComicPageEntry';

  static int _$index(ComicPageEntry v) => v.index;
  static const Field<ComicPageEntry, int> _f$index = Field('index', _$index);
  static String _$name(ComicPageEntry v) => v.name;
  static const Field<ComicPageEntry, String> _f$name = Field(
    'name',
    _$name,
    opt: true,
    def: '',
  );
  static double? _$width(ComicPageEntry v) => v.width;
  static const Field<ComicPageEntry, double> _f$width = Field(
    'width',
    _$width,
    opt: true,
  );
  static double? _$height(ComicPageEntry v) => v.height;
  static const Field<ComicPageEntry, double> _f$height = Field(
    'height',
    _$height,
    opt: true,
  );

  @override
  final MappableFields<ComicPageEntry> fields = const {
    #index: _f$index,
    #name: _f$name,
    #width: _f$width,
    #height: _f$height,
  };

  static ComicPageEntry _instantiate(DecodingData data) {
    return ComicPageEntry(
      index: data.dec(_f$index),
      name: data.dec(_f$name),
      width: data.dec(_f$width),
      height: data.dec(_f$height),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static ComicPageEntry fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ComicPageEntry>(map);
  }

  static ComicPageEntry fromJson(String json) {
    return ensureInitialized().decodeJson<ComicPageEntry>(json);
  }
}

mixin ComicPageEntryMappable {
  String toJson() {
    return ComicPageEntryMapper.ensureInitialized().encodeJson<ComicPageEntry>(
      this as ComicPageEntry,
    );
  }

  Map<String, dynamic> toMap() {
    return ComicPageEntryMapper.ensureInitialized().encodeMap<ComicPageEntry>(
      this as ComicPageEntry,
    );
  }

  ComicPageEntryCopyWith<ComicPageEntry, ComicPageEntry, ComicPageEntry>
  get copyWith => _ComicPageEntryCopyWithImpl<ComicPageEntry, ComicPageEntry>(
    this as ComicPageEntry,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return ComicPageEntryMapper.ensureInitialized().stringifyValue(
      this as ComicPageEntry,
    );
  }

  @override
  bool operator ==(Object other) {
    return ComicPageEntryMapper.ensureInitialized().equalsValue(
      this as ComicPageEntry,
      other,
    );
  }

  @override
  int get hashCode {
    return ComicPageEntryMapper.ensureInitialized().hashValue(
      this as ComicPageEntry,
    );
  }
}

extension ComicPageEntryValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ComicPageEntry, $Out> {
  ComicPageEntryCopyWith<$R, ComicPageEntry, $Out> get $asComicPageEntry =>
      $base.as((v, t, t2) => _ComicPageEntryCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class ComicPageEntryCopyWith<$R, $In extends ComicPageEntry, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({int? index, String? name, double? width, double? height});
  ComicPageEntryCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ComicPageEntryCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ComicPageEntry, $Out>
    implements ComicPageEntryCopyWith<$R, ComicPageEntry, $Out> {
  _ComicPageEntryCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ComicPageEntry> $mapper =
      ComicPageEntryMapper.ensureInitialized();
  @override
  $R call({
    int? index,
    String? name,
    Object? width = $none,
    Object? height = $none,
  }) => $apply(
    FieldCopyWithData({
      if (index != null) #index: index,
      if (name != null) #name: name,
      if (width != $none) #width: width,
      if (height != $none) #height: height,
    }),
  );
  @override
  ComicPageEntry $make(CopyWithData data) => ComicPageEntry(
    index: data.get(#index, or: $value.index),
    name: data.get(#name, or: $value.name),
    width: data.get(#width, or: $value.width),
    height: data.get(#height, or: $value.height),
  );

  @override
  ComicPageEntryCopyWith<$R2, ComicPageEntry, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ComicPageEntryCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class ComicChapterEntryMapper extends ClassMapperBase<ComicChapterEntry> {
  ComicChapterEntryMapper._();

  static ComicChapterEntryMapper? _instance;
  static ComicChapterEntryMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ComicChapterEntryMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'ComicChapterEntry';

  static String _$title(ComicChapterEntry v) => v.title;
  static const Field<ComicChapterEntry, String> _f$title = Field(
    'title',
    _$title,
  );
  static int _$startPageIndex(ComicChapterEntry v) => v.startPageIndex;
  static const Field<ComicChapterEntry, int> _f$startPageIndex = Field(
    'startPageIndex',
    _$startPageIndex,
  );

  @override
  final MappableFields<ComicChapterEntry> fields = const {
    #title: _f$title,
    #startPageIndex: _f$startPageIndex,
  };

  static ComicChapterEntry _instantiate(DecodingData data) {
    return ComicChapterEntry(
      title: data.dec(_f$title),
      startPageIndex: data.dec(_f$startPageIndex),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static ComicChapterEntry fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ComicChapterEntry>(map);
  }

  static ComicChapterEntry fromJson(String json) {
    return ensureInitialized().decodeJson<ComicChapterEntry>(json);
  }
}

mixin ComicChapterEntryMappable {
  String toJson() {
    return ComicChapterEntryMapper.ensureInitialized()
        .encodeJson<ComicChapterEntry>(this as ComicChapterEntry);
  }

  Map<String, dynamic> toMap() {
    return ComicChapterEntryMapper.ensureInitialized()
        .encodeMap<ComicChapterEntry>(this as ComicChapterEntry);
  }

  ComicChapterEntryCopyWith<
    ComicChapterEntry,
    ComicChapterEntry,
    ComicChapterEntry
  >
  get copyWith =>
      _ComicChapterEntryCopyWithImpl<ComicChapterEntry, ComicChapterEntry>(
        this as ComicChapterEntry,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return ComicChapterEntryMapper.ensureInitialized().stringifyValue(
      this as ComicChapterEntry,
    );
  }

  @override
  bool operator ==(Object other) {
    return ComicChapterEntryMapper.ensureInitialized().equalsValue(
      this as ComicChapterEntry,
      other,
    );
  }

  @override
  int get hashCode {
    return ComicChapterEntryMapper.ensureInitialized().hashValue(
      this as ComicChapterEntry,
    );
  }
}

extension ComicChapterEntryValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ComicChapterEntry, $Out> {
  ComicChapterEntryCopyWith<$R, ComicChapterEntry, $Out>
  get $asComicChapterEntry => $base.as(
    (v, t, t2) => _ComicChapterEntryCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class ComicChapterEntryCopyWith<
  $R,
  $In extends ComicChapterEntry,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? title, int? startPageIndex});
  ComicChapterEntryCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ComicChapterEntryCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ComicChapterEntry, $Out>
    implements ComicChapterEntryCopyWith<$R, ComicChapterEntry, $Out> {
  _ComicChapterEntryCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ComicChapterEntry> $mapper =
      ComicChapterEntryMapper.ensureInitialized();
  @override
  $R call({String? title, int? startPageIndex}) => $apply(
    FieldCopyWithData({
      if (title != null) #title: title,
      if (startPageIndex != null) #startPageIndex: startPageIndex,
    }),
  );
  @override
  ComicChapterEntry $make(CopyWithData data) => ComicChapterEntry(
    title: data.get(#title, or: $value.title),
    startPageIndex: data.get(#startPageIndex, or: $value.startPageIndex),
  );

  @override
  ComicChapterEntryCopyWith<$R2, ComicChapterEntry, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ComicChapterEntryCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class ComicSessionManifestMapper extends ClassMapperBase<ComicSessionManifest> {
  ComicSessionManifestMapper._();

  static ComicSessionManifestMapper? _instance;
  static ComicSessionManifestMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ComicSessionManifestMapper._());
      ComicPageEntryMapper.ensureInitialized();
      ComicChapterEntryMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'ComicSessionManifest';

  static String _$sessionId(ComicSessionManifest v) => v.sessionId;
  static const Field<ComicSessionManifest, String> _f$sessionId = Field(
    'sessionId',
    _$sessionId,
  );
  static String _$title(ComicSessionManifest v) => v.title;
  static const Field<ComicSessionManifest, String> _f$title = Field(
    'title',
    _$title,
    opt: true,
    def: 'Comic',
  );
  static String _$format(ComicSessionManifest v) => v.format;
  static const Field<ComicSessionManifest, String> _f$format = Field(
    'format',
    _$format,
    opt: true,
    def: 'CBZ',
  );
  static int _$pageCount(ComicSessionManifest v) => v.pageCount;
  static const Field<ComicSessionManifest, int> _f$pageCount = Field(
    'pageCount',
    _$pageCount,
    opt: true,
    def: 0,
  );
  static List<ComicPageEntry> _$pages(ComicSessionManifest v) => v.pages;
  static const Field<ComicSessionManifest, List<ComicPageEntry>> _f$pages =
      Field('pages', _$pages);
  static List<ComicChapterEntry> _$chapters(ComicSessionManifest v) =>
      v.chapters;
  static const Field<ComicSessionManifest, List<ComicChapterEntry>>
  _f$chapters = Field('chapters', _$chapters, opt: true, def: const []);

  @override
  final MappableFields<ComicSessionManifest> fields = const {
    #sessionId: _f$sessionId,
    #title: _f$title,
    #format: _f$format,
    #pageCount: _f$pageCount,
    #pages: _f$pages,
    #chapters: _f$chapters,
  };

  static ComicSessionManifest _instantiate(DecodingData data) {
    return ComicSessionManifest(
      sessionId: data.dec(_f$sessionId),
      title: data.dec(_f$title),
      format: data.dec(_f$format),
      pageCount: data.dec(_f$pageCount),
      pages: data.dec(_f$pages),
      chapters: data.dec(_f$chapters),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static ComicSessionManifest fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ComicSessionManifest>(map);
  }

  static ComicSessionManifest fromJson(String json) {
    return ensureInitialized().decodeJson<ComicSessionManifest>(json);
  }
}

mixin ComicSessionManifestMappable {
  String toJson() {
    return ComicSessionManifestMapper.ensureInitialized()
        .encodeJson<ComicSessionManifest>(this as ComicSessionManifest);
  }

  Map<String, dynamic> toMap() {
    return ComicSessionManifestMapper.ensureInitialized()
        .encodeMap<ComicSessionManifest>(this as ComicSessionManifest);
  }

  ComicSessionManifestCopyWith<
    ComicSessionManifest,
    ComicSessionManifest,
    ComicSessionManifest
  >
  get copyWith =>
      _ComicSessionManifestCopyWithImpl<
        ComicSessionManifest,
        ComicSessionManifest
      >(this as ComicSessionManifest, $identity, $identity);
  @override
  String toString() {
    return ComicSessionManifestMapper.ensureInitialized().stringifyValue(
      this as ComicSessionManifest,
    );
  }

  @override
  bool operator ==(Object other) {
    return ComicSessionManifestMapper.ensureInitialized().equalsValue(
      this as ComicSessionManifest,
      other,
    );
  }

  @override
  int get hashCode {
    return ComicSessionManifestMapper.ensureInitialized().hashValue(
      this as ComicSessionManifest,
    );
  }
}

extension ComicSessionManifestValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ComicSessionManifest, $Out> {
  ComicSessionManifestCopyWith<$R, ComicSessionManifest, $Out>
  get $asComicSessionManifest => $base.as(
    (v, t, t2) => _ComicSessionManifestCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class ComicSessionManifestCopyWith<
  $R,
  $In extends ComicSessionManifest,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<
    $R,
    ComicPageEntry,
    ComicPageEntryCopyWith<$R, ComicPageEntry, ComicPageEntry>
  >
  get pages;
  ListCopyWith<
    $R,
    ComicChapterEntry,
    ComicChapterEntryCopyWith<$R, ComicChapterEntry, ComicChapterEntry>
  >
  get chapters;
  $R call({
    String? sessionId,
    String? title,
    String? format,
    int? pageCount,
    List<ComicPageEntry>? pages,
    List<ComicChapterEntry>? chapters,
  });
  ComicSessionManifestCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ComicSessionManifestCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ComicSessionManifest, $Out>
    implements ComicSessionManifestCopyWith<$R, ComicSessionManifest, $Out> {
  _ComicSessionManifestCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ComicSessionManifest> $mapper =
      ComicSessionManifestMapper.ensureInitialized();
  @override
  ListCopyWith<
    $R,
    ComicPageEntry,
    ComicPageEntryCopyWith<$R, ComicPageEntry, ComicPageEntry>
  >
  get pages => ListCopyWith(
    $value.pages,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(pages: v),
  );
  @override
  ListCopyWith<
    $R,
    ComicChapterEntry,
    ComicChapterEntryCopyWith<$R, ComicChapterEntry, ComicChapterEntry>
  >
  get chapters => ListCopyWith(
    $value.chapters,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(chapters: v),
  );
  @override
  $R call({
    String? sessionId,
    String? title,
    String? format,
    int? pageCount,
    List<ComicPageEntry>? pages,
    List<ComicChapterEntry>? chapters,
  }) => $apply(
    FieldCopyWithData({
      if (sessionId != null) #sessionId: sessionId,
      if (title != null) #title: title,
      if (format != null) #format: format,
      if (pageCount != null) #pageCount: pageCount,
      if (pages != null) #pages: pages,
      if (chapters != null) #chapters: chapters,
    }),
  );
  @override
  ComicSessionManifest $make(CopyWithData data) => ComicSessionManifest(
    sessionId: data.get(#sessionId, or: $value.sessionId),
    title: data.get(#title, or: $value.title),
    format: data.get(#format, or: $value.format),
    pageCount: data.get(#pageCount, or: $value.pageCount),
    pages: data.get(#pages, or: $value.pages),
    chapters: data.get(#chapters, or: $value.chapters),
  );

  @override
  ComicSessionManifestCopyWith<$R2, ComicSessionManifest, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _ComicSessionManifestCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class VaultPageBookmarkMapper extends ClassMapperBase<VaultPageBookmark> {
  VaultPageBookmarkMapper._();

  static VaultPageBookmarkMapper? _instance;
  static VaultPageBookmarkMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = VaultPageBookmarkMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'VaultPageBookmark';

  static String _$id(VaultPageBookmark v) => v.id;
  static const Field<VaultPageBookmark, String> _f$id = Field('id', _$id);
  static String _$itemId(VaultPageBookmark v) => v.itemId;
  static const Field<VaultPageBookmark, String> _f$itemId = Field(
    'itemId',
    _$itemId,
  );
  static int _$pageIndex(VaultPageBookmark v) => v.pageIndex;
  static const Field<VaultPageBookmark, int> _f$pageIndex = Field(
    'pageIndex',
    _$pageIndex,
  );
  static String? _$chapterLabel(VaultPageBookmark v) => v.chapterLabel;
  static const Field<VaultPageBookmark, String> _f$chapterLabel = Field(
    'chapterLabel',
    _$chapterLabel,
    opt: true,
  );
  static String? _$note(VaultPageBookmark v) => v.note;
  static const Field<VaultPageBookmark, String> _f$note = Field(
    'note',
    _$note,
    opt: true,
  );
  static DateTime _$updatedAt(VaultPageBookmark v) => v.updatedAt;
  static const Field<VaultPageBookmark, DateTime> _f$updatedAt = Field(
    'updatedAt',
    _$updatedAt,
  );

  @override
  final MappableFields<VaultPageBookmark> fields = const {
    #id: _f$id,
    #itemId: _f$itemId,
    #pageIndex: _f$pageIndex,
    #chapterLabel: _f$chapterLabel,
    #note: _f$note,
    #updatedAt: _f$updatedAt,
  };

  static VaultPageBookmark _instantiate(DecodingData data) {
    return VaultPageBookmark(
      id: data.dec(_f$id),
      itemId: data.dec(_f$itemId),
      pageIndex: data.dec(_f$pageIndex),
      chapterLabel: data.dec(_f$chapterLabel),
      note: data.dec(_f$note),
      updatedAt: data.dec(_f$updatedAt),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static VaultPageBookmark fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<VaultPageBookmark>(map);
  }

  static VaultPageBookmark fromJson(String json) {
    return ensureInitialized().decodeJson<VaultPageBookmark>(json);
  }
}

mixin VaultPageBookmarkMappable {
  String toJson() {
    return VaultPageBookmarkMapper.ensureInitialized()
        .encodeJson<VaultPageBookmark>(this as VaultPageBookmark);
  }

  Map<String, dynamic> toMap() {
    return VaultPageBookmarkMapper.ensureInitialized()
        .encodeMap<VaultPageBookmark>(this as VaultPageBookmark);
  }

  VaultPageBookmarkCopyWith<
    VaultPageBookmark,
    VaultPageBookmark,
    VaultPageBookmark
  >
  get copyWith =>
      _VaultPageBookmarkCopyWithImpl<VaultPageBookmark, VaultPageBookmark>(
        this as VaultPageBookmark,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return VaultPageBookmarkMapper.ensureInitialized().stringifyValue(
      this as VaultPageBookmark,
    );
  }

  @override
  bool operator ==(Object other) {
    return VaultPageBookmarkMapper.ensureInitialized().equalsValue(
      this as VaultPageBookmark,
      other,
    );
  }

  @override
  int get hashCode {
    return VaultPageBookmarkMapper.ensureInitialized().hashValue(
      this as VaultPageBookmark,
    );
  }
}

extension VaultPageBookmarkValueCopy<$R, $Out>
    on ObjectCopyWith<$R, VaultPageBookmark, $Out> {
  VaultPageBookmarkCopyWith<$R, VaultPageBookmark, $Out>
  get $asVaultPageBookmark => $base.as(
    (v, t, t2) => _VaultPageBookmarkCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class VaultPageBookmarkCopyWith<
  $R,
  $In extends VaultPageBookmark,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    String? id,
    String? itemId,
    int? pageIndex,
    String? chapterLabel,
    String? note,
    DateTime? updatedAt,
  });
  VaultPageBookmarkCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _VaultPageBookmarkCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, VaultPageBookmark, $Out>
    implements VaultPageBookmarkCopyWith<$R, VaultPageBookmark, $Out> {
  _VaultPageBookmarkCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<VaultPageBookmark> $mapper =
      VaultPageBookmarkMapper.ensureInitialized();
  @override
  $R call({
    String? id,
    String? itemId,
    int? pageIndex,
    Object? chapterLabel = $none,
    Object? note = $none,
    DateTime? updatedAt,
  }) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (itemId != null) #itemId: itemId,
      if (pageIndex != null) #pageIndex: pageIndex,
      if (chapterLabel != $none) #chapterLabel: chapterLabel,
      if (note != $none) #note: note,
      if (updatedAt != null) #updatedAt: updatedAt,
    }),
  );
  @override
  VaultPageBookmark $make(CopyWithData data) => VaultPageBookmark(
    id: data.get(#id, or: $value.id),
    itemId: data.get(#itemId, or: $value.itemId),
    pageIndex: data.get(#pageIndex, or: $value.pageIndex),
    chapterLabel: data.get(#chapterLabel, or: $value.chapterLabel),
    note: data.get(#note, or: $value.note),
    updatedAt: data.get(#updatedAt, or: $value.updatedAt),
  );

  @override
  VaultPageBookmarkCopyWith<$R2, VaultPageBookmark, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _VaultPageBookmarkCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class VaultClipBookmarkMapper extends ClassMapperBase<VaultClipBookmark> {
  VaultClipBookmarkMapper._();

  static VaultClipBookmarkMapper? _instance;
  static VaultClipBookmarkMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = VaultClipBookmarkMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'VaultClipBookmark';

  static String _$id(VaultClipBookmark v) => v.id;
  static const Field<VaultClipBookmark, String> _f$id = Field('id', _$id);
  static String _$itemId(VaultClipBookmark v) => v.itemId;
  static const Field<VaultClipBookmark, String> _f$itemId = Field(
    'itemId',
    _$itemId,
  );
  static int _$startMs(VaultClipBookmark v) => v.startMs;
  static const Field<VaultClipBookmark, int> _f$startMs = Field(
    'startMs',
    _$startMs,
  );
  static int? _$endMs(VaultClipBookmark v) => v.endMs;
  static const Field<VaultClipBookmark, int> _f$endMs = Field(
    'endMs',
    _$endMs,
    opt: true,
  );
  static String _$label(VaultClipBookmark v) => v.label;
  static const Field<VaultClipBookmark, String> _f$label = Field(
    'label',
    _$label,
  );
  static bool _$isLooping(VaultClipBookmark v) => v.isLooping;
  static const Field<VaultClipBookmark, bool> _f$isLooping = Field(
    'isLooping',
    _$isLooping,
    opt: true,
    def: false,
  );
  static DateTime _$updatedAt(VaultClipBookmark v) => v.updatedAt;
  static const Field<VaultClipBookmark, DateTime> _f$updatedAt = Field(
    'updatedAt',
    _$updatedAt,
  );

  @override
  final MappableFields<VaultClipBookmark> fields = const {
    #id: _f$id,
    #itemId: _f$itemId,
    #startMs: _f$startMs,
    #endMs: _f$endMs,
    #label: _f$label,
    #isLooping: _f$isLooping,
    #updatedAt: _f$updatedAt,
  };

  static VaultClipBookmark _instantiate(DecodingData data) {
    return VaultClipBookmark(
      id: data.dec(_f$id),
      itemId: data.dec(_f$itemId),
      startMs: data.dec(_f$startMs),
      endMs: data.dec(_f$endMs),
      label: data.dec(_f$label),
      isLooping: data.dec(_f$isLooping),
      updatedAt: data.dec(_f$updatedAt),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static VaultClipBookmark fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<VaultClipBookmark>(map);
  }

  static VaultClipBookmark fromJson(String json) {
    return ensureInitialized().decodeJson<VaultClipBookmark>(json);
  }
}

mixin VaultClipBookmarkMappable {
  String toJson() {
    return VaultClipBookmarkMapper.ensureInitialized()
        .encodeJson<VaultClipBookmark>(this as VaultClipBookmark);
  }

  Map<String, dynamic> toMap() {
    return VaultClipBookmarkMapper.ensureInitialized()
        .encodeMap<VaultClipBookmark>(this as VaultClipBookmark);
  }

  VaultClipBookmarkCopyWith<
    VaultClipBookmark,
    VaultClipBookmark,
    VaultClipBookmark
  >
  get copyWith =>
      _VaultClipBookmarkCopyWithImpl<VaultClipBookmark, VaultClipBookmark>(
        this as VaultClipBookmark,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return VaultClipBookmarkMapper.ensureInitialized().stringifyValue(
      this as VaultClipBookmark,
    );
  }

  @override
  bool operator ==(Object other) {
    return VaultClipBookmarkMapper.ensureInitialized().equalsValue(
      this as VaultClipBookmark,
      other,
    );
  }

  @override
  int get hashCode {
    return VaultClipBookmarkMapper.ensureInitialized().hashValue(
      this as VaultClipBookmark,
    );
  }
}

extension VaultClipBookmarkValueCopy<$R, $Out>
    on ObjectCopyWith<$R, VaultClipBookmark, $Out> {
  VaultClipBookmarkCopyWith<$R, VaultClipBookmark, $Out>
  get $asVaultClipBookmark => $base.as(
    (v, t, t2) => _VaultClipBookmarkCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class VaultClipBookmarkCopyWith<
  $R,
  $In extends VaultClipBookmark,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    String? id,
    String? itemId,
    int? startMs,
    int? endMs,
    String? label,
    bool? isLooping,
    DateTime? updatedAt,
  });
  VaultClipBookmarkCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _VaultClipBookmarkCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, VaultClipBookmark, $Out>
    implements VaultClipBookmarkCopyWith<$R, VaultClipBookmark, $Out> {
  _VaultClipBookmarkCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<VaultClipBookmark> $mapper =
      VaultClipBookmarkMapper.ensureInitialized();
  @override
  $R call({
    String? id,
    String? itemId,
    int? startMs,
    Object? endMs = $none,
    String? label,
    bool? isLooping,
    DateTime? updatedAt,
  }) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (itemId != null) #itemId: itemId,
      if (startMs != null) #startMs: startMs,
      if (endMs != $none) #endMs: endMs,
      if (label != null) #label: label,
      if (isLooping != null) #isLooping: isLooping,
      if (updatedAt != null) #updatedAt: updatedAt,
    }),
  );
  @override
  VaultClipBookmark $make(CopyWithData data) => VaultClipBookmark(
    id: data.get(#id, or: $value.id),
    itemId: data.get(#itemId, or: $value.itemId),
    startMs: data.get(#startMs, or: $value.startMs),
    endMs: data.get(#endMs, or: $value.endMs),
    label: data.get(#label, or: $value.label),
    isLooping: data.get(#isLooping, or: $value.isLooping),
    updatedAt: data.get(#updatedAt, or: $value.updatedAt),
  );

  @override
  VaultClipBookmarkCopyWith<$R2, VaultClipBookmark, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _VaultClipBookmarkCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class VaultSubtitleTrackMapper extends ClassMapperBase<VaultSubtitleTrack> {
  VaultSubtitleTrackMapper._();

  static VaultSubtitleTrackMapper? _instance;
  static VaultSubtitleTrackMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = VaultSubtitleTrackMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'VaultSubtitleTrack';

  static String _$subId(VaultSubtitleTrack v) => v.subId;
  static const Field<VaultSubtitleTrack, String> _f$subId = Field(
    'subId',
    _$subId,
  );
  static String _$itemId(VaultSubtitleTrack v) => v.itemId;
  static const Field<VaultSubtitleTrack, String> _f$itemId = Field(
    'itemId',
    _$itemId,
  );
  static String _$label(VaultSubtitleTrack v) => v.label;
  static const Field<VaultSubtitleTrack, String> _f$label = Field(
    'label',
    _$label,
  );
  static String _$languageCode(VaultSubtitleTrack v) => v.languageCode;
  static const Field<VaultSubtitleTrack, String> _f$languageCode = Field(
    'languageCode',
    _$languageCode,
  );
  static String _$format(VaultSubtitleTrack v) => v.format;
  static const Field<VaultSubtitleTrack, String> _f$format = Field(
    'format',
    _$format,
  );
  static String _$source(VaultSubtitleTrack v) => v.source;
  static const Field<VaultSubtitleTrack, String> _f$source = Field(
    'source',
    _$source,
  );

  @override
  final MappableFields<VaultSubtitleTrack> fields = const {
    #subId: _f$subId,
    #itemId: _f$itemId,
    #label: _f$label,
    #languageCode: _f$languageCode,
    #format: _f$format,
    #source: _f$source,
  };

  static VaultSubtitleTrack _instantiate(DecodingData data) {
    return VaultSubtitleTrack(
      subId: data.dec(_f$subId),
      itemId: data.dec(_f$itemId),
      label: data.dec(_f$label),
      languageCode: data.dec(_f$languageCode),
      format: data.dec(_f$format),
      source: data.dec(_f$source),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static VaultSubtitleTrack fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<VaultSubtitleTrack>(map);
  }

  static VaultSubtitleTrack fromJson(String json) {
    return ensureInitialized().decodeJson<VaultSubtitleTrack>(json);
  }
}

mixin VaultSubtitleTrackMappable {
  String toJson() {
    return VaultSubtitleTrackMapper.ensureInitialized()
        .encodeJson<VaultSubtitleTrack>(this as VaultSubtitleTrack);
  }

  Map<String, dynamic> toMap() {
    return VaultSubtitleTrackMapper.ensureInitialized()
        .encodeMap<VaultSubtitleTrack>(this as VaultSubtitleTrack);
  }

  VaultSubtitleTrackCopyWith<
    VaultSubtitleTrack,
    VaultSubtitleTrack,
    VaultSubtitleTrack
  >
  get copyWith =>
      _VaultSubtitleTrackCopyWithImpl<VaultSubtitleTrack, VaultSubtitleTrack>(
        this as VaultSubtitleTrack,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return VaultSubtitleTrackMapper.ensureInitialized().stringifyValue(
      this as VaultSubtitleTrack,
    );
  }

  @override
  bool operator ==(Object other) {
    return VaultSubtitleTrackMapper.ensureInitialized().equalsValue(
      this as VaultSubtitleTrack,
      other,
    );
  }

  @override
  int get hashCode {
    return VaultSubtitleTrackMapper.ensureInitialized().hashValue(
      this as VaultSubtitleTrack,
    );
  }
}

extension VaultSubtitleTrackValueCopy<$R, $Out>
    on ObjectCopyWith<$R, VaultSubtitleTrack, $Out> {
  VaultSubtitleTrackCopyWith<$R, VaultSubtitleTrack, $Out>
  get $asVaultSubtitleTrack => $base.as(
    (v, t, t2) => _VaultSubtitleTrackCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class VaultSubtitleTrackCopyWith<
  $R,
  $In extends VaultSubtitleTrack,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    String? subId,
    String? itemId,
    String? label,
    String? languageCode,
    String? format,
    String? source,
  });
  VaultSubtitleTrackCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _VaultSubtitleTrackCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, VaultSubtitleTrack, $Out>
    implements VaultSubtitleTrackCopyWith<$R, VaultSubtitleTrack, $Out> {
  _VaultSubtitleTrackCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<VaultSubtitleTrack> $mapper =
      VaultSubtitleTrackMapper.ensureInitialized();
  @override
  $R call({
    String? subId,
    String? itemId,
    String? label,
    String? languageCode,
    String? format,
    String? source,
  }) => $apply(
    FieldCopyWithData({
      if (subId != null) #subId: subId,
      if (itemId != null) #itemId: itemId,
      if (label != null) #label: label,
      if (languageCode != null) #languageCode: languageCode,
      if (format != null) #format: format,
      if (source != null) #source: source,
    }),
  );
  @override
  VaultSubtitleTrack $make(CopyWithData data) => VaultSubtitleTrack(
    subId: data.get(#subId, or: $value.subId),
    itemId: data.get(#itemId, or: $value.itemId),
    label: data.get(#label, or: $value.label),
    languageCode: data.get(#languageCode, or: $value.languageCode),
    format: data.get(#format, or: $value.format),
    source: data.get(#source, or: $value.source),
  );

  @override
  VaultSubtitleTrackCopyWith<$R2, VaultSubtitleTrack, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _VaultSubtitleTrackCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

