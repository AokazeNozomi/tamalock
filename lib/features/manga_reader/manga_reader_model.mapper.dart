// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'manga_reader_model.dart';

class MangaReaderStateMapper extends ClassMapperBase<MangaReaderState> {
  MangaReaderStateMapper._();

  static MangaReaderStateMapper? _instance;
  static MangaReaderStateMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = MangaReaderStateMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'MangaReaderState';

  static String _$title(MangaReaderState v) => v.title;
  static const Field<MangaReaderState, String> _f$title = Field(
    'title',
    _$title,
  );
  static bool _$isLoading(MangaReaderState v) => v.isLoading;
  static const Field<MangaReaderState, bool> _f$isLoading = Field(
    'isLoading',
    _$isLoading,
    opt: true,
    def: true,
  );
  static int _$currentPage(MangaReaderState v) => v.currentPage;
  static const Field<MangaReaderState, int> _f$currentPage = Field(
    'currentPage',
    _$currentPage,
    opt: true,
    def: 0,
  );
  static List<ComicPageBookmark> _$bookmarks(MangaReaderState v) => v.bookmarks;
  static const Field<MangaReaderState, List<ComicPageBookmark>> _f$bookmarks =
      Field('bookmarks', _$bookmarks, opt: true, def: const []);
  static Set<int> _$wideSpreadPages(MangaReaderState v) => v.wideSpreadPages;
  static const Field<MangaReaderState, Set<int>> _f$wideSpreadPages = Field(
    'wideSpreadPages',
    _$wideSpreadPages,
    opt: true,
    def: const {},
  );
  static int _$pageGridColumns(MangaReaderState v) => v.pageGridColumns;
  static const Field<MangaReaderState, int> _f$pageGridColumns = Field(
    'pageGridColumns',
    _$pageGridColumns,
    opt: true,
    def: 6,
  );
  static String? _$errorMessage(MangaReaderState v) => v.errorMessage;
  static const Field<MangaReaderState, String> _f$errorMessage = Field(
    'errorMessage',
    _$errorMessage,
    opt: true,
  );

  @override
  final MappableFields<MangaReaderState> fields = const {
    #title: _f$title,
    #isLoading: _f$isLoading,
    #currentPage: _f$currentPage,
    #bookmarks: _f$bookmarks,
    #wideSpreadPages: _f$wideSpreadPages,
    #pageGridColumns: _f$pageGridColumns,
    #errorMessage: _f$errorMessage,
  };

  static MangaReaderState _instantiate(DecodingData data) {
    return MangaReaderState(
      title: data.dec(_f$title),
      isLoading: data.dec(_f$isLoading),
      currentPage: data.dec(_f$currentPage),
      bookmarks: data.dec(_f$bookmarks),
      wideSpreadPages: data.dec(_f$wideSpreadPages),
      pageGridColumns: data.dec(_f$pageGridColumns),
      errorMessage: data.dec(_f$errorMessage),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin MangaReaderStateMappable {
  MangaReaderStateCopyWith<MangaReaderState, MangaReaderState, MangaReaderState>
  get copyWith =>
      _MangaReaderStateCopyWithImpl<MangaReaderState, MangaReaderState>(
        this as MangaReaderState,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return MangaReaderStateMapper.ensureInitialized().stringifyValue(
      this as MangaReaderState,
    );
  }

  @override
  bool operator ==(Object other) {
    return MangaReaderStateMapper.ensureInitialized().equalsValue(
      this as MangaReaderState,
      other,
    );
  }

  @override
  int get hashCode {
    return MangaReaderStateMapper.ensureInitialized().hashValue(
      this as MangaReaderState,
    );
  }
}

extension MangaReaderStateValueCopy<$R, $Out>
    on ObjectCopyWith<$R, MangaReaderState, $Out> {
  MangaReaderStateCopyWith<$R, MangaReaderState, $Out>
  get $asMangaReaderState =>
      $base.as((v, t, t2) => _MangaReaderStateCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class MangaReaderStateCopyWith<$R, $In extends MangaReaderState, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<
    $R,
    ComicPageBookmark,
    ObjectCopyWith<$R, ComicPageBookmark, ComicPageBookmark>
  >
  get bookmarks;
  $R call({
    String? title,
    bool? isLoading,
    int? currentPage,
    List<ComicPageBookmark>? bookmarks,
    Set<int>? wideSpreadPages,
    int? pageGridColumns,
    String? errorMessage,
  });
  MangaReaderStateCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _MangaReaderStateCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, MangaReaderState, $Out>
    implements MangaReaderStateCopyWith<$R, MangaReaderState, $Out> {
  _MangaReaderStateCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<MangaReaderState> $mapper =
      MangaReaderStateMapper.ensureInitialized();
  @override
  ListCopyWith<
    $R,
    ComicPageBookmark,
    ObjectCopyWith<$R, ComicPageBookmark, ComicPageBookmark>
  >
  get bookmarks => ListCopyWith(
    $value.bookmarks,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(bookmarks: v),
  );
  @override
  $R call({
    String? title,
    bool? isLoading,
    int? currentPage,
    List<ComicPageBookmark>? bookmarks,
    Set<int>? wideSpreadPages,
    int? pageGridColumns,
    Object? errorMessage = $none,
  }) => $apply(
    FieldCopyWithData({
      if (title != null) #title: title,
      if (isLoading != null) #isLoading: isLoading,
      if (currentPage != null) #currentPage: currentPage,
      if (bookmarks != null) #bookmarks: bookmarks,
      if (wideSpreadPages != null) #wideSpreadPages: wideSpreadPages,
      if (pageGridColumns != null) #pageGridColumns: pageGridColumns,
      if (errorMessage != $none) #errorMessage: errorMessage,
    }),
  );
  @override
  MangaReaderState $make(CopyWithData data) => MangaReaderState(
    title: data.get(#title, or: $value.title),
    isLoading: data.get(#isLoading, or: $value.isLoading),
    currentPage: data.get(#currentPage, or: $value.currentPage),
    bookmarks: data.get(#bookmarks, or: $value.bookmarks),
    wideSpreadPages: data.get(#wideSpreadPages, or: $value.wideSpreadPages),
    pageGridColumns: data.get(#pageGridColumns, or: $value.pageGridColumns),
    errorMessage: data.get(#errorMessage, or: $value.errorMessage),
  );

  @override
  MangaReaderStateCopyWith<$R2, MangaReaderState, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _MangaReaderStateCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

