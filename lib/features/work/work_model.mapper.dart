// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'work_model.dart';

class WorkKindMapper extends EnumMapper<WorkKind> {
  WorkKindMapper._();

  static WorkKindMapper? _instance;
  static WorkKindMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = WorkKindMapper._());
    }
    return _instance!;
  }

  static WorkKind fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  WorkKind decode(dynamic value) {
    switch (value) {
      case r'importStagedFiles':
        return WorkKind.importStagedFiles;
      case r'transferItems':
        return WorkKind.transferItems;
      case r'saveSharedItems':
        return WorkKind.saveSharedItems;
      default:
        throw MapperException.unknownEnumValue(value);
    }
  }

  @override
  dynamic encode(WorkKind self) {
    switch (self) {
      case WorkKind.importStagedFiles:
        return r'importStagedFiles';
      case WorkKind.transferItems:
        return r'transferItems';
      case WorkKind.saveSharedItems:
        return r'saveSharedItems';
    }
  }
}

extension WorkKindMapperExtension on WorkKind {
  String toValue() {
    WorkKindMapper.ensureInitialized();
    return MapperContainer.globals.toValue<WorkKind>(this) as String;
  }
}

class WorkStatusMapper extends EnumMapper<WorkStatus> {
  WorkStatusMapper._();

  static WorkStatusMapper? _instance;
  static WorkStatusMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = WorkStatusMapper._());
    }
    return _instance!;
  }

  static WorkStatus fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  WorkStatus decode(dynamic value) {
    switch (value) {
      case r'queued':
        return WorkStatus.queued;
      case r'running':
        return WorkStatus.running;
      case r'cancelling':
        return WorkStatus.cancelling;
      case r'succeeded':
        return WorkStatus.succeeded;
      case r'failed':
        return WorkStatus.failed;
      case r'cancelled':
        return WorkStatus.cancelled;
      default:
        throw MapperException.unknownEnumValue(value);
    }
  }

  @override
  dynamic encode(WorkStatus self) {
    switch (self) {
      case WorkStatus.queued:
        return r'queued';
      case WorkStatus.running:
        return r'running';
      case WorkStatus.cancelling:
        return r'cancelling';
      case WorkStatus.succeeded:
        return r'succeeded';
      case WorkStatus.failed:
        return r'failed';
      case WorkStatus.cancelled:
        return r'cancelled';
    }
  }
}

extension WorkStatusMapperExtension on WorkStatus {
  String toValue() {
    WorkStatusMapper.ensureInitialized();
    return MapperContainer.globals.toValue<WorkStatus>(this) as String;
  }
}

class WorkRunSummaryMapper extends ClassMapperBase<WorkRunSummary> {
  WorkRunSummaryMapper._();

  static WorkRunSummaryMapper? _instance;
  static WorkRunSummaryMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = WorkRunSummaryMapper._());
      WorkKindMapper.ensureInitialized();
      WorkStatusMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'WorkRunSummary';

  static String _$runId(WorkRunSummary v) => v.runId;
  static const Field<WorkRunSummary, String> _f$runId = Field('runId', _$runId);
  static WorkKind _$kind(WorkRunSummary v) => v.kind;
  static const Field<WorkRunSummary, WorkKind> _f$kind = Field('kind', _$kind);
  static String _$primaryBoxId(WorkRunSummary v) => v.primaryBoxId;
  static const Field<WorkRunSummary, String> _f$primaryBoxId = Field(
    'primaryBoxId',
    _$primaryBoxId,
  );
  static Set<String> _$boxIds(WorkRunSummary v) => v.boxIds;
  static const Field<WorkRunSummary, Set<String>> _f$boxIds = Field(
    'boxIds',
    _$boxIds,
  );
  static WorkStatus _$status(WorkRunSummary v) => v.status;
  static const Field<WorkRunSummary, WorkStatus> _f$status = Field(
    'status',
    _$status,
  );
  static int _$completed(WorkRunSummary v) => v.completed;
  static const Field<WorkRunSummary, int> _f$completed = Field(
    'completed',
    _$completed,
  );
  static int _$total(WorkRunSummary v) => v.total;
  static const Field<WorkRunSummary, int> _f$total = Field('total', _$total);
  static String? _$errorMessage(WorkRunSummary v) => v.errorMessage;
  static const Field<WorkRunSummary, String> _f$errorMessage = Field(
    'errorMessage',
    _$errorMessage,
    opt: true,
  );

  @override
  final MappableFields<WorkRunSummary> fields = const {
    #runId: _f$runId,
    #kind: _f$kind,
    #primaryBoxId: _f$primaryBoxId,
    #boxIds: _f$boxIds,
    #status: _f$status,
    #completed: _f$completed,
    #total: _f$total,
    #errorMessage: _f$errorMessage,
  };

  static WorkRunSummary _instantiate(DecodingData data) {
    return WorkRunSummary(
      runId: data.dec(_f$runId),
      kind: data.dec(_f$kind),
      primaryBoxId: data.dec(_f$primaryBoxId),
      boxIds: data.dec(_f$boxIds),
      status: data.dec(_f$status),
      completed: data.dec(_f$completed),
      total: data.dec(_f$total),
      errorMessage: data.dec(_f$errorMessage),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static WorkRunSummary fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<WorkRunSummary>(map);
  }

  static WorkRunSummary fromJson(String json) {
    return ensureInitialized().decodeJson<WorkRunSummary>(json);
  }
}

