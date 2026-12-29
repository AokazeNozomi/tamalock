// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'box_catalog_model.dart';

class BoxCatalogStateMapper extends ClassMapperBase<BoxCatalogState> {
  BoxCatalogStateMapper._();

  static BoxCatalogStateMapper? _instance;
  static BoxCatalogStateMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = BoxCatalogStateMapper._());
      BoxSummaryMapper.ensureInitialized();
      VaultCapabilitiesMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'BoxCatalogState';

  static List<BoxSummary> _$boxes(BoxCatalogState v) => v.boxes;
  static const Field<BoxCatalogState, List<BoxSummary>> _f$boxes = Field(
    'boxes',
    _$boxes,
    opt: true,
    def: const [],
  );
  static VaultCapabilities _$capabilities(BoxCatalogState v) => v.capabilities;
  static const Field<BoxCatalogState, VaultCapabilities> _f$capabilities =
      Field(
        'capabilities',
        _$capabilities,
        opt: true,
        def: const VaultCapabilities(
          biometryKind: BiometryKind.none,
          isICloudAvailable: false,
        ),
      );
  static bool _$isInitialized(BoxCatalogState v) => v.isInitialized;
  static const Field<BoxCatalogState, bool> _f$isInitialized = Field(
    'isInitialized',
    _$isInitialized,
    opt: true,
    def: false,
  );
  static String? _$errorMessage(BoxCatalogState v) => v.errorMessage;
  static const Field<BoxCatalogState, String> _f$errorMessage = Field(
    'errorMessage',
    _$errorMessage,
    opt: true,
  );
  static Map<String, int> _$metadataRevisions(BoxCatalogState v) =>
      v.metadataRevisions;
  static const Field<BoxCatalogState, Map<String, int>> _f$metadataRevisions =
      Field('metadataRevisions', _$metadataRevisions, opt: true, def: const {});

  @override
  final MappableFields<BoxCatalogState> fields = const {
    #boxes: _f$boxes,
    #capabilities: _f$capabilities,
    #isInitialized: _f$isInitialized,
    #errorMessage: _f$errorMessage,
    #metadataRevisions: _f$metadataRevisions,
  };

  static BoxCatalogState _instantiate(DecodingData data) {
    return BoxCatalogState(
      boxes: data.dec(_f$boxes),
      capabilities: data.dec(_f$capabilities),
      isInitialized: data.dec(_f$isInitialized),
      errorMessage: data.dec(_f$errorMessage),
      metadataRevisions: data.dec(_f$metadataRevisions),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin BoxCatalogStateMappable {
  BoxCatalogStateCopyWith<BoxCatalogState, BoxCatalogState, BoxCatalogState>
  get copyWith =>
      _BoxCatalogStateCopyWithImpl<BoxCatalogState, BoxCatalogState>(
        this as BoxCatalogState,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return BoxCatalogStateMapper.ensureInitialized().stringifyValue(
      this as BoxCatalogState,
    );
  }

  @override
  bool operator ==(Object other) {
    return BoxCatalogStateMapper.ensureInitialized().equalsValue(
      this as BoxCatalogState,
      other,
    );
  }

  @override
  int get hashCode {
    return BoxCatalogStateMapper.ensureInitialized().hashValue(
      this as BoxCatalogState,
    );
  }
}

extension BoxCatalogStateValueCopy<$R, $Out>
    on ObjectCopyWith<$R, BoxCatalogState, $Out> {
  BoxCatalogStateCopyWith<$R, BoxCatalogState, $Out> get $asBoxCatalogState =>
      $base.as((v, t, t2) => _BoxCatalogStateCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class BoxCatalogStateCopyWith<$R, $In extends BoxCatalogState, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, BoxSummary, BoxSummaryCopyWith<$R, BoxSummary, BoxSummary>>
  get boxes;
  VaultCapabilitiesCopyWith<$R, VaultCapabilities, VaultCapabilities>
  get capabilities;
  MapCopyWith<$R, String, int, ObjectCopyWith<$R, int, int>>
  get metadataRevisions;
  $R call({
    List<BoxSummary>? boxes,
    VaultCapabilities? capabilities,
    bool? isInitialized,
    String? errorMessage,
    Map<String, int>? metadataRevisions,
  });
  BoxCatalogStateCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _BoxCatalogStateCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, BoxCatalogState, $Out>
    implements BoxCatalogStateCopyWith<$R, BoxCatalogState, $Out> {
  _BoxCatalogStateCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<BoxCatalogState> $mapper =
      BoxCatalogStateMapper.ensureInitialized();
  @override
  ListCopyWith<$R, BoxSummary, BoxSummaryCopyWith<$R, BoxSummary, BoxSummary>>
  get boxes => ListCopyWith(
    $value.boxes,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(boxes: v),
  );
  @override
  VaultCapabilitiesCopyWith<$R, VaultCapabilities, VaultCapabilities>
  get capabilities =>
      $value.capabilities.copyWith.$chain((v) => call(capabilities: v));
  @override
  MapCopyWith<$R, String, int, ObjectCopyWith<$R, int, int>>
  get metadataRevisions => MapCopyWith(
    $value.metadataRevisions,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(metadataRevisions: v),
  );
  @override
  $R call({
    List<BoxSummary>? boxes,
    VaultCapabilities? capabilities,
    bool? isInitialized,
    Object? errorMessage = $none,
    Map<String, int>? metadataRevisions,
  }) => $apply(
    FieldCopyWithData({
      if (boxes != null) #boxes: boxes,
      if (capabilities != null) #capabilities: capabilities,
      if (isInitialized != null) #isInitialized: isInitialized,
      if (errorMessage != $none) #errorMessage: errorMessage,
      if (metadataRevisions != null) #metadataRevisions: metadataRevisions,
    }),
  );
  @override
  BoxCatalogState $make(CopyWithData data) => BoxCatalogState(
    boxes: data.get(#boxes, or: $value.boxes),
    capabilities: data.get(#capabilities, or: $value.capabilities),
    isInitialized: data.get(#isInitialized, or: $value.isInitialized),
    errorMessage: data.get(#errorMessage, or: $value.errorMessage),
    metadataRevisions: data.get(
      #metadataRevisions,
      or: $value.metadataRevisions,
    ),
  );

  @override
  BoxCatalogStateCopyWith<$R2, BoxCatalogState, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _BoxCatalogStateCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

