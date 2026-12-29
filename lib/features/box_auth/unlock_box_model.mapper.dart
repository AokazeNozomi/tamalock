// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'unlock_box_model.dart';

class UnlockBoxStateMapper extends ClassMapperBase<UnlockBoxState> {
  UnlockBoxStateMapper._();

  static UnlockBoxStateMapper? _instance;
  static UnlockBoxStateMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = UnlockBoxStateMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'UnlockBoxState';

  static bool _$isUnlocking(UnlockBoxState v) => v.isUnlocking;
  static const Field<UnlockBoxState, bool> _f$isUnlocking = Field(
    'isUnlocking',
    _$isUnlocking,
    opt: true,
    def: false,
  );
  static bool _$enableBiometricOnUnlock(UnlockBoxState v) =>
      v.enableBiometricOnUnlock;
  static const Field<UnlockBoxState, bool> _f$enableBiometricOnUnlock = Field(
    'enableBiometricOnUnlock',
    _$enableBiometricOnUnlock,
    opt: true,
    def: false,
  );
  static String? _$errorMessage(UnlockBoxState v) => v.errorMessage;
  static const Field<UnlockBoxState, String> _f$errorMessage = Field(
    'errorMessage',
    _$errorMessage,
    opt: true,
  );

  @override
  final MappableFields<UnlockBoxState> fields = const {
    #isUnlocking: _f$isUnlocking,
    #enableBiometricOnUnlock: _f$enableBiometricOnUnlock,
    #errorMessage: _f$errorMessage,
  };

  static UnlockBoxState _instantiate(DecodingData data) {
    return UnlockBoxState(
      isUnlocking: data.dec(_f$isUnlocking),
      enableBiometricOnUnlock: data.dec(_f$enableBiometricOnUnlock),
      errorMessage: data.dec(_f$errorMessage),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin UnlockBoxStateMappable {
  UnlockBoxStateCopyWith<UnlockBoxState, UnlockBoxState, UnlockBoxState>
  get copyWith => _UnlockBoxStateCopyWithImpl<UnlockBoxState, UnlockBoxState>(
    this as UnlockBoxState,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return UnlockBoxStateMapper.ensureInitialized().stringifyValue(
      this as UnlockBoxState,
    );
  }

  @override
  bool operator ==(Object other) {
    return UnlockBoxStateMapper.ensureInitialized().equalsValue(
      this as UnlockBoxState,
      other,
    );
  }

  @override
  int get hashCode {
    return UnlockBoxStateMapper.ensureInitialized().hashValue(
      this as UnlockBoxState,
    );
  }
}

extension UnlockBoxStateValueCopy<$R, $Out>
    on ObjectCopyWith<$R, UnlockBoxState, $Out> {
  UnlockBoxStateCopyWith<$R, UnlockBoxState, $Out> get $asUnlockBoxState =>
      $base.as((v, t, t2) => _UnlockBoxStateCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class UnlockBoxStateCopyWith<$R, $In extends UnlockBoxState, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    bool? isUnlocking,
    bool? enableBiometricOnUnlock,
    String? errorMessage,
  });
  UnlockBoxStateCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _UnlockBoxStateCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, UnlockBoxState, $Out>
    implements UnlockBoxStateCopyWith<$R, UnlockBoxState, $Out> {
  _UnlockBoxStateCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<UnlockBoxState> $mapper =
      UnlockBoxStateMapper.ensureInitialized();
  @override
  $R call({
    bool? isUnlocking,
    bool? enableBiometricOnUnlock,
    Object? errorMessage = $none,
  }) => $apply(
    FieldCopyWithData({
      if (isUnlocking != null) #isUnlocking: isUnlocking,
      if (enableBiometricOnUnlock != null)
        #enableBiometricOnUnlock: enableBiometricOnUnlock,
      if (errorMessage != $none) #errorMessage: errorMessage,
    }),
  );
  @override
  UnlockBoxState $make(CopyWithData data) => UnlockBoxState(
    isUnlocking: data.get(#isUnlocking, or: $value.isUnlocking),
    enableBiometricOnUnlock: data.get(
      #enableBiometricOnUnlock,
      or: $value.enableBiometricOnUnlock,
    ),
    errorMessage: data.get(#errorMessage, or: $value.errorMessage),
  );

  @override
  UnlockBoxStateCopyWith<$R2, UnlockBoxState, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _UnlockBoxStateCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

