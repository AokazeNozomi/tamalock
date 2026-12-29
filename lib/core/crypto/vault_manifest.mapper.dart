// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'vault_manifest.dart';

class VaultKeySlotKindMapper extends EnumMapper<VaultKeySlotKind> {
  VaultKeySlotKindMapper._();

  static VaultKeySlotKindMapper? _instance;
  static VaultKeySlotKindMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = VaultKeySlotKindMapper._());
    }
    return _instance!;
  }

  static VaultKeySlotKind fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  VaultKeySlotKind decode(dynamic value) {
    switch (value) {
      case 'password_argon2id':
        return VaultKeySlotKind.password;
      case 'hybrid_mlkem1024_x25519':
        return VaultKeySlotKind.hybridPqBiometric;
      default:
        throw MapperException.unknownEnumValue(value);
    }
  }

  @override
  dynamic encode(VaultKeySlotKind self) {
    switch (self) {
      case VaultKeySlotKind.password:
        return 'password_argon2id';
      case VaultKeySlotKind.hybridPqBiometric:
        return 'hybrid_mlkem1024_x25519';
    }
  }
}

extension VaultKeySlotKindMapperExtension on VaultKeySlotKind {
  dynamic toValue() {
    VaultKeySlotKindMapper.ensureInitialized();
    return MapperContainer.globals.toValue<VaultKeySlotKind>(this);
  }
}

class VaultKeySlotMapper extends ClassMapperBase<VaultKeySlot> {
  VaultKeySlotMapper._();

  static VaultKeySlotMapper? _instance;
  static VaultKeySlotMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = VaultKeySlotMapper._());
      MapperContainer.globals.useAll([
        Base64Uint8ListMapper(),
        Argon2idParamsMapper(),
      ]);
      VaultKeySlotKindMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'VaultKeySlot';

  static String _$slotId(VaultKeySlot v) => v.slotId;
  static const Field<VaultKeySlot, String> _f$slotId = Field(
    'slotId',
    _$slotId,
  );
  static VaultKeySlotKind _$kind(VaultKeySlot v) => v.kind;
  static const Field<VaultKeySlot, VaultKeySlotKind> _f$kind = Field(
    'kind',
    _$kind,
  );
  static Uint8List _$salt(VaultKeySlot v) => v.salt;
  static const Field<VaultKeySlot, Uint8List> _f$salt = Field(
    'salt',
    _$salt,
    key: r'saltB64',
  );
  static Uint8List _$wrappedMasterKey(VaultKeySlot v) => v.wrappedMasterKey;
  static const Field<VaultKeySlot, Uint8List> _f$wrappedMasterKey = Field(
    'wrappedMasterKey',
    _$wrappedMasterKey,
    key: r'wrappedMasterKeyB64',
  );
  static Argon2idParams? _$argon2Params(VaultKeySlot v) => v.argon2Params;
  static const Field<VaultKeySlot, Argon2idParams> _f$argon2Params = Field(
    'argon2Params',
    _$argon2Params,
    key: r'argon2',
    opt: true,
  );
  static String? _$biometricAccount(VaultKeySlot v) => v.biometricAccount;
  static const Field<VaultKeySlot, String> _f$biometricAccount = Field(
    'biometricAccount',
    _$biometricAccount,
    opt: true,
  );
  static Uint8List? _$pqCiphertext(VaultKeySlot v) => v.pqCiphertext;
  static const Field<VaultKeySlot, Uint8List> _f$pqCiphertext = Field(
    'pqCiphertext',
    _$pqCiphertext,
    key: r'pqCiphertextB64',
    opt: true,
  );
  static Uint8List? _$x25519EphemeralPublicKey(VaultKeySlot v) =>
      v.x25519EphemeralPublicKey;
  static const Field<VaultKeySlot, Uint8List> _f$x25519EphemeralPublicKey =
      Field(
        'x25519EphemeralPublicKey',
        _$x25519EphemeralPublicKey,
        key: r'x25519EphemeralPublicKeyB64',
        opt: true,
      );

  @override
  final MappableFields<VaultKeySlot> fields = const {
    #slotId: _f$slotId,
    #kind: _f$kind,
    #salt: _f$salt,
    #wrappedMasterKey: _f$wrappedMasterKey,
    #argon2Params: _f$argon2Params,
    #biometricAccount: _f$biometricAccount,
    #pqCiphertext: _f$pqCiphertext,
    #x25519EphemeralPublicKey: _f$x25519EphemeralPublicKey,
  };
  @override
  final bool ignoreNull = true;

  static VaultKeySlot _instantiate(DecodingData data) {
    return VaultKeySlot(
      slotId: data.dec(_f$slotId),
      kind: data.dec(_f$kind),
      salt: data.dec(_f$salt),
      wrappedMasterKey: data.dec(_f$wrappedMasterKey),
      argon2Params: data.dec(_f$argon2Params),
      biometricAccount: data.dec(_f$biometricAccount),
      pqCiphertext: data.dec(_f$pqCiphertext),
      x25519EphemeralPublicKey: data.dec(_f$x25519EphemeralPublicKey),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static VaultKeySlot fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<VaultKeySlot>(map);
  }

  static VaultKeySlot fromJson(String json) {
    return ensureInitialized().decodeJson<VaultKeySlot>(json);
  }
}

