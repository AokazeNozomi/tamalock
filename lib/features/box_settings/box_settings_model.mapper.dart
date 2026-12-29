// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'box_settings_model.dart';

class BoxSettingsStateMapper extends ClassMapperBase<BoxSettingsState> {
  BoxSettingsStateMapper._();

  static BoxSettingsStateMapper? _instance;
  static BoxSettingsStateMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = BoxSettingsStateMapper._());
      BoxSummaryMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'BoxSettingsState';

  static BoxSummary? _$box(BoxSettingsState v) => v.box;
  static const Field<BoxSettingsState, BoxSummary> _f$box = Field(
    'box',
    _$box,
    opt: true,
  );
  static int? _$sizeBytes(BoxSettingsState v) => v.sizeBytes;
  static const Field<BoxSettingsState, int> _f$sizeBytes = Field(
    'sizeBytes',
    _$sizeBytes,
    opt: true,
  );
  static bool _$isBusy(BoxSettingsState v) => v.isBusy;
  static const Field<BoxSettingsState, bool> _f$isBusy = Field(
    'isBusy',
    _$isBusy,
    opt: true,
    def: false,
  );
  static bool _$boxDeleted(BoxSettingsState v) => v.boxDeleted;
  static const Field<BoxSettingsState, bool> _f$boxDeleted = Field(
    'boxDeleted',
    _$boxDeleted,
    opt: true,
    def: false,
  );
  static String? _$errorMessage(BoxSettingsState v) => v.errorMessage;
  static const Field<BoxSettingsState, String> _f$errorMessage = Field(
    'errorMessage',
    _$errorMessage,
    opt: true,
  );

  @override
  final MappableFields<BoxSettingsState> fields = const {
    #box: _f$box,
    #sizeBytes: _f$sizeBytes,
    #isBusy: _f$isBusy,
    #boxDeleted: _f$boxDeleted,
    #errorMessage: _f$errorMessage,
  };

  static BoxSettingsState _instantiate(DecodingData data) {
    return BoxSettingsState(
      box: data.dec(_f$box),
      sizeBytes: data.dec(_f$sizeBytes),
      isBusy: data.dec(_f$isBusy),
      boxDeleted: data.dec(_f$boxDeleted),
      errorMessage: data.dec(_f$errorMessage),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin BoxSettingsStateMappable {
  BoxSettingsStateCopyWith<BoxSettingsState, BoxSettingsState, BoxSettingsState>
  get copyWith =>
      _BoxSettingsStateCopyWithImpl<BoxSettingsState, BoxSettingsState>(
        this as BoxSettingsState,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return BoxSettingsStateMapper.ensureInitialized().stringifyValue(
      this as BoxSettingsState,
    );
  }

  @override
  bool operator ==(Object other) {
    return BoxSettingsStateMapper.ensureInitialized().equalsValue(
      this as BoxSettingsState,
      other,
    );
  }

  @override
  int get hashCode {
    return BoxSettingsStateMapper.ensureInitialized().hashValue(
      this as BoxSettingsState,
    );
  }
}

extension BoxSettingsStateValueCopy<$R, $Out>
    on ObjectCopyWith<$R, BoxSettingsState, $Out> {
  BoxSettingsStateCopyWith<$R, BoxSettingsState, $Out>
  get $asBoxSettingsState =>
      $base.as((v, t, t2) => _BoxSettingsStateCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class BoxSettingsStateCopyWith<$R, $In extends BoxSettingsState, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  BoxSummaryCopyWith<$R, BoxSummary, BoxSummary>? get box;
  $R call({
    BoxSummary? box,
    int? sizeBytes,
    bool? isBusy,
    bool? boxDeleted,
    String? errorMessage,
  });
  BoxSettingsStateCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _BoxSettingsStateCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, BoxSettingsState, $Out>
    implements BoxSettingsStateCopyWith<$R, BoxSettingsState, $Out> {
  _BoxSettingsStateCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<BoxSettingsState> $mapper =
      BoxSettingsStateMapper.ensureInitialized();
  @override
  BoxSummaryCopyWith<$R, BoxSummary, BoxSummary>? get box =>
      $value.box?.copyWith.$chain((v) => call(box: v));
  @override
  $R call({
    Object? box = $none,
    Object? sizeBytes = $none,
    bool? isBusy,
    bool? boxDeleted,
    Object? errorMessage = $none,
  }) => $apply(
    FieldCopyWithData({
      if (box != $none) #box: box,
      if (sizeBytes != $none) #sizeBytes: sizeBytes,
      if (isBusy != null) #isBusy: isBusy,
      if (boxDeleted != null) #boxDeleted: boxDeleted,
      if (errorMessage != $none) #errorMessage: errorMessage,
    }),
  );
  @override
  BoxSettingsState $make(CopyWithData data) => BoxSettingsState(
    box: data.get(#box, or: $value.box),
    sizeBytes: data.get(#sizeBytes, or: $value.sizeBytes),
    isBusy: data.get(#isBusy, or: $value.isBusy),
    boxDeleted: data.get(#boxDeleted, or: $value.boxDeleted),
    errorMessage: data.get(#errorMessage, or: $value.errorMessage),
  );

  @override
  BoxSettingsStateCopyWith<$R2, BoxSettingsState, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _BoxSettingsStateCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

