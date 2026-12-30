// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'metadata_log.dart';

class VaultMetaOpKindMapper extends EnumMapper<VaultMetaOpKind> {
  VaultMetaOpKindMapper._();

  static VaultMetaOpKindMapper? _instance;
  static VaultMetaOpKindMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = VaultMetaOpKindMapper._());
    }
    return _instance!;
  }

  static VaultMetaOpKind fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  VaultMetaOpKind decode(dynamic value) {
    switch (value) {
      case 'upsert_folder':
        return VaultMetaOpKind.upsertFolder;
      case 'delete_folder':
        return VaultMetaOpKind.deleteFolder;
      case 'upsert_item':
        return VaultMetaOpKind.upsertItem;
      case 'delete_item':
        return VaultMetaOpKind.deleteItem;
      case 'upsert_collection':
        return VaultMetaOpKind.upsertCollection;
      case 'delete_collection':
        return VaultMetaOpKind.deleteCollection;
      case 'set_item_collections':
        return VaultMetaOpKind.setItemCollections;
      case 'upsert_reading_progress':
        return VaultMetaOpKind.upsertReadingProgress;
      case 'upsert_page_bookmark':
        return VaultMetaOpKind.upsertPageBookmark;
      case 'set_wide_spread_override':
        return VaultMetaOpKind.setWideSpreadOverride;
      case 'upsert_clip_bookmark':
        return VaultMetaOpKind.upsertClipBookmark;
      case 'attach_subtitle_track':
        return VaultMetaOpKind.attachSubtitleTrack;
      case 'set_manual_order':
        return VaultMetaOpKind.setManualOrder;
      case 'upsert_media_progress':
        return VaultMetaOpKind.upsertMediaProgress;
      case 'unknown':
        return VaultMetaOpKind.unknown;
      default:
        return VaultMetaOpKind.values[14];
    }
  }

  @override
  dynamic encode(VaultMetaOpKind self) {
    switch (self) {
      case VaultMetaOpKind.upsertFolder:
        return 'upsert_folder';
      case VaultMetaOpKind.deleteFolder:
        return 'delete_folder';
      case VaultMetaOpKind.upsertItem:
        return 'upsert_item';
      case VaultMetaOpKind.deleteItem:
        return 'delete_item';
      case VaultMetaOpKind.upsertCollection:
        return 'upsert_collection';
      case VaultMetaOpKind.deleteCollection:
        return 'delete_collection';
      case VaultMetaOpKind.setItemCollections:
        return 'set_item_collections';
      case VaultMetaOpKind.upsertReadingProgress:
        return 'upsert_reading_progress';
      case VaultMetaOpKind.upsertPageBookmark:
        return 'upsert_page_bookmark';
      case VaultMetaOpKind.setWideSpreadOverride:
        return 'set_wide_spread_override';
      case VaultMetaOpKind.upsertClipBookmark:
        return 'upsert_clip_bookmark';
      case VaultMetaOpKind.attachSubtitleTrack:
        return 'attach_subtitle_track';
      case VaultMetaOpKind.setManualOrder:
        return 'set_manual_order';
      case VaultMetaOpKind.upsertMediaProgress:
        return 'upsert_media_progress';
      case VaultMetaOpKind.unknown:
        return 'unknown';
    }
  }
}

extension VaultMetaOpKindMapperExtension on VaultMetaOpKind {
  dynamic toValue() {
    VaultMetaOpKindMapper.ensureInitialized();
    return MapperContainer.globals.toValue<VaultMetaOpKind>(this);
  }
}

class HlcTimestampMapper extends ClassMapperBase<HlcTimestamp> {
  HlcTimestampMapper._();

  static HlcTimestampMapper? _instance;
  static HlcTimestampMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = HlcTimestampMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'HlcTimestamp';

  static int _$wallMs(HlcTimestamp v) => v.wallMs;
  static const Field<HlcTimestamp, int> _f$wallMs = Field('wallMs', _$wallMs);
  static int _$counter(HlcTimestamp v) => v.counter;
  static const Field<HlcTimestamp, int> _f$counter = Field(
    'counter',
    _$counter,
  );
  static String _$deviceId(HlcTimestamp v) => v.deviceId;
  static const Field<HlcTimestamp, String> _f$deviceId = Field(
    'deviceId',
    _$deviceId,
    hook: _LowercaseStringHook(),
  );

  @override
  final MappableFields<HlcTimestamp> fields = const {
    #wallMs: _f$wallMs,
    #counter: _f$counter,
    #deviceId: _f$deviceId,
  };

