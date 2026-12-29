// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'share_target_model.dart';

class ShareTargetStateMapper extends ClassMapperBase<ShareTargetState> {
  ShareTargetStateMapper._();

  static ShareTargetStateMapper? _instance;
  static ShareTargetStateMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ShareTargetStateMapper._());
      VaultFolderNodeMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'ShareTargetState';

  static String? _$selectedBoxId(ShareTargetState v) => v.selectedBoxId;
  static const Field<ShareTargetState, String> _f$selectedBoxId = Field(
    'selectedBoxId',
    _$selectedBoxId,
    opt: true,
  );
  static String? _$selectedFolderId(ShareTargetState v) => v.selectedFolderId;
  static const Field<ShareTargetState, String> _f$selectedFolderId = Field(
    'selectedFolderId',
    _$selectedFolderId,
    opt: true,
  );
  static String _$selectedFolderLabel(ShareTargetState v) =>
      v.selectedFolderLabel;
  static const Field<ShareTargetState, String> _f$selectedFolderLabel = Field(
    'selectedFolderLabel',
    _$selectedFolderLabel,
    opt: true,
    def: 'Root',
  );
  static List<VaultFolderNode> _$folderTree(ShareTargetState v) => v.folderTree;
  static const Field<ShareTargetState, List<VaultFolderNode>> _f$folderTree =
      Field('folderTree', _$folderTree, opt: true, def: const []);
  static bool _$folderPickerOpen(ShareTargetState v) => v.folderPickerOpen;
  static const Field<ShareTargetState, bool> _f$folderPickerOpen = Field(
    'folderPickerOpen',
    _$folderPickerOpen,
    opt: true,
    def: false,
  );
  static bool _$isUnlocking(ShareTargetState v) => v.isUnlocking;
  static const Field<ShareTargetState, bool> _f$isUnlocking = Field(
    'isUnlocking',
    _$isUnlocking,
    opt: true,
    def: false,
  );
  static bool _$isSaving(ShareTargetState v) => v.isSaving;
  static const Field<ShareTargetState, bool> _f$isSaving = Field(
    'isSaving',
    _$isSaving,
    opt: true,
    def: false,
  );
  static int _$savedCount(ShareTargetState v) => v.savedCount;
  static const Field<ShareTargetState, int> _f$savedCount = Field(
    'savedCount',
    _$savedCount,
    opt: true,
    def: 0,
  );
  static String? _$error(ShareTargetState v) => v.error;
  static const Field<ShareTargetState, String> _f$error = Field(
    'error',
    _$error,
    opt: true,
  );

  @override
  final MappableFields<ShareTargetState> fields = const {
    #selectedBoxId: _f$selectedBoxId,
    #selectedFolderId: _f$selectedFolderId,
    #selectedFolderLabel: _f$selectedFolderLabel,
    #folderTree: _f$folderTree,
    #folderPickerOpen: _f$folderPickerOpen,
    #isUnlocking: _f$isUnlocking,
    #isSaving: _f$isSaving,
    #savedCount: _f$savedCount,
    #error: _f$error,
  };

  static ShareTargetState _instantiate(DecodingData data) {
    return ShareTargetState(
      selectedBoxId: data.dec(_f$selectedBoxId),
      selectedFolderId: data.dec(_f$selectedFolderId),
      selectedFolderLabel: data.dec(_f$selectedFolderLabel),
      folderTree: data.dec(_f$folderTree),
      folderPickerOpen: data.dec(_f$folderPickerOpen),
      isUnlocking: data.dec(_f$isUnlocking),
      isSaving: data.dec(_f$isSaving),
      savedCount: data.dec(_f$savedCount),
      error: data.dec(_f$error),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin ShareTargetStateMappable {
  ShareTargetStateCopyWith<ShareTargetState, ShareTargetState, ShareTargetState>
  get copyWith =>
      _ShareTargetStateCopyWithImpl<ShareTargetState, ShareTargetState>(
        this as ShareTargetState,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return ShareTargetStateMapper.ensureInitialized().stringifyValue(
      this as ShareTargetState,
    );
  }

  @override
  bool operator ==(Object other) {
    return ShareTargetStateMapper.ensureInitialized().equalsValue(
      this as ShareTargetState,
      other,
    );
  }

  @override
  int get hashCode {
    return ShareTargetStateMapper.ensureInitialized().hashValue(
      this as ShareTargetState,
    );
  }
}

extension ShareTargetStateValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ShareTargetState, $Out> {
  ShareTargetStateCopyWith<$R, ShareTargetState, $Out>
  get $asShareTargetState =>
      $base.as((v, t, t2) => _ShareTargetStateCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class ShareTargetStateCopyWith<$R, $In extends ShareTargetState, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<
    $R,
    VaultFolderNode,
    VaultFolderNodeCopyWith<$R, VaultFolderNode, VaultFolderNode>
  >
  get folderTree;
  $R call({
    String? selectedBoxId,
    String? selectedFolderId,
    String? selectedFolderLabel,
    List<VaultFolderNode>? folderTree,
    bool? folderPickerOpen,
    bool? isUnlocking,
    bool? isSaving,
    int? savedCount,
    String? error,
  });
  ShareTargetStateCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ShareTargetStateCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ShareTargetState, $Out>
    implements ShareTargetStateCopyWith<$R, ShareTargetState, $Out> {
  _ShareTargetStateCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ShareTargetState> $mapper =
      ShareTargetStateMapper.ensureInitialized();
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
  $R call({
    Object? selectedBoxId = $none,
    Object? selectedFolderId = $none,
    String? selectedFolderLabel,
    List<VaultFolderNode>? folderTree,
    bool? folderPickerOpen,
    bool? isUnlocking,
    bool? isSaving,
    int? savedCount,
    Object? error = $none,
  }) => $apply(
    FieldCopyWithData({
      if (selectedBoxId != $none) #selectedBoxId: selectedBoxId,
      if (selectedFolderId != $none) #selectedFolderId: selectedFolderId,
      if (selectedFolderLabel != null)
        #selectedFolderLabel: selectedFolderLabel,
      if (folderTree != null) #folderTree: folderTree,
      if (folderPickerOpen != null) #folderPickerOpen: folderPickerOpen,
      if (isUnlocking != null) #isUnlocking: isUnlocking,
      if (isSaving != null) #isSaving: isSaving,
      if (savedCount != null) #savedCount: savedCount,
      if (error != $none) #error: error,
    }),
  );
  @override
  ShareTargetState $make(CopyWithData data) => ShareTargetState(
    selectedBoxId: data.get(#selectedBoxId, or: $value.selectedBoxId),
    selectedFolderId: data.get(#selectedFolderId, or: $value.selectedFolderId),
    selectedFolderLabel: data.get(
      #selectedFolderLabel,
      or: $value.selectedFolderLabel,
    ),
    folderTree: data.get(#folderTree, or: $value.folderTree),
    folderPickerOpen: data.get(#folderPickerOpen, or: $value.folderPickerOpen),
    isUnlocking: data.get(#isUnlocking, or: $value.isUnlocking),
    isSaving: data.get(#isSaving, or: $value.isSaving),
    savedCount: data.get(#savedCount, or: $value.savedCount),
    error: data.get(#error, or: $value.error),
  );

  @override
  ShareTargetStateCopyWith<$R2, ShareTargetState, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ShareTargetStateCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

