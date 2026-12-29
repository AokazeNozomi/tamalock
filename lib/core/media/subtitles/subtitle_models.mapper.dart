// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'subtitle_models.dart';

class SubtitleSourceKindMapper extends EnumMapper<SubtitleSourceKind> {
  SubtitleSourceKindMapper._();

  static SubtitleSourceKindMapper? _instance;
  static SubtitleSourceKindMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = SubtitleSourceKindMapper._());
    }
    return _instance!;
  }

  static SubtitleSourceKind fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  SubtitleSourceKind decode(dynamic value) {
    switch (value) {
      case 'embedded':
        return SubtitleSourceKind.embedded;
      case 'sidecar':
        return SubtitleSourceKind.sidecar;
      case 'imported':
        return SubtitleSourceKind.imported;
      default:
        return SubtitleSourceKind.values[1];
    }
  }

  @override
  dynamic encode(SubtitleSourceKind self) {
    switch (self) {
      case SubtitleSourceKind.embedded:
        return 'embedded';
      case SubtitleSourceKind.sidecar:
        return 'sidecar';
      case SubtitleSourceKind.imported:
        return 'imported';
    }
  }
}

extension SubtitleSourceKindMapperExtension on SubtitleSourceKind {
  dynamic toValue() {
    SubtitleSourceKindMapper.ensureInitialized();
    return MapperContainer.globals.toValue<SubtitleSourceKind>(this);
  }
}

class SubtitleStyleMapper extends ClassMapperBase<SubtitleStyle> {
  SubtitleStyleMapper._();

  static SubtitleStyleMapper? _instance;
  static SubtitleStyleMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = SubtitleStyleMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'SubtitleStyle';

  static String _$name(SubtitleStyle v) => v.name;
  static const Field<SubtitleStyle, String> _f$name = Field(
    'name',
    _$name,
    opt: true,
    def: 'Default',
  );
  static String? _$fontName(SubtitleStyle v) => v.fontName;
  static const Field<SubtitleStyle, String> _f$fontName = Field(
    'fontName',
    _$fontName,
    opt: true,
  );
  static double _$fontSize(SubtitleStyle v) => v.fontSize;
  static const Field<SubtitleStyle, double> _f$fontSize = Field(
    'fontSize',
    _$fontSize,
    opt: true,
    def: 48.0,
  );
  static int _$primaryColorArgb(SubtitleStyle v) => v.primaryColorArgb;
  static const Field<SubtitleStyle, int> _f$primaryColorArgb = Field(
    'primaryColorArgb',
    _$primaryColorArgb,
    opt: true,
    def: 0xFFFFFFFF,
  );
  static int _$outlineColorArgb(SubtitleStyle v) => v.outlineColorArgb;
  static const Field<SubtitleStyle, int> _f$outlineColorArgb = Field(
    'outlineColorArgb',
    _$outlineColorArgb,
    opt: true,
    def: 0xFF000000,
  );
  static int _$backColorArgb(SubtitleStyle v) => v.backColorArgb;
  static const Field<SubtitleStyle, int> _f$backColorArgb = Field(
    'backColorArgb',
    _$backColorArgb,
    opt: true,
    def: 0x99000000,
  );
  static bool _$bold(SubtitleStyle v) => v.bold;
  static const Field<SubtitleStyle, bool> _f$bold = Field(
    'bold',
    _$bold,
    opt: true,
    def: false,
  );
  static bool _$italic(SubtitleStyle v) => v.italic;
  static const Field<SubtitleStyle, bool> _f$italic = Field(
    'italic',
    _$italic,
    opt: true,
    def: false,
  );
  static bool _$underline(SubtitleStyle v) => v.underline;
  static const Field<SubtitleStyle, bool> _f$underline = Field(
    'underline',
    _$underline,
    opt: true,
    def: false,
  );
  static bool _$strikeOut(SubtitleStyle v) => v.strikeOut;
  static const Field<SubtitleStyle, bool> _f$strikeOut = Field(
    'strikeOut',
    _$strikeOut,
    opt: true,
    def: false,
  );
  static int _$borderStyle(SubtitleStyle v) => v.borderStyle;
  static const Field<SubtitleStyle, int> _f$borderStyle = Field(
    'borderStyle',
    _$borderStyle,
    opt: true,
    def: 1,
  );
  static double _$outline(SubtitleStyle v) => v.outline;
  static const Field<SubtitleStyle, double> _f$outline = Field(
    'outline',
    _$outline,
    opt: true,
    def: 2.6,
  );
  static double _$shadow(SubtitleStyle v) => v.shadow;
  static const Field<SubtitleStyle, double> _f$shadow = Field(
    'shadow',
    _$shadow,
    opt: true,
    def: 1.6,
  );
  static int _$alignment(SubtitleStyle v) => v.alignment;
  static const Field<SubtitleStyle, int> _f$alignment = Field(
    'alignment',
    _$alignment,
    opt: true,
    def: 2,
  );
  static double _$marginL(SubtitleStyle v) => v.marginL;
  static const Field<SubtitleStyle, double> _f$marginL = Field(
    'marginL',
    _$marginL,
    opt: true,
    def: 36.0,
  );
  static double _$marginR(SubtitleStyle v) => v.marginR;
  static const Field<SubtitleStyle, double> _f$marginR = Field(
    'marginR',
    _$marginR,
    opt: true,
    def: 36.0,
  );
  static double _$marginV(SubtitleStyle v) => v.marginV;
  static const Field<SubtitleStyle, double> _f$marginV = Field(
    'marginV',
    _$marginV,
    opt: true,
    def: 30.0,
  );
  static double _$rotationZ(SubtitleStyle v) => v.rotationZ;
  static const Field<SubtitleStyle, double> _f$rotationZ = Field(
    'rotationZ',
    _$rotationZ,
    opt: true,
    def: 0.0,
  );

