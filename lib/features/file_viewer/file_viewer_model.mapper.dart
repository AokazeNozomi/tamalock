// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'file_viewer_model.dart';

class FileViewerStateMapper extends ClassMapperBase<FileViewerState> {
  FileViewerStateMapper._();

  static FileViewerStateMapper? _instance;
  static FileViewerStateMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = FileViewerStateMapper._());
      VaultItemMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'FileViewerState';

  static VaultItem _$item(FileViewerState v) => v.item;
  static const Field<FileViewerState, VaultItem> _f$item = Field(
    'item',
    _$item,
  );
  static FileViewerMode _$mode(FileViewerState v) => v.mode;
  static const Field<FileViewerState, FileViewerMode> _f$mode = Field(
    'mode',
    _$mode,
  );
  static bool _$isLoading(FileViewerState v) => v.isLoading;
  static const Field<FileViewerState, bool> _f$isLoading = Field(
    'isLoading',
    _$isLoading,
    opt: true,
    def: true,
  );
  static bool _$showRaw(FileViewerState v) => v.showRaw;
  static const Field<FileViewerState, bool> _f$showRaw = Field(
    'showRaw',
    _$showRaw,
    opt: true,
    def: false,
  );
  static bool _$wordWrap(FileViewerState v) => v.wordWrap;
  static const Field<FileViewerState, bool> _f$wordWrap = Field(
    'wordWrap',
    _$wordWrap,
    opt: true,
    def: true,
  );
  static SvgBackdropStyle _$svgBackdrop(FileViewerState v) => v.svgBackdrop;
  static const Field<FileViewerState, SvgBackdropStyle> _f$svgBackdrop = Field(
    'svgBackdrop',
    _$svgBackdrop,
    opt: true,
    def: SvgBackdropStyle.checkerboard,
  );
  static String? _$textContent(FileViewerState v) => v.textContent;
  static const Field<FileViewerState, String> _f$textContent = Field(
    'textContent',
    _$textContent,
    opt: true,
  );
  static String? _$renderedHtml(FileViewerState v) => v.renderedHtml;
  static const Field<FileViewerState, String> _f$renderedHtml = Field(
    'renderedHtml',
    _$renderedHtml,
    opt: true,
  );
  static Uint8List? _$sanitizedSvgBytes(FileViewerState v) =>
      v.sanitizedSvgBytes;
  static const Field<FileViewerState, Uint8List> _f$sanitizedSvgBytes = Field(
    'sanitizedSvgBytes',
    _$sanitizedSvgBytes,
    opt: true,
  );
  static List<List<String>> _$csvRows(FileViewerState v) => v.csvRows;
  static const Field<FileViewerState, List<List<String>>> _f$csvRows = Field(
    'csvRows',
    _$csvRows,
    opt: true,
    def: const [],
  );
  static bool _$findVisible(FileViewerState v) => v.findVisible;
  static const Field<FileViewerState, bool> _f$findVisible = Field(
    'findVisible',
    _$findVisible,
    opt: true,
    def: false,
  );
  static String _$findQuery(FileViewerState v) => v.findQuery;
  static const Field<FileViewerState, String> _f$findQuery = Field(
    'findQuery',
    _$findQuery,
    opt: true,
    def: '',
  );
  static List<int> _$matchOffsets(FileViewerState v) => v.matchOffsets;
  static const Field<FileViewerState, List<int>> _f$matchOffsets = Field(
    'matchOffsets',
    _$matchOffsets,
    opt: true,
    def: const [],
  );
  static int _$activeMatchIndex(FileViewerState v) => v.activeMatchIndex;
  static const Field<FileViewerState, int> _f$activeMatchIndex = Field(
    'activeMatchIndex',
    _$activeMatchIndex,
    opt: true,
    def: 0,
  );
  static bool _$exceedsPreviewLimit(FileViewerState v) => v.exceedsPreviewLimit;
  static const Field<FileViewerState, bool> _f$exceedsPreviewLimit = Field(
    'exceedsPreviewLimit',
    _$exceedsPreviewLimit,
    opt: true,
    def: false,
  );
  static String? _$errorMessage(FileViewerState v) => v.errorMessage;
  static const Field<FileViewerState, String> _f$errorMessage = Field(
    'errorMessage',
    _$errorMessage,
    opt: true,
  );

  @override
  final MappableFields<FileViewerState> fields = const {
    #item: _f$item,
    #mode: _f$mode,
    #isLoading: _f$isLoading,
    #showRaw: _f$showRaw,
    #wordWrap: _f$wordWrap,
    #svgBackdrop: _f$svgBackdrop,
    #textContent: _f$textContent,
    #renderedHtml: _f$renderedHtml,
    #sanitizedSvgBytes: _f$sanitizedSvgBytes,
    #csvRows: _f$csvRows,
    #findVisible: _f$findVisible,
    #findQuery: _f$findQuery,
    #matchOffsets: _f$matchOffsets,
    #activeMatchIndex: _f$activeMatchIndex,
    #exceedsPreviewLimit: _f$exceedsPreviewLimit,
    #errorMessage: _f$errorMessage,
  };

  static FileViewerState _instantiate(DecodingData data) {
    return FileViewerState(
      item: data.dec(_f$item),
      mode: data.dec(_f$mode),
      isLoading: data.dec(_f$isLoading),
      showRaw: data.dec(_f$showRaw),
      wordWrap: data.dec(_f$wordWrap),
      svgBackdrop: data.dec(_f$svgBackdrop),
      textContent: data.dec(_f$textContent),
      renderedHtml: data.dec(_f$renderedHtml),
      sanitizedSvgBytes: data.dec(_f$sanitizedSvgBytes),
      csvRows: data.dec(_f$csvRows),
      findVisible: data.dec(_f$findVisible),
      findQuery: data.dec(_f$findQuery),
      matchOffsets: data.dec(_f$matchOffsets),
      activeMatchIndex: data.dec(_f$activeMatchIndex),
      exceedsPreviewLimit: data.dec(_f$exceedsPreviewLimit),
      errorMessage: data.dec(_f$errorMessage),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin FileViewerStateMappable {
  FileViewerStateCopyWith<FileViewerState, FileViewerState, FileViewerState>
  get copyWith =>
      _FileViewerStateCopyWithImpl<FileViewerState, FileViewerState>(
        this as FileViewerState,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return FileViewerStateMapper.ensureInitialized().stringifyValue(
      this as FileViewerState,
    );
  }

  @override
  bool operator ==(Object other) {
    return FileViewerStateMapper.ensureInitialized().equalsValue(
      this as FileViewerState,
      other,
    );
  }

  @override
  int get hashCode {
    return FileViewerStateMapper.ensureInitialized().hashValue(
      this as FileViewerState,
    );
  }
}

extension FileViewerStateValueCopy<$R, $Out>
    on ObjectCopyWith<$R, FileViewerState, $Out> {
  FileViewerStateCopyWith<$R, FileViewerState, $Out> get $asFileViewerState =>
      $base.as((v, t, t2) => _FileViewerStateCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class FileViewerStateCopyWith<$R, $In extends FileViewerState, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  VaultItemCopyWith<$R, VaultItem, VaultItem> get item;
  ListCopyWith<$R, List<String>, ObjectCopyWith<$R, List<String>, List<String>>>
  get csvRows;
  ListCopyWith<$R, int, ObjectCopyWith<$R, int, int>> get matchOffsets;
  $R call({
    VaultItem? item,
    FileViewerMode? mode,
    bool? isLoading,
    bool? showRaw,
    bool? wordWrap,
    SvgBackdropStyle? svgBackdrop,
    String? textContent,
    String? renderedHtml,
    Uint8List? sanitizedSvgBytes,
    List<List<String>>? csvRows,
    bool? findVisible,
    String? findQuery,
    List<int>? matchOffsets,
    int? activeMatchIndex,
    bool? exceedsPreviewLimit,
    String? errorMessage,
  });
  FileViewerStateCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _FileViewerStateCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, FileViewerState, $Out>
    implements FileViewerStateCopyWith<$R, FileViewerState, $Out> {
  _FileViewerStateCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<FileViewerState> $mapper =
      FileViewerStateMapper.ensureInitialized();
  @override
  VaultItemCopyWith<$R, VaultItem, VaultItem> get item =>
      $value.item.copyWith.$chain((v) => call(item: v));
  @override
  ListCopyWith<$R, List<String>, ObjectCopyWith<$R, List<String>, List<String>>>
  get csvRows => ListCopyWith(
    $value.csvRows,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(csvRows: v),
  );
  @override
  ListCopyWith<$R, int, ObjectCopyWith<$R, int, int>> get matchOffsets =>
      ListCopyWith(
        $value.matchOffsets,
        (v, t) => ObjectCopyWith(v, $identity, t),
        (v) => call(matchOffsets: v),
      );
  @override
  $R call({
    VaultItem? item,
    FileViewerMode? mode,
    bool? isLoading,
    bool? showRaw,
    bool? wordWrap,
    SvgBackdropStyle? svgBackdrop,
    Object? textContent = $none,
    Object? renderedHtml = $none,
    Object? sanitizedSvgBytes = $none,
    List<List<String>>? csvRows,
    bool? findVisible,
    String? findQuery,
    List<int>? matchOffsets,
    int? activeMatchIndex,
    bool? exceedsPreviewLimit,
    Object? errorMessage = $none,
  }) => $apply(
    FieldCopyWithData({
      if (item != null) #item: item,
      if (mode != null) #mode: mode,
      if (isLoading != null) #isLoading: isLoading,
      if (showRaw != null) #showRaw: showRaw,
      if (wordWrap != null) #wordWrap: wordWrap,
      if (svgBackdrop != null) #svgBackdrop: svgBackdrop,
      if (textContent != $none) #textContent: textContent,
      if (renderedHtml != $none) #renderedHtml: renderedHtml,
      if (sanitizedSvgBytes != $none) #sanitizedSvgBytes: sanitizedSvgBytes,
      if (csvRows != null) #csvRows: csvRows,
      if (findVisible != null) #findVisible: findVisible,
      if (findQuery != null) #findQuery: findQuery,
      if (matchOffsets != null) #matchOffsets: matchOffsets,
      if (activeMatchIndex != null) #activeMatchIndex: activeMatchIndex,
      if (exceedsPreviewLimit != null)
        #exceedsPreviewLimit: exceedsPreviewLimit,
      if (errorMessage != $none) #errorMessage: errorMessage,
    }),
  );
  @override
  FileViewerState $make(CopyWithData data) => FileViewerState(
    item: data.get(#item, or: $value.item),
    mode: data.get(#mode, or: $value.mode),
    isLoading: data.get(#isLoading, or: $value.isLoading),
    showRaw: data.get(#showRaw, or: $value.showRaw),
    wordWrap: data.get(#wordWrap, or: $value.wordWrap),
    svgBackdrop: data.get(#svgBackdrop, or: $value.svgBackdrop),
    textContent: data.get(#textContent, or: $value.textContent),
    renderedHtml: data.get(#renderedHtml, or: $value.renderedHtml),
    sanitizedSvgBytes: data.get(
      #sanitizedSvgBytes,
      or: $value.sanitizedSvgBytes,
    ),
    csvRows: data.get(#csvRows, or: $value.csvRows),
    findVisible: data.get(#findVisible, or: $value.findVisible),
    findQuery: data.get(#findQuery, or: $value.findQuery),
    matchOffsets: data.get(#matchOffsets, or: $value.matchOffsets),
    activeMatchIndex: data.get(#activeMatchIndex, or: $value.activeMatchIndex),
    exceedsPreviewLimit: data.get(
      #exceedsPreviewLimit,
      or: $value.exceedsPreviewLimit,
    ),
    errorMessage: data.get(#errorMessage, or: $value.errorMessage),
  );

  @override
  FileViewerStateCopyWith<$R2, FileViewerState, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _FileViewerStateCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

