// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'vault_models.dart';

class UnlockPolicyMapper extends EnumMapper<UnlockPolicy> {
  UnlockPolicyMapper._();

  static UnlockPolicyMapper? _instance;
  static UnlockPolicyMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = UnlockPolicyMapper._());
    }
    return _instance!;
  }

  static UnlockPolicy fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  UnlockPolicy decode(dynamic value) {
    switch (value) {
      case 'password_only':
        return UnlockPolicy.passwordOnly;
      case 'biometric_only':
        return UnlockPolicy.biometricOnly;
      case 'biometric_or_password':
        return UnlockPolicy.biometricOrPassword;
      default:
        return UnlockPolicy.values[0];
    }
  }

  @override
  dynamic encode(UnlockPolicy self) {
    switch (self) {
      case UnlockPolicy.passwordOnly:
        return 'password_only';
      case UnlockPolicy.biometricOnly:
        return 'biometric_only';
      case UnlockPolicy.biometricOrPassword:
        return 'biometric_or_password';
    }
  }
}

extension UnlockPolicyMapperExtension on UnlockPolicy {
  dynamic toValue() {
    UnlockPolicyMapper.ensureInitialized();
    return MapperContainer.globals.toValue<UnlockPolicy>(this);
  }
}

class StorageModeMapper extends EnumMapper<StorageMode> {
  StorageModeMapper._();

  static StorageModeMapper? _instance;
  static StorageModeMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = StorageModeMapper._());
    }
    return _instance!;
  }

  static StorageMode fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  StorageMode decode(dynamic value) {
    switch (value) {
      case 'local':
        return StorageMode.local;
      case 'icloud':
        return StorageMode.icloud;
      case 'synced_folder':
        return StorageMode.syncedFolder;
      default:
        return StorageMode.values[0];
    }
  }

  @override
  dynamic encode(StorageMode self) {
    switch (self) {
      case StorageMode.local:
        return 'local';
      case StorageMode.icloud:
        return 'icloud';
      case StorageMode.syncedFolder:
        return 'synced_folder';
    }
  }
}

extension StorageModeMapperExtension on StorageMode {
  dynamic toValue() {
    StorageModeMapper.ensureInitialized();
    return MapperContainer.globals.toValue<StorageMode>(this);
  }
}

class CloudSyncKindMapper extends EnumMapper<CloudSyncKind> {
  CloudSyncKindMapper._();

  static CloudSyncKindMapper? _instance;
  static CloudSyncKindMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = CloudSyncKindMapper._());
    }
    return _instance!;
  }

  static CloudSyncKind fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  CloudSyncKind decode(dynamic value) {
    switch (value) {
      case 'icloud':
        return CloudSyncKind.icloud;
      case 'synced_folder':
        return CloudSyncKind.syncedFolder;
      case 'none':
        return CloudSyncKind.none;
      default:
        return CloudSyncKind.values[2];
    }
  }

  @override
  dynamic encode(CloudSyncKind self) {
    switch (self) {
      case CloudSyncKind.icloud:
        return 'icloud';
      case CloudSyncKind.syncedFolder:
        return 'synced_folder';
      case CloudSyncKind.none:
        return 'none';
    }
  }
}

extension CloudSyncKindMapperExtension on CloudSyncKind {
  dynamic toValue() {
    CloudSyncKindMapper.ensureInitialized();
    return MapperContainer.globals.toValue<CloudSyncKind>(this);
  }
}

class BiometryKindMapper extends EnumMapper<BiometryKind> {
  BiometryKindMapper._();

  static BiometryKindMapper? _instance;
  static BiometryKindMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = BiometryKindMapper._());
    }
    return _instance!;
  }

  static BiometryKind fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  BiometryKind decode(dynamic value) {
    switch (value) {
      case 'face_id':
        return BiometryKind.faceID;
      case 'touch_id':
        return BiometryKind.touchID;
      case 'optic_id':
        return BiometryKind.opticID;
      case 'fingerprint':
        return BiometryKind.fingerprint;
      case 'face_unlock':
        return BiometryKind.faceUnlock;
      case 'biometric':
        return BiometryKind.biometric;
      case 'windows_hello':
        return BiometryKind.windowsHello;
      case 'none':
        return BiometryKind.none;
      default:
        return BiometryKind.values[7];
    }
  }

  @override
  dynamic encode(BiometryKind self) {
    switch (self) {
      case BiometryKind.faceID:
        return 'face_id';
      case BiometryKind.touchID:
        return 'touch_id';
      case BiometryKind.opticID:
        return 'optic_id';
      case BiometryKind.fingerprint:
        return 'fingerprint';
      case BiometryKind.faceUnlock:
        return 'face_unlock';
      case BiometryKind.biometric:
        return 'biometric';
      case BiometryKind.windowsHello:
        return 'windows_hello';
      case BiometryKind.none:
        return 'none';
    }
  }
}

extension BiometryKindMapperExtension on BiometryKind {
  dynamic toValue() {
    BiometryKindMapper.ensureInitialized();
    return MapperContainer.globals.toValue<BiometryKind>(this);
  }
}

class VaultItemKindMapper extends EnumMapper<VaultItemKind> {
  VaultItemKindMapper._();

  static VaultItemKindMapper? _instance;
  static VaultItemKindMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = VaultItemKindMapper._());
    }
    return _instance!;
  }

  static VaultItemKind fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  VaultItemKind decode(dynamic value) {
    switch (value) {
      case 'photo':
        return VaultItemKind.photo;
      case 'video':
        return VaultItemKind.video;
      case 'audio':
        return VaultItemKind.audio;
      case 'comic':
        return VaultItemKind.comic;
      case 'file':
        return VaultItemKind.file;
      case 'folder':
        return VaultItemKind.folder;
      default:
        return VaultItemKind.values[4];
    }
  }

  @override
  dynamic encode(VaultItemKind self) {
    switch (self) {
      case VaultItemKind.photo:
        return 'photo';
      case VaultItemKind.video:
        return 'video';
      case VaultItemKind.audio:
        return 'audio';
      case VaultItemKind.comic:
        return 'comic';
      case VaultItemKind.file:
        return 'file';
      case VaultItemKind.folder:
        return 'folder';
    }
  }
}

extension VaultItemKindMapperExtension on VaultItemKind {
  dynamic toValue() {
    VaultItemKindMapper.ensureInitialized();
    return MapperContainer.globals.toValue<VaultItemKind>(this);
  }
}

class VaultSearchMatchReasonMapper extends EnumMapper<VaultSearchMatchReason> {
  VaultSearchMatchReasonMapper._();

  static VaultSearchMatchReasonMapper? _instance;
  static VaultSearchMatchReasonMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = VaultSearchMatchReasonMapper._());
    }
    return _instance!;
  }

  static VaultSearchMatchReason fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  VaultSearchMatchReason decode(dynamic value) {
    switch (value) {
      case r'itemName':
        return VaultSearchMatchReason.itemName;
      case r'folderName':
        return VaultSearchMatchReason.folderName;
      case r'collection':
        return VaultSearchMatchReason.collection;
      case r'bookmark':
        return VaultSearchMatchReason.bookmark;
      default:
        throw MapperException.unknownEnumValue(value);
    }
  }

  @override
  dynamic encode(VaultSearchMatchReason self) {
    switch (self) {
      case VaultSearchMatchReason.itemName:
        return r'itemName';
      case VaultSearchMatchReason.folderName:
        return r'folderName';
      case VaultSearchMatchReason.collection:
        return r'collection';
      case VaultSearchMatchReason.bookmark:
        return r'bookmark';
    }
  }
}

extension VaultSearchMatchReasonMapperExtension on VaultSearchMatchReason {
  String toValue() {
    VaultSearchMatchReasonMapper.ensureInitialized();
    return MapperContainer.globals.toValue<VaultSearchMatchReason>(this)
        as String;
  }
}

class BrowserSortModeMapper extends EnumMapper<BrowserSortMode> {
  BrowserSortModeMapper._();

