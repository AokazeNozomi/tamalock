// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'vision_overlay_model.dart';

class VisionOverlayStateMapper extends ClassMapperBase<VisionOverlayState> {
  VisionOverlayStateMapper._();

  static VisionOverlayStateMapper? _instance;
  static VisionOverlayStateMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = VisionOverlayStateMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'VisionOverlayState';

  static VisionCapabilities _$capabilities(VisionOverlayState v) =>
      v.capabilities;
  static const Field<VisionOverlayState, VisionCapabilities> _f$capabilities =
      Field(
        'capabilities',
        _$capabilities,
        opt: true,
        def: VisionCapabilities.none,
      );
  static VisionOverlayMode? _$activeMode(VisionOverlayState v) => v.activeMode;
  static const Field<VisionOverlayState, VisionOverlayMode> _f$activeMode =
      Field('activeMode', _$activeMode, opt: true);

  @override
  final MappableFields<VisionOverlayState> fields = const {
    #capabilities: _f$capabilities,
    #activeMode: _f$activeMode,
  };

  static VisionOverlayState _instantiate(DecodingData data) {
    return VisionOverlayState(
      capabilities: data.dec(_f$capabilities),
      activeMode: data.dec(_f$activeMode),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin VisionOverlayStateMappable {
  VisionOverlayStateCopyWith<
    VisionOverlayState,
    VisionOverlayState,
    VisionOverlayState
  >
  get copyWith =>
      _VisionOverlayStateCopyWithImpl<VisionOverlayState, VisionOverlayState>(
        this as VisionOverlayState,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return VisionOverlayStateMapper.ensureInitialized().stringifyValue(
      this as VisionOverlayState,
    );
  }

  @override
  bool operator ==(Object other) {
    return VisionOverlayStateMapper.ensureInitialized().equalsValue(
      this as VisionOverlayState,
      other,
    );
  }

  @override
  int get hashCode {
    return VisionOverlayStateMapper.ensureInitialized().hashValue(
      this as VisionOverlayState,
    );
  }
}

extension VisionOverlayStateValueCopy<$R, $Out>
    on ObjectCopyWith<$R, VisionOverlayState, $Out> {
  VisionOverlayStateCopyWith<$R, VisionOverlayState, $Out>
  get $asVisionOverlayState => $base.as(
    (v, t, t2) => _VisionOverlayStateCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class VisionOverlayStateCopyWith<
  $R,
  $In extends VisionOverlayState,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({VisionCapabilities? capabilities, VisionOverlayMode? activeMode});
  VisionOverlayStateCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _VisionOverlayStateCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, VisionOverlayState, $Out>
    implements VisionOverlayStateCopyWith<$R, VisionOverlayState, $Out> {
  _VisionOverlayStateCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<VisionOverlayState> $mapper =
      VisionOverlayStateMapper.ensureInitialized();
  @override
  $R call({VisionCapabilities? capabilities, Object? activeMode = $none}) =>
      $apply(
        FieldCopyWithData({
          if (capabilities != null) #capabilities: capabilities,
          if (activeMode != $none) #activeMode: activeMode,
        }),
      );
  @override
  VisionOverlayState $make(CopyWithData data) => VisionOverlayState(
    capabilities: data.get(#capabilities, or: $value.capabilities),
    activeMode: data.get(#activeMode, or: $value.activeMode),
  );

  @override
  VisionOverlayStateCopyWith<$R2, VisionOverlayState, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _VisionOverlayStateCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