mixin VaultKeySlotMappable {
  String toJson() {
    return VaultKeySlotMapper.ensureInitialized().encodeJson<VaultKeySlot>(
      this as VaultKeySlot,
    );
  }

  Map<String, dynamic> toMap() {
    return VaultKeySlotMapper.ensureInitialized().encodeMap<VaultKeySlot>(
      this as VaultKeySlot,
    );
  }

  VaultKeySlotCopyWith<VaultKeySlot, VaultKeySlot, VaultKeySlot> get copyWith =>
      _VaultKeySlotCopyWithImpl<VaultKeySlot, VaultKeySlot>(
        this as VaultKeySlot,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return VaultKeySlotMapper.ensureInitialized().stringifyValue(
      this as VaultKeySlot,
    );
  }

  @override
  bool operator ==(Object other) {
    return VaultKeySlotMapper.ensureInitialized().equalsValue(
      this as VaultKeySlot,
      other,
    );
  }

  @override
  int get hashCode {
    return VaultKeySlotMapper.ensureInitialized().hashValue(
      this as VaultKeySlot,
    );
  }
}

extension VaultKeySlotValueCopy<$R, $Out>
    on ObjectCopyWith<$R, VaultKeySlot, $Out> {
  VaultKeySlotCopyWith<$R, VaultKeySlot, $Out> get $asVaultKeySlot =>
      $base.as((v, t, t2) => _VaultKeySlotCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class VaultKeySlotCopyWith<$R, $In extends VaultKeySlot, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    String? slotId,
    VaultKeySlotKind? kind,
    Uint8List? salt,
    Uint8List? wrappedMasterKey,
    Argon2idParams? argon2Params,
    String? biometricAccount,
    Uint8List? pqCiphertext,
    Uint8List? x25519EphemeralPublicKey,
  });
  VaultKeySlotCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _VaultKeySlotCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, VaultKeySlot, $Out>
    implements VaultKeySlotCopyWith<$R, VaultKeySlot, $Out> {
  _VaultKeySlotCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<VaultKeySlot> $mapper =
      VaultKeySlotMapper.ensureInitialized();
  @override
  $R call({
    String? slotId,
    VaultKeySlotKind? kind,
    Uint8List? salt,
    Uint8List? wrappedMasterKey,
    Object? argon2Params = $none,
    Object? biometricAccount = $none,
    Object? pqCiphertext = $none,
    Object? x25519EphemeralPublicKey = $none,
  }) => $apply(
    FieldCopyWithData({
      if (slotId != null) #slotId: slotId,
      if (kind != null) #kind: kind,
      if (salt != null) #salt: salt,
      if (wrappedMasterKey != null) #wrappedMasterKey: wrappedMasterKey,
      if (argon2Params != $none) #argon2Params: argon2Params,
      if (biometricAccount != $none) #biometricAccount: biometricAccount,
      if (pqCiphertext != $none) #pqCiphertext: pqCiphertext,
      if (x25519EphemeralPublicKey != $none)
        #x25519EphemeralPublicKey: x25519EphemeralPublicKey,
    }),
  );
  @override
  VaultKeySlot $make(CopyWithData data) => VaultKeySlot(
    slotId: data.get(#slotId, or: $value.slotId),
    kind: data.get(#kind, or: $value.kind),
    salt: data.get(#salt, or: $value.salt),
    wrappedMasterKey: data.get(#wrappedMasterKey, or: $value.wrappedMasterKey),
    argon2Params: data.get(#argon2Params, or: $value.argon2Params),
    biometricAccount: data.get(#biometricAccount, or: $value.biometricAccount),
    pqCiphertext: data.get(#pqCiphertext, or: $value.pqCiphertext),
    x25519EphemeralPublicKey: data.get(
      #x25519EphemeralPublicKey,
      or: $value.x25519EphemeralPublicKey,
    ),
  );

  @override
  VaultKeySlotCopyWith<$R2, VaultKeySlot, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _VaultKeySlotCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class DecryptedBoxHeaderMapper extends ClassMapperBase<DecryptedBoxHeader> {
  DecryptedBoxHeaderMapper._();

  static DecryptedBoxHeaderMapper? _instance;
  static DecryptedBoxHeaderMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = DecryptedBoxHeaderMapper._());
      MapperContainer.globals.useAll([EpochMillisDateTimeMapper()]);
    }
    return _instance!;
  }

  @override
  final String id = 'DecryptedBoxHeader';

  static String _$name(DecryptedBoxHeader v) => v.name;
  static const Field<DecryptedBoxHeader, String> _f$name = Field(
    'name',
    _$name,
  );
  static String _$storageLocation(DecryptedBoxHeader v) => v.storageLocation;
  static const Field<DecryptedBoxHeader, String> _f$storageLocation = Field(
    'storageLocation',
    _$storageLocation,
    opt: true,
    def: 'local',
  );
  static DateTime _$createdAt(DecryptedBoxHeader v) => v.createdAt;
  static const Field<DecryptedBoxHeader, DateTime> _f$createdAt = Field(
    'createdAt',
    _$createdAt,
    key: r'createdAtMs',
  );
  static DateTime _$updatedAt(DecryptedBoxHeader v) => v.updatedAt;
  static const Field<DecryptedBoxHeader, DateTime> _f$updatedAt = Field(
    'updatedAt',
    _$updatedAt,
    key: r'updatedAtMs',
  );

  @override
  final MappableFields<DecryptedBoxHeader> fields = const {
    #name: _f$name,
    #storageLocation: _f$storageLocation,
    #createdAt: _f$createdAt,
    #updatedAt: _f$updatedAt,
  };

  static DecryptedBoxHeader _instantiate(DecodingData data) {
    return DecryptedBoxHeader(
      name: data.dec(_f$name),
      storageLocation: data.dec(_f$storageLocation),
      createdAt: data.dec(_f$createdAt),
      updatedAt: data.dec(_f$updatedAt),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static DecryptedBoxHeader fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<DecryptedBoxHeader>(map);
  }

  static DecryptedBoxHeader fromJson(String json) {
    return ensureInitialized().decodeJson<DecryptedBoxHeader>(json);
  }
}

mixin DecryptedBoxHeaderMappable {
  String toJson() {
    return DecryptedBoxHeaderMapper.ensureInitialized()
        .encodeJson<DecryptedBoxHeader>(this as DecryptedBoxHeader);
  }

  Map<String, dynamic> toMap() {
    return DecryptedBoxHeaderMapper.ensureInitialized()
        .encodeMap<DecryptedBoxHeader>(this as DecryptedBoxHeader);
  }

  DecryptedBoxHeaderCopyWith<
    DecryptedBoxHeader,
    DecryptedBoxHeader,
    DecryptedBoxHeader
  >
  get copyWith =>
      _DecryptedBoxHeaderCopyWithImpl<DecryptedBoxHeader, DecryptedBoxHeader>(
        this as DecryptedBoxHeader,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return DecryptedBoxHeaderMapper.ensureInitialized().stringifyValue(
      this as DecryptedBoxHeader,
    );
  }

  @override
  bool operator ==(Object other) {
    return DecryptedBoxHeaderMapper.ensureInitialized().equalsValue(
      this as DecryptedBoxHeader,
      other,
    );
  }

  @override
  int get hashCode {
    return DecryptedBoxHeaderMapper.ensureInitialized().hashValue(
      this as DecryptedBoxHeader,
    );
  }
}

extension DecryptedBoxHeaderValueCopy<$R, $Out>
    on ObjectCopyWith<$R, DecryptedBoxHeader, $Out> {
  DecryptedBoxHeaderCopyWith<$R, DecryptedBoxHeader, $Out>
  get $asDecryptedBoxHeader => $base.as(
    (v, t, t2) => _DecryptedBoxHeaderCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class DecryptedBoxHeaderCopyWith<
  $R,
  $In extends DecryptedBoxHeader,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    String? name,
    String? storageLocation,
    DateTime? createdAt,
    DateTime? updatedAt,
  });
  DecryptedBoxHeaderCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _DecryptedBoxHeaderCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, DecryptedBoxHeader, $Out>
    implements DecryptedBoxHeaderCopyWith<$R, DecryptedBoxHeader, $Out> {
  _DecryptedBoxHeaderCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<DecryptedBoxHeader> $mapper =
      DecryptedBoxHeaderMapper.ensureInitialized();
  @override
  $R call({
    String? name,
    String? storageLocation,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => $apply(
    FieldCopyWithData({
      if (name != null) #name: name,
      if (storageLocation != null) #storageLocation: storageLocation,
      if (createdAt != null) #createdAt: createdAt,
      if (updatedAt != null) #updatedAt: updatedAt,
    }),
  );
  @override
  DecryptedBoxHeader $make(CopyWithData data) => DecryptedBoxHeader(
    name: data.get(#name, or: $value.name),
    storageLocation: data.get(#storageLocation, or: $value.storageLocation),
    createdAt: data.get(#createdAt, or: $value.createdAt),
    updatedAt: data.get(#updatedAt, or: $value.updatedAt),
  );

  @override
  DecryptedBoxHeaderCopyWith<$R2, DecryptedBoxHeader, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _DecryptedBoxHeaderCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class VaultManifestV2Mapper extends ClassMapperBase<VaultManifestV2> {
  VaultManifestV2Mapper._();

  static VaultManifestV2Mapper? _instance;
  static VaultManifestV2Mapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = VaultManifestV2Mapper._());
      MapperContainer.globals.useAll([
        Base64Uint8ListMapper(),
        Argon2idParamsMapper(),
      ]);
      VaultKeySlotMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'VaultManifestV2';

  static String _$boxId(VaultManifestV2 v) => v.boxId;
  static const Field<VaultManifestV2, String> _f$boxId = Field(
    'boxId',
    _$boxId,
  );
  static List<VaultKeySlot> _$slots(VaultManifestV2 v) => v.slots;
  static const Field<VaultManifestV2, List<VaultKeySlot>> _f$slots = Field(
    'slots',
    _$slots,
  );
  static Uint8List _$encryptedHeader(VaultManifestV2 v) => v.encryptedHeader;
  static const Field<VaultManifestV2, Uint8List> _f$encryptedHeader = Field(
    'encryptedHeader',
    _$encryptedHeader,
    key: r'encryptedHeaderB64',
  );
  static int _$version(VaultManifestV2 v) => v.version;
  static const Field<VaultManifestV2, int> _f$version = Field(
    'version',
    _$version,
    opt: true,
    def: VaultManifestV2.currentVersion,
  );
  static String _$cipherSuite(VaultManifestV2 v) => v.cipherSuite;
  static const Field<VaultManifestV2, String> _f$cipherSuite = Field(
    'cipherSuite',
    _$cipherSuite,
    opt: true,
    def: PqCrypto.cipherSuiteId,
  );

  @override
  final MappableFields<VaultManifestV2> fields = const {
    #boxId: _f$boxId,
    #slots: _f$slots,
    #encryptedHeader: _f$encryptedHeader,
    #version: _f$version,
    #cipherSuite: _f$cipherSuite,
  };
  @override
  final bool ignoreNull = true;

  static VaultManifestV2 _instantiate(DecodingData data) {
    return VaultManifestV2(
      boxId: data.dec(_f$boxId),
      slots: data.dec(_f$slots),
      encryptedHeader: data.dec(_f$encryptedHeader),
      version: data.dec(_f$version),
      cipherSuite: data.dec(_f$cipherSuite),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static VaultManifestV2 fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<VaultManifestV2>(map);
  }

  static VaultManifestV2 fromJson(String json) {
    return ensureInitialized().decodeJson<VaultManifestV2>(json);
  }
}

mixin VaultManifestV2Mappable {
  String toJson() {
    return VaultManifestV2Mapper.ensureInitialized()
        .encodeJson<VaultManifestV2>(this as VaultManifestV2);
  }

  Map<String, dynamic> toMap() {
    return VaultManifestV2Mapper.ensureInitialized().encodeMap<VaultManifestV2>(
      this as VaultManifestV2,
    );
  }

  VaultManifestV2CopyWith<VaultManifestV2, VaultManifestV2, VaultManifestV2>
  get copyWith =>
      _VaultManifestV2CopyWithImpl<VaultManifestV2, VaultManifestV2>(
        this as VaultManifestV2,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return VaultManifestV2Mapper.ensureInitialized().stringifyValue(
      this as VaultManifestV2,
    );
  }

  @override
  bool operator ==(Object other) {
    return VaultManifestV2Mapper.ensureInitialized().equalsValue(
      this as VaultManifestV2,
      other,
    );
  }

  @override
  int get hashCode {
    return VaultManifestV2Mapper.ensureInitialized().hashValue(
      this as VaultManifestV2,
    );
  }
}

extension VaultManifestV2ValueCopy<$R, $Out>
    on ObjectCopyWith<$R, VaultManifestV2, $Out> {
  VaultManifestV2CopyWith<$R, VaultManifestV2, $Out> get $asVaultManifestV2 =>
      $base.as((v, t, t2) => _VaultManifestV2CopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class VaultManifestV2CopyWith<$R, $In extends VaultManifestV2, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<
    $R,
    VaultKeySlot,
    VaultKeySlotCopyWith<$R, VaultKeySlot, VaultKeySlot>
  >
  get slots;
  $R call({
    String? boxId,
    List<VaultKeySlot>? slots,
    Uint8List? encryptedHeader,
    int? version,
    String? cipherSuite,
  });
  VaultManifestV2CopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _VaultManifestV2CopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, VaultManifestV2, $Out>
    implements VaultManifestV2CopyWith<$R, VaultManifestV2, $Out> {
  _VaultManifestV2CopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<VaultManifestV2> $mapper =
      VaultManifestV2Mapper.ensureInitialized();
  @override
  ListCopyWith<
    $R,
    VaultKeySlot,
    VaultKeySlotCopyWith<$R, VaultKeySlot, VaultKeySlot>
  >
  get slots => ListCopyWith(
    $value.slots,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(slots: v),
  );
  @override
  $R call({
    String? boxId,
    List<VaultKeySlot>? slots,
    Uint8List? encryptedHeader,
    int? version,
    String? cipherSuite,
  }) => $apply(
    FieldCopyWithData({
      if (boxId != null) #boxId: boxId,
      if (slots != null) #slots: slots,
      if (encryptedHeader != null) #encryptedHeader: encryptedHeader,
      if (version != null) #version: version,
      if (cipherSuite != null) #cipherSuite: cipherSuite,
    }),
  );
  @override
  VaultManifestV2 $make(CopyWithData data) => VaultManifestV2(
    boxId: data.get(#boxId, or: $value.boxId),
    slots: data.get(#slots, or: $value.slots),
    encryptedHeader: data.get(#encryptedHeader, or: $value.encryptedHeader),
    version: data.get(#version, or: $value.version),
    cipherSuite: data.get(#cipherSuite, or: $value.cipherSuite),
  );

  @override
  VaultManifestV2CopyWith<$R2, VaultManifestV2, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _VaultManifestV2CopyWithImpl<$R2, $Out2>($value, $cast, t);
}