  @override
  final MappableFields<SubtitleStyle> fields = const {
    #name: _f$name,
    #fontName: _f$fontName,
    #fontSize: _f$fontSize,
    #primaryColorArgb: _f$primaryColorArgb,
    #outlineColorArgb: _f$outlineColorArgb,
    #backColorArgb: _f$backColorArgb,
    #bold: _f$bold,
    #italic: _f$italic,
    #underline: _f$underline,
    #strikeOut: _f$strikeOut,
    #borderStyle: _f$borderStyle,
    #outline: _f$outline,
    #shadow: _f$shadow,
    #alignment: _f$alignment,
    #marginL: _f$marginL,
    #marginR: _f$marginR,
    #marginV: _f$marginV,
    #rotationZ: _f$rotationZ,
  };

  static SubtitleStyle _instantiate(DecodingData data) {
    return SubtitleStyle(
      name: data.dec(_f$name),
      fontName: data.dec(_f$fontName),
      fontSize: data.dec(_f$fontSize),
      primaryColorArgb: data.dec(_f$primaryColorArgb),
      outlineColorArgb: data.dec(_f$outlineColorArgb),
      backColorArgb: data.dec(_f$backColorArgb),
      bold: data.dec(_f$bold),
      italic: data.dec(_f$italic),
      underline: data.dec(_f$underline),
      strikeOut: data.dec(_f$strikeOut),
      borderStyle: data.dec(_f$borderStyle),
      outline: data.dec(_f$outline),
      shadow: data.dec(_f$shadow),
      alignment: data.dec(_f$alignment),
      marginL: data.dec(_f$marginL),
      marginR: data.dec(_f$marginR),
      marginV: data.dec(_f$marginV),
      rotationZ: data.dec(_f$rotationZ),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static SubtitleStyle fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<SubtitleStyle>(map);
  }

  static SubtitleStyle fromJson(String json) {
    return ensureInitialized().decodeJson<SubtitleStyle>(json);
  }
}

mixin SubtitleStyleMappable {
  String toJson() {
    return SubtitleStyleMapper.ensureInitialized().encodeJson<SubtitleStyle>(
      this as SubtitleStyle,
    );
  }

  Map<String, dynamic> toMap() {
    return SubtitleStyleMapper.ensureInitialized().encodeMap<SubtitleStyle>(
      this as SubtitleStyle,
    );
  }

  SubtitleStyleCopyWith<SubtitleStyle, SubtitleStyle, SubtitleStyle>
  get copyWith => _SubtitleStyleCopyWithImpl<SubtitleStyle, SubtitleStyle>(
    this as SubtitleStyle,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return SubtitleStyleMapper.ensureInitialized().stringifyValue(
      this as SubtitleStyle,
    );
  }

  @override
  bool operator ==(Object other) {
    return SubtitleStyleMapper.ensureInitialized().equalsValue(
      this as SubtitleStyle,
      other,
    );
  }

  @override
  int get hashCode {
    return SubtitleStyleMapper.ensureInitialized().hashValue(
      this as SubtitleStyle,
    );
  }
}

extension SubtitleStyleValueCopy<$R, $Out>
    on ObjectCopyWith<$R, SubtitleStyle, $Out> {
  SubtitleStyleCopyWith<$R, SubtitleStyle, $Out> get $asSubtitleStyle =>
      $base.as((v, t, t2) => _SubtitleStyleCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class SubtitleStyleCopyWith<$R, $In extends SubtitleStyle, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    String? name,
    String? fontName,
    double? fontSize,
    int? primaryColorArgb,
    int? outlineColorArgb,
    int? backColorArgb,
    bool? bold,
    bool? italic,
    bool? underline,
    bool? strikeOut,
    int? borderStyle,
    double? outline,
    double? shadow,
    int? alignment,
    double? marginL,
    double? marginR,
    double? marginV,
    double? rotationZ,
  });
  SubtitleStyleCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _SubtitleStyleCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, SubtitleStyle, $Out>
    implements SubtitleStyleCopyWith<$R, SubtitleStyle, $Out> {
  _SubtitleStyleCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<SubtitleStyle> $mapper =
      SubtitleStyleMapper.ensureInitialized();
  @override
  $R call({
    String? name,
    Object? fontName = $none,
    double? fontSize,
    int? primaryColorArgb,
    int? outlineColorArgb,
    int? backColorArgb,
    bool? bold,
    bool? italic,
    bool? underline,
    bool? strikeOut,
    int? borderStyle,
    double? outline,
    double? shadow,
    int? alignment,
    double? marginL,
    double? marginR,
    double? marginV,
    double? rotationZ,
  }) => $apply(
    FieldCopyWithData({
      if (name != null) #name: name,
      if (fontName != $none) #fontName: fontName,
      if (fontSize != null) #fontSize: fontSize,
      if (primaryColorArgb != null) #primaryColorArgb: primaryColorArgb,
      if (outlineColorArgb != null) #outlineColorArgb: outlineColorArgb,
      if (backColorArgb != null) #backColorArgb: backColorArgb,
      if (bold != null) #bold: bold,
      if (italic != null) #italic: italic,
      if (underline != null) #underline: underline,
      if (strikeOut != null) #strikeOut: strikeOut,
      if (borderStyle != null) #borderStyle: borderStyle,
      if (outline != null) #outline: outline,
      if (shadow != null) #shadow: shadow,
      if (alignment != null) #alignment: alignment,
      if (marginL != null) #marginL: marginL,
      if (marginR != null) #marginR: marginR,
      if (marginV != null) #marginV: marginV,
      if (rotationZ != null) #rotationZ: rotationZ,
    }),
  );
  @override
  SubtitleStyle $make(CopyWithData data) => SubtitleStyle(
    name: data.get(#name, or: $value.name),
    fontName: data.get(#fontName, or: $value.fontName),
    fontSize: data.get(#fontSize, or: $value.fontSize),
    primaryColorArgb: data.get(#primaryColorArgb, or: $value.primaryColorArgb),
    outlineColorArgb: data.get(#outlineColorArgb, or: $value.outlineColorArgb),
    backColorArgb: data.get(#backColorArgb, or: $value.backColorArgb),
    bold: data.get(#bold, or: $value.bold),
    italic: data.get(#italic, or: $value.italic),
    underline: data.get(#underline, or: $value.underline),
    strikeOut: data.get(#strikeOut, or: $value.strikeOut),
    borderStyle: data.get(#borderStyle, or: $value.borderStyle),
    outline: data.get(#outline, or: $value.outline),
    shadow: data.get(#shadow, or: $value.shadow),
    alignment: data.get(#alignment, or: $value.alignment),
    marginL: data.get(#marginL, or: $value.marginL),
    marginR: data.get(#marginR, or: $value.marginR),
    marginV: data.get(#marginV, or: $value.marginV),
    rotationZ: data.get(#rotationZ, or: $value.rotationZ),
  );

  @override
  SubtitleStyleCopyWith<$R2, SubtitleStyle, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _SubtitleStyleCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

