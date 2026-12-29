// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'photo_viewer_model.dart';

class PhotoViewerStateMapper extends ClassMapperBase<PhotoViewerState> {
  PhotoViewerStateMapper._();

  static PhotoViewerStateMapper? _instance;
  static PhotoViewerStateMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = PhotoViewerStateMapper._());
      VaultItemMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'PhotoViewerState';

  static List<VaultItem> _$photos(PhotoViewerState v) => v.photos;
  static const Field<PhotoViewerState, List<VaultItem>> _f$photos = Field(
    'photos',
    _$photos,
  );
  static int _$currentIndex(PhotoViewerState v) => v.currentIndex;
  static const Field<PhotoViewerState, int> _f$currentIndex = Field(
    'currentIndex',
    _$currentIndex,
  );
  static List<String> _$currentCollectionNames(PhotoViewerState v) =>
      v.currentCollectionNames;
  static const Field<PhotoViewerState, List<String>> _f$currentCollectionNames =
      Field(
        'currentCollectionNames',
        _$currentCollectionNames,
        opt: true,
        def: const [],
      );
  static bool _$showChrome(PhotoViewerState v) => v.showChrome;
  static const Field<PhotoViewerState, bool> _f$showChrome = Field(
    'showChrome',
    _$showChrome,
    opt: true,
    def: true,
  );
  static bool _$isSharing(PhotoViewerState v) => v.isSharing;
  static const Field<PhotoViewerState, bool> _f$isSharing = Field(
    'isSharing',
    _$isSharing,
    opt: true,
    def: false,
  );
  static int _$rotationQuarterTurns(PhotoViewerState v) =>
      v.rotationQuarterTurns;
  static const Field<PhotoViewerState, int> _f$rotationQuarterTurns = Field(
    'rotationQuarterTurns',
    _$rotationQuarterTurns,
    opt: true,
    def: 0,
  );
  static bool _$isSlideshowPlaying(PhotoViewerState v) => v.isSlideshowPlaying;
  static const Field<PhotoViewerState, bool> _f$isSlideshowPlaying = Field(
    'isSlideshowPlaying',
    _$isSlideshowPlaying,
    opt: true,
    def: false,
  );

  @override
  final MappableFields<PhotoViewerState> fields = const {
    #photos: _f$photos,
    #currentIndex: _f$currentIndex,
    #currentCollectionNames: _f$currentCollectionNames,
    #showChrome: _f$showChrome,
    #isSharing: _f$isSharing,
    #rotationQuarterTurns: _f$rotationQuarterTurns,
    #isSlideshowPlaying: _f$isSlideshowPlaying,
  };

  static PhotoViewerState _instantiate(DecodingData data) {
    return PhotoViewerState(
      photos: data.dec(_f$photos),
      currentIndex: data.dec(_f$currentIndex),
      currentCollectionNames: data.dec(_f$currentCollectionNames),
      showChrome: data.dec(_f$showChrome),
      isSharing: data.dec(_f$isSharing),
      rotationQuarterTurns: data.dec(_f$rotationQuarterTurns),
      isSlideshowPlaying: data.dec(_f$isSlideshowPlaying),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin PhotoViewerStateMappable {
  PhotoViewerStateCopyWith<PhotoViewerState, PhotoViewerState, PhotoViewerState>
  get copyWith =>
      _PhotoViewerStateCopyWithImpl<PhotoViewerState, PhotoViewerState>(
        this as PhotoViewerState,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return PhotoViewerStateMapper.ensureInitialized().stringifyValue(
      this as PhotoViewerState,
    );
  }

  @override
  bool operator ==(Object other) {
    return PhotoViewerStateMapper.ensureInitialized().equalsValue(
      this as PhotoViewerState,
      other,
    );
  }

  @override
  int get hashCode {
    return PhotoViewerStateMapper.ensureInitialized().hashValue(
      this as PhotoViewerState,
    );
  }
}

extension PhotoViewerStateValueCopy<$R, $Out>
    on ObjectCopyWith<$R, PhotoViewerState, $Out> {
  PhotoViewerStateCopyWith<$R, PhotoViewerState, $Out>
  get $asPhotoViewerState =>
      $base.as((v, t, t2) => _PhotoViewerStateCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class PhotoViewerStateCopyWith<$R, $In extends PhotoViewerState, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, VaultItem, VaultItemCopyWith<$R, VaultItem, VaultItem>>
  get photos;
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>>
  get currentCollectionNames;
  $R call({
    List<VaultItem>? photos,
    int? currentIndex,
    List<String>? currentCollectionNames,
    bool? showChrome,
    bool? isSharing,
    int? rotationQuarterTurns,
    bool? isSlideshowPlaying,
  });
  PhotoViewerStateCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _PhotoViewerStateCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, PhotoViewerState, $Out>
    implements PhotoViewerStateCopyWith<$R, PhotoViewerState, $Out> {
  _PhotoViewerStateCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<PhotoViewerState> $mapper =
      PhotoViewerStateMapper.ensureInitialized();
  @override
  ListCopyWith<$R, VaultItem, VaultItemCopyWith<$R, VaultItem, VaultItem>>
  get photos => ListCopyWith(
    $value.photos,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(photos: v),
  );
  @override
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>>
  get currentCollectionNames => ListCopyWith(
    $value.currentCollectionNames,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(currentCollectionNames: v),
  );
  @override
  $R call({
    List<VaultItem>? photos,
    int? currentIndex,
    List<String>? currentCollectionNames,
    bool? showChrome,
    bool? isSharing,
    int? rotationQuarterTurns,
    bool? isSlideshowPlaying,
  }) => $apply(
    FieldCopyWithData({
      if (photos != null) #photos: photos,
      if (currentIndex != null) #currentIndex: currentIndex,
      if (currentCollectionNames != null)
        #currentCollectionNames: currentCollectionNames,
      if (showChrome != null) #showChrome: showChrome,
      if (isSharing != null) #isSharing: isSharing,
      if (rotationQuarterTurns != null)
        #rotationQuarterTurns: rotationQuarterTurns,
      if (isSlideshowPlaying != null) #isSlideshowPlaying: isSlideshowPlaying,
    }),
  );
  @override
  PhotoViewerState $make(CopyWithData data) => PhotoViewerState(
    photos: data.get(#photos, or: $value.photos),
    currentIndex: data.get(#currentIndex, or: $value.currentIndex),
    currentCollectionNames: data.get(
      #currentCollectionNames,
      or: $value.currentCollectionNames,
    ),
    showChrome: data.get(#showChrome, or: $value.showChrome),
    isSharing: data.get(#isSharing, or: $value.isSharing),
    rotationQuarterTurns: data.get(
      #rotationQuarterTurns,
      or: $value.rotationQuarterTurns,
    ),
    isSlideshowPlaying: data.get(
      #isSlideshowPlaying,
      or: $value.isSlideshowPlaying,
    ),
  );

  @override
  PhotoViewerStateCopyWith<$R2, PhotoViewerState, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _PhotoViewerStateCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

