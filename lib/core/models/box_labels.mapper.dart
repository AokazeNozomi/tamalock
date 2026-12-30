// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'box_labels.dart';

class BoxLabelsMapper extends ClassMapperBase<BoxLabels> {
  BoxLabelsMapper._();

  static BoxLabelsMapper? _instance;
  static BoxLabelsMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = BoxLabelsMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'BoxLabels';

  static Map<String, String> _$labels(BoxLabels v) => v.labels;
  static const Field<BoxLabels, Map<String, String>> _f$labels = Field(
    'labels',
    _$labels,
    opt: true,
    def: const {},
  );

  @override
  final MappableFields<BoxLabels> fields = const {#labels: _f$labels};

  static BoxLabels _instantiate(DecodingData data) {
    return BoxLabels(labels: data.dec(_f$labels));
  }

  @override
  final Function instantiate = _instantiate;

  static BoxLabels fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<BoxLabels>(map);
  }

  static BoxLabels fromJson(String json) {
    return ensureInitialized().decodeJson<BoxLabels>(json);
  }
}

mixin BoxLabelsMappable {
  String toJson() {
    return BoxLabelsMapper.ensureInitialized().encodeJson<BoxLabels>(
      this as BoxLabels,
    );
  }

  Map<String, dynamic> toMap() {
    return BoxLabelsMapper.ensureInitialized().encodeMap<BoxLabels>(
      this as BoxLabels,
    );
  }

  BoxLabelsCopyWith<BoxLabels, BoxLabels, BoxLabels> get copyWith =>
      _BoxLabelsCopyWithImpl<BoxLabels, BoxLabels>(
        this as BoxLabels,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return BoxLabelsMapper.ensureInitialized().stringifyValue(
      this as BoxLabels,
    );
  }

  @override
  bool operator ==(Object other) {
    return BoxLabelsMapper.ensureInitialized().equalsValue(
      this as BoxLabels,
      other,
    );
  }

  @override
  int get hashCode {
    return BoxLabelsMapper.ensureInitialized().hashValue(this as BoxLabels);
  }
}

extension BoxLabelsValueCopy<$R, $Out> on ObjectCopyWith<$R, BoxLabels, $Out> {
  BoxLabelsCopyWith<$R, BoxLabels, $Out> get $asBoxLabels =>
      $base.as((v, t, t2) => _BoxLabelsCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class BoxLabelsCopyWith<$R, $In extends BoxLabels, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  MapCopyWith<$R, String, String, ObjectCopyWith<$R, String, String>>
  get labels;
  $R call({Map<String, String>? labels});
  BoxLabelsCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _BoxLabelsCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, BoxLabels, $Out>
    implements BoxLabelsCopyWith<$R, BoxLabels, $Out> {
  _BoxLabelsCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<BoxLabels> $mapper =
      BoxLabelsMapper.ensureInitialized();
  @override
  MapCopyWith<$R, String, String, ObjectCopyWith<$R, String, String>>
  get labels => MapCopyWith(
    $value.labels,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(labels: v),
  );
  @override
  $R call({Map<String, String>? labels}) =>
      $apply(FieldCopyWithData({if (labels != null) #labels: labels}));
  @override
  BoxLabels $make(CopyWithData data) =>
      BoxLabels(labels: data.get(#labels, or: $value.labels));

  @override
  BoxLabelsCopyWith<$R2, BoxLabels, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _BoxLabelsCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

