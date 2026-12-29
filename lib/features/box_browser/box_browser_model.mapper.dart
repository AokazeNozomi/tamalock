// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'box_browser_model.dart';

class FolderCrumbMapper extends ClassMapperBase<FolderCrumb> {
  FolderCrumbMapper._();

  static FolderCrumbMapper? _instance;
  static FolderCrumbMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = FolderCrumbMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'FolderCrumb';

  static String _$id(FolderCrumb v) => v.id;
  static const Field<FolderCrumb, String> _f$id = Field('id', _$id);
  static String _$name(FolderCrumb v) => v.name;
  static const Field<FolderCrumb, String> _f$name = Field('name', _$name);

  @override
  final MappableFields<FolderCrumb> fields = const {#id: _f$id, #name: _f$name};

  static FolderCrumb _instantiate(DecodingData data) {
    return FolderCrumb(id: data.dec(_f$id), name: data.dec(_f$name));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin FolderCrumbMappable {
  FolderCrumbCopyWith<FolderCrumb, FolderCrumb, FolderCrumb> get copyWith =>
      _FolderCrumbCopyWithImpl<FolderCrumb, FolderCrumb>(
        this as FolderCrumb,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return FolderCrumbMapper.ensureInitialized().stringifyValue(
      this as FolderCrumb,
    );
  }

  @override
  bool operator ==(Object other) {
    return FolderCrumbMapper.ensureInitialized().equalsValue(
      this as FolderCrumb,
      other,
    );
  }

  @override
  int get hashCode {
    return FolderCrumbMapper.ensureInitialized().hashValue(this as FolderCrumb);
  }
}

extension FolderCrumbValueCopy<$R, $Out>
    on ObjectCopyWith<$R, FolderCrumb, $Out> {
  FolderCrumbCopyWith<$R, FolderCrumb, $Out> get $asFolderCrumb =>
      $base.as((v, t, t2) => _FolderCrumbCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class FolderCrumbCopyWith<$R, $In extends FolderCrumb, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? id, String? name});
  FolderCrumbCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _FolderCrumbCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, FolderCrumb, $Out>
    implements FolderCrumbCopyWith<$R, FolderCrumb, $Out> {
  _FolderCrumbCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<FolderCrumb> $mapper =
      FolderCrumbMapper.ensureInitialized();
  @override
  $R call({String? id, String? name}) => $apply(
    FieldCopyWithData({if (id != null) #id: id, if (name != null) #name: name}),
  );
  @override
  FolderCrumb $make(CopyWithData data) => FolderCrumb(
    id: data.get(#id, or: $value.id),
    name: data.get(#name, or: $value.name),
  );

  @override
  FolderCrumbCopyWith<$R2, FolderCrumb, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _FolderCrumbCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class BoxBrowserStateMapper extends ClassMapperBase<BoxBrowserState> {
  BoxBrowserStateMapper._();

  static BoxBrowserStateMapper? _instance;
  static BoxBrowserStateMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = BoxBrowserStateMapper._());
      VaultItemMapper.ensureInitialized();
      FolderCrumbMapper.ensureInitialized();
      VaultFolderNodeMapper.ensureInitialized();
      VaultCollectionMapper.ensureInitialized();
      VaultItemKindMapper.ensureInitialized();
      BrowserSortModeMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'BoxBrowserState';

  static List<VaultItem> _$items(BoxBrowserState v) => v.items;
  static const Field<BoxBrowserState, List<VaultItem>> _f$items = Field(
    'items',
    _$items,
    opt: true,
    def: const [],
  );
  static List<FolderCrumb> _$folderStack(BoxBrowserState v) => v.folderStack;
  static const Field<BoxBrowserState, List<FolderCrumb>> _f$folderStack = Field(
    'folderStack',
    _$folderStack,
    opt: true,
    def: const [],
  );
  static List<VaultFolderNode> _$folderTree(BoxBrowserState v) => v.folderTree;
  static const Field<BoxBrowserState, List<VaultFolderNode>> _f$folderTree =
      Field('folderTree', _$folderTree, opt: true, def: const []);
  static List<VaultCollection> _$collections(BoxBrowserState v) =>
      v.collections;
  static const Field<BoxBrowserState, List<VaultCollection>> _f$collections =
      Field('collections', _$collections, opt: true, def: const []);
  static Set<String> _$selectedIds(BoxBrowserState v) => v.selectedIds;
  static const Field<BoxBrowserState, Set<String>> _f$selectedIds = Field(
    'selectedIds',
    _$selectedIds,
    opt: true,
    def: const {},
  );
  static String? _$activeCollectionId(BoxBrowserState v) =>
      v.activeCollectionId;
  static const Field<BoxBrowserState, String> _f$activeCollectionId = Field(
    'activeCollectionId',
    _$activeCollectionId,
    opt: true,
  );
  static VaultItemKind? _$typeFilter(BoxBrowserState v) => v.typeFilter;
  static const Field<BoxBrowserState, VaultItemKind> _f$typeFilter = Field(
    'typeFilter',
    _$typeFilter,
    opt: true,
  );
  static BrowserSortMode _$sortMode(BoxBrowserState v) => v.sortMode;
  static const Field<BoxBrowserState, BrowserSortMode> _f$sortMode = Field(
    'sortMode',
    _$sortMode,
    opt: true,
    def: BrowserSortMode.newest,
  );
  static String _$searchQuery(BoxBrowserState v) => v.searchQuery;
  static const Field<BoxBrowserState, String> _f$searchQuery = Field(
    'searchQuery',
    _$searchQuery,
    opt: true,
    def: '',
  );
  static bool _$searchExpanded(BoxBrowserState v) => v.searchExpanded;
  static const Field<BoxBrowserState, bool> _f$searchExpanded = Field(
    'searchExpanded',
    _$searchExpanded,
    opt: true,
    def: false,
  );
  static List<VaultItem> _$searchResults(BoxBrowserState v) => v.searchResults;
  static const Field<BoxBrowserState, List<VaultItem>> _f$searchResults = Field(
    'searchResults',
    _$searchResults,
    opt: true,
    def: const [],
  );
  static Map<String, List<String>> _$searchResultFolderPaths(
    BoxBrowserState v,
  ) => v.searchResultFolderPaths;
  static const Field<BoxBrowserState, Map<String, List<String>>>
  _f$searchResultFolderPaths = Field(
    'searchResultFolderPaths',
    _$searchResultFolderPaths,
    opt: true,
    def: const {},
  );
  static bool _$isLoading(BoxBrowserState v) => v.isLoading;
  static const Field<BoxBrowserState, bool> _f$isLoading = Field(
    'isLoading',
    _$isLoading,
    opt: true,
    def: true,
  );
  static String? _$errorMessage(BoxBrowserState v) => v.errorMessage;
  static const Field<BoxBrowserState, String> _f$errorMessage = Field(
    'errorMessage',
    _$errorMessage,
    opt: true,
  );
  static int _$folderTransitionDirection(BoxBrowserState v) =>
      v.folderTransitionDirection;
  static const Field<BoxBrowserState, int> _f$folderTransitionDirection = Field(
    'folderTransitionDirection',
    _$folderTransitionDirection,
    opt: true,
    def: 0,
  );

  @override
  final MappableFields<BoxBrowserState> fields = const {
    #items: _f$items,
    #folderStack: _f$folderStack,
    #folderTree: _f$folderTree,
    #collections: _f$collections,
    #selectedIds: _f$selectedIds,
    #activeCollectionId: _f$activeCollectionId,
    #typeFilter: _f$typeFilter,
    #sortMode: _f$sortMode,
    #searchQuery: _f$searchQuery,
    #searchExpanded: _f$searchExpanded,
    #searchResults: _f$searchResults,
    #searchResultFolderPaths: _f$searchResultFolderPaths,
    #isLoading: _f$isLoading,
    #errorMessage: _f$errorMessage,
    #folderTransitionDirection: _f$folderTransitionDirection,
  };

  static BoxBrowserState _instantiate(DecodingData data) {
    return BoxBrowserState(
      items: data.dec(_f$items),
      folderStack: data.dec(_f$folderStack),
      folderTree: data.dec(_f$folderTree),
      collections: data.dec(_f$collections),
      selectedIds: data.dec(_f$selectedIds),
      activeCollectionId: data.dec(_f$activeCollectionId),
      typeFilter: data.dec(_f$typeFilter),
      sortMode: data.dec(_f$sortMode),
      searchQuery: data.dec(_f$searchQuery),
      searchExpanded: data.dec(_f$searchExpanded),
      searchResults: data.dec(_f$searchResults),
      searchResultFolderPaths: data.dec(_f$searchResultFolderPaths),
      isLoading: data.dec(_f$isLoading),
      errorMessage: data.dec(_f$errorMessage),
      folderTransitionDirection: data.dec(_f$folderTransitionDirection),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin BoxBrowserStateMappable {
  BoxBrowserStateCopyWith<BoxBrowserState, BoxBrowserState, BoxBrowserState>
  get copyWith =>
      _BoxBrowserStateCopyWithImpl<BoxBrowserState, BoxBrowserState>(
        this as BoxBrowserState,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return BoxBrowserStateMapper.ensureInitialized().stringifyValue(
      this as BoxBrowserState,
    );
  }

  @override
  bool operator ==(Object other) {
    return BoxBrowserStateMapper.ensureInitialized().equalsValue(
      this as BoxBrowserState,
      other,
    );
  }

  @override
  int get hashCode {
    return BoxBrowserStateMapper.ensureInitialized().hashValue(
      this as BoxBrowserState,
    );
  }
}

extension BoxBrowserStateValueCopy<$R, $Out>
    on ObjectCopyWith<$R, BoxBrowserState, $Out> {
  BoxBrowserStateCopyWith<$R, BoxBrowserState, $Out> get $asBoxBrowserState =>
      $base.as((v, t, t2) => _BoxBrowserStateCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class BoxBrowserStateCopyWith<$R, $In extends BoxBrowserState, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, VaultItem, VaultItemCopyWith<$R, VaultItem, VaultItem>>
  get items;
  ListCopyWith<
    $R,
    FolderCrumb,
    FolderCrumbCopyWith<$R, FolderCrumb, FolderCrumb>
  >
  get folderStack;
  ListCopyWith<
    $R,
    VaultFolderNode,
    VaultFolderNodeCopyWith<$R, VaultFolderNode, VaultFolderNode>
  >
  get folderTree;
  ListCopyWith<
    $R,
    VaultCollection,
    VaultCollectionCopyWith<$R, VaultCollection, VaultCollection>
  >
  get collections;
  ListCopyWith<$R, VaultItem, VaultItemCopyWith<$R, VaultItem, VaultItem>>
  get searchResults;
  MapCopyWith<
    $R,
    String,
    List<String>,
    ObjectCopyWith<$R, List<String>, List<String>>
  >
  get searchResultFolderPaths;
  $R call({
    List<VaultItem>? items,
    List<FolderCrumb>? folderStack,
    List<VaultFolderNode>? folderTree,
    List<VaultCollection>? collections,
    Set<String>? selectedIds,
    String? activeCollectionId,
    VaultItemKind? typeFilter,
    BrowserSortMode? sortMode,
    String? searchQuery,
    bool? searchExpanded,
    List<VaultItem>? searchResults,
    Map<String, List<String>>? searchResultFolderPaths,
    bool? isLoading,
    String? errorMessage,
    int? folderTransitionDirection,
  });
  BoxBrowserStateCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _BoxBrowserStateCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, BoxBrowserState, $Out>
    implements BoxBrowserStateCopyWith<$R, BoxBrowserState, $Out> {
  _BoxBrowserStateCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<BoxBrowserState> $mapper =
      BoxBrowserStateMapper.ensureInitialized();
  @override
  ListCopyWith<$R, VaultItem, VaultItemCopyWith<$R, VaultItem, VaultItem>>
  get items => ListCopyWith(
    $value.items,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(items: v),
  );
  @override
  ListCopyWith<
    $R,
    FolderCrumb,
    FolderCrumbCopyWith<$R, FolderCrumb, FolderCrumb>
  >
  get folderStack => ListCopyWith(
    $value.folderStack,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(folderStack: v),
  );
  @override
  ListCopyWith<
    $R,
    VaultFolderNode,
    VaultFolderNodeCopyWith<$R, VaultFolderNode, VaultFolderNode>
  >
  get folderTree => ListCopyWith(
    $value.folderTree,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(folderTree: v),
  );
  @override
  ListCopyWith<
    $R,
    VaultCollection,
    VaultCollectionCopyWith<$R, VaultCollection, VaultCollection>
  >
  get collections => ListCopyWith(
    $value.collections,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(collections: v),
  );
  @override
  ListCopyWith<$R, VaultItem, VaultItemCopyWith<$R, VaultItem, VaultItem>>
  get searchResults => ListCopyWith(
    $value.searchResults,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(searchResults: v),
  );
  @override
  MapCopyWith<
    $R,
    String,
    List<String>,
    ObjectCopyWith<$R, List<String>, List<String>>
  >
  get searchResultFolderPaths => MapCopyWith(
    $value.searchResultFolderPaths,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(searchResultFolderPaths: v),
  );
  @override
  $R call({
    List<VaultItem>? items,
    List<FolderCrumb>? folderStack,
    List<VaultFolderNode>? folderTree,
    List<VaultCollection>? collections,
    Set<String>? selectedIds,
    Object? activeCollectionId = $none,
    Object? typeFilter = $none,
    BrowserSortMode? sortMode,
    String? searchQuery,
    bool? searchExpanded,
    List<VaultItem>? searchResults,
    Map<String, List<String>>? searchResultFolderPaths,
    bool? isLoading,
    Object? errorMessage = $none,
    int? folderTransitionDirection,
  }) => $apply(
    FieldCopyWithData({
      if (items != null) #items: items,
      if (folderStack != null) #folderStack: folderStack,
      if (folderTree != null) #folderTree: folderTree,
      if (collections != null) #collections: collections,
      if (selectedIds != null) #selectedIds: selectedIds,
      if (activeCollectionId != $none) #activeCollectionId: activeCollectionId,
      if (typeFilter != $none) #typeFilter: typeFilter,
      if (sortMode != null) #sortMode: sortMode,
      if (searchQuery != null) #searchQuery: searchQuery,
      if (searchExpanded != null) #searchExpanded: searchExpanded,
      if (searchResults != null) #searchResults: searchResults,
      if (searchResultFolderPaths != null)
        #searchResultFolderPaths: searchResultFolderPaths,
      if (isLoading != null) #isLoading: isLoading,
      if (errorMessage != $none) #errorMessage: errorMessage,
      if (folderTransitionDirection != null)
        #folderTransitionDirection: folderTransitionDirection,
    }),
  );
  @override
  BoxBrowserState $make(CopyWithData data) => BoxBrowserState(
    items: data.get(#items, or: $value.items),
    folderStack: data.get(#folderStack, or: $value.folderStack),
    folderTree: data.get(#folderTree, or: $value.folderTree),
    collections: data.get(#collections, or: $value.collections),
    selectedIds: data.get(#selectedIds, or: $value.selectedIds),
    activeCollectionId: data.get(
      #activeCollectionId,
      or: $value.activeCollectionId,
    ),
    typeFilter: data.get(#typeFilter, or: $value.typeFilter),
    sortMode: data.get(#sortMode, or: $value.sortMode),
    searchQuery: data.get(#searchQuery, or: $value.searchQuery),
    searchExpanded: data.get(#searchExpanded, or: $value.searchExpanded),
    searchResults: data.get(#searchResults, or: $value.searchResults),
    searchResultFolderPaths: data.get(
      #searchResultFolderPaths,
      or: $value.searchResultFolderPaths,
    ),
    isLoading: data.get(#isLoading, or: $value.isLoading),
    errorMessage: data.get(#errorMessage, or: $value.errorMessage),
    folderTransitionDirection: data.get(
      #folderTransitionDirection,
      or: $value.folderTransitionDirection,
    ),
  );

  @override
  BoxBrowserStateCopyWith<$R2, BoxBrowserState, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _BoxBrowserStateCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