  static BrowserSortModeMapper? _instance;
  static BrowserSortModeMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = BrowserSortModeMapper._());
    }
    return _instance!;
  }

  static BrowserSortMode fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  BrowserSortMode decode(dynamic value) {
    switch (value) {
      case r'newest':
        return BrowserSortMode.newest;
      case r'oldest':
        return BrowserSortMode.oldest;
      case r'recentlyViewed':
        return BrowserSortMode.recentlyViewed;
      case r'nameAsc':
        return BrowserSortMode.nameAsc;
      case r'nameDesc':
        return BrowserSortMode.nameDesc;
      case r'largest':
        return BrowserSortMode.largest;
      case r'manual':
        return BrowserSortMode.manual;
      default:
        throw MapperException.unknownEnumValue(value);
    }
  }

  @override
  dynamic encode(BrowserSortMode self) {
    switch (self) {
      case BrowserSortMode.newest:
        return r'newest';
      case BrowserSortMode.oldest:
        return r'oldest';
      case BrowserSortMode.recentlyViewed:
        return r'recentlyViewed';
      case BrowserSortMode.nameAsc:
        return r'nameAsc';
      case BrowserSortMode.nameDesc:
        return r'nameDesc';
      case BrowserSortMode.largest:
        return r'largest';
      case BrowserSortMode.manual:
        return r'manual';
    }
  }
}

extension BrowserSortModeMapperExtension on BrowserSortMode {
  String toValue() {
    BrowserSortModeMapper.ensureInitialized();
    return MapperContainer.globals.toValue<BrowserSortMode>(this) as String;
  }
}

class VaultCapabilitiesMapper extends ClassMapperBase<VaultCapabilities> {
  VaultCapabilitiesMapper._();

  static VaultCapabilitiesMapper? _instance;
  static VaultCapabilitiesMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = VaultCapabilitiesMapper._());
      BiometryKindMapper.ensureInitialized();
      CloudSyncKindMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'VaultCapabilities';

  static BiometryKind _$biometryKind(VaultCapabilities v) => v.biometryKind;
  static const Field<VaultCapabilities, BiometryKind> _f$biometryKind = Field(
    'biometryKind',
    _$biometryKind,
  );
  static bool _$isICloudAvailable(VaultCapabilities v) => v.isICloudAvailable;
  static const Field<VaultCapabilities, bool> _f$isICloudAvailable = Field(
    'isICloudAvailable',
    _$isICloudAvailable,
  );
  static CloudSyncKind _$cloudSyncKind(VaultCapabilities v) => v.cloudSyncKind;
  static const Field<VaultCapabilities, CloudSyncKind> _f$cloudSyncKind = Field(
    'cloudSyncKind',
    _$cloudSyncKind,
    opt: true,
  );
  static String? _$syncedFolderPath(VaultCapabilities v) => v.syncedFolderPath;
  static const Field<VaultCapabilities, String> _f$syncedFolderPath = Field(
    'syncedFolderPath',
    _$syncedFolderPath,
    opt: true,
  );
  static bool _$supportsSyncedFolderConfig(VaultCapabilities v) =>
      v.supportsSyncedFolderConfig;
  static const Field<VaultCapabilities, bool> _f$supportsSyncedFolderConfig =
      Field(
        'supportsSyncedFolderConfig',
        _$supportsSyncedFolderConfig,
        opt: true,
        def: false,
      );
  static bool _$supportsPhotoLibrary(VaultCapabilities v) =>
      v.supportsPhotoLibrary;
  static const Field<VaultCapabilities, bool> _f$supportsPhotoLibrary = Field(
    'supportsPhotoLibrary',
    _$supportsPhotoLibrary,
    opt: true,
    def: true,
  );
  static bool _$supportsCamera(VaultCapabilities v) => v.supportsCamera;
  static const Field<VaultCapabilities, bool> _f$supportsCamera = Field(
    'supportsCamera',
    _$supportsCamera,
    opt: true,
    def: false,
  );
  static bool _$supportsDeletePhotoOriginals(VaultCapabilities v) =>
      v.supportsDeletePhotoOriginals;
  static const Field<VaultCapabilities, bool> _f$supportsDeletePhotoOriginals =
      Field(
        'supportsDeletePhotoOriginals',
        _$supportsDeletePhotoOriginals,
        opt: true,
        def: true,
      );
  static bool _$supportsFoldPostures(VaultCapabilities v) =>
      v.supportsFoldPostures;
  static const Field<VaultCapabilities, bool> _f$supportsFoldPostures = Field(
    'supportsFoldPostures',
    _$supportsFoldPostures,
    opt: true,
    def: true,
  );
  static bool _$supportsScreenCaptureBlock(VaultCapabilities v) =>
      v.supportsScreenCaptureBlock;
  static const Field<VaultCapabilities, bool> _f$supportsScreenCaptureBlock =
      Field(
        'supportsScreenCaptureBlock',
        _$supportsScreenCaptureBlock,
        opt: true,
        def: false,
      );
  static bool _$supportsVisionOverlay(VaultCapabilities v) =>
      v.supportsVisionOverlay;
  static const Field<VaultCapabilities, bool> _f$supportsVisionOverlay = Field(
    'supportsVisionOverlay',
    _$supportsVisionOverlay,
    opt: true,
    def: false,
  );
  static bool _$supportsNativePageLift(VaultCapabilities v) =>
      v.supportsNativePageLift;
  static const Field<VaultCapabilities, bool> _f$supportsNativePageLift = Field(
    'supportsNativePageLift',
    _$supportsNativePageLift,
    opt: true,
    def: false,
  );

  @override
  final MappableFields<VaultCapabilities> fields = const {
    #biometryKind: _f$biometryKind,
    #isICloudAvailable: _f$isICloudAvailable,
    #cloudSyncKind: _f$cloudSyncKind,
    #syncedFolderPath: _f$syncedFolderPath,
    #supportsSyncedFolderConfig: _f$supportsSyncedFolderConfig,
    #supportsPhotoLibrary: _f$supportsPhotoLibrary,
    #supportsCamera: _f$supportsCamera,
    #supportsDeletePhotoOriginals: _f$supportsDeletePhotoOriginals,
    #supportsFoldPostures: _f$supportsFoldPostures,
    #supportsScreenCaptureBlock: _f$supportsScreenCaptureBlock,
    #supportsVisionOverlay: _f$supportsVisionOverlay,
    #supportsNativePageLift: _f$supportsNativePageLift,
  };

  static VaultCapabilities _instantiate(DecodingData data) {
    return VaultCapabilities(
      biometryKind: data.dec(_f$biometryKind),
      isICloudAvailable: data.dec(_f$isICloudAvailable),
      cloudSyncKind: data.dec(_f$cloudSyncKind),
      syncedFolderPath: data.dec(_f$syncedFolderPath),
      supportsSyncedFolderConfig: data.dec(_f$supportsSyncedFolderConfig),
      supportsPhotoLibrary: data.dec(_f$supportsPhotoLibrary),
      supportsCamera: data.dec(_f$supportsCamera),
      supportsDeletePhotoOriginals: data.dec(_f$supportsDeletePhotoOriginals),
      supportsFoldPostures: data.dec(_f$supportsFoldPostures),
      supportsScreenCaptureBlock: data.dec(_f$supportsScreenCaptureBlock),
      supportsVisionOverlay: data.dec(_f$supportsVisionOverlay),
      supportsNativePageLift: data.dec(_f$supportsNativePageLift),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static VaultCapabilities fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<VaultCapabilities>(map);
  }

  static VaultCapabilities fromJson(String json) {
    return ensureInitialized().decodeJson<VaultCapabilities>(json);
  }
}

mixin VaultCapabilitiesMappable {
  String toJson() {
    return VaultCapabilitiesMapper.ensureInitialized()
        .encodeJson<VaultCapabilities>(this as VaultCapabilities);
  }

  Map<String, dynamic> toMap() {
    return VaultCapabilitiesMapper.ensureInitialized()
        .encodeMap<VaultCapabilities>(this as VaultCapabilities);
  }

  VaultCapabilitiesCopyWith<
    VaultCapabilities,
    VaultCapabilities,
    VaultCapabilities
  >
  get copyWith =>
      _VaultCapabilitiesCopyWithImpl<VaultCapabilities, VaultCapabilities>(
        this as VaultCapabilities,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return VaultCapabilitiesMapper.ensureInitialized().stringifyValue(
      this as VaultCapabilities,
    );
  }

  @override
  bool operator ==(Object other) {
    return VaultCapabilitiesMapper.ensureInitialized().equalsValue(
      this as VaultCapabilities,
      other,
    );
  }

  @override
  int get hashCode {
    return VaultCapabilitiesMapper.ensureInitialized().hashValue(
      this as VaultCapabilities,
    );
  }
}