mixin WorkRunSummaryMappable {
  String toJson() {
    return WorkRunSummaryMapper.ensureInitialized().encodeJson<WorkRunSummary>(
      this as WorkRunSummary,
    );
  }

  Map<String, dynamic> toMap() {
    return WorkRunSummaryMapper.ensureInitialized().encodeMap<WorkRunSummary>(
      this as WorkRunSummary,
    );
  }

  WorkRunSummaryCopyWith<WorkRunSummary, WorkRunSummary, WorkRunSummary>
  get copyWith => _WorkRunSummaryCopyWithImpl<WorkRunSummary, WorkRunSummary>(
    this as WorkRunSummary,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return WorkRunSummaryMapper.ensureInitialized().stringifyValue(
      this as WorkRunSummary,
    );
  }

  @override
  bool operator ==(Object other) {
    return WorkRunSummaryMapper.ensureInitialized().equalsValue(
      this as WorkRunSummary,
      other,
    );
  }

  @override
  int get hashCode {
    return WorkRunSummaryMapper.ensureInitialized().hashValue(
      this as WorkRunSummary,
    );
  }
}

extension WorkRunSummaryValueCopy<$R, $Out>
    on ObjectCopyWith<$R, WorkRunSummary, $Out> {
  WorkRunSummaryCopyWith<$R, WorkRunSummary, $Out> get $asWorkRunSummary =>
      $base.as((v, t, t2) => _WorkRunSummaryCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class WorkRunSummaryCopyWith<$R, $In extends WorkRunSummary, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    String? runId,
    WorkKind? kind,
    String? primaryBoxId,
    Set<String>? boxIds,
    WorkStatus? status,
    int? completed,
    int? total,
    String? errorMessage,
  });
  WorkRunSummaryCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _WorkRunSummaryCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, WorkRunSummary, $Out>
    implements WorkRunSummaryCopyWith<$R, WorkRunSummary, $Out> {
  _WorkRunSummaryCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<WorkRunSummary> $mapper =
      WorkRunSummaryMapper.ensureInitialized();
  @override
  $R call({
    String? runId,
    WorkKind? kind,
    String? primaryBoxId,
    Set<String>? boxIds,
    WorkStatus? status,
    int? completed,
    int? total,
    Object? errorMessage = $none,
  }) => $apply(
    FieldCopyWithData({
      if (runId != null) #runId: runId,
      if (kind != null) #kind: kind,
      if (primaryBoxId != null) #primaryBoxId: primaryBoxId,
      if (boxIds != null) #boxIds: boxIds,
      if (status != null) #status: status,
      if (completed != null) #completed: completed,
      if (total != null) #total: total,
      if (errorMessage != $none) #errorMessage: errorMessage,
    }),
  );
  @override
  WorkRunSummary $make(CopyWithData data) => WorkRunSummary(
    runId: data.get(#runId, or: $value.runId),
    kind: data.get(#kind, or: $value.kind),
    primaryBoxId: data.get(#primaryBoxId, or: $value.primaryBoxId),
    boxIds: data.get(#boxIds, or: $value.boxIds),
    status: data.get(#status, or: $value.status),
    completed: data.get(#completed, or: $value.completed),
    total: data.get(#total, or: $value.total),
    errorMessage: data.get(#errorMessage, or: $value.errorMessage),
  );

  @override
  WorkRunSummaryCopyWith<$R2, WorkRunSummary, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _WorkRunSummaryCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class WorkQueueStateMapper extends ClassMapperBase<WorkQueueState> {
  WorkQueueStateMapper._();

  static WorkQueueStateMapper? _instance;
  static WorkQueueStateMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = WorkQueueStateMapper._());
      WorkRunSummaryMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'WorkQueueState';

  static List<WorkRunSummary> _$runs(WorkQueueState v) => v.runs;
  static const Field<WorkQueueState, List<WorkRunSummary>> _f$runs = Field(
    'runs',
    _$runs,
    opt: true,
    def: const [],
  );

  @override
  final MappableFields<WorkQueueState> fields = const {#runs: _f$runs};

  static WorkQueueState _instantiate(DecodingData data) {
    return WorkQueueState(runs: data.dec(_f$runs));
  }

  @override
  final Function instantiate = _instantiate;

  static WorkQueueState fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<WorkQueueState>(map);
  }

  static WorkQueueState fromJson(String json) {
    return ensureInitialized().decodeJson<WorkQueueState>(json);
  }
}

mixin WorkQueueStateMappable {
  String toJson() {
    return WorkQueueStateMapper.ensureInitialized().encodeJson<WorkQueueState>(
      this as WorkQueueState,
    );
  }

  Map<String, dynamic> toMap() {
    return WorkQueueStateMapper.ensureInitialized().encodeMap<WorkQueueState>(
      this as WorkQueueState,
    );
  }

  WorkQueueStateCopyWith<WorkQueueState, WorkQueueState, WorkQueueState>
  get copyWith => _WorkQueueStateCopyWithImpl<WorkQueueState, WorkQueueState>(
    this as WorkQueueState,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return WorkQueueStateMapper.ensureInitialized().stringifyValue(
      this as WorkQueueState,
    );
  }

  @override
  bool operator ==(Object other) {
    return WorkQueueStateMapper.ensureInitialized().equalsValue(
      this as WorkQueueState,
      other,
    );
  }

  @override
  int get hashCode {
    return WorkQueueStateMapper.ensureInitialized().hashValue(
      this as WorkQueueState,
    );
  }
}

extension WorkQueueStateValueCopy<$R, $Out>
    on ObjectCopyWith<$R, WorkQueueState, $Out> {
  WorkQueueStateCopyWith<$R, WorkQueueState, $Out> get $asWorkQueueState =>
      $base.as((v, t, t2) => _WorkQueueStateCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class WorkQueueStateCopyWith<$R, $In extends WorkQueueState, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<
    $R,
    WorkRunSummary,
    WorkRunSummaryCopyWith<$R, WorkRunSummary, WorkRunSummary>
  >
  get runs;
  $R call({List<WorkRunSummary>? runs});
  WorkQueueStateCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _WorkQueueStateCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, WorkQueueState, $Out>
    implements WorkQueueStateCopyWith<$R, WorkQueueState, $Out> {
  _WorkQueueStateCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<WorkQueueState> $mapper =
      WorkQueueStateMapper.ensureInitialized();
  @override
  ListCopyWith<
    $R,
    WorkRunSummary,
    WorkRunSummaryCopyWith<$R, WorkRunSummary, WorkRunSummary>
  >
  get runs => ListCopyWith(
    $value.runs,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(runs: v),
  );
  @override
  $R call({List<WorkRunSummary>? runs}) =>
      $apply(FieldCopyWithData({if (runs != null) #runs: runs}));
  @override
  WorkQueueState $make(CopyWithData data) =>
      WorkQueueState(runs: data.get(#runs, or: $value.runs));

  @override
  WorkQueueStateCopyWith<$R2, WorkQueueState, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _WorkQueueStateCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

