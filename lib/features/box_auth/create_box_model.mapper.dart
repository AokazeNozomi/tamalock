// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'create_box_model.dart';

class CreateBoxStateMapper extends ClassMapperBase<CreateBoxState> {
  CreateBoxStateMapper._();

  static CreateBoxStateMapper? _instance;
  static CreateBoxStateMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = CreateBoxStateMapper._());
      StorageModeMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'CreateBoxState';

  static StorageMode _$storageMode(CreateBoxState v) => v.storageMode;
  static const Field<CreateBoxState, StorageMode> _f$storageMode = Field(
    'storageMode',
    _$storageMode,
    opt: true,
    def: StorageMode.local,
  );
  static bool _$enableBiometric(CreateBoxState v) => v.enableBiometric;
  static const Field<CreateBoxState, bool> _f$enableBiometric = Field(
    'enableBiometric',
    _$enableBiometric,
    opt: true,
    def: false,
  );
  static bool _$isSubmitting(CreateBoxState v) => v.isSubmitting;
  static const Field<CreateBoxState, bool> _f$isSubmitting = Field(
    'isSubmitting',
    _$isSubmitting,
    opt: true,
    def: false,
  );
  static String? _$errorMessage(CreateBoxState v) => v.errorMessage;
  static const Field<CreateBoxState, String> _f$errorMessage = Field(
    'errorMessage',
    _$errorMessage,
    opt: true,
  );

  @override
  final MappableFields<CreateBoxState> fields = const {
    #storageMode: _f$storageMode,
    #enableBiometric: _f$enableBiometric,
    #isSubmitting: _f$isSubmitting,
    #errorMessage: _f$errorMessage,
  };

  static CreateBoxState _instantiate(DecodingData data) {
    return CreateBoxState(
      storageMode: data.dec(_f$storageMode),
      enableBiometric: data.dec(_f$enableBiometric),
      isSubmitting: data.dec(_f$isSubmitting),
      errorMessage: data.dec(_f$errorMessage),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin CreateBoxStateMappable {
  CreateBoxStateCopyWith<CreateBoxState, CreateBoxState, CreateBoxState>
  get copyWith => _CreateBoxStateCopyWithImpl<CreateBoxState, CreateBoxState>(
    this as CreateBoxState,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return CreateBoxStateMapper.ensureInitialized().stringifyValue(
      this as CreateBoxState,
    );
  }

  @override
  bool operator ==(Object other) {
    return CreateBoxStateMapper.ensureInitialized().equalsValue(
      this as CreateBoxState,
      other,
    );
  }

  @override
  int get hashCode {
    return CreateBoxStateMapper.ensureInitialized().hashValue(
      this as CreateBoxState,
    );
  }
}

extension CreateBoxStateValueCopy<$R, $Out>
    on ObjectCopyWith<$R, CreateBoxState, $Out> {
  CreateBoxStateCopyWith<$R, CreateBoxState, $Out> get $asCreateBoxState =>
      $base.as((v, t, t2) => _CreateBoxStateCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class CreateBoxStateCopyWith<$R, $In extends CreateBoxState, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    StorageMode? storageMode,
    bool? enableBiometric,
    bool? isSubmitting,
    String? errorMessage,
  });
  CreateBoxStateCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _CreateBoxStateCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, CreateBoxState, $Out>
    implements CreateBoxStateCopyWith<$R, CreateBoxState, $Out> {
  _CreateBoxStateCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<CreateBoxState> $mapper =
      CreateBoxStateMapper.ensureInitialized();
  @override
  $R call({
    StorageMode? storageMode,
    bool? enableBiometric,
    bool? isSubmitting,
    Object? errorMessage = $none,
  }) => $apply(
    FieldCopyWithData({
      if (storageMode != null) #storageMode: storageMode,
      if (enableBiometric != null) #enableBiometric: enableBiometric,
      if (isSubmitting != null) #isSubmitting: isSubmitting,
      if (errorMessage != $none) #errorMessage: errorMessage,
    }),
  );
  @override
  CreateBoxState $make(CopyWithData data) => CreateBoxState(
    storageMode: data.get(#storageMode, or: $value.storageMode),
    enableBiometric: data.get(#enableBiometric, or: $value.enableBiometric),
    isSubmitting: data.get(#isSubmitting, or: $value.isSubmitting),
    errorMessage: data.get(#errorMessage, or: $value.errorMessage),
  );

  @override
  CreateBoxStateCopyWith<$R2, CreateBoxState, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _CreateBoxStateCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

