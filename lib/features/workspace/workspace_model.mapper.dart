// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'workspace_model.dart';

class WorkspaceStateMapper extends ClassMapperBase<WorkspaceState> {
  WorkspaceStateMapper._();

  static WorkspaceStateMapper? _instance;
  static WorkspaceStateMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = WorkspaceStateMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'WorkspaceState';

  static String? _$selectedBoxId(WorkspaceState v) => v.selectedBoxId;
  static const Field<WorkspaceState, String> _f$selectedBoxId = Field(
    'selectedBoxId',
    _$selectedBoxId,
    opt: true,
  );
  static WorkspaceDestination _$destination(WorkspaceState v) => v.destination;
  static const Field<WorkspaceState, WorkspaceDestination> _f$destination =
      Field(
        'destination',
        _$destination,
        opt: true,
        def: WorkspaceDestination.box,
      );
  static bool _$sidebarCollapsed(WorkspaceState v) => v.sidebarCollapsed;
  static const Field<WorkspaceState, bool> _f$sidebarCollapsed = Field(
    'sidebarCollapsed',
    _$sidebarCollapsed,
    opt: true,
    def: false,
  );

  @override
  final MappableFields<WorkspaceState> fields = const {
    #selectedBoxId: _f$selectedBoxId,
    #destination: _f$destination,
    #sidebarCollapsed: _f$sidebarCollapsed,
  };

  static WorkspaceState _instantiate(DecodingData data) {
    return WorkspaceState(
      selectedBoxId: data.dec(_f$selectedBoxId),
      destination: data.dec(_f$destination),
      sidebarCollapsed: data.dec(_f$sidebarCollapsed),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin WorkspaceStateMappable {
  WorkspaceStateCopyWith<WorkspaceState, WorkspaceState, WorkspaceState>
  get copyWith => _WorkspaceStateCopyWithImpl<WorkspaceState, WorkspaceState>(
    this as WorkspaceState,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return WorkspaceStateMapper.ensureInitialized().stringifyValue(
      this as WorkspaceState,
    );
  }

  @override
  bool operator ==(Object other) {
    return WorkspaceStateMapper.ensureInitialized().equalsValue(
      this as WorkspaceState,
      other,
    );
  }

  @override
  int get hashCode {
    return WorkspaceStateMapper.ensureInitialized().hashValue(
      this as WorkspaceState,
    );
  }
}

extension WorkspaceStateValueCopy<$R, $Out>
    on ObjectCopyWith<$R, WorkspaceState, $Out> {
  WorkspaceStateCopyWith<$R, WorkspaceState, $Out> get $asWorkspaceState =>
      $base.as((v, t, t2) => _WorkspaceStateCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class WorkspaceStateCopyWith<$R, $In extends WorkspaceState, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    String? selectedBoxId,
    WorkspaceDestination? destination,
    bool? sidebarCollapsed,
  });
  WorkspaceStateCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _WorkspaceStateCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, WorkspaceState, $Out>
    implements WorkspaceStateCopyWith<$R, WorkspaceState, $Out> {
  _WorkspaceStateCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<WorkspaceState> $mapper =
      WorkspaceStateMapper.ensureInitialized();
  @override
  $R call({
    Object? selectedBoxId = $none,
    WorkspaceDestination? destination,
    bool? sidebarCollapsed,
  }) => $apply(
    FieldCopyWithData({
      if (selectedBoxId != $none) #selectedBoxId: selectedBoxId,
      if (destination != null) #destination: destination,
      if (sidebarCollapsed != null) #sidebarCollapsed: sidebarCollapsed,
    }),
  );
  @override
  WorkspaceState $make(CopyWithData data) => WorkspaceState(
    selectedBoxId: data.get(#selectedBoxId, or: $value.selectedBoxId),
    destination: data.get(#destination, or: $value.destination),
    sidebarCollapsed: data.get(#sidebarCollapsed, or: $value.sidebarCollapsed),
  );

  @override
  WorkspaceStateCopyWith<$R2, WorkspaceState, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _WorkspaceStateCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