extension VaultCapabilitiesValueCopy<$R, $Out>
    on ObjectCopyWith<$R, VaultCapabilities, $Out> {
  VaultCapabilitiesCopyWith<$R, VaultCapabilities, $Out>
  get $asVaultCapabilities => $base.as(
    (v, t, t2) => _VaultCapabilitiesCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class VaultCapabilitiesCopyWith<
  $R,
  $In extends VaultCapabilities,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    BiometryKind? biometryKind,
    bool? isICloudAvailable,
    CloudSyncKind? cloudSyncKind,
    String? syncedFolderPath,
    bool? supportsSyncedFolderConfig,
    bool? supportsPhotoLibrary,
    bool? supportsCamera,
    bool? supportsDeletePhotoOriginals,
    bool? supportsFoldPostures,
    bool? supportsScreenCaptureBlock,
    bool? supportsVisionOverlay,
    bool? supportsNativePageLift,
  });
  VaultCapabilitiesCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _VaultCapabilitiesCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, VaultCapabilities, $Out>
    implements VaultCapabilitiesCopyWith<$R, VaultCapabilities, $Out> {
  _VaultCapabilitiesCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<VaultCapabilities> $mapper =
      VaultCapabilitiesMapper.ensureInitialized();
  @override
  $R call({
    BiometryKind? biometryKind,
    bool? isICloudAvailable,
    Object? cloudSyncKind = $none,
    Object? syncedFolderPath = $none,
    bool? supportsSyncedFolderConfig,
    bool? supportsPhotoLibrary,
    bool? supportsCamera,
    bool? supportsDeletePhotoOriginals,
    bool? supportsFoldPostures,
    bool? supportsScreenCaptureBlock,
    bool? supportsVisionOverlay,
    bool? supportsNativePageLift,
  }) => $apply(
    FieldCopyWithData({
      if (biometryKind != null) #biometryKind: biometryKind,
      if (isICloudAvailable != null) #isICloudAvailable: isICloudAvailable,
      if (cloudSyncKind != $none) #cloudSyncKind: cloudSyncKind,
      if (syncedFolderPath != $none) #syncedFolderPath: syncedFolderPath,
      if (supportsSyncedFolderConfig != null)
        #supportsSyncedFolderConfig: supportsSyncedFolderConfig,
      if (supportsPhotoLibrary != null)
        #supportsPhotoLibrary: supportsPhotoLibrary,
      if (supportsCamera != null) #supportsCamera: supportsCamera,
      if (supportsDeletePhotoOriginals != null)
        #supportsDeletePhotoOriginals: supportsDeletePhotoOriginals,
      if (supportsFoldPostures != null)
        #supportsFoldPostures: supportsFoldPostures,
      if (supportsScreenCaptureBlock != null)
        #supportsScreenCaptureBlock: supportsScreenCaptureBlock,
      if (supportsVisionOverlay != null)
        #supportsVisionOverlay: supportsVisionOverlay,
      if (supportsNativePageLift != null)
        #supportsNativePageLift: supportsNativePageLift,
    }),
  );
  @override
  VaultCapabilities $make(CopyWithData data) => VaultCapabilities(
    biometryKind: data.get(#biometryKind, or: $value.biometryKind),
    isICloudAvailable: data.get(
      #isICloudAvailable,
      or: $value.isICloudAvailable,
    ),
    cloudSyncKind: data.get(#cloudSyncKind, or: $value.cloudSyncKind),
    syncedFolderPath: data.get(#syncedFolderPath, or: $value.syncedFolderPath),
    supportsSyncedFolderConfig: data.get(
      #supportsSyncedFolderConfig,
      or: $value.supportsSyncedFolderConfig,
    ),
    supportsPhotoLibrary: data.get(
      #supportsPhotoLibrary,
      or: $value.supportsPhotoLibrary,
    ),
    supportsCamera: data.get(#supportsCamera, or: $value.supportsCamera),
    supportsDeletePhotoOriginals: data.get(
      #supportsDeletePhotoOriginals,
      or: $value.supportsDeletePhotoOriginals,
    ),
    supportsFoldPostures: data.get(
      #supportsFoldPostures,
      or: $value.supportsFoldPostures,
    ),
    supportsScreenCaptureBlock: data.get(
      #supportsScreenCaptureBlock,
      or: $value.supportsScreenCaptureBlock,
    ),
    supportsVisionOverlay: data.get(
      #supportsVisionOverlay,
      or: $value.supportsVisionOverlay,
    ),
    supportsNativePageLift: data.get(
      #supportsNativePageLift,
      or: $value.supportsNativePageLift,
    ),
  );

  @override
  VaultCapabilitiesCopyWith<$R2, VaultCapabilities, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _VaultCapabilitiesCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class BoxSummaryMapper extends ClassMapperBase<BoxSummary> {
  BoxSummaryMapper._();

  static BoxSummaryMapper? _instance;
  static BoxSummaryMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = BoxSummaryMapper._());
      UnlockPolicyMapper.ensureInitialized();
      StorageModeMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'BoxSummary';

  static String _$id(BoxSummary v) => v.id;
  static const Field<BoxSummary, String> _f$id = Field('id', _$id);
  static String _$name(BoxSummary v) => v.name;
  static const Field<BoxSummary, String> _f$name = Field('name', _$name);
  static UnlockPolicy _$unlockPolicy(BoxSummary v) => v.unlockPolicy;
  static const Field<BoxSummary, UnlockPolicy> _f$unlockPolicy = Field(
    'unlockPolicy',
    _$unlockPolicy,
  );
  static StorageMode _$storageMode(BoxSummary v) => v.storageMode;
  static const Field<BoxSummary, StorageMode> _f$storageMode = Field(
    'storageMode',
    _$storageMode,
  );
  static bool _$isUnlocked(BoxSummary v) => v.isUnlocked;
  static const Field<BoxSummary, bool> _f$isUnlocked = Field(
    'isUnlocked',
    _$isUnlocked,
  );
  static int? _$itemCount(BoxSummary v) => v.itemCount;
  static const Field<BoxSummary, int> _f$itemCount = Field(
    'itemCount',
    _$itemCount,
  );
  static DateTime _$createdAt(BoxSummary v) => v.createdAt;
  static const Field<BoxSummary, DateTime> _f$createdAt = Field(
    'createdAt',
    _$createdAt,
  );
  static DateTime _$updatedAt(BoxSummary v) => v.updatedAt;
  static const Field<BoxSummary, DateTime> _f$updatedAt = Field(
    'updatedAt',
    _$updatedAt,
  );

  @override
  final MappableFields<BoxSummary> fields = const {
    #id: _f$id,
    #name: _f$name,
    #unlockPolicy: _f$unlockPolicy,
    #storageMode: _f$storageMode,
    #isUnlocked: _f$isUnlocked,
    #itemCount: _f$itemCount,
    #createdAt: _f$createdAt,
    #updatedAt: _f$updatedAt,
  };

  static BoxSummary _instantiate(DecodingData data) {
    return BoxSummary(
      id: data.dec(_f$id),
      name: data.dec(_f$name),
      unlockPolicy: data.dec(_f$unlockPolicy),
      storageMode: data.dec(_f$storageMode),
      isUnlocked: data.dec(_f$isUnlocked),
      itemCount: data.dec(_f$itemCount),
      createdAt: data.dec(_f$createdAt),
      updatedAt: data.dec(_f$updatedAt),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static BoxSummary fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<BoxSummary>(map);
  }

  static BoxSummary fromJson(String json) {
    return ensureInitialized().decodeJson<BoxSummary>(json);
  }
}

mixin BoxSummaryMappable {
  String toJson() {
    return BoxSummaryMapper.ensureInitialized().encodeJson<BoxSummary>(
      this as BoxSummary,
    );
  }

  Map<String, dynamic> toMap() {
    return BoxSummaryMapper.ensureInitialized().encodeMap<BoxSummary>(
      this as BoxSummary,
    );
  }

  BoxSummaryCopyWith<BoxSummary, BoxSummary, BoxSummary> get copyWith =>
      _BoxSummaryCopyWithImpl<BoxSummary, BoxSummary>(
        this as BoxSummary,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return BoxSummaryMapper.ensureInitialized().stringifyValue(
      this as BoxSummary,
    );
  }

  @override
  bool operator ==(Object other) {
    return BoxSummaryMapper.ensureInitialized().equalsValue(
      this as BoxSummary,
      other,
    );
  }

  @override
  int get hashCode {
    return BoxSummaryMapper.ensureInitialized().hashValue(this as BoxSummary);
  }
}

extension BoxSummaryValueCopy<$R, $Out>
    on ObjectCopyWith<$R, BoxSummary, $Out> {
  BoxSummaryCopyWith<$R, BoxSummary, $Out> get $asBoxSummary =>
      $base.as((v, t, t2) => _BoxSummaryCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class BoxSummaryCopyWith<$R, $In extends BoxSummary, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    String? id,
    String? name,
    UnlockPolicy? unlockPolicy,
    StorageMode? storageMode,
    bool? isUnlocked,
    int? itemCount,
    DateTime? createdAt,
    DateTime? updatedAt,
  });
  BoxSummaryCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _BoxSummaryCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, BoxSummary, $Out>
    implements BoxSummaryCopyWith<$R, BoxSummary, $Out> {
  _BoxSummaryCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<BoxSummary> $mapper =
      BoxSummaryMapper.ensureInitialized();
  @override
  $R call({
    String? id,
    String? name,
    UnlockPolicy? unlockPolicy,
    StorageMode? storageMode,
    bool? isUnlocked,
    Object? itemCount = $none,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (name != null) #name: name,
      if (unlockPolicy != null) #unlockPolicy: unlockPolicy,
      if (storageMode != null) #storageMode: storageMode,
      if (isUnlocked != null) #isUnlocked: isUnlocked,
      if (itemCount != $none) #itemCount: itemCount,
      if (createdAt != null) #createdAt: createdAt,
      if (updatedAt != null) #updatedAt: updatedAt,
    }),
  );
  @override
  BoxSummary $make(CopyWithData data) => BoxSummary(
    id: data.get(#id, or: $value.id),
    name: data.get(#name, or: $value.name),
    unlockPolicy: data.get(#unlockPolicy, or: $value.unlockPolicy),
    storageMode: data.get(#storageMode, or: $value.storageMode),
    isUnlocked: data.get(#isUnlocked, or: $value.isUnlocked),
    itemCount: data.get(#itemCount, or: $value.itemCount),
    createdAt: data.get(#createdAt, or: $value.createdAt),
    updatedAt: data.get(#updatedAt, or: $value.updatedAt),
  );

  @override
  BoxSummaryCopyWith<$R2, BoxSummary, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _BoxSummaryCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class VaultSearchHitMapper extends ClassMapperBase<VaultSearchHit> {
  VaultSearchHitMapper._();

  static VaultSearchHitMapper? _instance;
  static VaultSearchHitMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = VaultSearchHitMapper._());
      VaultItemMapper.ensureInitialized();
      VaultSearchMatchReasonMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'VaultSearchHit';

  static VaultItem _$item(VaultSearchHit v) => v.item;
  static const Field<VaultSearchHit, VaultItem> _f$item = Field('item', _$item);
  static List<String> _$folderPathNames(VaultSearchHit v) => v.folderPathNames;
  static const Field<VaultSearchHit, List<String>> _f$folderPathNames = Field(
    'folderPathNames',
    _$folderPathNames,
    opt: true,
    def: const [],
  );
  static VaultSearchMatchReason _$matchReason(VaultSearchHit v) =>
      v.matchReason;
  static const Field<VaultSearchHit, VaultSearchMatchReason> _f$matchReason =
      Field(
        'matchReason',
        _$matchReason,
        opt: true,
        def: VaultSearchMatchReason.itemName,
      );

  @override
  final MappableFields<VaultSearchHit> fields = const {
    #item: _f$item,
    #folderPathNames: _f$folderPathNames,
    #matchReason: _f$matchReason,
  };

  static VaultSearchHit _instantiate(DecodingData data) {
    return VaultSearchHit(
      item: data.dec(_f$item),
      folderPathNames: data.dec(_f$folderPathNames),
      matchReason: data.dec(_f$matchReason),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static VaultSearchHit fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<VaultSearchHit>(map);
  }

  static VaultSearchHit fromJson(String json) {
    return ensureInitialized().decodeJson<VaultSearchHit>(json);
  }
}

mixin VaultSearchHitMappable {
  String toJson() {
    return VaultSearchHitMapper.ensureInitialized().encodeJson<VaultSearchHit>(
      this as VaultSearchHit,
    );
  }

  Map<String, dynamic> toMap() {
    return VaultSearchHitMapper.ensureInitialized().encodeMap<VaultSearchHit>(
      this as VaultSearchHit,
    );
  }

  VaultSearchHitCopyWith<VaultSearchHit, VaultSearchHit, VaultSearchHit>
  get copyWith => _VaultSearchHitCopyWithImpl<VaultSearchHit, VaultSearchHit>(
    this as VaultSearchHit,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return VaultSearchHitMapper.ensureInitialized().stringifyValue(
      this as VaultSearchHit,
    );
  }

  @override
  bool operator ==(Object other) {
    return VaultSearchHitMapper.ensureInitialized().equalsValue(
      this as VaultSearchHit,
      other,
    );
  }

  @override
  int get hashCode {
    return VaultSearchHitMapper.ensureInitialized().hashValue(
      this as VaultSearchHit,
    );
  }
}

extension VaultSearchHitValueCopy<$R, $Out>
    on ObjectCopyWith<$R, VaultSearchHit, $Out> {
  VaultSearchHitCopyWith<$R, VaultSearchHit, $Out> get $asVaultSearchHit =>
      $base.as((v, t, t2) => _VaultSearchHitCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class VaultSearchHitCopyWith<$R, $In extends VaultSearchHit, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  VaultItemCopyWith<$R, VaultItem, VaultItem> get item;
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>>
  get folderPathNames;
  $R call({
    VaultItem? item,
    List<String>? folderPathNames,
    VaultSearchMatchReason? matchReason,
  });
  VaultSearchHitCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _VaultSearchHitCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, VaultSearchHit, $Out>
    implements VaultSearchHitCopyWith<$R, VaultSearchHit, $Out> {
  _VaultSearchHitCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<VaultSearchHit> $mapper =
      VaultSearchHitMapper.ensureInitialized();
  @override
  VaultItemCopyWith<$R, VaultItem, VaultItem> get item =>
      $value.item.copyWith.$chain((v) => call(item: v));
  @override
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>>
  get folderPathNames => ListCopyWith(
    $value.folderPathNames,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(folderPathNames: v),
  );
  @override
  $R call({
    VaultItem? item,
    List<String>? folderPathNames,
    VaultSearchMatchReason? matchReason,
  }) => $apply(
    FieldCopyWithData({
      if (item != null) #item: item,
      if (folderPathNames != null) #folderPathNames: folderPathNames,
      if (matchReason != null) #matchReason: matchReason,
    }),
  );
  @override
  VaultSearchHit $make(CopyWithData data) => VaultSearchHit(
    item: data.get(#item, or: $value.item),
    folderPathNames: data.get(#folderPathNames, or: $value.folderPathNames),
    matchReason: data.get(#matchReason, or: $value.matchReason),
  );

  @override
  VaultSearchHitCopyWith<$R2, VaultSearchHit, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _VaultSearchHitCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class VaultItemMapper extends ClassMapperBase<VaultItem> {
  VaultItemMapper._();

  static VaultItemMapper? _instance;
  static VaultItemMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = VaultItemMapper._());
      VaultItemKindMapper.ensureInitialized();
      ComicReadingProgressMapper.ensureInitialized();
      MediaPlaybackProgressMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'VaultItem';

  static String _$id(VaultItem v) => v.id;
  static const Field<VaultItem, String> _f$id = Field('id', _$id);
  static String? _$parentFolderId(VaultItem v) => v.parentFolderId;
  static const Field<VaultItem, String> _f$parentFolderId = Field(
    'parentFolderId',
    _$parentFolderId,
  );
  static VaultItemKind _$kind(VaultItem v) => v.kind;
  static const Field<VaultItem, VaultItemKind> _f$kind = Field('kind', _$kind);
  static String _$name(VaultItem v) => v.name;
  static const Field<VaultItem, String> _f$name = Field('name', _$name);
  static String _$mimeType(VaultItem v) => v.mimeType;
  static const Field<VaultItem, String> _f$mimeType = Field(
    'mimeType',
    _$mimeType,
  );
  static int _$sizeBytes(VaultItem v) => v.sizeBytes;
  static const Field<VaultItem, int> _f$sizeBytes = Field(
    'sizeBytes',
    _$sizeBytes,
  );
  static DateTime _$createdAt(VaultItem v) => v.createdAt;
  static const Field<VaultItem, DateTime> _f$createdAt = Field(
    'createdAt',
    _$createdAt,
  );
  static int? _$width(VaultItem v) => v.width;
  static const Field<VaultItem, int> _f$width = Field(
    'width',
    _$width,
    opt: true,
  );
  static int? _$height(VaultItem v) => v.height;
  static const Field<VaultItem, int> _f$height = Field(
    'height',
    _$height,
    opt: true,
  );
  static double? _$durationSeconds(VaultItem v) => v.durationSeconds;
  static const Field<VaultItem, double> _f$durationSeconds = Field(
    'durationSeconds',
    _$durationSeconds,
    opt: true,
  );
  static bool _$hasThumbnail(VaultItem v) => v.hasThumbnail;
  static const Field<VaultItem, bool> _f$hasThumbnail = Field(
    'hasThumbnail',
    _$hasThumbnail,
  );
  static bool _$hasTrickplay(VaultItem v) => v.hasTrickplay;
  static const Field<VaultItem, bool> _f$hasTrickplay = Field(
    'hasTrickplay',
    _$hasTrickplay,
    opt: true,
    def: false,
  );
  static ComicReadingProgress? _$comicProgress(VaultItem v) => v.comicProgress;
  static const Field<VaultItem, ComicReadingProgress> _f$comicProgress = Field(
    'comicProgress',
    _$comicProgress,
    opt: true,
  );
  static MediaPlaybackProgress? _$mediaProgress(VaultItem v) => v.mediaProgress;
  static const Field<VaultItem, MediaPlaybackProgress> _f$mediaProgress = Field(
    'mediaProgress',
    _$mediaProgress,
    opt: true,
  );
  static int? _$lastOpenedAtMilliseconds(VaultItem v) =>
      v.lastOpenedAtMilliseconds;
  static const Field<VaultItem, int> _f$lastOpenedAtMilliseconds = Field(
    'lastOpenedAtMilliseconds',
    _$lastOpenedAtMilliseconds,
    opt: true,
  );
  static String? _$attachedToItemId(VaultItem v) => v.attachedToItemId;
  static const Field<VaultItem, String> _f$attachedToItemId = Field(
    'attachedToItemId',
    _$attachedToItemId,
    opt: true,
  );
  static String? _$contentSha256(VaultItem v) => v.contentSha256;
  static const Field<VaultItem, String> _f$contentSha256 = Field(
    'contentSha256',
    _$contentSha256,
    opt: true,
  );
  static Map<String, dynamic> _$exif(VaultItem v) => v.exif;
  static const Field<VaultItem, Map<String, dynamic>> _f$exif = Field(
    'exif',
    _$exif,
    opt: true,
    def: const {},
  );

  @override
  final MappableFields<VaultItem> fields = const {
    #id: _f$id,
    #parentFolderId: _f$parentFolderId,
    #kind: _f$kind,
    #name: _f$name,
    #mimeType: _f$mimeType,
    #sizeBytes: _f$sizeBytes,
    #createdAt: _f$createdAt,
    #width: _f$width,
    #height: _f$height,
    #durationSeconds: _f$durationSeconds,
    #hasThumbnail: _f$hasThumbnail,
    #hasTrickplay: _f$hasTrickplay,
    #comicProgress: _f$comicProgress,
    #mediaProgress: _f$mediaProgress,
    #lastOpenedAtMilliseconds: _f$lastOpenedAtMilliseconds,
    #attachedToItemId: _f$attachedToItemId,
    #contentSha256: _f$contentSha256,
    #exif: _f$exif,
  };

  static VaultItem _instantiate(DecodingData data) {
    return VaultItem(
      id: data.dec(_f$id),
      parentFolderId: data.dec(_f$parentFolderId),
      kind: data.dec(_f$kind),
      name: data.dec(_f$name),
      mimeType: data.dec(_f$mimeType),
      sizeBytes: data.dec(_f$sizeBytes),
      createdAt: data.dec(_f$createdAt),
      width: data.dec(_f$width),
      height: data.dec(_f$height),
      durationSeconds: data.dec(_f$durationSeconds),
      hasThumbnail: data.dec(_f$hasThumbnail),
      hasTrickplay: data.dec(_f$hasTrickplay),
      comicProgress: data.dec(_f$comicProgress),
      mediaProgress: data.dec(_f$mediaProgress),
      lastOpenedAtMilliseconds: data.dec(_f$lastOpenedAtMilliseconds),
      attachedToItemId: data.dec(_f$attachedToItemId),
      contentSha256: data.dec(_f$contentSha256),
      exif: data.dec(_f$exif),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static VaultItem fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<VaultItem>(map);
  }

  static VaultItem fromJson(String json) {
    return ensureInitialized().decodeJson<VaultItem>(json);
  }
}

mixin VaultItemMappable {
  String toJson() {
    return VaultItemMapper.ensureInitialized().encodeJson<VaultItem>(
      this as VaultItem,
    );
  }

  Map<String, dynamic> toMap() {
    return VaultItemMapper.ensureInitialized().encodeMap<VaultItem>(
      this as VaultItem,
    );
  }

  VaultItemCopyWith<VaultItem, VaultItem, VaultItem> get copyWith =>
      _VaultItemCopyWithImpl<VaultItem, VaultItem>(
        this as VaultItem,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return VaultItemMapper.ensureInitialized().stringifyValue(
      this as VaultItem,
    );
  }

  @override
  bool operator ==(Object other) {
    return VaultItemMapper.ensureInitialized().equalsValue(
      this as VaultItem,
      other,
    );
  }

  @override
  int get hashCode {
    return VaultItemMapper.ensureInitialized().hashValue(this as VaultItem);
  }
}

extension VaultItemValueCopy<$R, $Out> on ObjectCopyWith<$R, VaultItem, $Out> {
  VaultItemCopyWith<$R, VaultItem, $Out> get $asVaultItem =>
      $base.as((v, t, t2) => _VaultItemCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class VaultItemCopyWith<$R, $In extends VaultItem, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ComicReadingProgressCopyWith<$R, ComicReadingProgress, ComicReadingProgress>?
  get comicProgress;
  MediaPlaybackProgressCopyWith<
    $R,
    MediaPlaybackProgress,
    MediaPlaybackProgress
  >?
  get mediaProgress;
  MapCopyWith<$R, String, dynamic, ObjectCopyWith<$R, dynamic, dynamic>?>
  get exif;
  $R call({
    String? id,
    String? parentFolderId,
    VaultItemKind? kind,
    String? name,
    String? mimeType,
    int? sizeBytes,
    DateTime? createdAt,
    int? width,
    int? height,
    double? durationSeconds,
    bool? hasThumbnail,
    bool? hasTrickplay,
    ComicReadingProgress? comicProgress,
    MediaPlaybackProgress? mediaProgress,
    int? lastOpenedAtMilliseconds,
    String? attachedToItemId,
    String? contentSha256,
    Map<String, dynamic>? exif,
  });
  VaultItemCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _VaultItemCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, VaultItem, $Out>
    implements VaultItemCopyWith<$R, VaultItem, $Out> {
  _VaultItemCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<VaultItem> $mapper =
      VaultItemMapper.ensureInitialized();
  @override
  ComicReadingProgressCopyWith<$R, ComicReadingProgress, ComicReadingProgress>?
  get comicProgress =>
      $value.comicProgress?.copyWith.$chain((v) => call(comicProgress: v));
  @override
  MediaPlaybackProgressCopyWith<
    $R,
    MediaPlaybackProgress,
    MediaPlaybackProgress
  >?
  get mediaProgress =>
      $value.mediaProgress?.copyWith.$chain((v) => call(mediaProgress: v));
  @override
  MapCopyWith<$R, String, dynamic, ObjectCopyWith<$R, dynamic, dynamic>?>
  get exif => MapCopyWith(
    $value.exif,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(exif: v),
  );
  @override
  $R call({
    String? id,
    Object? parentFolderId = $none,
    VaultItemKind? kind,
    String? name,
    String? mimeType,
    int? sizeBytes,
    DateTime? createdAt,
    Object? width = $none,
    Object? height = $none,
    Object? durationSeconds = $none,
    bool? hasThumbnail,
    bool? hasTrickplay,
    Object? comicProgress = $none,
    Object? mediaProgress = $none,
    Object? lastOpenedAtMilliseconds = $none,
    Object? attachedToItemId = $none,
    Object? contentSha256 = $none,
    Map<String, dynamic>? exif,
  }) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (parentFolderId != $none) #parentFolderId: parentFolderId,
      if (kind != null) #kind: kind,
      if (name != null) #name: name,
      if (mimeType != null) #mimeType: mimeType,
      if (sizeBytes != null) #sizeBytes: sizeBytes,
      if (createdAt != null) #createdAt: createdAt,
      if (width != $none) #width: width,
      if (height != $none) #height: height,
      if (durationSeconds != $none) #durationSeconds: durationSeconds,
      if (hasThumbnail != null) #hasThumbnail: hasThumbnail,
      if (hasTrickplay != null) #hasTrickplay: hasTrickplay,
      if (comicProgress != $none) #comicProgress: comicProgress,
      if (mediaProgress != $none) #mediaProgress: mediaProgress,
      if (lastOpenedAtMilliseconds != $none)
        #lastOpenedAtMilliseconds: lastOpenedAtMilliseconds,
      if (attachedToItemId != $none) #attachedToItemId: attachedToItemId,
      if (contentSha256 != $none) #contentSha256: contentSha256,
      if (exif != null) #exif: exif,
    }),
  );
  @override
  VaultItem $make(CopyWithData data) => VaultItem(
    id: data.get(#id, or: $value.id),
    parentFolderId: data.get(#parentFolderId, or: $value.parentFolderId),
    kind: data.get(#kind, or: $value.kind),
    name: data.get(#name, or: $value.name),
    mimeType: data.get(#mimeType, or: $value.mimeType),
    sizeBytes: data.get(#sizeBytes, or: $value.sizeBytes),
    createdAt: data.get(#createdAt, or: $value.createdAt),
    width: data.get(#width, or: $value.width),
    height: data.get(#height, or: $value.height),
    durationSeconds: data.get(#durationSeconds, or: $value.durationSeconds),
    hasThumbnail: data.get(#hasThumbnail, or: $value.hasThumbnail),
    hasTrickplay: data.get(#hasTrickplay, or: $value.hasTrickplay),
    comicProgress: data.get(#comicProgress, or: $value.comicProgress),
    mediaProgress: data.get(#mediaProgress, or: $value.mediaProgress),
    lastOpenedAtMilliseconds: data.get(
      #lastOpenedAtMilliseconds,
      or: $value.lastOpenedAtMilliseconds,
    ),
    attachedToItemId: data.get(#attachedToItemId, or: $value.attachedToItemId),
    contentSha256: data.get(#contentSha256, or: $value.contentSha256),
    exif: data.get(#exif, or: $value.exif),
  );

  @override
  VaultItemCopyWith<$R2, VaultItem, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _VaultItemCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class VaultDragPayloadMapper extends ClassMapperBase<VaultDragPayload> {
  VaultDragPayloadMapper._();

  static VaultDragPayloadMapper? _instance;
  static VaultDragPayloadMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = VaultDragPayloadMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'VaultDragPayload';

  static String _$boxId(VaultDragPayload v) => v.boxId;
  static const Field<VaultDragPayload, String> _f$boxId = Field(
    'boxId',
    _$boxId,
  );
  static List<String> _$itemIds(VaultDragPayload v) => v.itemIds;
  static const Field<VaultDragPayload, List<String>> _f$itemIds = Field(
    'itemIds',
    _$itemIds,
  );
  static bool _$includesFolders(VaultDragPayload v) => v.includesFolders;
  static const Field<VaultDragPayload, bool> _f$includesFolders = Field(
    'includesFolders',
    _$includesFolders,
    opt: true,
    def: false,
  );

  @override
  final MappableFields<VaultDragPayload> fields = const {
    #boxId: _f$boxId,
    #itemIds: _f$itemIds,
    #includesFolders: _f$includesFolders,
  };

  static VaultDragPayload _instantiate(DecodingData data) {
    return VaultDragPayload(
      boxId: data.dec(_f$boxId),
      itemIds: data.dec(_f$itemIds),
      includesFolders: data.dec(_f$includesFolders),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static VaultDragPayload fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<VaultDragPayload>(map);
  }

  static VaultDragPayload fromJson(String json) {
    return ensureInitialized().decodeJson<VaultDragPayload>(json);
  }
}

mixin VaultDragPayloadMappable {
  String toJson() {
    return VaultDragPayloadMapper.ensureInitialized()
        .encodeJson<VaultDragPayload>(this as VaultDragPayload);
  }

  Map<String, dynamic> toMap() {
    return VaultDragPayloadMapper.ensureInitialized()
        .encodeMap<VaultDragPayload>(this as VaultDragPayload);
  }

  VaultDragPayloadCopyWith<VaultDragPayload, VaultDragPayload, VaultDragPayload>
  get copyWith =>
      _VaultDragPayloadCopyWithImpl<VaultDragPayload, VaultDragPayload>(
        this as VaultDragPayload,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return VaultDragPayloadMapper.ensureInitialized().stringifyValue(
      this as VaultDragPayload,
    );
  }

  @override
  bool operator ==(Object other) {
    return VaultDragPayloadMapper.ensureInitialized().equalsValue(
      this as VaultDragPayload,
      other,
    );
  }

  @override
  int get hashCode {
    return VaultDragPayloadMapper.ensureInitialized().hashValue(
      this as VaultDragPayload,
    );
  }
}

extension VaultDragPayloadValueCopy<$R, $Out>
    on ObjectCopyWith<$R, VaultDragPayload, $Out> {
  VaultDragPayloadCopyWith<$R, VaultDragPayload, $Out>
  get $asVaultDragPayload =>
      $base.as((v, t, t2) => _VaultDragPayloadCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class VaultDragPayloadCopyWith<$R, $In extends VaultDragPayload, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get itemIds;
  $R call({String? boxId, List<String>? itemIds, bool? includesFolders});
  VaultDragPayloadCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _VaultDragPayloadCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, VaultDragPayload, $Out>
    implements VaultDragPayloadCopyWith<$R, VaultDragPayload, $Out> {
  _VaultDragPayloadCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<VaultDragPayload> $mapper =
      VaultDragPayloadMapper.ensureInitialized();
  @override
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get itemIds =>
      ListCopyWith(
        $value.itemIds,
        (v, t) => ObjectCopyWith(v, $identity, t),
        (v) => call(itemIds: v),
      );
  @override
  $R call({String? boxId, List<String>? itemIds, bool? includesFolders}) =>
      $apply(
        FieldCopyWithData({
          if (boxId != null) #boxId: boxId,
          if (itemIds != null) #itemIds: itemIds,
          if (includesFolders != null) #includesFolders: includesFolders,
        }),
      );
  @override
  VaultDragPayload $make(CopyWithData data) => VaultDragPayload(
    boxId: data.get(#boxId, or: $value.boxId),
    itemIds: data.get(#itemIds, or: $value.itemIds),
    includesFolders: data.get(#includesFolders, or: $value.includesFolders),
  );

  @override
  VaultDragPayloadCopyWith<$R2, VaultDragPayload, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _VaultDragPayloadCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class VaultFolderNodeMapper extends ClassMapperBase<VaultFolderNode> {
  VaultFolderNodeMapper._();

  static VaultFolderNodeMapper? _instance;
  static VaultFolderNodeMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = VaultFolderNodeMapper._());
      VaultFolderNodeMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'VaultFolderNode';

  static String _$id(VaultFolderNode v) => v.id;
  static const Field<VaultFolderNode, String> _f$id = Field('id', _$id);
  static String _$name(VaultFolderNode v) => v.name;
  static const Field<VaultFolderNode, String> _f$name = Field('name', _$name);
  static String? _$parentFolderId(VaultFolderNode v) => v.parentFolderId;
  static const Field<VaultFolderNode, String> _f$parentFolderId = Field(
    'parentFolderId',
    _$parentFolderId,
    opt: true,
  );
  static int _$itemCount(VaultFolderNode v) => v.itemCount;
  static const Field<VaultFolderNode, int> _f$itemCount = Field(
    'itemCount',
    _$itemCount,
    opt: true,
    def: 0,
  );
  static List<String> _$previewItemIds(VaultFolderNode v) => v.previewItemIds;
  static const Field<VaultFolderNode, List<String>> _f$previewItemIds = Field(
    'previewItemIds',
    _$previewItemIds,
    opt: true,
    def: const [],
  );
  static List<VaultFolderNode> _$children(VaultFolderNode v) => v.children;
  static const Field<VaultFolderNode, List<VaultFolderNode>> _f$children =
      Field('children', _$children, opt: true, def: const []);

  @override
  final MappableFields<VaultFolderNode> fields = const {
    #id: _f$id,
    #name: _f$name,
    #parentFolderId: _f$parentFolderId,
    #itemCount: _f$itemCount,
    #previewItemIds: _f$previewItemIds,
    #children: _f$children,
  };

  static VaultFolderNode _instantiate(DecodingData data) {
    return VaultFolderNode(
      id: data.dec(_f$id),
      name: data.dec(_f$name),
      parentFolderId: data.dec(_f$parentFolderId),
      itemCount: data.dec(_f$itemCount),
      previewItemIds: data.dec(_f$previewItemIds),
      children: data.dec(_f$children),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static VaultFolderNode fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<VaultFolderNode>(map);
  }

  static VaultFolderNode fromJson(String json) {
    return ensureInitialized().decodeJson<VaultFolderNode>(json);
  }
}

mixin VaultFolderNodeMappable {
  String toJson() {
    return VaultFolderNodeMapper.ensureInitialized()
        .encodeJson<VaultFolderNode>(this as VaultFolderNode);
  }

  Map<String, dynamic> toMap() {
    return VaultFolderNodeMapper.ensureInitialized().encodeMap<VaultFolderNode>(
      this as VaultFolderNode,
    );
  }

  VaultFolderNodeCopyWith<VaultFolderNode, VaultFolderNode, VaultFolderNode>
  get copyWith =>
      _VaultFolderNodeCopyWithImpl<VaultFolderNode, VaultFolderNode>(
        this as VaultFolderNode,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return VaultFolderNodeMapper.ensureInitialized().stringifyValue(
      this as VaultFolderNode,
    );
  }

  @override
  bool operator ==(Object other) {
    return VaultFolderNodeMapper.ensureInitialized().equalsValue(
      this as VaultFolderNode,
      other,
    );
  }

  @override
  int get hashCode {
    return VaultFolderNodeMapper.ensureInitialized().hashValue(
      this as VaultFolderNode,
    );
  }
}

extension VaultFolderNodeValueCopy<$R, $Out>
    on ObjectCopyWith<$R, VaultFolderNode, $Out> {
  VaultFolderNodeCopyWith<$R, VaultFolderNode, $Out> get $asVaultFolderNode =>
      $base.as((v, t, t2) => _VaultFolderNodeCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class VaultFolderNodeCopyWith<$R, $In extends VaultFolderNode, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>>
  get previewItemIds;
  ListCopyWith<
    $R,
    VaultFolderNode,
    VaultFolderNodeCopyWith<$R, VaultFolderNode, VaultFolderNode>
  >
  get children;
  $R call({
    String? id,
    String? name,
    String? parentFolderId,
    int? itemCount,
    List<String>? previewItemIds,
    List<VaultFolderNode>? children,
  });
  VaultFolderNodeCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _VaultFolderNodeCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, VaultFolderNode, $Out>
    implements VaultFolderNodeCopyWith<$R, VaultFolderNode, $Out> {
  _VaultFolderNodeCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<VaultFolderNode> $mapper =
      VaultFolderNodeMapper.ensureInitialized();
  @override
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>>
  get previewItemIds => ListCopyWith(
    $value.previewItemIds,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(previewItemIds: v),
  );
  @override
  ListCopyWith<
    $R,
    VaultFolderNode,
    VaultFolderNodeCopyWith<$R, VaultFolderNode, VaultFolderNode>
  >
  get children => ListCopyWith(
    $value.children,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(children: v),
  );
  @override
  $R call({
    String? id,
    String? name,
    Object? parentFolderId = $none,
    int? itemCount,
    List<String>? previewItemIds,
    List<VaultFolderNode>? children,
  }) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (name != null) #name: name,
      if (parentFolderId != $none) #parentFolderId: parentFolderId,
      if (itemCount != null) #itemCount: itemCount,
      if (previewItemIds != null) #previewItemIds: previewItemIds,
      if (children != null) #children: children,
    }),
  );
  @override
  VaultFolderNode $make(CopyWithData data) => VaultFolderNode(
    id: data.get(#id, or: $value.id),
    name: data.get(#name, or: $value.name),
    parentFolderId: data.get(#parentFolderId, or: $value.parentFolderId),
    itemCount: data.get(#itemCount, or: $value.itemCount),
    previewItemIds: data.get(#previewItemIds, or: $value.previewItemIds),
    children: data.get(#children, or: $value.children),
  );

  @override
  VaultFolderNodeCopyWith<$R2, VaultFolderNode, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _VaultFolderNodeCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class VaultCollectionMapper extends ClassMapperBase<VaultCollection> {
  VaultCollectionMapper._();

  static VaultCollectionMapper? _instance;
  static VaultCollectionMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = VaultCollectionMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'VaultCollection';

  static String _$id(VaultCollection v) => v.id;
  static const Field<VaultCollection, String> _f$id = Field('id', _$id);
  static String _$name(VaultCollection v) => v.name;
  static const Field<VaultCollection, String> _f$name = Field('name', _$name);
  static int _$itemCount(VaultCollection v) => v.itemCount;
  static const Field<VaultCollection, int> _f$itemCount = Field(
    'itemCount',
    _$itemCount,
    opt: true,
    def: 0,
  );

  @override
  final MappableFields<VaultCollection> fields = const {
    #id: _f$id,
    #name: _f$name,
    #itemCount: _f$itemCount,
  };

  static VaultCollection _instantiate(DecodingData data) {
    return VaultCollection(
      id: data.dec(_f$id),
      name: data.dec(_f$name),
      itemCount: data.dec(_f$itemCount),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static VaultCollection fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<VaultCollection>(map);
  }

  static VaultCollection fromJson(String json) {
    return ensureInitialized().decodeJson<VaultCollection>(json);
  }
}

mixin VaultCollectionMappable {
  String toJson() {
    return VaultCollectionMapper.ensureInitialized()
        .encodeJson<VaultCollection>(this as VaultCollection);
  }

  Map<String, dynamic> toMap() {
    return VaultCollectionMapper.ensureInitialized().encodeMap<VaultCollection>(
      this as VaultCollection,
    );
  }

  VaultCollectionCopyWith<VaultCollection, VaultCollection, VaultCollection>
  get copyWith =>
      _VaultCollectionCopyWithImpl<VaultCollection, VaultCollection>(
        this as VaultCollection,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return VaultCollectionMapper.ensureInitialized().stringifyValue(
      this as VaultCollection,
    );
  }

  @override
  bool operator ==(Object other) {
    return VaultCollectionMapper.ensureInitialized().equalsValue(
      this as VaultCollection,
      other,
    );
  }

  @override
  int get hashCode {
    return VaultCollectionMapper.ensureInitialized().hashValue(
      this as VaultCollection,
    );
  }
}

extension VaultCollectionValueCopy<$R, $Out>
    on ObjectCopyWith<$R, VaultCollection, $Out> {
  VaultCollectionCopyWith<$R, VaultCollection, $Out> get $asVaultCollection =>
      $base.as((v, t, t2) => _VaultCollectionCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class VaultCollectionCopyWith<$R, $In extends VaultCollection, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? id, String? name, int? itemCount});
  VaultCollectionCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _VaultCollectionCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, VaultCollection, $Out>
    implements VaultCollectionCopyWith<$R, VaultCollection, $Out> {
  _VaultCollectionCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<VaultCollection> $mapper =
      VaultCollectionMapper.ensureInitialized();
  @override
  $R call({String? id, String? name, int? itemCount}) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (name != null) #name: name,
      if (itemCount != null) #itemCount: itemCount,
    }),
  );
  @override
  VaultCollection $make(CopyWithData data) => VaultCollection(
    id: data.get(#id, or: $value.id),
    name: data.get(#name, or: $value.name),
    itemCount: data.get(#itemCount, or: $value.itemCount),
  );

  @override
  VaultCollectionCopyWith<$R2, VaultCollection, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _VaultCollectionCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class ImportBatchProgressMapper extends ClassMapperBase<ImportBatchProgress> {
  ImportBatchProgressMapper._();

  static ImportBatchProgressMapper? _instance;
  static ImportBatchProgressMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ImportBatchProgressMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'ImportBatchProgress';

  static String _$boxId(ImportBatchProgress v) => v.boxId;
  static const Field<ImportBatchProgress, String> _f$boxId = Field(
    'boxId',
    _$boxId,
  );
  static int _$completed(ImportBatchProgress v) => v.completed;
  static const Field<ImportBatchProgress, int> _f$completed = Field(
    'completed',
    _$completed,
  );
  static int _$total(ImportBatchProgress v) => v.total;
  static const Field<ImportBatchProgress, int> _f$total = Field(
    'total',
    _$total,
  );
  static bool _$isCancelling(ImportBatchProgress v) => v.isCancelling;
  static const Field<ImportBatchProgress, bool> _f$isCancelling = Field(
    'isCancelling',
    _$isCancelling,
    opt: true,
    def: false,
  );

  @override
  final MappableFields<ImportBatchProgress> fields = const {
    #boxId: _f$boxId,
    #completed: _f$completed,
    #total: _f$total,
    #isCancelling: _f$isCancelling,
  };

  static ImportBatchProgress _instantiate(DecodingData data) {
    return ImportBatchProgress(
      boxId: data.dec(_f$boxId),
      completed: data.dec(_f$completed),
      total: data.dec(_f$total),
      isCancelling: data.dec(_f$isCancelling),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static ImportBatchProgress fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ImportBatchProgress>(map);
  }

  static ImportBatchProgress fromJson(String json) {
    return ensureInitialized().decodeJson<ImportBatchProgress>(json);
  }
}

mixin ImportBatchProgressMappable {
  String toJson() {
    return ImportBatchProgressMapper.ensureInitialized()
        .encodeJson<ImportBatchProgress>(this as ImportBatchProgress);
  }

  Map<String, dynamic> toMap() {
    return ImportBatchProgressMapper.ensureInitialized()
        .encodeMap<ImportBatchProgress>(this as ImportBatchProgress);
  }

  ImportBatchProgressCopyWith<
    ImportBatchProgress,
    ImportBatchProgress,
    ImportBatchProgress
  >
  get copyWith =>
      _ImportBatchProgressCopyWithImpl<
        ImportBatchProgress,
        ImportBatchProgress
      >(this as ImportBatchProgress, $identity, $identity);
  @override
  String toString() {
    return ImportBatchProgressMapper.ensureInitialized().stringifyValue(
      this as ImportBatchProgress,
    );
  }

  @override
  bool operator ==(Object other) {
    return ImportBatchProgressMapper.ensureInitialized().equalsValue(
      this as ImportBatchProgress,
      other,
    );
  }

  @override
  int get hashCode {
    return ImportBatchProgressMapper.ensureInitialized().hashValue(
      this as ImportBatchProgress,
    );
  }
}

extension ImportBatchProgressValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ImportBatchProgress, $Out> {
  ImportBatchProgressCopyWith<$R, ImportBatchProgress, $Out>
  get $asImportBatchProgress => $base.as(
    (v, t, t2) => _ImportBatchProgressCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class ImportBatchProgressCopyWith<
  $R,
  $In extends ImportBatchProgress,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? boxId, int? completed, int? total, bool? isCancelling});
  ImportBatchProgressCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ImportBatchProgressCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ImportBatchProgress, $Out>
    implements ImportBatchProgressCopyWith<$R, ImportBatchProgress, $Out> {
  _ImportBatchProgressCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ImportBatchProgress> $mapper =
      ImportBatchProgressMapper.ensureInitialized();
  @override
  $R call({String? boxId, int? completed, int? total, bool? isCancelling}) =>
      $apply(
        FieldCopyWithData({
          if (boxId != null) #boxId: boxId,
          if (completed != null) #completed: completed,
          if (total != null) #total: total,
          if (isCancelling != null) #isCancelling: isCancelling,
        }),
      );
  @override
  ImportBatchProgress $make(CopyWithData data) => ImportBatchProgress(
    boxId: data.get(#boxId, or: $value.boxId),
    completed: data.get(#completed, or: $value.completed),
    total: data.get(#total, or: $value.total),
    isCancelling: data.get(#isCancelling, or: $value.isCancelling),
  );

  @override
  ImportBatchProgressCopyWith<$R2, ImportBatchProgress, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _ImportBatchProgressCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class ImportResultMapper extends ClassMapperBase<ImportResult> {
  ImportResultMapper._();

  static ImportResultMapper? _instance;
  static ImportResultMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ImportResultMapper._());
      VaultItemMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'ImportResult';

  static List<VaultItem> _$importedItems(ImportResult v) => v.importedItems;
  static const Field<ImportResult, List<VaultItem>> _f$importedItems = Field(
    'importedItems',
    _$importedItems,
  );
  static bool _$originalsDeleted(ImportResult v) => v.originalsDeleted;
  static const Field<ImportResult, bool> _f$originalsDeleted = Field(
    'originalsDeleted',
    _$originalsDeleted,
  );
  static int _$skippedCount(ImportResult v) => v.skippedCount;
  static const Field<ImportResult, int> _f$skippedCount = Field(
    'skippedCount',
    _$skippedCount,
  );
  static int _$duplicateCount(ImportResult v) => v.duplicateCount;
  static const Field<ImportResult, int> _f$duplicateCount = Field(
    'duplicateCount',
    _$duplicateCount,
    opt: true,
    def: 0,
  );

  @override
  final MappableFields<ImportResult> fields = const {
    #importedItems: _f$importedItems,
    #originalsDeleted: _f$originalsDeleted,
    #skippedCount: _f$skippedCount,
    #duplicateCount: _f$duplicateCount,
  };

  static ImportResult _instantiate(DecodingData data) {
    return ImportResult(
      importedItems: data.dec(_f$importedItems),
      originalsDeleted: data.dec(_f$originalsDeleted),
      skippedCount: data.dec(_f$skippedCount),
      duplicateCount: data.dec(_f$duplicateCount),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static ImportResult fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ImportResult>(map);
  }

  static ImportResult fromJson(String json) {
    return ensureInitialized().decodeJson<ImportResult>(json);
  }
}

mixin ImportResultMappable {
  String toJson() {
    return ImportResultMapper.ensureInitialized().encodeJson<ImportResult>(
      this as ImportResult,
    );
  }

  Map<String, dynamic> toMap() {
    return ImportResultMapper.ensureInitialized().encodeMap<ImportResult>(
      this as ImportResult,
    );
  }

  ImportResultCopyWith<ImportResult, ImportResult, ImportResult> get copyWith =>
      _ImportResultCopyWithImpl<ImportResult, ImportResult>(
        this as ImportResult,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return ImportResultMapper.ensureInitialized().stringifyValue(
      this as ImportResult,
    );
  }

  @override
  bool operator ==(Object other) {
    return ImportResultMapper.ensureInitialized().equalsValue(
      this as ImportResult,
      other,
    );
  }

  @override
  int get hashCode {
    return ImportResultMapper.ensureInitialized().hashValue(
      this as ImportResult,
    );
  }
}

extension ImportResultValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ImportResult, $Out> {
  ImportResultCopyWith<$R, ImportResult, $Out> get $asImportResult =>
      $base.as((v, t, t2) => _ImportResultCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class ImportResultCopyWith<$R, $In extends ImportResult, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, VaultItem, VaultItemCopyWith<$R, VaultItem, VaultItem>>
  get importedItems;
  $R call({
    List<VaultItem>? importedItems,
    bool? originalsDeleted,
    int? skippedCount,
    int? duplicateCount,
  });
  ImportResultCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _ImportResultCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ImportResult, $Out>
    implements ImportResultCopyWith<$R, ImportResult, $Out> {
  _ImportResultCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ImportResult> $mapper =
      ImportResultMapper.ensureInitialized();
  @override
  ListCopyWith<$R, VaultItem, VaultItemCopyWith<$R, VaultItem, VaultItem>>
  get importedItems => ListCopyWith(
    $value.importedItems,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(importedItems: v),
  );
  @override
  $R call({
    List<VaultItem>? importedItems,
    bool? originalsDeleted,
    int? skippedCount,
    int? duplicateCount,
  }) => $apply(
    FieldCopyWithData({
      if (importedItems != null) #importedItems: importedItems,
      if (originalsDeleted != null) #originalsDeleted: originalsDeleted,
      if (skippedCount != null) #skippedCount: skippedCount,
      if (duplicateCount != null) #duplicateCount: duplicateCount,
    }),
  );
  @override
  ImportResult $make(CopyWithData data) => ImportResult(
    importedItems: data.get(#importedItems, or: $value.importedItems),
    originalsDeleted: data.get(#originalsDeleted, or: $value.originalsDeleted),
    skippedCount: data.get(#skippedCount, or: $value.skippedCount),
    duplicateCount: data.get(#duplicateCount, or: $value.duplicateCount),
  );

  @override
  ImportResultCopyWith<$R2, ImportResult, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ImportResultCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