  static HlcTimestamp _instantiate(DecodingData data) {
    return HlcTimestamp(
      wallMs: data.dec(_f$wallMs),
      counter: data.dec(_f$counter),
      deviceId: data.dec(_f$deviceId),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static HlcTimestamp fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<HlcTimestamp>(map);
  }

  static HlcTimestamp fromJson(String json) {
    return ensureInitialized().decodeJson<HlcTimestamp>(json);
  }
}

mixin HlcTimestampMappable {
  String toJson() {
    return HlcTimestampMapper.ensureInitialized().encodeJson<HlcTimestamp>(
      this as HlcTimestamp,
    );
  }

  Map<String, dynamic> toMap() {
    return HlcTimestampMapper.ensureInitialized().encodeMap<HlcTimestamp>(
      this as HlcTimestamp,
    );
  }

  HlcTimestampCopyWith<HlcTimestamp, HlcTimestamp, HlcTimestamp> get copyWith =>
      _HlcTimestampCopyWithImpl<HlcTimestamp, HlcTimestamp>(
        this as HlcTimestamp,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return HlcTimestampMapper.ensureInitialized().stringifyValue(
      this as HlcTimestamp,
    );
  }

  @override
  bool operator ==(Object other) {
    return HlcTimestampMapper.ensureInitialized().equalsValue(
      this as HlcTimestamp,
      other,
    );
  }

  @override
  int get hashCode {
    return HlcTimestampMapper.ensureInitialized().hashValue(
      this as HlcTimestamp,
    );
  }
}

extension HlcTimestampValueCopy<$R, $Out>
    on ObjectCopyWith<$R, HlcTimestamp, $Out> {
  HlcTimestampCopyWith<$R, HlcTimestamp, $Out> get $asHlcTimestamp =>
      $base.as((v, t, t2) => _HlcTimestampCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class HlcTimestampCopyWith<$R, $In extends HlcTimestamp, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({int? wallMs, int? counter, String? deviceId});
  HlcTimestampCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _HlcTimestampCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, HlcTimestamp, $Out>
    implements HlcTimestampCopyWith<$R, HlcTimestamp, $Out> {
  _HlcTimestampCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<HlcTimestamp> $mapper =
      HlcTimestampMapper.ensureInitialized();
  @override
  $R call({int? wallMs, int? counter, String? deviceId}) => $apply(
    FieldCopyWithData({
      if (wallMs != null) #wallMs: wallMs,
      if (counter != null) #counter: counter,
      if (deviceId != null) #deviceId: deviceId,
    }),
  );
  @override
  HlcTimestamp $make(CopyWithData data) => HlcTimestamp(
    wallMs: data.get(#wallMs, or: $value.wallMs),
    counter: data.get(#counter, or: $value.counter),
    deviceId: data.get(#deviceId, or: $value.deviceId),
  );

  @override
  HlcTimestampCopyWith<$R2, HlcTimestamp, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _HlcTimestampCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class VaultMetaOpMapper extends ClassMapperBase<VaultMetaOp> {
  VaultMetaOpMapper._();

  static VaultMetaOpMapper? _instance;
  static VaultMetaOpMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = VaultMetaOpMapper._());
      UpsertFolderOpMapper.ensureInitialized();
      DeleteFolderOpMapper.ensureInitialized();
      UpsertItemOpMapper.ensureInitialized();
      DeleteItemOpMapper.ensureInitialized();
      UpsertCollectionOpMapper.ensureInitialized();
      DeleteCollectionOpMapper.ensureInitialized();
      SetItemCollectionsOpMapper.ensureInitialized();
      UpsertReadingProgressOpMapper.ensureInitialized();
      UpsertPageBookmarkOpMapper.ensureInitialized();
      SetWideSpreadOverrideOpMapper.ensureInitialized();
      UpsertClipBookmarkOpMapper.ensureInitialized();
      AttachSubtitleTrackOpMapper.ensureInitialized();
      SetManualOrderOpMapper.ensureInitialized();
      UpsertMediaProgressOpMapper.ensureInitialized();
      UnknownMetaOpMapper.ensureInitialized();
      HlcTimestampMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'VaultMetaOp';

  static String _$opId(VaultMetaOp v) => v.opId;
  static const Field<VaultMetaOp, String> _f$opId = Field('opId', _$opId);
  static HlcTimestamp _$timestamp(VaultMetaOp v) => v.timestamp;
  static const Field<VaultMetaOp, HlcTimestamp> _f$timestamp = Field(
    'timestamp',
    _$timestamp,
    key: r'ts',
  );
  static String _$targetId(VaultMetaOp v) => v.targetId;
  static const Field<VaultMetaOp, String> _f$targetId = Field(
    'targetId',
    _$targetId,
  );

  @override
  final MappableFields<VaultMetaOp> fields = const {
    #opId: _f$opId,
    #timestamp: _f$timestamp,
    #targetId: _f$targetId,
  };

  @override
  final MappingHook hook = const VaultMetaOpEnvelopeHook();
  static VaultMetaOp _instantiate(DecodingData data) {
    throw MapperException.missingSubclass(
      'VaultMetaOp',
      'kind',
      '${data.value['kind']}',
    );
  }

  @override
  final Function instantiate = _instantiate;

  static VaultMetaOp fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<VaultMetaOp>(map);
  }

  static VaultMetaOp fromJson(String json) {
    return ensureInitialized().decodeJson<VaultMetaOp>(json);
  }
}

mixin VaultMetaOpMappable {
  String toJson();
  Map<String, dynamic> toMap();
  VaultMetaOpCopyWith<VaultMetaOp, VaultMetaOp, VaultMetaOp> get copyWith;
}

abstract class VaultMetaOpCopyWith<$R, $In extends VaultMetaOp, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp;
  $R call({String? opId, HlcTimestamp? timestamp, String? targetId});
  VaultMetaOpCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class UpsertFolderOpMapper extends SubClassMapperBase<UpsertFolderOp> {
  UpsertFolderOpMapper._();

  static UpsertFolderOpMapper? _instance;
  static UpsertFolderOpMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = UpsertFolderOpMapper._());
      VaultMetaOpMapper.ensureInitialized().addSubMapper(_instance!);
      HlcTimestampMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'UpsertFolderOp';

  static String _$opId(UpsertFolderOp v) => v.opId;
  static const Field<UpsertFolderOp, String> _f$opId = Field('opId', _$opId);
  static HlcTimestamp _$timestamp(UpsertFolderOp v) => v.timestamp;
  static const Field<UpsertFolderOp, HlcTimestamp> _f$timestamp = Field(
    'timestamp',
    _$timestamp,
    key: r'ts',
  );
  static String _$targetId(UpsertFolderOp v) => v.targetId;
  static const Field<UpsertFolderOp, String> _f$targetId = Field(
    'targetId',
    _$targetId,
  );
  static String _$name(UpsertFolderOp v) => v.name;
  static const Field<UpsertFolderOp, String> _f$name = Field(
    'name',
    _$name,
    opt: true,
    def: '',
  );
  static String? _$parentFolderId(UpsertFolderOp v) => v.parentFolderId;
  static const Field<UpsertFolderOp, String> _f$parentFolderId = Field(
    'parentFolderId',
    _$parentFolderId,
    opt: true,
  );
  static int _$createdAtMs(UpsertFolderOp v) => v.createdAtMs;
  static const Field<UpsertFolderOp, int> _f$createdAtMs = Field(
    'createdAtMs',
    _$createdAtMs,
  );

  @override
  final MappableFields<UpsertFolderOp> fields = const {
    #opId: _f$opId,
    #timestamp: _f$timestamp,
    #targetId: _f$targetId,
    #name: _f$name,
    #parentFolderId: _f$parentFolderId,
    #createdAtMs: _f$createdAtMs,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'upsert_folder';
  @override
  late final ClassMapperBase superMapper =
      VaultMetaOpMapper.ensureInitialized();

  @override
  final MappingHook superHook = const VaultMetaOpEnvelopeHook();

  static UpsertFolderOp _instantiate(DecodingData data) {
    return UpsertFolderOp(
      opId: data.dec(_f$opId),
      timestamp: data.dec(_f$timestamp),
      targetId: data.dec(_f$targetId),
      name: data.dec(_f$name),
      parentFolderId: data.dec(_f$parentFolderId),
      createdAtMs: data.dec(_f$createdAtMs),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static UpsertFolderOp fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<UpsertFolderOp>(map);
  }

  static UpsertFolderOp fromJson(String json) {
    return ensureInitialized().decodeJson<UpsertFolderOp>(json);
  }
}

mixin UpsertFolderOpMappable {
  String toJson() {
    return UpsertFolderOpMapper.ensureInitialized().encodeJson<UpsertFolderOp>(
      this as UpsertFolderOp,
    );
  }

  Map<String, dynamic> toMap() {
    return UpsertFolderOpMapper.ensureInitialized().encodeMap<UpsertFolderOp>(
      this as UpsertFolderOp,
    );
  }

  UpsertFolderOpCopyWith<UpsertFolderOp, UpsertFolderOp, UpsertFolderOp>
  get copyWith => _UpsertFolderOpCopyWithImpl<UpsertFolderOp, UpsertFolderOp>(
    this as UpsertFolderOp,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return UpsertFolderOpMapper.ensureInitialized().stringifyValue(
      this as UpsertFolderOp,
    );
  }

  @override
  bool operator ==(Object other) {
    return UpsertFolderOpMapper.ensureInitialized().equalsValue(
      this as UpsertFolderOp,
      other,
    );
  }

  @override
  int get hashCode {
    return UpsertFolderOpMapper.ensureInitialized().hashValue(
      this as UpsertFolderOp,
    );
  }
}

extension UpsertFolderOpValueCopy<$R, $Out>
    on ObjectCopyWith<$R, UpsertFolderOp, $Out> {
  UpsertFolderOpCopyWith<$R, UpsertFolderOp, $Out> get $asUpsertFolderOp =>
      $base.as((v, t, t2) => _UpsertFolderOpCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class UpsertFolderOpCopyWith<$R, $In extends UpsertFolderOp, $Out>
    implements VaultMetaOpCopyWith<$R, $In, $Out> {
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp;
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    String? name,
    String? parentFolderId,
    int? createdAtMs,
  });
  UpsertFolderOpCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _UpsertFolderOpCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, UpsertFolderOp, $Out>
    implements UpsertFolderOpCopyWith<$R, UpsertFolderOp, $Out> {
  _UpsertFolderOpCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<UpsertFolderOp> $mapper =
      UpsertFolderOpMapper.ensureInitialized();
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp =>
      $value.timestamp.copyWith.$chain((v) => call(timestamp: v));
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    String? name,
    Object? parentFolderId = $none,
    int? createdAtMs,
  }) => $apply(
    FieldCopyWithData({
      if (opId != null) #opId: opId,
      if (timestamp != null) #timestamp: timestamp,
      if (targetId != null) #targetId: targetId,
      if (name != null) #name: name,
      if (parentFolderId != $none) #parentFolderId: parentFolderId,
      if (createdAtMs != null) #createdAtMs: createdAtMs,
    }),
  );
  @override
  UpsertFolderOp $make(CopyWithData data) => UpsertFolderOp(
    opId: data.get(#opId, or: $value.opId),
    timestamp: data.get(#timestamp, or: $value.timestamp),
    targetId: data.get(#targetId, or: $value.targetId),
    name: data.get(#name, or: $value.name),
    parentFolderId: data.get(#parentFolderId, or: $value.parentFolderId),
    createdAtMs: data.get(#createdAtMs, or: $value.createdAtMs),
  );

  @override
  UpsertFolderOpCopyWith<$R2, UpsertFolderOp, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _UpsertFolderOpCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class DeleteFolderOpMapper extends SubClassMapperBase<DeleteFolderOp> {
  DeleteFolderOpMapper._();

  static DeleteFolderOpMapper? _instance;
  static DeleteFolderOpMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = DeleteFolderOpMapper._());
      VaultMetaOpMapper.ensureInitialized().addSubMapper(_instance!);
      HlcTimestampMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'DeleteFolderOp';

  static String _$opId(DeleteFolderOp v) => v.opId;
  static const Field<DeleteFolderOp, String> _f$opId = Field('opId', _$opId);
  static HlcTimestamp _$timestamp(DeleteFolderOp v) => v.timestamp;
  static const Field<DeleteFolderOp, HlcTimestamp> _f$timestamp = Field(
    'timestamp',
    _$timestamp,
    key: r'ts',
  );
  static String _$targetId(DeleteFolderOp v) => v.targetId;
  static const Field<DeleteFolderOp, String> _f$targetId = Field(
    'targetId',
    _$targetId,
  );

  @override
  final MappableFields<DeleteFolderOp> fields = const {
    #opId: _f$opId,
    #timestamp: _f$timestamp,
    #targetId: _f$targetId,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'delete_folder';
  @override
  late final ClassMapperBase superMapper =
      VaultMetaOpMapper.ensureInitialized();

  @override
  final MappingHook superHook = const VaultMetaOpEnvelopeHook();

  static DeleteFolderOp _instantiate(DecodingData data) {
    return DeleteFolderOp(
      opId: data.dec(_f$opId),
      timestamp: data.dec(_f$timestamp),
      targetId: data.dec(_f$targetId),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static DeleteFolderOp fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<DeleteFolderOp>(map);
  }

  static DeleteFolderOp fromJson(String json) {
    return ensureInitialized().decodeJson<DeleteFolderOp>(json);
  }
}

mixin DeleteFolderOpMappable {
  String toJson() {
    return DeleteFolderOpMapper.ensureInitialized().encodeJson<DeleteFolderOp>(
      this as DeleteFolderOp,
    );
  }

  Map<String, dynamic> toMap() {
    return DeleteFolderOpMapper.ensureInitialized().encodeMap<DeleteFolderOp>(
      this as DeleteFolderOp,
    );
  }

  DeleteFolderOpCopyWith<DeleteFolderOp, DeleteFolderOp, DeleteFolderOp>
  get copyWith => _DeleteFolderOpCopyWithImpl<DeleteFolderOp, DeleteFolderOp>(
    this as DeleteFolderOp,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return DeleteFolderOpMapper.ensureInitialized().stringifyValue(
      this as DeleteFolderOp,
    );
  }

  @override
  bool operator ==(Object other) {
    return DeleteFolderOpMapper.ensureInitialized().equalsValue(
      this as DeleteFolderOp,
      other,
    );
  }

  @override
  int get hashCode {
    return DeleteFolderOpMapper.ensureInitialized().hashValue(
      this as DeleteFolderOp,
    );
  }
}

extension DeleteFolderOpValueCopy<$R, $Out>
    on ObjectCopyWith<$R, DeleteFolderOp, $Out> {
  DeleteFolderOpCopyWith<$R, DeleteFolderOp, $Out> get $asDeleteFolderOp =>
      $base.as((v, t, t2) => _DeleteFolderOpCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class DeleteFolderOpCopyWith<$R, $In extends DeleteFolderOp, $Out>
    implements VaultMetaOpCopyWith<$R, $In, $Out> {
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp;
  @override
  $R call({String? opId, HlcTimestamp? timestamp, String? targetId});
  DeleteFolderOpCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _DeleteFolderOpCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, DeleteFolderOp, $Out>
    implements DeleteFolderOpCopyWith<$R, DeleteFolderOp, $Out> {
  _DeleteFolderOpCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<DeleteFolderOp> $mapper =
      DeleteFolderOpMapper.ensureInitialized();
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp =>
      $value.timestamp.copyWith.$chain((v) => call(timestamp: v));
  @override
  $R call({String? opId, HlcTimestamp? timestamp, String? targetId}) => $apply(
    FieldCopyWithData({
      if (opId != null) #opId: opId,
      if (timestamp != null) #timestamp: timestamp,
      if (targetId != null) #targetId: targetId,
    }),
  );
  @override
  DeleteFolderOp $make(CopyWithData data) => DeleteFolderOp(
    opId: data.get(#opId, or: $value.opId),
    timestamp: data.get(#timestamp, or: $value.timestamp),
    targetId: data.get(#targetId, or: $value.targetId),
  );

  @override
  DeleteFolderOpCopyWith<$R2, DeleteFolderOp, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _DeleteFolderOpCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class UpsertItemOpMapper extends SubClassMapperBase<UpsertItemOp> {
  UpsertItemOpMapper._();

  static UpsertItemOpMapper? _instance;
  static UpsertItemOpMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = UpsertItemOpMapper._());
      VaultMetaOpMapper.ensureInitialized().addSubMapper(_instance!);
      HlcTimestampMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'UpsertItemOp';

  static String _$opId(UpsertItemOp v) => v.opId;
  static const Field<UpsertItemOp, String> _f$opId = Field('opId', _$opId);
  static HlcTimestamp _$timestamp(UpsertItemOp v) => v.timestamp;
  static const Field<UpsertItemOp, HlcTimestamp> _f$timestamp = Field(
    'timestamp',
    _$timestamp,
    key: r'ts',
  );
  static String _$targetId(UpsertItemOp v) => v.targetId;
  static const Field<UpsertItemOp, String> _f$targetId = Field(
    'targetId',
    _$targetId,
  );
  static String _$itemKind(UpsertItemOp v) => v.itemKind;
  static const Field<UpsertItemOp, String> _f$itemKind = Field(
    'itemKind',
    _$itemKind,
    opt: true,
    def: 'file',
  );
  static String _$name(UpsertItemOp v) => v.name;
  static const Field<UpsertItemOp, String> _f$name = Field(
    'name',
    _$name,
    opt: true,
    def: '',
  );
  static String _$mimeType(UpsertItemOp v) => v.mimeType;
  static const Field<UpsertItemOp, String> _f$mimeType = Field(
    'mimeType',
    _$mimeType,
    opt: true,
    def: 'application/octet-stream',
  );
  static int _$sizeBytes(UpsertItemOp v) => v.sizeBytes;
  static const Field<UpsertItemOp, int> _f$sizeBytes = Field(
    'sizeBytes',
    _$sizeBytes,
    opt: true,
    def: 0,
  );
  static int _$createdAtMs(UpsertItemOp v) => v.createdAtMs;
  static const Field<UpsertItemOp, int> _f$createdAtMs = Field(
    'createdAtMs',
    _$createdAtMs,
  );
  static String? _$parentFolderId(UpsertItemOp v) => v.parentFolderId;
  static const Field<UpsertItemOp, String> _f$parentFolderId = Field(
    'parentFolderId',
    _$parentFolderId,
    opt: true,
  );
  static int? _$width(UpsertItemOp v) => v.width;
  static const Field<UpsertItemOp, int> _f$width = Field(
    'width',
    _$width,
    opt: true,
  );
  static int? _$height(UpsertItemOp v) => v.height;
  static const Field<UpsertItemOp, int> _f$height = Field(
    'height',
    _$height,
    opt: true,
  );
  static double? _$durationSeconds(UpsertItemOp v) => v.durationSeconds;
  static const Field<UpsertItemOp, double> _f$durationSeconds = Field(
    'durationSeconds',
    _$durationSeconds,
    opt: true,
  );
  static bool _$hasThumbnail(UpsertItemOp v) => v.hasThumbnail;
  static const Field<UpsertItemOp, bool> _f$hasThumbnail = Field(
    'hasThumbnail',
    _$hasThumbnail,
    opt: true,
    def: false,
  );
  static bool _$hasTrickplay(UpsertItemOp v) => v.hasTrickplay;
  static const Field<UpsertItemOp, bool> _f$hasTrickplay = Field(
    'hasTrickplay',
    _$hasTrickplay,
    opt: true,
    def: false,
  );
  static String? _$attachedToItemId(UpsertItemOp v) => v.attachedToItemId;
  static const Field<UpsertItemOp, String> _f$attachedToItemId = Field(
    'attachedToItemId',
    _$attachedToItemId,
    opt: true,
  );
  static Map<String, dynamic> _$exif(UpsertItemOp v) => v.exif;
  static const Field<UpsertItemOp, Map<String, dynamic>> _f$exif = Field(
    'exif',
    _$exif,
    opt: true,
    def: const {},
  );
  static String? _$contentSha256(UpsertItemOp v) => v.contentSha256;
  static const Field<UpsertItemOp, String> _f$contentSha256 = Field(
    'contentSha256',
    _$contentSha256,
    opt: true,
  );

  @override
  final MappableFields<UpsertItemOp> fields = const {
    #opId: _f$opId,
    #timestamp: _f$timestamp,
    #targetId: _f$targetId,
    #itemKind: _f$itemKind,
    #name: _f$name,
    #mimeType: _f$mimeType,
    #sizeBytes: _f$sizeBytes,
    #createdAtMs: _f$createdAtMs,
    #parentFolderId: _f$parentFolderId,
    #width: _f$width,
    #height: _f$height,
    #durationSeconds: _f$durationSeconds,
    #hasThumbnail: _f$hasThumbnail,
    #hasTrickplay: _f$hasTrickplay,
    #attachedToItemId: _f$attachedToItemId,
    #exif: _f$exif,
    #contentSha256: _f$contentSha256,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'upsert_item';
  @override
  late final ClassMapperBase superMapper =
      VaultMetaOpMapper.ensureInitialized();

  @override
  final MappingHook superHook = const VaultMetaOpEnvelopeHook();

  static UpsertItemOp _instantiate(DecodingData data) {
    return UpsertItemOp(
      opId: data.dec(_f$opId),
      timestamp: data.dec(_f$timestamp),
      targetId: data.dec(_f$targetId),
      itemKind: data.dec(_f$itemKind),
      name: data.dec(_f$name),
      mimeType: data.dec(_f$mimeType),
      sizeBytes: data.dec(_f$sizeBytes),
      createdAtMs: data.dec(_f$createdAtMs),
      parentFolderId: data.dec(_f$parentFolderId),
      width: data.dec(_f$width),
      height: data.dec(_f$height),
      durationSeconds: data.dec(_f$durationSeconds),
      hasThumbnail: data.dec(_f$hasThumbnail),
      hasTrickplay: data.dec(_f$hasTrickplay),
      attachedToItemId: data.dec(_f$attachedToItemId),
      exif: data.dec(_f$exif),
      contentSha256: data.dec(_f$contentSha256),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static UpsertItemOp fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<UpsertItemOp>(map);
  }

  static UpsertItemOp fromJson(String json) {
    return ensureInitialized().decodeJson<UpsertItemOp>(json);
  }
}

mixin UpsertItemOpMappable {
  String toJson() {
    return UpsertItemOpMapper.ensureInitialized().encodeJson<UpsertItemOp>(
      this as UpsertItemOp,
    );
  }

  Map<String, dynamic> toMap() {
    return UpsertItemOpMapper.ensureInitialized().encodeMap<UpsertItemOp>(
      this as UpsertItemOp,
    );
  }

  UpsertItemOpCopyWith<UpsertItemOp, UpsertItemOp, UpsertItemOp> get copyWith =>
      _UpsertItemOpCopyWithImpl<UpsertItemOp, UpsertItemOp>(
        this as UpsertItemOp,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return UpsertItemOpMapper.ensureInitialized().stringifyValue(
      this as UpsertItemOp,
    );
  }

  @override
  bool operator ==(Object other) {
    return UpsertItemOpMapper.ensureInitialized().equalsValue(
      this as UpsertItemOp,
      other,
    );
  }

  @override
  int get hashCode {
    return UpsertItemOpMapper.ensureInitialized().hashValue(
      this as UpsertItemOp,
    );
  }
}

extension UpsertItemOpValueCopy<$R, $Out>
    on ObjectCopyWith<$R, UpsertItemOp, $Out> {
  UpsertItemOpCopyWith<$R, UpsertItemOp, $Out> get $asUpsertItemOp =>
      $base.as((v, t, t2) => _UpsertItemOpCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class UpsertItemOpCopyWith<$R, $In extends UpsertItemOp, $Out>
    implements VaultMetaOpCopyWith<$R, $In, $Out> {
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp;
  MapCopyWith<$R, String, dynamic, ObjectCopyWith<$R, dynamic, dynamic>?>
  get exif;
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    String? itemKind,
    String? name,
    String? mimeType,
    int? sizeBytes,
    int? createdAtMs,
    String? parentFolderId,
    int? width,
    int? height,
    double? durationSeconds,
    bool? hasThumbnail,
    bool? hasTrickplay,
    String? attachedToItemId,
    Map<String, dynamic>? exif,
    String? contentSha256,
  });
  UpsertItemOpCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _UpsertItemOpCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, UpsertItemOp, $Out>
    implements UpsertItemOpCopyWith<$R, UpsertItemOp, $Out> {
  _UpsertItemOpCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<UpsertItemOp> $mapper =
      UpsertItemOpMapper.ensureInitialized();
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp =>
      $value.timestamp.copyWith.$chain((v) => call(timestamp: v));
  @override
  MapCopyWith<$R, String, dynamic, ObjectCopyWith<$R, dynamic, dynamic>?>
  get exif => MapCopyWith(
    $value.exif,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(exif: v),
  );
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    String? itemKind,
    String? name,
    String? mimeType,
    int? sizeBytes,
    int? createdAtMs,
    Object? parentFolderId = $none,
    Object? width = $none,
    Object? height = $none,
    Object? durationSeconds = $none,
    bool? hasThumbnail,
    bool? hasTrickplay,
    Object? attachedToItemId = $none,
    Map<String, dynamic>? exif,
    Object? contentSha256 = $none,
  }) => $apply(
    FieldCopyWithData({
      if (opId != null) #opId: opId,
      if (timestamp != null) #timestamp: timestamp,
      if (targetId != null) #targetId: targetId,
      if (itemKind != null) #itemKind: itemKind,
      if (name != null) #name: name,
      if (mimeType != null) #mimeType: mimeType,
      if (sizeBytes != null) #sizeBytes: sizeBytes,
      if (createdAtMs != null) #createdAtMs: createdAtMs,
      if (parentFolderId != $none) #parentFolderId: parentFolderId,
      if (width != $none) #width: width,
      if (height != $none) #height: height,
      if (durationSeconds != $none) #durationSeconds: durationSeconds,
      if (hasThumbnail != null) #hasThumbnail: hasThumbnail,
      if (hasTrickplay != null) #hasTrickplay: hasTrickplay,
      if (attachedToItemId != $none) #attachedToItemId: attachedToItemId,
      if (exif != null) #exif: exif,
      if (contentSha256 != $none) #contentSha256: contentSha256,
    }),
  );
  @override
  UpsertItemOp $make(CopyWithData data) => UpsertItemOp(
    opId: data.get(#opId, or: $value.opId),
    timestamp: data.get(#timestamp, or: $value.timestamp),
    targetId: data.get(#targetId, or: $value.targetId),
    itemKind: data.get(#itemKind, or: $value.itemKind),
    name: data.get(#name, or: $value.name),
    mimeType: data.get(#mimeType, or: $value.mimeType),
    sizeBytes: data.get(#sizeBytes, or: $value.sizeBytes),
    createdAtMs: data.get(#createdAtMs, or: $value.createdAtMs),
    parentFolderId: data.get(#parentFolderId, or: $value.parentFolderId),
    width: data.get(#width, or: $value.width),
    height: data.get(#height, or: $value.height),
    durationSeconds: data.get(#durationSeconds, or: $value.durationSeconds),
    hasThumbnail: data.get(#hasThumbnail, or: $value.hasThumbnail),
    hasTrickplay: data.get(#hasTrickplay, or: $value.hasTrickplay),
    attachedToItemId: data.get(#attachedToItemId, or: $value.attachedToItemId),
    exif: data.get(#exif, or: $value.exif),
    contentSha256: data.get(#contentSha256, or: $value.contentSha256),
  );

  @override
  UpsertItemOpCopyWith<$R2, UpsertItemOp, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _UpsertItemOpCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class DeleteItemOpMapper extends SubClassMapperBase<DeleteItemOp> {
  DeleteItemOpMapper._();

  static DeleteItemOpMapper? _instance;
  static DeleteItemOpMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = DeleteItemOpMapper._());
      VaultMetaOpMapper.ensureInitialized().addSubMapper(_instance!);
      HlcTimestampMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'DeleteItemOp';

  static String _$opId(DeleteItemOp v) => v.opId;
  static const Field<DeleteItemOp, String> _f$opId = Field('opId', _$opId);
  static HlcTimestamp _$timestamp(DeleteItemOp v) => v.timestamp;
  static const Field<DeleteItemOp, HlcTimestamp> _f$timestamp = Field(
    'timestamp',
    _$timestamp,
    key: r'ts',
  );
  static String _$targetId(DeleteItemOp v) => v.targetId;
  static const Field<DeleteItemOp, String> _f$targetId = Field(
    'targetId',
    _$targetId,
  );

  @override
  final MappableFields<DeleteItemOp> fields = const {
    #opId: _f$opId,
    #timestamp: _f$timestamp,
    #targetId: _f$targetId,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'delete_item';
  @override
  late final ClassMapperBase superMapper =
      VaultMetaOpMapper.ensureInitialized();

  @override
  final MappingHook superHook = const VaultMetaOpEnvelopeHook();

  static DeleteItemOp _instantiate(DecodingData data) {
    return DeleteItemOp(
      opId: data.dec(_f$opId),
      timestamp: data.dec(_f$timestamp),
      targetId: data.dec(_f$targetId),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static DeleteItemOp fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<DeleteItemOp>(map);
  }

  static DeleteItemOp fromJson(String json) {
    return ensureInitialized().decodeJson<DeleteItemOp>(json);
  }
}

mixin DeleteItemOpMappable {
  String toJson() {
    return DeleteItemOpMapper.ensureInitialized().encodeJson<DeleteItemOp>(
      this as DeleteItemOp,
    );
  }

  Map<String, dynamic> toMap() {
    return DeleteItemOpMapper.ensureInitialized().encodeMap<DeleteItemOp>(
      this as DeleteItemOp,
    );
  }

  DeleteItemOpCopyWith<DeleteItemOp, DeleteItemOp, DeleteItemOp> get copyWith =>
      _DeleteItemOpCopyWithImpl<DeleteItemOp, DeleteItemOp>(
        this as DeleteItemOp,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return DeleteItemOpMapper.ensureInitialized().stringifyValue(
      this as DeleteItemOp,
    );
  }

  @override
  bool operator ==(Object other) {
    return DeleteItemOpMapper.ensureInitialized().equalsValue(
      this as DeleteItemOp,
      other,
    );
  }

  @override
  int get hashCode {
    return DeleteItemOpMapper.ensureInitialized().hashValue(
      this as DeleteItemOp,
    );
  }
}

extension DeleteItemOpValueCopy<$R, $Out>
    on ObjectCopyWith<$R, DeleteItemOp, $Out> {
  DeleteItemOpCopyWith<$R, DeleteItemOp, $Out> get $asDeleteItemOp =>
      $base.as((v, t, t2) => _DeleteItemOpCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class DeleteItemOpCopyWith<$R, $In extends DeleteItemOp, $Out>
    implements VaultMetaOpCopyWith<$R, $In, $Out> {
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp;
  @override
  $R call({String? opId, HlcTimestamp? timestamp, String? targetId});
  DeleteItemOpCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _DeleteItemOpCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, DeleteItemOp, $Out>
    implements DeleteItemOpCopyWith<$R, DeleteItemOp, $Out> {
  _DeleteItemOpCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<DeleteItemOp> $mapper =
      DeleteItemOpMapper.ensureInitialized();
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp =>
      $value.timestamp.copyWith.$chain((v) => call(timestamp: v));
  @override
  $R call({String? opId, HlcTimestamp? timestamp, String? targetId}) => $apply(
    FieldCopyWithData({
      if (opId != null) #opId: opId,
      if (timestamp != null) #timestamp: timestamp,
      if (targetId != null) #targetId: targetId,
    }),
  );
  @override
  DeleteItemOp $make(CopyWithData data) => DeleteItemOp(
    opId: data.get(#opId, or: $value.opId),
    timestamp: data.get(#timestamp, or: $value.timestamp),
    targetId: data.get(#targetId, or: $value.targetId),
  );

  @override
  DeleteItemOpCopyWith<$R2, DeleteItemOp, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _DeleteItemOpCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class UpsertCollectionOpMapper extends SubClassMapperBase<UpsertCollectionOp> {
  UpsertCollectionOpMapper._();

  static UpsertCollectionOpMapper? _instance;
  static UpsertCollectionOpMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = UpsertCollectionOpMapper._());
      VaultMetaOpMapper.ensureInitialized().addSubMapper(_instance!);
      HlcTimestampMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'UpsertCollectionOp';

  static String _$opId(UpsertCollectionOp v) => v.opId;
  static const Field<UpsertCollectionOp, String> _f$opId = Field(
    'opId',
    _$opId,
  );
  static HlcTimestamp _$timestamp(UpsertCollectionOp v) => v.timestamp;
  static const Field<UpsertCollectionOp, HlcTimestamp> _f$timestamp = Field(
    'timestamp',
    _$timestamp,
    key: r'ts',
  );
  static String _$targetId(UpsertCollectionOp v) => v.targetId;
  static const Field<UpsertCollectionOp, String> _f$targetId = Field(
    'targetId',
    _$targetId,
  );
  static String _$name(UpsertCollectionOp v) => v.name;
  static const Field<UpsertCollectionOp, String> _f$name = Field(
    'name',
    _$name,
    opt: true,
    def: '',
  );

  @override
  final MappableFields<UpsertCollectionOp> fields = const {
    #opId: _f$opId,
    #timestamp: _f$timestamp,
    #targetId: _f$targetId,
    #name: _f$name,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'upsert_collection';
  @override
  late final ClassMapperBase superMapper =
      VaultMetaOpMapper.ensureInitialized();

  @override
  final MappingHook superHook = const VaultMetaOpEnvelopeHook();

  static UpsertCollectionOp _instantiate(DecodingData data) {
    return UpsertCollectionOp(
      opId: data.dec(_f$opId),
      timestamp: data.dec(_f$timestamp),
      targetId: data.dec(_f$targetId),
      name: data.dec(_f$name),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static UpsertCollectionOp fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<UpsertCollectionOp>(map);
  }

  static UpsertCollectionOp fromJson(String json) {
    return ensureInitialized().decodeJson<UpsertCollectionOp>(json);
  }
}

mixin UpsertCollectionOpMappable {
  String toJson() {
    return UpsertCollectionOpMapper.ensureInitialized()
        .encodeJson<UpsertCollectionOp>(this as UpsertCollectionOp);
  }

  Map<String, dynamic> toMap() {
    return UpsertCollectionOpMapper.ensureInitialized()
        .encodeMap<UpsertCollectionOp>(this as UpsertCollectionOp);
  }

  UpsertCollectionOpCopyWith<
    UpsertCollectionOp,
    UpsertCollectionOp,
    UpsertCollectionOp
  >
  get copyWith =>
      _UpsertCollectionOpCopyWithImpl<UpsertCollectionOp, UpsertCollectionOp>(
        this as UpsertCollectionOp,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return UpsertCollectionOpMapper.ensureInitialized().stringifyValue(
      this as UpsertCollectionOp,
    );
  }

  @override
  bool operator ==(Object other) {
    return UpsertCollectionOpMapper.ensureInitialized().equalsValue(
      this as UpsertCollectionOp,
      other,
    );
  }

  @override
  int get hashCode {
    return UpsertCollectionOpMapper.ensureInitialized().hashValue(
      this as UpsertCollectionOp,
    );
  }
}

extension UpsertCollectionOpValueCopy<$R, $Out>
    on ObjectCopyWith<$R, UpsertCollectionOp, $Out> {
  UpsertCollectionOpCopyWith<$R, UpsertCollectionOp, $Out>
  get $asUpsertCollectionOp => $base.as(
    (v, t, t2) => _UpsertCollectionOpCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class UpsertCollectionOpCopyWith<
  $R,
  $In extends UpsertCollectionOp,
  $Out
>
    implements VaultMetaOpCopyWith<$R, $In, $Out> {
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp;
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    String? name,
  });
  UpsertCollectionOpCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _UpsertCollectionOpCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, UpsertCollectionOp, $Out>
    implements UpsertCollectionOpCopyWith<$R, UpsertCollectionOp, $Out> {
  _UpsertCollectionOpCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<UpsertCollectionOp> $mapper =
      UpsertCollectionOpMapper.ensureInitialized();
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp =>
      $value.timestamp.copyWith.$chain((v) => call(timestamp: v));
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    String? name,
  }) => $apply(
    FieldCopyWithData({
      if (opId != null) #opId: opId,
      if (timestamp != null) #timestamp: timestamp,
      if (targetId != null) #targetId: targetId,
      if (name != null) #name: name,
    }),
  );
  @override
  UpsertCollectionOp $make(CopyWithData data) => UpsertCollectionOp(
    opId: data.get(#opId, or: $value.opId),
    timestamp: data.get(#timestamp, or: $value.timestamp),
    targetId: data.get(#targetId, or: $value.targetId),
    name: data.get(#name, or: $value.name),
  );

  @override
  UpsertCollectionOpCopyWith<$R2, UpsertCollectionOp, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _UpsertCollectionOpCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class DeleteCollectionOpMapper extends SubClassMapperBase<DeleteCollectionOp> {
  DeleteCollectionOpMapper._();

  static DeleteCollectionOpMapper? _instance;
  static DeleteCollectionOpMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = DeleteCollectionOpMapper._());
      VaultMetaOpMapper.ensureInitialized().addSubMapper(_instance!);
      HlcTimestampMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'DeleteCollectionOp';

  static String _$opId(DeleteCollectionOp v) => v.opId;
  static const Field<DeleteCollectionOp, String> _f$opId = Field(
    'opId',
    _$opId,
  );
  static HlcTimestamp _$timestamp(DeleteCollectionOp v) => v.timestamp;
  static const Field<DeleteCollectionOp, HlcTimestamp> _f$timestamp = Field(
    'timestamp',
    _$timestamp,
    key: r'ts',
  );
  static String _$targetId(DeleteCollectionOp v) => v.targetId;
  static const Field<DeleteCollectionOp, String> _f$targetId = Field(
    'targetId',
    _$targetId,
  );

  @override
  final MappableFields<DeleteCollectionOp> fields = const {
    #opId: _f$opId,
    #timestamp: _f$timestamp,
    #targetId: _f$targetId,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'delete_collection';
  @override
  late final ClassMapperBase superMapper =
      VaultMetaOpMapper.ensureInitialized();

  @override
  final MappingHook superHook = const VaultMetaOpEnvelopeHook();

  static DeleteCollectionOp _instantiate(DecodingData data) {
    return DeleteCollectionOp(
      opId: data.dec(_f$opId),
      timestamp: data.dec(_f$timestamp),
      targetId: data.dec(_f$targetId),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static DeleteCollectionOp fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<DeleteCollectionOp>(map);
  }

  static DeleteCollectionOp fromJson(String json) {
    return ensureInitialized().decodeJson<DeleteCollectionOp>(json);
  }
}

mixin DeleteCollectionOpMappable {
  String toJson() {
    return DeleteCollectionOpMapper.ensureInitialized()
        .encodeJson<DeleteCollectionOp>(this as DeleteCollectionOp);
  }

  Map<String, dynamic> toMap() {
    return DeleteCollectionOpMapper.ensureInitialized()
        .encodeMap<DeleteCollectionOp>(this as DeleteCollectionOp);
  }

  DeleteCollectionOpCopyWith<
    DeleteCollectionOp,
    DeleteCollectionOp,
    DeleteCollectionOp
  >
  get copyWith =>
      _DeleteCollectionOpCopyWithImpl<DeleteCollectionOp, DeleteCollectionOp>(
        this as DeleteCollectionOp,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return DeleteCollectionOpMapper.ensureInitialized().stringifyValue(
      this as DeleteCollectionOp,
    );
  }

  @override
  bool operator ==(Object other) {
    return DeleteCollectionOpMapper.ensureInitialized().equalsValue(
      this as DeleteCollectionOp,
      other,
    );
  }

  @override
  int get hashCode {
    return DeleteCollectionOpMapper.ensureInitialized().hashValue(
      this as DeleteCollectionOp,
    );
  }
}

extension DeleteCollectionOpValueCopy<$R, $Out>
    on ObjectCopyWith<$R, DeleteCollectionOp, $Out> {
  DeleteCollectionOpCopyWith<$R, DeleteCollectionOp, $Out>
  get $asDeleteCollectionOp => $base.as(
    (v, t, t2) => _DeleteCollectionOpCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class DeleteCollectionOpCopyWith<
  $R,
  $In extends DeleteCollectionOp,
  $Out
>
    implements VaultMetaOpCopyWith<$R, $In, $Out> {
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp;
  @override
  $R call({String? opId, HlcTimestamp? timestamp, String? targetId});
  DeleteCollectionOpCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _DeleteCollectionOpCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, DeleteCollectionOp, $Out>
    implements DeleteCollectionOpCopyWith<$R, DeleteCollectionOp, $Out> {
  _DeleteCollectionOpCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<DeleteCollectionOp> $mapper =
      DeleteCollectionOpMapper.ensureInitialized();
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp =>
      $value.timestamp.copyWith.$chain((v) => call(timestamp: v));
  @override
  $R call({String? opId, HlcTimestamp? timestamp, String? targetId}) => $apply(
    FieldCopyWithData({
      if (opId != null) #opId: opId,
      if (timestamp != null) #timestamp: timestamp,
      if (targetId != null) #targetId: targetId,
    }),
  );
  @override
  DeleteCollectionOp $make(CopyWithData data) => DeleteCollectionOp(
    opId: data.get(#opId, or: $value.opId),
    timestamp: data.get(#timestamp, or: $value.timestamp),
    targetId: data.get(#targetId, or: $value.targetId),
  );

  @override
  DeleteCollectionOpCopyWith<$R2, DeleteCollectionOp, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _DeleteCollectionOpCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class SetItemCollectionsOpMapper
    extends SubClassMapperBase<SetItemCollectionsOp> {
  SetItemCollectionsOpMapper._();

  static SetItemCollectionsOpMapper? _instance;
  static SetItemCollectionsOpMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = SetItemCollectionsOpMapper._());
      VaultMetaOpMapper.ensureInitialized().addSubMapper(_instance!);
      HlcTimestampMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'SetItemCollectionsOp';

  static String _$opId(SetItemCollectionsOp v) => v.opId;
  static const Field<SetItemCollectionsOp, String> _f$opId = Field(
    'opId',
    _$opId,
  );
  static HlcTimestamp _$timestamp(SetItemCollectionsOp v) => v.timestamp;
  static const Field<SetItemCollectionsOp, HlcTimestamp> _f$timestamp = Field(
    'timestamp',
    _$timestamp,
    key: r'ts',
  );
  static String _$targetId(SetItemCollectionsOp v) => v.targetId;
  static const Field<SetItemCollectionsOp, String> _f$targetId = Field(
    'targetId',
    _$targetId,
  );
  static Set<String> _$collectionIds(SetItemCollectionsOp v) => v.collectionIds;
  static const Field<SetItemCollectionsOp, Set<String>> _f$collectionIds =
      Field('collectionIds', _$collectionIds, opt: true, def: const {});

  @override
  final MappableFields<SetItemCollectionsOp> fields = const {
    #opId: _f$opId,
    #timestamp: _f$timestamp,
    #targetId: _f$targetId,
    #collectionIds: _f$collectionIds,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'set_item_collections';
  @override
  late final ClassMapperBase superMapper =
      VaultMetaOpMapper.ensureInitialized();

  @override
  final MappingHook superHook = const VaultMetaOpEnvelopeHook();

  static SetItemCollectionsOp _instantiate(DecodingData data) {
    return SetItemCollectionsOp(
      opId: data.dec(_f$opId),
      timestamp: data.dec(_f$timestamp),
      targetId: data.dec(_f$targetId),
      collectionIds: data.dec(_f$collectionIds),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static SetItemCollectionsOp fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<SetItemCollectionsOp>(map);
  }

  static SetItemCollectionsOp fromJson(String json) {
    return ensureInitialized().decodeJson<SetItemCollectionsOp>(json);
  }
}

mixin SetItemCollectionsOpMappable {
  String toJson() {
    return SetItemCollectionsOpMapper.ensureInitialized()
        .encodeJson<SetItemCollectionsOp>(this as SetItemCollectionsOp);
  }

  Map<String, dynamic> toMap() {
    return SetItemCollectionsOpMapper.ensureInitialized()
        .encodeMap<SetItemCollectionsOp>(this as SetItemCollectionsOp);
  }

  SetItemCollectionsOpCopyWith<
    SetItemCollectionsOp,
    SetItemCollectionsOp,
    SetItemCollectionsOp
  >
  get copyWith =>
      _SetItemCollectionsOpCopyWithImpl<
        SetItemCollectionsOp,
        SetItemCollectionsOp
      >(this as SetItemCollectionsOp, $identity, $identity);
  @override
  String toString() {
    return SetItemCollectionsOpMapper.ensureInitialized().stringifyValue(
      this as SetItemCollectionsOp,
    );
  }

  @override
  bool operator ==(Object other) {
    return SetItemCollectionsOpMapper.ensureInitialized().equalsValue(
      this as SetItemCollectionsOp,
      other,
    );
  }

  @override
  int get hashCode {
    return SetItemCollectionsOpMapper.ensureInitialized().hashValue(
      this as SetItemCollectionsOp,
    );
  }
}

extension SetItemCollectionsOpValueCopy<$R, $Out>
    on ObjectCopyWith<$R, SetItemCollectionsOp, $Out> {
  SetItemCollectionsOpCopyWith<$R, SetItemCollectionsOp, $Out>
  get $asSetItemCollectionsOp => $base.as(
    (v, t, t2) => _SetItemCollectionsOpCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class SetItemCollectionsOpCopyWith<
  $R,
  $In extends SetItemCollectionsOp,
  $Out
>
    implements VaultMetaOpCopyWith<$R, $In, $Out> {
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp;
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    Set<String>? collectionIds,
  });
  SetItemCollectionsOpCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _SetItemCollectionsOpCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, SetItemCollectionsOp, $Out>
    implements SetItemCollectionsOpCopyWith<$R, SetItemCollectionsOp, $Out> {
  _SetItemCollectionsOpCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<SetItemCollectionsOp> $mapper =
      SetItemCollectionsOpMapper.ensureInitialized();
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp =>
      $value.timestamp.copyWith.$chain((v) => call(timestamp: v));
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    Set<String>? collectionIds,
  }) => $apply(
    FieldCopyWithData({
      if (opId != null) #opId: opId,
      if (timestamp != null) #timestamp: timestamp,
      if (targetId != null) #targetId: targetId,
      if (collectionIds != null) #collectionIds: collectionIds,
    }),
  );
  @override
  SetItemCollectionsOp $make(CopyWithData data) => SetItemCollectionsOp(
    opId: data.get(#opId, or: $value.opId),
    timestamp: data.get(#timestamp, or: $value.timestamp),
    targetId: data.get(#targetId, or: $value.targetId),
    collectionIds: data.get(#collectionIds, or: $value.collectionIds),
  );

  @override
  SetItemCollectionsOpCopyWith<$R2, SetItemCollectionsOp, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _SetItemCollectionsOpCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class UpsertReadingProgressOpMapper
    extends SubClassMapperBase<UpsertReadingProgressOp> {
  UpsertReadingProgressOpMapper._();

  static UpsertReadingProgressOpMapper? _instance;
  static UpsertReadingProgressOpMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(
        _instance = UpsertReadingProgressOpMapper._(),
      );
      VaultMetaOpMapper.ensureInitialized().addSubMapper(_instance!);
      HlcTimestampMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'UpsertReadingProgressOp';

  static String _$opId(UpsertReadingProgressOp v) => v.opId;
  static const Field<UpsertReadingProgressOp, String> _f$opId = Field(
    'opId',
    _$opId,
  );
  static HlcTimestamp _$timestamp(UpsertReadingProgressOp v) => v.timestamp;
  static const Field<UpsertReadingProgressOp, HlcTimestamp> _f$timestamp =
      Field('timestamp', _$timestamp, key: r'ts');
  static String _$targetId(UpsertReadingProgressOp v) => v.targetId;
  static const Field<UpsertReadingProgressOp, String> _f$targetId = Field(
    'targetId',
    _$targetId,
  );
  static int _$pageIndex(UpsertReadingProgressOp v) => v.pageIndex;
  static const Field<UpsertReadingProgressOp, int> _f$pageIndex = Field(
    'pageIndex',
    _$pageIndex,
    opt: true,
    def: 0,
  );
  static int _$totalPages(UpsertReadingProgressOp v) => v.totalPages;
  static const Field<UpsertReadingProgressOp, int> _f$totalPages = Field(
    'totalPages',
    _$totalPages,
    opt: true,
    def: 0,
  );
  static String _$readingDirection(UpsertReadingProgressOp v) =>
      v.readingDirection;
  static const Field<UpsertReadingProgressOp, String> _f$readingDirection =
      Field('readingDirection', _$readingDirection, opt: true, def: 'rtl');
  static String _$layoutMode(UpsertReadingProgressOp v) => v.layoutMode;
  static const Field<UpsertReadingProgressOp, String> _f$layoutMode = Field(
    'layoutMode',
    _$layoutMode,
    opt: true,
    def: 'auto',
  );
  static bool _$offsetFirstPage(UpsertReadingProgressOp v) => v.offsetFirstPage;
  static const Field<UpsertReadingProgressOp, bool> _f$offsetFirstPage = Field(
    'offsetFirstPage',
    _$offsetFirstPage,
    opt: true,
    def: true,
  );

  @override
  final MappableFields<UpsertReadingProgressOp> fields = const {
    #opId: _f$opId,
    #timestamp: _f$timestamp,
    #targetId: _f$targetId,
    #pageIndex: _f$pageIndex,
    #totalPages: _f$totalPages,
    #readingDirection: _f$readingDirection,
    #layoutMode: _f$layoutMode,
    #offsetFirstPage: _f$offsetFirstPage,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'upsert_reading_progress';
  @override
  late final ClassMapperBase superMapper =
      VaultMetaOpMapper.ensureInitialized();

  @override
  final MappingHook superHook = const VaultMetaOpEnvelopeHook();

  static UpsertReadingProgressOp _instantiate(DecodingData data) {
    return UpsertReadingProgressOp(
      opId: data.dec(_f$opId),
      timestamp: data.dec(_f$timestamp),
      targetId: data.dec(_f$targetId),
      pageIndex: data.dec(_f$pageIndex),
      totalPages: data.dec(_f$totalPages),
      readingDirection: data.dec(_f$readingDirection),
      layoutMode: data.dec(_f$layoutMode),
      offsetFirstPage: data.dec(_f$offsetFirstPage),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static UpsertReadingProgressOp fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<UpsertReadingProgressOp>(map);
  }

  static UpsertReadingProgressOp fromJson(String json) {
    return ensureInitialized().decodeJson<UpsertReadingProgressOp>(json);
  }
}

mixin UpsertReadingProgressOpMappable {
  String toJson() {
    return UpsertReadingProgressOpMapper.ensureInitialized()
        .encodeJson<UpsertReadingProgressOp>(this as UpsertReadingProgressOp);
  }

  Map<String, dynamic> toMap() {
    return UpsertReadingProgressOpMapper.ensureInitialized()
        .encodeMap<UpsertReadingProgressOp>(this as UpsertReadingProgressOp);
  }

  UpsertReadingProgressOpCopyWith<
    UpsertReadingProgressOp,
    UpsertReadingProgressOp,
    UpsertReadingProgressOp
  >
  get copyWith =>
      _UpsertReadingProgressOpCopyWithImpl<
        UpsertReadingProgressOp,
        UpsertReadingProgressOp
      >(this as UpsertReadingProgressOp, $identity, $identity);
  @override
  String toString() {
    return UpsertReadingProgressOpMapper.ensureInitialized().stringifyValue(
      this as UpsertReadingProgressOp,
    );
  }

  @override
  bool operator ==(Object other) {
    return UpsertReadingProgressOpMapper.ensureInitialized().equalsValue(
      this as UpsertReadingProgressOp,
      other,
    );
  }

  @override
  int get hashCode {
    return UpsertReadingProgressOpMapper.ensureInitialized().hashValue(
      this as UpsertReadingProgressOp,
    );
  }
}

extension UpsertReadingProgressOpValueCopy<$R, $Out>
    on ObjectCopyWith<$R, UpsertReadingProgressOp, $Out> {
  UpsertReadingProgressOpCopyWith<$R, UpsertReadingProgressOp, $Out>
  get $asUpsertReadingProgressOp => $base.as(
    (v, t, t2) => _UpsertReadingProgressOpCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class UpsertReadingProgressOpCopyWith<
  $R,
  $In extends UpsertReadingProgressOp,
  $Out
>
    implements VaultMetaOpCopyWith<$R, $In, $Out> {
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp;
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    int? pageIndex,
    int? totalPages,
    String? readingDirection,
    String? layoutMode,
    bool? offsetFirstPage,
  });
  UpsertReadingProgressOpCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _UpsertReadingProgressOpCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, UpsertReadingProgressOp, $Out>
    implements
        UpsertReadingProgressOpCopyWith<$R, UpsertReadingProgressOp, $Out> {
  _UpsertReadingProgressOpCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<UpsertReadingProgressOp> $mapper =
      UpsertReadingProgressOpMapper.ensureInitialized();
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp =>
      $value.timestamp.copyWith.$chain((v) => call(timestamp: v));
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    int? pageIndex,
    int? totalPages,
    String? readingDirection,
    String? layoutMode,
    bool? offsetFirstPage,
  }) => $apply(
    FieldCopyWithData({
      if (opId != null) #opId: opId,
      if (timestamp != null) #timestamp: timestamp,
      if (targetId != null) #targetId: targetId,
      if (pageIndex != null) #pageIndex: pageIndex,
      if (totalPages != null) #totalPages: totalPages,
      if (readingDirection != null) #readingDirection: readingDirection,
      if (layoutMode != null) #layoutMode: layoutMode,
      if (offsetFirstPage != null) #offsetFirstPage: offsetFirstPage,
    }),
  );
  @override
  UpsertReadingProgressOp $make(CopyWithData data) => UpsertReadingProgressOp(
    opId: data.get(#opId, or: $value.opId),
    timestamp: data.get(#timestamp, or: $value.timestamp),
    targetId: data.get(#targetId, or: $value.targetId),
    pageIndex: data.get(#pageIndex, or: $value.pageIndex),
    totalPages: data.get(#totalPages, or: $value.totalPages),
    readingDirection: data.get(#readingDirection, or: $value.readingDirection),
    layoutMode: data.get(#layoutMode, or: $value.layoutMode),
    offsetFirstPage: data.get(#offsetFirstPage, or: $value.offsetFirstPage),
  );

  @override
  UpsertReadingProgressOpCopyWith<$R2, UpsertReadingProgressOp, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _UpsertReadingProgressOpCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class UpsertPageBookmarkOpMapper
    extends SubClassMapperBase<UpsertPageBookmarkOp> {
  UpsertPageBookmarkOpMapper._();

  static UpsertPageBookmarkOpMapper? _instance;
  static UpsertPageBookmarkOpMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = UpsertPageBookmarkOpMapper._());
      VaultMetaOpMapper.ensureInitialized().addSubMapper(_instance!);
      HlcTimestampMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'UpsertPageBookmarkOp';

  static String _$opId(UpsertPageBookmarkOp v) => v.opId;
  static const Field<UpsertPageBookmarkOp, String> _f$opId = Field(
    'opId',
    _$opId,
  );
  static HlcTimestamp _$timestamp(UpsertPageBookmarkOp v) => v.timestamp;
  static const Field<UpsertPageBookmarkOp, HlcTimestamp> _f$timestamp = Field(
    'timestamp',
    _$timestamp,
    key: r'ts',
  );
  static String _$targetId(UpsertPageBookmarkOp v) => v.targetId;
  static const Field<UpsertPageBookmarkOp, String> _f$targetId = Field(
    'targetId',
    _$targetId,
  );
  static String _$itemId(UpsertPageBookmarkOp v) => v.itemId;
  static const Field<UpsertPageBookmarkOp, String> _f$itemId = Field(
    'itemId',
    _$itemId,
    opt: true,
    def: '',
  );
  static int _$pageIndex(UpsertPageBookmarkOp v) => v.pageIndex;
  static const Field<UpsertPageBookmarkOp, int> _f$pageIndex = Field(
    'pageIndex',
    _$pageIndex,
    opt: true,
    def: 0,
  );
  static String? _$chapterLabel(UpsertPageBookmarkOp v) => v.chapterLabel;
  static const Field<UpsertPageBookmarkOp, String> _f$chapterLabel = Field(
    'chapterLabel',
    _$chapterLabel,
    opt: true,
  );
  static String? _$note(UpsertPageBookmarkOp v) => v.note;
  static const Field<UpsertPageBookmarkOp, String> _f$note = Field(
    'note',
    _$note,
    opt: true,
  );
  static bool _$deleted(UpsertPageBookmarkOp v) => v.deleted;
  static const Field<UpsertPageBookmarkOp, bool> _f$deleted = Field(
    'deleted',
    _$deleted,
    opt: true,
    def: false,
  );

  @override
  final MappableFields<UpsertPageBookmarkOp> fields = const {
    #opId: _f$opId,
    #timestamp: _f$timestamp,
    #targetId: _f$targetId,
    #itemId: _f$itemId,
    #pageIndex: _f$pageIndex,
    #chapterLabel: _f$chapterLabel,
    #note: _f$note,
    #deleted: _f$deleted,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'upsert_page_bookmark';
  @override
  late final ClassMapperBase superMapper =
      VaultMetaOpMapper.ensureInitialized();

  @override
  final MappingHook superHook = const VaultMetaOpEnvelopeHook();

  static UpsertPageBookmarkOp _instantiate(DecodingData data) {
    return UpsertPageBookmarkOp(
      opId: data.dec(_f$opId),
      timestamp: data.dec(_f$timestamp),
      targetId: data.dec(_f$targetId),
      itemId: data.dec(_f$itemId),
      pageIndex: data.dec(_f$pageIndex),
      chapterLabel: data.dec(_f$chapterLabel),
      note: data.dec(_f$note),
      deleted: data.dec(_f$deleted),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static UpsertPageBookmarkOp fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<UpsertPageBookmarkOp>(map);
  }

  static UpsertPageBookmarkOp fromJson(String json) {
    return ensureInitialized().decodeJson<UpsertPageBookmarkOp>(json);
  }
}

mixin UpsertPageBookmarkOpMappable {
  String toJson() {
    return UpsertPageBookmarkOpMapper.ensureInitialized()
        .encodeJson<UpsertPageBookmarkOp>(this as UpsertPageBookmarkOp);
  }

  Map<String, dynamic> toMap() {
    return UpsertPageBookmarkOpMapper.ensureInitialized()
        .encodeMap<UpsertPageBookmarkOp>(this as UpsertPageBookmarkOp);
  }

  UpsertPageBookmarkOpCopyWith<
    UpsertPageBookmarkOp,
    UpsertPageBookmarkOp,
    UpsertPageBookmarkOp
  >
  get copyWith =>
      _UpsertPageBookmarkOpCopyWithImpl<
        UpsertPageBookmarkOp,
        UpsertPageBookmarkOp
      >(this as UpsertPageBookmarkOp, $identity, $identity);
  @override
  String toString() {
    return UpsertPageBookmarkOpMapper.ensureInitialized().stringifyValue(
      this as UpsertPageBookmarkOp,
    );
  }

  @override
  bool operator ==(Object other) {
    return UpsertPageBookmarkOpMapper.ensureInitialized().equalsValue(
      this as UpsertPageBookmarkOp,
      other,
    );
  }

  @override
  int get hashCode {
    return UpsertPageBookmarkOpMapper.ensureInitialized().hashValue(
      this as UpsertPageBookmarkOp,
    );
  }
}

extension UpsertPageBookmarkOpValueCopy<$R, $Out>
    on ObjectCopyWith<$R, UpsertPageBookmarkOp, $Out> {
  UpsertPageBookmarkOpCopyWith<$R, UpsertPageBookmarkOp, $Out>
  get $asUpsertPageBookmarkOp => $base.as(
    (v, t, t2) => _UpsertPageBookmarkOpCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class UpsertPageBookmarkOpCopyWith<
  $R,
  $In extends UpsertPageBookmarkOp,
  $Out
>
    implements VaultMetaOpCopyWith<$R, $In, $Out> {
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp;
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    String? itemId,
    int? pageIndex,
    String? chapterLabel,
    String? note,
    bool? deleted,
  });
  UpsertPageBookmarkOpCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _UpsertPageBookmarkOpCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, UpsertPageBookmarkOp, $Out>
    implements UpsertPageBookmarkOpCopyWith<$R, UpsertPageBookmarkOp, $Out> {
  _UpsertPageBookmarkOpCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<UpsertPageBookmarkOp> $mapper =
      UpsertPageBookmarkOpMapper.ensureInitialized();
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp =>
      $value.timestamp.copyWith.$chain((v) => call(timestamp: v));
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    String? itemId,
    int? pageIndex,
    Object? chapterLabel = $none,
    Object? note = $none,
    bool? deleted,
  }) => $apply(
    FieldCopyWithData({
      if (opId != null) #opId: opId,
      if (timestamp != null) #timestamp: timestamp,
      if (targetId != null) #targetId: targetId,
      if (itemId != null) #itemId: itemId,
      if (pageIndex != null) #pageIndex: pageIndex,
      if (chapterLabel != $none) #chapterLabel: chapterLabel,
      if (note != $none) #note: note,
      if (deleted != null) #deleted: deleted,
    }),
  );
  @override
  UpsertPageBookmarkOp $make(CopyWithData data) => UpsertPageBookmarkOp(
    opId: data.get(#opId, or: $value.opId),
    timestamp: data.get(#timestamp, or: $value.timestamp),
    targetId: data.get(#targetId, or: $value.targetId),
    itemId: data.get(#itemId, or: $value.itemId),
    pageIndex: data.get(#pageIndex, or: $value.pageIndex),
    chapterLabel: data.get(#chapterLabel, or: $value.chapterLabel),
    note: data.get(#note, or: $value.note),
    deleted: data.get(#deleted, or: $value.deleted),
  );

  @override
  UpsertPageBookmarkOpCopyWith<$R2, UpsertPageBookmarkOp, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _UpsertPageBookmarkOpCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class SetWideSpreadOverrideOpMapper
    extends SubClassMapperBase<SetWideSpreadOverrideOp> {
  SetWideSpreadOverrideOpMapper._();

  static SetWideSpreadOverrideOpMapper? _instance;
  static SetWideSpreadOverrideOpMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(
        _instance = SetWideSpreadOverrideOpMapper._(),
      );
      VaultMetaOpMapper.ensureInitialized().addSubMapper(_instance!);
      HlcTimestampMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'SetWideSpreadOverrideOp';

  static String _$opId(SetWideSpreadOverrideOp v) => v.opId;
  static const Field<SetWideSpreadOverrideOp, String> _f$opId = Field(
    'opId',
    _$opId,
  );
  static HlcTimestamp _$timestamp(SetWideSpreadOverrideOp v) => v.timestamp;
  static const Field<SetWideSpreadOverrideOp, HlcTimestamp> _f$timestamp =
      Field('timestamp', _$timestamp, key: r'ts');
  static String _$targetId(SetWideSpreadOverrideOp v) => v.targetId;
  static const Field<SetWideSpreadOverrideOp, String> _f$targetId = Field(
    'targetId',
    _$targetId,
  );
  static int _$pageIndex(SetWideSpreadOverrideOp v) => v.pageIndex;
  static const Field<SetWideSpreadOverrideOp, int> _f$pageIndex = Field(
    'pageIndex',
    _$pageIndex,
    opt: true,
    def: 0,
  );
  static bool _$isWideSpread(SetWideSpreadOverrideOp v) => v.isWideSpread;
  static const Field<SetWideSpreadOverrideOp, bool> _f$isWideSpread = Field(
    'isWideSpread',
    _$isWideSpread,
    opt: true,
    def: false,
  );

  @override
  final MappableFields<SetWideSpreadOverrideOp> fields = const {
    #opId: _f$opId,
    #timestamp: _f$timestamp,
    #targetId: _f$targetId,
    #pageIndex: _f$pageIndex,
    #isWideSpread: _f$isWideSpread,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'set_wide_spread_override';
  @override
  late final ClassMapperBase superMapper =
      VaultMetaOpMapper.ensureInitialized();

  @override
  final MappingHook superHook = const VaultMetaOpEnvelopeHook();

  static SetWideSpreadOverrideOp _instantiate(DecodingData data) {
    return SetWideSpreadOverrideOp(
      opId: data.dec(_f$opId),
      timestamp: data.dec(_f$timestamp),
      targetId: data.dec(_f$targetId),
      pageIndex: data.dec(_f$pageIndex),
      isWideSpread: data.dec(_f$isWideSpread),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static SetWideSpreadOverrideOp fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<SetWideSpreadOverrideOp>(map);
  }

  static SetWideSpreadOverrideOp fromJson(String json) {
    return ensureInitialized().decodeJson<SetWideSpreadOverrideOp>(json);
  }
}

mixin SetWideSpreadOverrideOpMappable {
  String toJson() {
    return SetWideSpreadOverrideOpMapper.ensureInitialized()
        .encodeJson<SetWideSpreadOverrideOp>(this as SetWideSpreadOverrideOp);
  }

  Map<String, dynamic> toMap() {
    return SetWideSpreadOverrideOpMapper.ensureInitialized()
        .encodeMap<SetWideSpreadOverrideOp>(this as SetWideSpreadOverrideOp);
  }

  SetWideSpreadOverrideOpCopyWith<
    SetWideSpreadOverrideOp,
    SetWideSpreadOverrideOp,
    SetWideSpreadOverrideOp
  >
  get copyWith =>
      _SetWideSpreadOverrideOpCopyWithImpl<
        SetWideSpreadOverrideOp,
        SetWideSpreadOverrideOp
      >(this as SetWideSpreadOverrideOp, $identity, $identity);
  @override
  String toString() {
    return SetWideSpreadOverrideOpMapper.ensureInitialized().stringifyValue(
      this as SetWideSpreadOverrideOp,
    );
  }

  @override
  bool operator ==(Object other) {
    return SetWideSpreadOverrideOpMapper.ensureInitialized().equalsValue(
      this as SetWideSpreadOverrideOp,
      other,
    );
  }

  @override
  int get hashCode {
    return SetWideSpreadOverrideOpMapper.ensureInitialized().hashValue(
      this as SetWideSpreadOverrideOp,
    );
  }
}

extension SetWideSpreadOverrideOpValueCopy<$R, $Out>
    on ObjectCopyWith<$R, SetWideSpreadOverrideOp, $Out> {
  SetWideSpreadOverrideOpCopyWith<$R, SetWideSpreadOverrideOp, $Out>
  get $asSetWideSpreadOverrideOp => $base.as(
    (v, t, t2) => _SetWideSpreadOverrideOpCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class SetWideSpreadOverrideOpCopyWith<
  $R,
  $In extends SetWideSpreadOverrideOp,
  $Out
>
    implements VaultMetaOpCopyWith<$R, $In, $Out> {
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp;
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    int? pageIndex,
    bool? isWideSpread,
  });
  SetWideSpreadOverrideOpCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _SetWideSpreadOverrideOpCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, SetWideSpreadOverrideOp, $Out>
    implements
        SetWideSpreadOverrideOpCopyWith<$R, SetWideSpreadOverrideOp, $Out> {
  _SetWideSpreadOverrideOpCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<SetWideSpreadOverrideOp> $mapper =
      SetWideSpreadOverrideOpMapper.ensureInitialized();
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp =>
      $value.timestamp.copyWith.$chain((v) => call(timestamp: v));
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    int? pageIndex,
    bool? isWideSpread,
  }) => $apply(
    FieldCopyWithData({
      if (opId != null) #opId: opId,
      if (timestamp != null) #timestamp: timestamp,
      if (targetId != null) #targetId: targetId,
      if (pageIndex != null) #pageIndex: pageIndex,
      if (isWideSpread != null) #isWideSpread: isWideSpread,
    }),
  );
  @override
  SetWideSpreadOverrideOp $make(CopyWithData data) => SetWideSpreadOverrideOp(
    opId: data.get(#opId, or: $value.opId),
    timestamp: data.get(#timestamp, or: $value.timestamp),
    targetId: data.get(#targetId, or: $value.targetId),
    pageIndex: data.get(#pageIndex, or: $value.pageIndex),
    isWideSpread: data.get(#isWideSpread, or: $value.isWideSpread),
  );

  @override
  SetWideSpreadOverrideOpCopyWith<$R2, SetWideSpreadOverrideOp, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _SetWideSpreadOverrideOpCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class UpsertClipBookmarkOpMapper
    extends SubClassMapperBase<UpsertClipBookmarkOp> {
  UpsertClipBookmarkOpMapper._();

  static UpsertClipBookmarkOpMapper? _instance;
  static UpsertClipBookmarkOpMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = UpsertClipBookmarkOpMapper._());
      VaultMetaOpMapper.ensureInitialized().addSubMapper(_instance!);
      HlcTimestampMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'UpsertClipBookmarkOp';

  static String _$opId(UpsertClipBookmarkOp v) => v.opId;
  static const Field<UpsertClipBookmarkOp, String> _f$opId = Field(
    'opId',
    _$opId,
  );
  static HlcTimestamp _$timestamp(UpsertClipBookmarkOp v) => v.timestamp;
  static const Field<UpsertClipBookmarkOp, HlcTimestamp> _f$timestamp = Field(
    'timestamp',
    _$timestamp,
    key: r'ts',
  );
  static String _$targetId(UpsertClipBookmarkOp v) => v.targetId;
  static const Field<UpsertClipBookmarkOp, String> _f$targetId = Field(
    'targetId',
    _$targetId,
  );
  static String _$itemId(UpsertClipBookmarkOp v) => v.itemId;
  static const Field<UpsertClipBookmarkOp, String> _f$itemId = Field(
    'itemId',
    _$itemId,
    opt: true,
    def: '',
  );
  static int _$startMs(UpsertClipBookmarkOp v) => v.startMs;
  static const Field<UpsertClipBookmarkOp, int> _f$startMs = Field(
    'startMs',
    _$startMs,
    opt: true,
    def: 0,
  );
  static int? _$endMs(UpsertClipBookmarkOp v) => v.endMs;
  static const Field<UpsertClipBookmarkOp, int> _f$endMs = Field(
    'endMs',
    _$endMs,
    opt: true,
  );
  static String _$label(UpsertClipBookmarkOp v) => v.label;
  static const Field<UpsertClipBookmarkOp, String> _f$label = Field(
    'label',
    _$label,
    opt: true,
    def: '',
  );
  static bool _$isLooping(UpsertClipBookmarkOp v) => v.isLooping;
  static const Field<UpsertClipBookmarkOp, bool> _f$isLooping = Field(
    'isLooping',
    _$isLooping,
    opt: true,
    def: false,
  );
  static bool _$deleted(UpsertClipBookmarkOp v) => v.deleted;
  static const Field<UpsertClipBookmarkOp, bool> _f$deleted = Field(
    'deleted',
    _$deleted,
    opt: true,
    def: false,
  );

  @override
  final MappableFields<UpsertClipBookmarkOp> fields = const {
    #opId: _f$opId,
    #timestamp: _f$timestamp,
    #targetId: _f$targetId,
    #itemId: _f$itemId,
    #startMs: _f$startMs,
    #endMs: _f$endMs,
    #label: _f$label,
    #isLooping: _f$isLooping,
    #deleted: _f$deleted,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'upsert_clip_bookmark';
  @override
  late final ClassMapperBase superMapper =
      VaultMetaOpMapper.ensureInitialized();

  @override
  final MappingHook superHook = const VaultMetaOpEnvelopeHook();

  static UpsertClipBookmarkOp _instantiate(DecodingData data) {
    return UpsertClipBookmarkOp(
      opId: data.dec(_f$opId),
      timestamp: data.dec(_f$timestamp),
      targetId: data.dec(_f$targetId),
      itemId: data.dec(_f$itemId),
      startMs: data.dec(_f$startMs),
      endMs: data.dec(_f$endMs),
      label: data.dec(_f$label),
      isLooping: data.dec(_f$isLooping),
      deleted: data.dec(_f$deleted),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static UpsertClipBookmarkOp fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<UpsertClipBookmarkOp>(map);
  }

  static UpsertClipBookmarkOp fromJson(String json) {
    return ensureInitialized().decodeJson<UpsertClipBookmarkOp>(json);
  }
}

mixin UpsertClipBookmarkOpMappable {
  String toJson() {
    return UpsertClipBookmarkOpMapper.ensureInitialized()
        .encodeJson<UpsertClipBookmarkOp>(this as UpsertClipBookmarkOp);
  }

  Map<String, dynamic> toMap() {
    return UpsertClipBookmarkOpMapper.ensureInitialized()
        .encodeMap<UpsertClipBookmarkOp>(this as UpsertClipBookmarkOp);
  }

  UpsertClipBookmarkOpCopyWith<
    UpsertClipBookmarkOp,
    UpsertClipBookmarkOp,
    UpsertClipBookmarkOp
  >
  get copyWith =>
      _UpsertClipBookmarkOpCopyWithImpl<
        UpsertClipBookmarkOp,
        UpsertClipBookmarkOp
      >(this as UpsertClipBookmarkOp, $identity, $identity);
  @override
  String toString() {
    return UpsertClipBookmarkOpMapper.ensureInitialized().stringifyValue(
      this as UpsertClipBookmarkOp,
    );
  }

  @override
  bool operator ==(Object other) {
    return UpsertClipBookmarkOpMapper.ensureInitialized().equalsValue(
      this as UpsertClipBookmarkOp,
      other,
    );
  }

  @override
  int get hashCode {
    return UpsertClipBookmarkOpMapper.ensureInitialized().hashValue(
      this as UpsertClipBookmarkOp,
    );
  }
}

extension UpsertClipBookmarkOpValueCopy<$R, $Out>
    on ObjectCopyWith<$R, UpsertClipBookmarkOp, $Out> {
  UpsertClipBookmarkOpCopyWith<$R, UpsertClipBookmarkOp, $Out>
  get $asUpsertClipBookmarkOp => $base.as(
    (v, t, t2) => _UpsertClipBookmarkOpCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class UpsertClipBookmarkOpCopyWith<
  $R,
  $In extends UpsertClipBookmarkOp,
  $Out
>
    implements VaultMetaOpCopyWith<$R, $In, $Out> {
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp;
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    String? itemId,
    int? startMs,
    int? endMs,
    String? label,
    bool? isLooping,
    bool? deleted,
  });
  UpsertClipBookmarkOpCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _UpsertClipBookmarkOpCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, UpsertClipBookmarkOp, $Out>
    implements UpsertClipBookmarkOpCopyWith<$R, UpsertClipBookmarkOp, $Out> {
  _UpsertClipBookmarkOpCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<UpsertClipBookmarkOp> $mapper =
      UpsertClipBookmarkOpMapper.ensureInitialized();
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp =>
      $value.timestamp.copyWith.$chain((v) => call(timestamp: v));
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    String? itemId,
    int? startMs,
    Object? endMs = $none,
    String? label,
    bool? isLooping,
    bool? deleted,
  }) => $apply(
    FieldCopyWithData({
      if (opId != null) #opId: opId,
      if (timestamp != null) #timestamp: timestamp,
      if (targetId != null) #targetId: targetId,
      if (itemId != null) #itemId: itemId,
      if (startMs != null) #startMs: startMs,
      if (endMs != $none) #endMs: endMs,
      if (label != null) #label: label,
      if (isLooping != null) #isLooping: isLooping,
      if (deleted != null) #deleted: deleted,
    }),
  );
  @override
  UpsertClipBookmarkOp $make(CopyWithData data) => UpsertClipBookmarkOp(
    opId: data.get(#opId, or: $value.opId),
    timestamp: data.get(#timestamp, or: $value.timestamp),
    targetId: data.get(#targetId, or: $value.targetId),
    itemId: data.get(#itemId, or: $value.itemId),
    startMs: data.get(#startMs, or: $value.startMs),
    endMs: data.get(#endMs, or: $value.endMs),
    label: data.get(#label, or: $value.label),
    isLooping: data.get(#isLooping, or: $value.isLooping),
    deleted: data.get(#deleted, or: $value.deleted),
  );

  @override
  UpsertClipBookmarkOpCopyWith<$R2, UpsertClipBookmarkOp, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _UpsertClipBookmarkOpCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class AttachSubtitleTrackOpMapper
    extends SubClassMapperBase<AttachSubtitleTrackOp> {
  AttachSubtitleTrackOpMapper._();

  static AttachSubtitleTrackOpMapper? _instance;
  static AttachSubtitleTrackOpMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AttachSubtitleTrackOpMapper._());
      VaultMetaOpMapper.ensureInitialized().addSubMapper(_instance!);
      HlcTimestampMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'AttachSubtitleTrackOp';

  static String _$opId(AttachSubtitleTrackOp v) => v.opId;
  static const Field<AttachSubtitleTrackOp, String> _f$opId = Field(
    'opId',
    _$opId,
  );
  static HlcTimestamp _$timestamp(AttachSubtitleTrackOp v) => v.timestamp;
  static const Field<AttachSubtitleTrackOp, HlcTimestamp> _f$timestamp = Field(
    'timestamp',
    _$timestamp,
    key: r'ts',
  );
  static String _$targetId(AttachSubtitleTrackOp v) => v.targetId;
  static const Field<AttachSubtitleTrackOp, String> _f$targetId = Field(
    'targetId',
    _$targetId,
  );
  static String _$itemId(AttachSubtitleTrackOp v) => v.itemId;
  static const Field<AttachSubtitleTrackOp, String> _f$itemId = Field(
    'itemId',
    _$itemId,
    opt: true,
    def: '',
  );
  static String _$label(AttachSubtitleTrackOp v) => v.label;
  static const Field<AttachSubtitleTrackOp, String> _f$label = Field(
    'label',
    _$label,
    opt: true,
    def: '',
  );
  static String _$languageCode(AttachSubtitleTrackOp v) => v.languageCode;
  static const Field<AttachSubtitleTrackOp, String> _f$languageCode = Field(
    'languageCode',
    _$languageCode,
    opt: true,
    def: 'und',
  );
  static String _$format(AttachSubtitleTrackOp v) => v.format;
  static const Field<AttachSubtitleTrackOp, String> _f$format = Field(
    'format',
    _$format,
    opt: true,
    def: 'vtt',
  );
  static String _$source(AttachSubtitleTrackOp v) => v.source;
  static const Field<AttachSubtitleTrackOp, String> _f$source = Field(
    'source',
    _$source,
    opt: true,
    def: 'imported',
  );
  static bool _$deleted(AttachSubtitleTrackOp v) => v.deleted;
  static const Field<AttachSubtitleTrackOp, bool> _f$deleted = Field(
    'deleted',
    _$deleted,
    opt: true,
    def: false,
  );

  @override
  final MappableFields<AttachSubtitleTrackOp> fields = const {
    #opId: _f$opId,
    #timestamp: _f$timestamp,
    #targetId: _f$targetId,
    #itemId: _f$itemId,
    #label: _f$label,
    #languageCode: _f$languageCode,
    #format: _f$format,
    #source: _f$source,
    #deleted: _f$deleted,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'attach_subtitle_track';
  @override
  late final ClassMapperBase superMapper =
      VaultMetaOpMapper.ensureInitialized();

  @override
  final MappingHook superHook = const VaultMetaOpEnvelopeHook();

  static AttachSubtitleTrackOp _instantiate(DecodingData data) {
    return AttachSubtitleTrackOp(
      opId: data.dec(_f$opId),
      timestamp: data.dec(_f$timestamp),
      targetId: data.dec(_f$targetId),
      itemId: data.dec(_f$itemId),
      label: data.dec(_f$label),
      languageCode: data.dec(_f$languageCode),
      format: data.dec(_f$format),
      source: data.dec(_f$source),
      deleted: data.dec(_f$deleted),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static AttachSubtitleTrackOp fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<AttachSubtitleTrackOp>(map);
  }

  static AttachSubtitleTrackOp fromJson(String json) {
    return ensureInitialized().decodeJson<AttachSubtitleTrackOp>(json);
  }
}

mixin AttachSubtitleTrackOpMappable {
  String toJson() {
    return AttachSubtitleTrackOpMapper.ensureInitialized()
        .encodeJson<AttachSubtitleTrackOp>(this as AttachSubtitleTrackOp);
  }

  Map<String, dynamic> toMap() {
    return AttachSubtitleTrackOpMapper.ensureInitialized()
        .encodeMap<AttachSubtitleTrackOp>(this as AttachSubtitleTrackOp);
  }

  AttachSubtitleTrackOpCopyWith<
    AttachSubtitleTrackOp,
    AttachSubtitleTrackOp,
    AttachSubtitleTrackOp
  >
  get copyWith =>
      _AttachSubtitleTrackOpCopyWithImpl<
        AttachSubtitleTrackOp,
        AttachSubtitleTrackOp
      >(this as AttachSubtitleTrackOp, $identity, $identity);
  @override
  String toString() {
    return AttachSubtitleTrackOpMapper.ensureInitialized().stringifyValue(
      this as AttachSubtitleTrackOp,
    );
  }

  @override
  bool operator ==(Object other) {
    return AttachSubtitleTrackOpMapper.ensureInitialized().equalsValue(
      this as AttachSubtitleTrackOp,
      other,
    );
  }

  @override
  int get hashCode {
    return AttachSubtitleTrackOpMapper.ensureInitialized().hashValue(
      this as AttachSubtitleTrackOp,
    );
  }
}

extension AttachSubtitleTrackOpValueCopy<$R, $Out>
    on ObjectCopyWith<$R, AttachSubtitleTrackOp, $Out> {
  AttachSubtitleTrackOpCopyWith<$R, AttachSubtitleTrackOp, $Out>
  get $asAttachSubtitleTrackOp => $base.as(
    (v, t, t2) => _AttachSubtitleTrackOpCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class AttachSubtitleTrackOpCopyWith<
  $R,
  $In extends AttachSubtitleTrackOp,
  $Out
>
    implements VaultMetaOpCopyWith<$R, $In, $Out> {
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp;
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    String? itemId,
    String? label,
    String? languageCode,
    String? format,
    String? source,
    bool? deleted,
  });
  AttachSubtitleTrackOpCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _AttachSubtitleTrackOpCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, AttachSubtitleTrackOp, $Out>
    implements AttachSubtitleTrackOpCopyWith<$R, AttachSubtitleTrackOp, $Out> {
  _AttachSubtitleTrackOpCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<AttachSubtitleTrackOp> $mapper =
      AttachSubtitleTrackOpMapper.ensureInitialized();
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp =>
      $value.timestamp.copyWith.$chain((v) => call(timestamp: v));
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    String? itemId,
    String? label,
    String? languageCode,
    String? format,
    String? source,
    bool? deleted,
  }) => $apply(
    FieldCopyWithData({
      if (opId != null) #opId: opId,
      if (timestamp != null) #timestamp: timestamp,
      if (targetId != null) #targetId: targetId,
      if (itemId != null) #itemId: itemId,
      if (label != null) #label: label,
      if (languageCode != null) #languageCode: languageCode,
      if (format != null) #format: format,
      if (source != null) #source: source,
      if (deleted != null) #deleted: deleted,
    }),
  );
  @override
  AttachSubtitleTrackOp $make(CopyWithData data) => AttachSubtitleTrackOp(
    opId: data.get(#opId, or: $value.opId),
    timestamp: data.get(#timestamp, or: $value.timestamp),
    targetId: data.get(#targetId, or: $value.targetId),
    itemId: data.get(#itemId, or: $value.itemId),
    label: data.get(#label, or: $value.label),
    languageCode: data.get(#languageCode, or: $value.languageCode),
    format: data.get(#format, or: $value.format),
    source: data.get(#source, or: $value.source),
    deleted: data.get(#deleted, or: $value.deleted),
  );

  @override
  AttachSubtitleTrackOpCopyWith<$R2, AttachSubtitleTrackOp, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _AttachSubtitleTrackOpCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class SetManualOrderOpMapper extends SubClassMapperBase<SetManualOrderOp> {
  SetManualOrderOpMapper._();

  static SetManualOrderOpMapper? _instance;
  static SetManualOrderOpMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = SetManualOrderOpMapper._());
      VaultMetaOpMapper.ensureInitialized().addSubMapper(_instance!);
      HlcTimestampMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'SetManualOrderOp';

  static String _$opId(SetManualOrderOp v) => v.opId;
  static const Field<SetManualOrderOp, String> _f$opId = Field('opId', _$opId);
  static HlcTimestamp _$timestamp(SetManualOrderOp v) => v.timestamp;
  static const Field<SetManualOrderOp, HlcTimestamp> _f$timestamp = Field(
    'timestamp',
    _$timestamp,
    key: r'ts',
  );
  static String _$targetId(SetManualOrderOp v) => v.targetId;
  static const Field<SetManualOrderOp, String> _f$targetId = Field(
    'targetId',
    _$targetId,
  );
  static List<String> _$orderedIds(SetManualOrderOp v) => v.orderedIds;
  static const Field<SetManualOrderOp, List<String>> _f$orderedIds = Field(
    'orderedIds',
    _$orderedIds,
    opt: true,
    def: const [],
  );

  @override
  final MappableFields<SetManualOrderOp> fields = const {
    #opId: _f$opId,
    #timestamp: _f$timestamp,
    #targetId: _f$targetId,
    #orderedIds: _f$orderedIds,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'set_manual_order';
  @override
  late final ClassMapperBase superMapper =
      VaultMetaOpMapper.ensureInitialized();

  @override
  final MappingHook superHook = const VaultMetaOpEnvelopeHook();

  static SetManualOrderOp _instantiate(DecodingData data) {
    return SetManualOrderOp(
      opId: data.dec(_f$opId),
      timestamp: data.dec(_f$timestamp),
      targetId: data.dec(_f$targetId),
      orderedIds: data.dec(_f$orderedIds),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static SetManualOrderOp fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<SetManualOrderOp>(map);
  }

  static SetManualOrderOp fromJson(String json) {
    return ensureInitialized().decodeJson<SetManualOrderOp>(json);
  }
}

mixin SetManualOrderOpMappable {
  String toJson() {
    return SetManualOrderOpMapper.ensureInitialized()
        .encodeJson<SetManualOrderOp>(this as SetManualOrderOp);
  }

  Map<String, dynamic> toMap() {
    return SetManualOrderOpMapper.ensureInitialized()
        .encodeMap<SetManualOrderOp>(this as SetManualOrderOp);
  }

  SetManualOrderOpCopyWith<SetManualOrderOp, SetManualOrderOp, SetManualOrderOp>
  get copyWith =>
      _SetManualOrderOpCopyWithImpl<SetManualOrderOp, SetManualOrderOp>(
        this as SetManualOrderOp,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return SetManualOrderOpMapper.ensureInitialized().stringifyValue(
      this as SetManualOrderOp,
    );
  }

  @override
  bool operator ==(Object other) {
    return SetManualOrderOpMapper.ensureInitialized().equalsValue(
      this as SetManualOrderOp,
      other,
    );
  }

  @override
  int get hashCode {
    return SetManualOrderOpMapper.ensureInitialized().hashValue(
      this as SetManualOrderOp,
    );
  }
}

extension SetManualOrderOpValueCopy<$R, $Out>
    on ObjectCopyWith<$R, SetManualOrderOp, $Out> {
  SetManualOrderOpCopyWith<$R, SetManualOrderOp, $Out>
  get $asSetManualOrderOp =>
      $base.as((v, t, t2) => _SetManualOrderOpCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class SetManualOrderOpCopyWith<$R, $In extends SetManualOrderOp, $Out>
    implements VaultMetaOpCopyWith<$R, $In, $Out> {
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp;
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get orderedIds;
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    List<String>? orderedIds,
  });
  SetManualOrderOpCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _SetManualOrderOpCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, SetManualOrderOp, $Out>
    implements SetManualOrderOpCopyWith<$R, SetManualOrderOp, $Out> {
  _SetManualOrderOpCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<SetManualOrderOp> $mapper =
      SetManualOrderOpMapper.ensureInitialized();
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp =>
      $value.timestamp.copyWith.$chain((v) => call(timestamp: v));
  @override
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get orderedIds =>
      ListCopyWith(
        $value.orderedIds,
        (v, t) => ObjectCopyWith(v, $identity, t),
        (v) => call(orderedIds: v),
      );
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    List<String>? orderedIds,
  }) => $apply(
    FieldCopyWithData({
      if (opId != null) #opId: opId,
      if (timestamp != null) #timestamp: timestamp,
      if (targetId != null) #targetId: targetId,
      if (orderedIds != null) #orderedIds: orderedIds,
    }),
  );
  @override
  SetManualOrderOp $make(CopyWithData data) => SetManualOrderOp(
    opId: data.get(#opId, or: $value.opId),
    timestamp: data.get(#timestamp, or: $value.timestamp),
    targetId: data.get(#targetId, or: $value.targetId),
    orderedIds: data.get(#orderedIds, or: $value.orderedIds),
  );

  @override
  SetManualOrderOpCopyWith<$R2, SetManualOrderOp, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _SetManualOrderOpCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class UpsertMediaProgressOpMapper
    extends SubClassMapperBase<UpsertMediaProgressOp> {
  UpsertMediaProgressOpMapper._();

  static UpsertMediaProgressOpMapper? _instance;
  static UpsertMediaProgressOpMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = UpsertMediaProgressOpMapper._());
      VaultMetaOpMapper.ensureInitialized().addSubMapper(_instance!);
      HlcTimestampMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'UpsertMediaProgressOp';

  static String _$opId(UpsertMediaProgressOp v) => v.opId;
  static const Field<UpsertMediaProgressOp, String> _f$opId = Field(
    'opId',
    _$opId,
  );
  static HlcTimestamp _$timestamp(UpsertMediaProgressOp v) => v.timestamp;
  static const Field<UpsertMediaProgressOp, HlcTimestamp> _f$timestamp = Field(
    'timestamp',
    _$timestamp,
    key: r'ts',
  );
  static String _$targetId(UpsertMediaProgressOp v) => v.targetId;
  static const Field<UpsertMediaProgressOp, String> _f$targetId = Field(
    'targetId',
    _$targetId,
  );
  static int _$positionMilliseconds(UpsertMediaProgressOp v) =>
      v.positionMilliseconds;
  static const Field<UpsertMediaProgressOp, int> _f$positionMilliseconds =
      Field('positionMilliseconds', _$positionMilliseconds, opt: true, def: 0);
  static int _$durationMilliseconds(UpsertMediaProgressOp v) =>
      v.durationMilliseconds;
  static const Field<UpsertMediaProgressOp, int> _f$durationMilliseconds =
      Field('durationMilliseconds', _$durationMilliseconds, opt: true, def: 0);
  static double _$playbackRate(UpsertMediaProgressOp v) => v.playbackRate;
  static const Field<UpsertMediaProgressOp, double> _f$playbackRate = Field(
    'playbackRate',
    _$playbackRate,
    opt: true,
    def: 1.0,
  );
  static String? _$audioTrackId(UpsertMediaProgressOp v) => v.audioTrackId;
  static const Field<UpsertMediaProgressOp, String> _f$audioTrackId = Field(
    'audioTrackId',
    _$audioTrackId,
    opt: true,
  );
  static String? _$primarySubtitleId(UpsertMediaProgressOp v) =>
      v.primarySubtitleId;
  static const Field<UpsertMediaProgressOp, String> _f$primarySubtitleId =
      Field('primarySubtitleId', _$primarySubtitleId, opt: true);
  static String? _$secondarySubtitleId(UpsertMediaProgressOp v) =>
      v.secondarySubtitleId;
  static const Field<UpsertMediaProgressOp, String> _f$secondarySubtitleId =
      Field('secondarySubtitleId', _$secondarySubtitleId, opt: true);
  static int _$lastOpenedAtMilliseconds(UpsertMediaProgressOp v) =>
      v.lastOpenedAtMilliseconds;
  static const Field<UpsertMediaProgressOp, int> _f$lastOpenedAtMilliseconds =
      Field('lastOpenedAtMilliseconds', _$lastOpenedAtMilliseconds);

  @override
  final MappableFields<UpsertMediaProgressOp> fields = const {
    #opId: _f$opId,
    #timestamp: _f$timestamp,
    #targetId: _f$targetId,
    #positionMilliseconds: _f$positionMilliseconds,
    #durationMilliseconds: _f$durationMilliseconds,
    #playbackRate: _f$playbackRate,
    #audioTrackId: _f$audioTrackId,
    #primarySubtitleId: _f$primarySubtitleId,
    #secondarySubtitleId: _f$secondarySubtitleId,
    #lastOpenedAtMilliseconds: _f$lastOpenedAtMilliseconds,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = 'upsert_media_progress';
  @override
  late final ClassMapperBase superMapper =
      VaultMetaOpMapper.ensureInitialized();

  @override
  final MappingHook superHook = const VaultMetaOpEnvelopeHook();

  static UpsertMediaProgressOp _instantiate(DecodingData data) {
    return UpsertMediaProgressOp(
      opId: data.dec(_f$opId),
      timestamp: data.dec(_f$timestamp),
      targetId: data.dec(_f$targetId),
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

  static UpsertMediaProgressOp fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<UpsertMediaProgressOp>(map);
  }

  static UpsertMediaProgressOp fromJson(String json) {
    return ensureInitialized().decodeJson<UpsertMediaProgressOp>(json);
  }
}

mixin UpsertMediaProgressOpMappable {
  String toJson() {
    return UpsertMediaProgressOpMapper.ensureInitialized()
        .encodeJson<UpsertMediaProgressOp>(this as UpsertMediaProgressOp);
  }

  Map<String, dynamic> toMap() {
    return UpsertMediaProgressOpMapper.ensureInitialized()
        .encodeMap<UpsertMediaProgressOp>(this as UpsertMediaProgressOp);
  }

  UpsertMediaProgressOpCopyWith<
    UpsertMediaProgressOp,
    UpsertMediaProgressOp,
    UpsertMediaProgressOp
  >
  get copyWith =>
      _UpsertMediaProgressOpCopyWithImpl<
        UpsertMediaProgressOp,
        UpsertMediaProgressOp
      >(this as UpsertMediaProgressOp, $identity, $identity);
  @override
  String toString() {
    return UpsertMediaProgressOpMapper.ensureInitialized().stringifyValue(
      this as UpsertMediaProgressOp,
    );
  }

  @override
  bool operator ==(Object other) {
    return UpsertMediaProgressOpMapper.ensureInitialized().equalsValue(
      this as UpsertMediaProgressOp,
      other,
    );
  }

  @override
  int get hashCode {
    return UpsertMediaProgressOpMapper.ensureInitialized().hashValue(
      this as UpsertMediaProgressOp,
    );
  }
}

extension UpsertMediaProgressOpValueCopy<$R, $Out>
    on ObjectCopyWith<$R, UpsertMediaProgressOp, $Out> {
  UpsertMediaProgressOpCopyWith<$R, UpsertMediaProgressOp, $Out>
  get $asUpsertMediaProgressOp => $base.as(
    (v, t, t2) => _UpsertMediaProgressOpCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class UpsertMediaProgressOpCopyWith<
  $R,
  $In extends UpsertMediaProgressOp,
  $Out
>
    implements VaultMetaOpCopyWith<$R, $In, $Out> {
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp;
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    int? positionMilliseconds,
    int? durationMilliseconds,
    double? playbackRate,
    String? audioTrackId,
    String? primarySubtitleId,
    String? secondarySubtitleId,
    int? lastOpenedAtMilliseconds,
  });
  UpsertMediaProgressOpCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _UpsertMediaProgressOpCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, UpsertMediaProgressOp, $Out>
    implements UpsertMediaProgressOpCopyWith<$R, UpsertMediaProgressOp, $Out> {
  _UpsertMediaProgressOpCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<UpsertMediaProgressOp> $mapper =
      UpsertMediaProgressOpMapper.ensureInitialized();
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp =>
      $value.timestamp.copyWith.$chain((v) => call(timestamp: v));
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    int? positionMilliseconds,
    int? durationMilliseconds,
    double? playbackRate,
    Object? audioTrackId = $none,
    Object? primarySubtitleId = $none,
    Object? secondarySubtitleId = $none,
    int? lastOpenedAtMilliseconds,
  }) => $apply(
    FieldCopyWithData({
      if (opId != null) #opId: opId,
      if (timestamp != null) #timestamp: timestamp,
      if (targetId != null) #targetId: targetId,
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
  UpsertMediaProgressOp $make(CopyWithData data) => UpsertMediaProgressOp(
    opId: data.get(#opId, or: $value.opId),
    timestamp: data.get(#timestamp, or: $value.timestamp),
    targetId: data.get(#targetId, or: $value.targetId),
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
  UpsertMediaProgressOpCopyWith<$R2, UpsertMediaProgressOp, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _UpsertMediaProgressOpCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class UnknownMetaOpMapper extends SubClassMapperBase<UnknownMetaOp> {
  UnknownMetaOpMapper._();

  static UnknownMetaOpMapper? _instance;
  static UnknownMetaOpMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = UnknownMetaOpMapper._());
      VaultMetaOpMapper.ensureInitialized().addSubMapper(_instance!);
      HlcTimestampMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'UnknownMetaOp';

  static String _$opId(UnknownMetaOp v) => v.opId;
  static const Field<UnknownMetaOp, String> _f$opId = Field('opId', _$opId);
  static HlcTimestamp _$timestamp(UnknownMetaOp v) => v.timestamp;
  static const Field<UnknownMetaOp, HlcTimestamp> _f$timestamp = Field(
    'timestamp',
    _$timestamp,
    key: r'ts',
  );
  static String _$targetId(UnknownMetaOp v) => v.targetId;
  static const Field<UnknownMetaOp, String> _f$targetId = Field(
    'targetId',
    _$targetId,
  );
  static String _$rawKind(UnknownMetaOp v) => v.rawKind;
  static const Field<UnknownMetaOp, String> _f$rawKind = Field(
    'rawKind',
    _$rawKind,
  );
  static Map<String, dynamic> _$rawPayload(UnknownMetaOp v) => v.rawPayload;
  static const Field<UnknownMetaOp, Map<String, dynamic>> _f$rawPayload = Field(
    'rawPayload',
    _$rawPayload,
    opt: true,
    def: const {},
  );

  @override
  final MappableFields<UnknownMetaOp> fields = const {
    #opId: _f$opId,
    #timestamp: _f$timestamp,
    #targetId: _f$targetId,
    #rawKind: _f$rawKind,
    #rawPayload: _f$rawPayload,
  };

  @override
  final String discriminatorKey = 'kind';
  @override
  final dynamic discriminatorValue = MappableClass.useAsDefault;
  @override
  late final ClassMapperBase superMapper =
      VaultMetaOpMapper.ensureInitialized();

  @override
  final MappingHook superHook = const VaultMetaOpEnvelopeHook();

  static UnknownMetaOp _instantiate(DecodingData data) {
    return UnknownMetaOp(
      opId: data.dec(_f$opId),
      timestamp: data.dec(_f$timestamp),
      targetId: data.dec(_f$targetId),
      rawKind: data.dec(_f$rawKind),
      rawPayload: data.dec(_f$rawPayload),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static UnknownMetaOp fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<UnknownMetaOp>(map);
  }

  static UnknownMetaOp fromJson(String json) {
    return ensureInitialized().decodeJson<UnknownMetaOp>(json);
  }
}

mixin UnknownMetaOpMappable {
  String toJson() {
    return UnknownMetaOpMapper.ensureInitialized().encodeJson<UnknownMetaOp>(
      this as UnknownMetaOp,
    );
  }

  Map<String, dynamic> toMap() {
    return UnknownMetaOpMapper.ensureInitialized().encodeMap<UnknownMetaOp>(
      this as UnknownMetaOp,
    );
  }

  UnknownMetaOpCopyWith<UnknownMetaOp, UnknownMetaOp, UnknownMetaOp>
  get copyWith => _UnknownMetaOpCopyWithImpl<UnknownMetaOp, UnknownMetaOp>(
    this as UnknownMetaOp,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return UnknownMetaOpMapper.ensureInitialized().stringifyValue(
      this as UnknownMetaOp,
    );
  }

  @override
  bool operator ==(Object other) {
    return UnknownMetaOpMapper.ensureInitialized().equalsValue(
      this as UnknownMetaOp,
      other,
    );
  }

  @override
  int get hashCode {
    return UnknownMetaOpMapper.ensureInitialized().hashValue(
      this as UnknownMetaOp,
    );
  }
}

extension UnknownMetaOpValueCopy<$R, $Out>
    on ObjectCopyWith<$R, UnknownMetaOp, $Out> {
  UnknownMetaOpCopyWith<$R, UnknownMetaOp, $Out> get $asUnknownMetaOp =>
      $base.as((v, t, t2) => _UnknownMetaOpCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class UnknownMetaOpCopyWith<$R, $In extends UnknownMetaOp, $Out>
    implements VaultMetaOpCopyWith<$R, $In, $Out> {
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp;
  MapCopyWith<$R, String, dynamic, ObjectCopyWith<$R, dynamic, dynamic>?>
  get rawPayload;
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    String? rawKind,
    Map<String, dynamic>? rawPayload,
  });
  UnknownMetaOpCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _UnknownMetaOpCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, UnknownMetaOp, $Out>
    implements UnknownMetaOpCopyWith<$R, UnknownMetaOp, $Out> {
  _UnknownMetaOpCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<UnknownMetaOp> $mapper =
      UnknownMetaOpMapper.ensureInitialized();
  @override
  HlcTimestampCopyWith<$R, HlcTimestamp, HlcTimestamp> get timestamp =>
      $value.timestamp.copyWith.$chain((v) => call(timestamp: v));
  @override
  MapCopyWith<$R, String, dynamic, ObjectCopyWith<$R, dynamic, dynamic>?>
  get rawPayload => MapCopyWith(
    $value.rawPayload,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(rawPayload: v),
  );
  @override
  $R call({
    String? opId,
    HlcTimestamp? timestamp,
    String? targetId,
    String? rawKind,
    Map<String, dynamic>? rawPayload,
  }) => $apply(
    FieldCopyWithData({
      if (opId != null) #opId: opId,
      if (timestamp != null) #timestamp: timestamp,
      if (targetId != null) #targetId: targetId,
      if (rawKind != null) #rawKind: rawKind,
      if (rawPayload != null) #rawPayload: rawPayload,
    }),
  );
  @override
  UnknownMetaOp $make(CopyWithData data) => UnknownMetaOp(
    opId: data.get(#opId, or: $value.opId),
    timestamp: data.get(#timestamp, or: $value.timestamp),
    targetId: data.get(#targetId, or: $value.targetId),
    rawKind: data.get(#rawKind, or: $value.rawKind),
    rawPayload: data.get(#rawPayload, or: $value.rawPayload),
  );

  @override
  UnknownMetaOpCopyWith<$R2, UnknownMetaOp, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _UnknownMetaOpCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class EncryptedMetadataLogMapper extends ClassMapperBase<EncryptedMetadataLog> {
  EncryptedMetadataLogMapper._();

  static EncryptedMetadataLogMapper? _instance;
  static EncryptedMetadataLogMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = EncryptedMetadataLogMapper._());
      VaultMetaOpMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'EncryptedMetadataLog';

  static String _$deviceId(EncryptedMetadataLog v) => v.deviceId;
  static const Field<EncryptedMetadataLog, String> _f$deviceId = Field(
    'deviceId',
    _$deviceId,
    hook: _LowercaseStringHook(),
  );
  static List<VaultMetaOp> _$ops(EncryptedMetadataLog v) => v.ops;
  static const Field<EncryptedMetadataLog, List<VaultMetaOp>> _f$ops = Field(
    'ops',
    _$ops,
  );
  static int _$version(EncryptedMetadataLog v) => v.version;
  static const Field<EncryptedMetadataLog, int> _f$version = Field(
    'version',
    _$version,
    opt: true,
    def: EncryptedMetadataLog.currentVersion,
  );

  @override
  final MappableFields<EncryptedMetadataLog> fields = const {
    #deviceId: _f$deviceId,
    #ops: _f$ops,
    #version: _f$version,
  };

  static EncryptedMetadataLog _instantiate(DecodingData data) {
    return EncryptedMetadataLog(
      deviceId: data.dec(_f$deviceId),
      ops: data.dec(_f$ops),
      version: data.dec(_f$version),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static EncryptedMetadataLog fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<EncryptedMetadataLog>(map);
  }

  static EncryptedMetadataLog fromJson(String json) {
    return ensureInitialized().decodeJson<EncryptedMetadataLog>(json);
  }
}

mixin EncryptedMetadataLogMappable {
  String toJson() {
    return EncryptedMetadataLogMapper.ensureInitialized()
        .encodeJson<EncryptedMetadataLog>(this as EncryptedMetadataLog);
  }

  Map<String, dynamic> toMap() {
    return EncryptedMetadataLogMapper.ensureInitialized()
        .encodeMap<EncryptedMetadataLog>(this as EncryptedMetadataLog);
  }

  EncryptedMetadataLogCopyWith<
    EncryptedMetadataLog,
    EncryptedMetadataLog,
    EncryptedMetadataLog
  >
  get copyWith =>
      _EncryptedMetadataLogCopyWithImpl<
        EncryptedMetadataLog,
        EncryptedMetadataLog
      >(this as EncryptedMetadataLog, $identity, $identity);
  @override
  String toString() {
    return EncryptedMetadataLogMapper.ensureInitialized().stringifyValue(
      this as EncryptedMetadataLog,
    );
  }

  @override
  bool operator ==(Object other) {
    return EncryptedMetadataLogMapper.ensureInitialized().equalsValue(
      this as EncryptedMetadataLog,
      other,
    );
  }

  @override
  int get hashCode {
    return EncryptedMetadataLogMapper.ensureInitialized().hashValue(
      this as EncryptedMetadataLog,
    );
  }
}

extension EncryptedMetadataLogValueCopy<$R, $Out>
    on ObjectCopyWith<$R, EncryptedMetadataLog, $Out> {
  EncryptedMetadataLogCopyWith<$R, EncryptedMetadataLog, $Out>
  get $asEncryptedMetadataLog => $base.as(
    (v, t, t2) => _EncryptedMetadataLogCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class EncryptedMetadataLogCopyWith<
  $R,
  $In extends EncryptedMetadataLog,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<
    $R,
    VaultMetaOp,
    VaultMetaOpCopyWith<$R, VaultMetaOp, VaultMetaOp>
  >
  get ops;
  $R call({String? deviceId, List<VaultMetaOp>? ops, int? version});
  EncryptedMetadataLogCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _EncryptedMetadataLogCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, EncryptedMetadataLog, $Out>
    implements EncryptedMetadataLogCopyWith<$R, EncryptedMetadataLog, $Out> {
  _EncryptedMetadataLogCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<EncryptedMetadataLog> $mapper =
      EncryptedMetadataLogMapper.ensureInitialized();
  @override
  ListCopyWith<
    $R,
    VaultMetaOp,
    VaultMetaOpCopyWith<$R, VaultMetaOp, VaultMetaOp>
  >
  get ops => ListCopyWith(
    $value.ops,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(ops: v),
  );
  @override
  $R call({String? deviceId, List<VaultMetaOp>? ops, int? version}) => $apply(
    FieldCopyWithData({
      if (deviceId != null) #deviceId: deviceId,
      if (ops != null) #ops: ops,
      if (version != null) #version: version,
    }),
  );
  @override
  EncryptedMetadataLog $make(CopyWithData data) => EncryptedMetadataLog(
    deviceId: data.get(#deviceId, or: $value.deviceId),
    ops: data.get(#ops, or: $value.ops),
    version: data.get(#version, or: $value.version),
  );

  @override
  EncryptedMetadataLogCopyWith<$R2, EncryptedMetadataLog, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _EncryptedMetadataLogCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

