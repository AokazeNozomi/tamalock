// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'video_player_model.dart';

class VideoAudioTrackOptionMapper
    extends ClassMapperBase<VideoAudioTrackOption> {
  VideoAudioTrackOptionMapper._();

  static VideoAudioTrackOptionMapper? _instance;
  static VideoAudioTrackOptionMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = VideoAudioTrackOptionMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'VideoAudioTrackOption';

  static String _$id(VideoAudioTrackOption v) => v.id;
  static const Field<VideoAudioTrackOption, String> _f$id = Field('id', _$id);
  static String _$label(VideoAudioTrackOption v) => v.label;
  static const Field<VideoAudioTrackOption, String> _f$label = Field(
    'label',
    _$label,
  );

  @override
  final MappableFields<VideoAudioTrackOption> fields = const {
    #id: _f$id,
    #label: _f$label,
  };

  static VideoAudioTrackOption _instantiate(DecodingData data) {
    return VideoAudioTrackOption(
      id: data.dec(_f$id),
      label: data.dec(_f$label),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin VideoAudioTrackOptionMappable {
  VideoAudioTrackOptionCopyWith<
    VideoAudioTrackOption,
    VideoAudioTrackOption,
    VideoAudioTrackOption
  >
  get copyWith =>
      _VideoAudioTrackOptionCopyWithImpl<
        VideoAudioTrackOption,
        VideoAudioTrackOption
      >(this as VideoAudioTrackOption, $identity, $identity);
  @override
  String toString() {
    return VideoAudioTrackOptionMapper.ensureInitialized().stringifyValue(
      this as VideoAudioTrackOption,
    );
  }

  @override
  bool operator ==(Object other) {
    return VideoAudioTrackOptionMapper.ensureInitialized().equalsValue(
      this as VideoAudioTrackOption,
      other,
    );
  }

  @override
  int get hashCode {
    return VideoAudioTrackOptionMapper.ensureInitialized().hashValue(
      this as VideoAudioTrackOption,
    );
  }
}

extension VideoAudioTrackOptionValueCopy<$R, $Out>
    on ObjectCopyWith<$R, VideoAudioTrackOption, $Out> {
  VideoAudioTrackOptionCopyWith<$R, VideoAudioTrackOption, $Out>
  get $asVideoAudioTrackOption => $base.as(
    (v, t, t2) => _VideoAudioTrackOptionCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class VideoAudioTrackOptionCopyWith<
  $R,
  $In extends VideoAudioTrackOption,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? id, String? label});
  VideoAudioTrackOptionCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _VideoAudioTrackOptionCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, VideoAudioTrackOption, $Out>
    implements VideoAudioTrackOptionCopyWith<$R, VideoAudioTrackOption, $Out> {
  _VideoAudioTrackOptionCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<VideoAudioTrackOption> $mapper =
      VideoAudioTrackOptionMapper.ensureInitialized();
  @override
  $R call({String? id, String? label}) => $apply(
    FieldCopyWithData({
      if (id != null) #id: id,
      if (label != null) #label: label,
    }),
  );
  @override
  VideoAudioTrackOption $make(CopyWithData data) => VideoAudioTrackOption(
    id: data.get(#id, or: $value.id),
    label: data.get(#label, or: $value.label),
  );

  @override
  VideoAudioTrackOptionCopyWith<$R2, VideoAudioTrackOption, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _VideoAudioTrackOptionCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class VideoPlayerStateMapper extends ClassMapperBase<VideoPlayerState> {
  VideoPlayerStateMapper._();

  static VideoPlayerStateMapper? _instance;
  static VideoPlayerStateMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = VideoPlayerStateMapper._());
      VideoAudioTrackOptionMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'VideoPlayerState';

  static String _$title(VideoPlayerState v) => v.title;
  static const Field<VideoPlayerState, String> _f$title = Field(
    'title',
    _$title,
  );
  static bool _$isInitializing(VideoPlayerState v) => v.isInitializing;
  static const Field<VideoPlayerState, bool> _f$isInitializing = Field(
    'isInitializing',
    _$isInitializing,
    opt: true,
    def: true,
  );
  static bool _$isPlaying(VideoPlayerState v) => v.isPlaying;
  static const Field<VideoPlayerState, bool> _f$isPlaying = Field(
    'isPlaying',
    _$isPlaying,
    opt: true,
    def: false,
  );
  static bool _$muted(VideoPlayerState v) => v.muted;
  static const Field<VideoPlayerState, bool> _f$muted = Field(
    'muted',
    _$muted,
    opt: true,
    def: false,
  );
  static double _$volume(VideoPlayerState v) => v.volume;
  static const Field<VideoPlayerState, double> _f$volume = Field(
    'volume',
    _$volume,
    opt: true,
    def: 100.0,
  );
  static double _$playbackRate(VideoPlayerState v) => v.playbackRate;
  static const Field<VideoPlayerState, double> _f$playbackRate = Field(
    'playbackRate',
    _$playbackRate,
    opt: true,
    def: 1.0,
  );
  static bool _$isHoldingFastForward(VideoPlayerState v) =>
      v.isHoldingFastForward;
  static const Field<VideoPlayerState, bool> _f$isHoldingFastForward = Field(
    'isHoldingFastForward',
    _$isHoldingFastForward,
    opt: true,
    def: false,
  );
  static bool _$fitCover(VideoPlayerState v) => v.fitCover;
  static const Field<VideoPlayerState, bool> _f$fitCover = Field(
    'fitCover',
    _$fitCover,
    opt: true,
    def: false,
  );
  static bool _$showHud(VideoPlayerState v) => v.showHud;
  static const Field<VideoPlayerState, bool> _f$showHud = Field(
    'showHud',
    _$showHud,
    opt: true,
    def: true,
  );
  static bool _$isScrubbing(VideoPlayerState v) => v.isScrubbing;
  static const Field<VideoPlayerState, bool> _f$isScrubbing = Field(
    'isScrubbing',
    _$isScrubbing,
    opt: true,
    def: false,
  );
  static double _$scrubProgress(VideoPlayerState v) => v.scrubProgress;
  static const Field<VideoPlayerState, double> _f$scrubProgress = Field(
    'scrubProgress',
    _$scrubProgress,
    opt: true,
    def: 0.0,
  );
  static double _$durationSeconds(VideoPlayerState v) => v.durationSeconds;
  static const Field<VideoPlayerState, double> _f$durationSeconds = Field(
    'durationSeconds',
    _$durationSeconds,
    opt: true,
    def: 0.0,
  );
  static Uint8List? _$thumbnailBytes(VideoPlayerState v) => v.thumbnailBytes;
  static const Field<VideoPlayerState, Uint8List> _f$thumbnailBytes = Field(
    'thumbnailBytes',
    _$thumbnailBytes,
    opt: true,
  );
  static TrickplayPack? _$trickplayPack(VideoPlayerState v) => v.trickplayPack;
  static const Field<VideoPlayerState, TrickplayPack> _f$trickplayPack = Field(
    'trickplayPack',
    _$trickplayPack,
    opt: true,
  );
  static List<VideoAudioTrackOption> _$audioTracks(VideoPlayerState v) =>
      v.audioTracks;
  static const Field<VideoPlayerState, List<VideoAudioTrackOption>>
  _f$audioTracks = Field(
    'audioTracks',
    _$audioTracks,
    opt: true,
    def: const [],
  );
  static String? _$selectedAudioTrackId(VideoPlayerState v) =>
      v.selectedAudioTrackId;
  static const Field<VideoPlayerState, String> _f$selectedAudioTrackId = Field(
    'selectedAudioTrackId',
    _$selectedAudioTrackId,
    opt: true,
  );
  static List<CaptionTrackOption> _$tracks(VideoPlayerState v) => v.tracks;
  static const Field<VideoPlayerState, List<CaptionTrackOption>> _f$tracks =
      Field('tracks', _$tracks, opt: true, def: const []);
  static String? _$primaryTrackId(VideoPlayerState v) => v.primaryTrackId;
  static const Field<VideoPlayerState, String> _f$primaryTrackId = Field(
    'primaryTrackId',
    _$primaryTrackId,
    opt: true,
  );
  static String? _$secondaryTrackId(VideoPlayerState v) => v.secondaryTrackId;
  static const Field<VideoPlayerState, String> _f$secondaryTrackId = Field(
    'secondaryTrackId',
    _$secondaryTrackId,
    opt: true,
  );
  static List<MediaTranscriptCue> _$transcriptCues(VideoPlayerState v) =>
      v.transcriptCues;
  static const Field<VideoPlayerState, List<MediaTranscriptCue>>
  _f$transcriptCues = Field(
    'transcriptCues',
    _$transcriptCues,
    opt: true,
    def: const [],
  );
  static List<MediaClipBookmark> _$clips(VideoPlayerState v) => v.clips;
  static const Field<VideoPlayerState, List<MediaClipBookmark>> _f$clips =
      Field('clips', _$clips, opt: true, def: const []);
  static String? _$selectedClipId(VideoPlayerState v) => v.selectedClipId;
  static const Field<VideoPlayerState, String> _f$selectedClipId = Field(
    'selectedClipId',
    _$selectedClipId,
    opt: true,
  );
  static double? _$pendingMarkStartSeconds(VideoPlayerState v) =>
      v.pendingMarkStartSeconds;
  static const Field<VideoPlayerState, double> _f$pendingMarkStartSeconds =
      Field('pendingMarkStartSeconds', _$pendingMarkStartSeconds, opt: true);
  static String? _$errorMessage(VideoPlayerState v) => v.errorMessage;
  static const Field<VideoPlayerState, String> _f$errorMessage = Field(
    'errorMessage',
    _$errorMessage,
    opt: true,
  );

  @override
  final MappableFields<VideoPlayerState> fields = const {
    #title: _f$title,
    #isInitializing: _f$isInitializing,
    #isPlaying: _f$isPlaying,
    #muted: _f$muted,
    #volume: _f$volume,
    #playbackRate: _f$playbackRate,
    #isHoldingFastForward: _f$isHoldingFastForward,
    #fitCover: _f$fitCover,
    #showHud: _f$showHud,
    #isScrubbing: _f$isScrubbing,
    #scrubProgress: _f$scrubProgress,
    #durationSeconds: _f$durationSeconds,
    #thumbnailBytes: _f$thumbnailBytes,
    #trickplayPack: _f$trickplayPack,
    #audioTracks: _f$audioTracks,
    #selectedAudioTrackId: _f$selectedAudioTrackId,
    #tracks: _f$tracks,
    #primaryTrackId: _f$primaryTrackId,
    #secondaryTrackId: _f$secondaryTrackId,
    #transcriptCues: _f$transcriptCues,
    #clips: _f$clips,
    #selectedClipId: _f$selectedClipId,
    #pendingMarkStartSeconds: _f$pendingMarkStartSeconds,
    #errorMessage: _f$errorMessage,
  };

  static VideoPlayerState _instantiate(DecodingData data) {
    return VideoPlayerState(
      title: data.dec(_f$title),
      isInitializing: data.dec(_f$isInitializing),
      isPlaying: data.dec(_f$isPlaying),
      muted: data.dec(_f$muted),
      volume: data.dec(_f$volume),
      playbackRate: data.dec(_f$playbackRate),
      isHoldingFastForward: data.dec(_f$isHoldingFastForward),
      fitCover: data.dec(_f$fitCover),
      showHud: data.dec(_f$showHud),
      isScrubbing: data.dec(_f$isScrubbing),
      scrubProgress: data.dec(_f$scrubProgress),
      durationSeconds: data.dec(_f$durationSeconds),
      thumbnailBytes: data.dec(_f$thumbnailBytes),
      trickplayPack: data.dec(_f$trickplayPack),
      audioTracks: data.dec(_f$audioTracks),
      selectedAudioTrackId: data.dec(_f$selectedAudioTrackId),
      tracks: data.dec(_f$tracks),
      primaryTrackId: data.dec(_f$primaryTrackId),
      secondaryTrackId: data.dec(_f$secondaryTrackId),
      transcriptCues: data.dec(_f$transcriptCues),
      clips: data.dec(_f$clips),
      selectedClipId: data.dec(_f$selectedClipId),
      pendingMarkStartSeconds: data.dec(_f$pendingMarkStartSeconds),
      errorMessage: data.dec(_f$errorMessage),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin VideoPlayerStateMappable {
  VideoPlayerStateCopyWith<VideoPlayerState, VideoPlayerState, VideoPlayerState>
  get copyWith =>
      _VideoPlayerStateCopyWithImpl<VideoPlayerState, VideoPlayerState>(
        this as VideoPlayerState,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return VideoPlayerStateMapper.ensureInitialized().stringifyValue(
      this as VideoPlayerState,
    );
  }

  @override
  bool operator ==(Object other) {
    return VideoPlayerStateMapper.ensureInitialized().equalsValue(
      this as VideoPlayerState,
      other,
    );
  }

  @override
  int get hashCode {
    return VideoPlayerStateMapper.ensureInitialized().hashValue(
      this as VideoPlayerState,
    );
  }
}

extension VideoPlayerStateValueCopy<$R, $Out>
    on ObjectCopyWith<$R, VideoPlayerState, $Out> {
  VideoPlayerStateCopyWith<$R, VideoPlayerState, $Out>
  get $asVideoPlayerState =>
      $base.as((v, t, t2) => _VideoPlayerStateCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class VideoPlayerStateCopyWith<$R, $In extends VideoPlayerState, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<
    $R,
    VideoAudioTrackOption,
    VideoAudioTrackOptionCopyWith<
      $R,
      VideoAudioTrackOption,
      VideoAudioTrackOption
    >
  >
  get audioTracks;
  ListCopyWith<
    $R,
    CaptionTrackOption,
    ObjectCopyWith<$R, CaptionTrackOption, CaptionTrackOption>
  >
  get tracks;
  ListCopyWith<
    $R,
    MediaTranscriptCue,
    ObjectCopyWith<$R, MediaTranscriptCue, MediaTranscriptCue>
  >
  get transcriptCues;
  ListCopyWith<
    $R,
    MediaClipBookmark,
    ObjectCopyWith<$R, MediaClipBookmark, MediaClipBookmark>
  >
  get clips;
  $R call({
    String? title,
    bool? isInitializing,
    bool? isPlaying,
    bool? muted,
    double? volume,
    double? playbackRate,
    bool? isHoldingFastForward,
    bool? fitCover,
    bool? showHud,
    bool? isScrubbing,
    double? scrubProgress,
    double? durationSeconds,
    Uint8List? thumbnailBytes,
    TrickplayPack? trickplayPack,
    List<VideoAudioTrackOption>? audioTracks,
    String? selectedAudioTrackId,
    List<CaptionTrackOption>? tracks,
    String? primaryTrackId,
    String? secondaryTrackId,
    List<MediaTranscriptCue>? transcriptCues,
    List<MediaClipBookmark>? clips,
    String? selectedClipId,
    double? pendingMarkStartSeconds,
    String? errorMessage,
  });
  VideoPlayerStateCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _VideoPlayerStateCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, VideoPlayerState, $Out>
    implements VideoPlayerStateCopyWith<$R, VideoPlayerState, $Out> {
  _VideoPlayerStateCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<VideoPlayerState> $mapper =
      VideoPlayerStateMapper.ensureInitialized();
  @override
  ListCopyWith<
    $R,
    VideoAudioTrackOption,
    VideoAudioTrackOptionCopyWith<
      $R,
      VideoAudioTrackOption,
      VideoAudioTrackOption
    >
  >
  get audioTracks => ListCopyWith(
    $value.audioTracks,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(audioTracks: v),
  );
  @override
  ListCopyWith<
    $R,
    CaptionTrackOption,
    ObjectCopyWith<$R, CaptionTrackOption, CaptionTrackOption>
  >
  get tracks => ListCopyWith(
    $value.tracks,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(tracks: v),
  );
  @override
  ListCopyWith<
    $R,
    MediaTranscriptCue,
    ObjectCopyWith<$R, MediaTranscriptCue, MediaTranscriptCue>
  >
  get transcriptCues => ListCopyWith(
    $value.transcriptCues,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(transcriptCues: v),
  );
  @override
  ListCopyWith<
    $R,
    MediaClipBookmark,
    ObjectCopyWith<$R, MediaClipBookmark, MediaClipBookmark>
  >
  get clips => ListCopyWith(
    $value.clips,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(clips: v),
  );
  @override
  $R call({
    String? title,
    bool? isInitializing,
    bool? isPlaying,
    bool? muted,
    double? volume,
    double? playbackRate,
    bool? isHoldingFastForward,
    bool? fitCover,
    bool? showHud,
    bool? isScrubbing,
    double? scrubProgress,
    double? durationSeconds,
    Object? thumbnailBytes = $none,
    Object? trickplayPack = $none,
    List<VideoAudioTrackOption>? audioTracks,
    Object? selectedAudioTrackId = $none,
    List<CaptionTrackOption>? tracks,
    Object? primaryTrackId = $none,
    Object? secondaryTrackId = $none,
    List<MediaTranscriptCue>? transcriptCues,
    List<MediaClipBookmark>? clips,
    Object? selectedClipId = $none,
    Object? pendingMarkStartSeconds = $none,
    Object? errorMessage = $none,
  }) => $apply(
    FieldCopyWithData({
      if (title != null) #title: title,
      if (isInitializing != null) #isInitializing: isInitializing,
      if (isPlaying != null) #isPlaying: isPlaying,
      if (muted != null) #muted: muted,
      if (volume != null) #volume: volume,
      if (playbackRate != null) #playbackRate: playbackRate,
      if (isHoldingFastForward != null)
        #isHoldingFastForward: isHoldingFastForward,
      if (fitCover != null) #fitCover: fitCover,
      if (showHud != null) #showHud: showHud,
      if (isScrubbing != null) #isScrubbing: isScrubbing,
      if (scrubProgress != null) #scrubProgress: scrubProgress,
      if (durationSeconds != null) #durationSeconds: durationSeconds,
      if (thumbnailBytes != $none) #thumbnailBytes: thumbnailBytes,
      if (trickplayPack != $none) #trickplayPack: trickplayPack,
      if (audioTracks != null) #audioTracks: audioTracks,
      if (selectedAudioTrackId != $none)
        #selectedAudioTrackId: selectedAudioTrackId,
      if (tracks != null) #tracks: tracks,
      if (primaryTrackId != $none) #primaryTrackId: primaryTrackId,
      if (secondaryTrackId != $none) #secondaryTrackId: secondaryTrackId,
      if (transcriptCues != null) #transcriptCues: transcriptCues,
      if (clips != null) #clips: clips,
      if (selectedClipId != $none) #selectedClipId: selectedClipId,
      if (pendingMarkStartSeconds != $none)
        #pendingMarkStartSeconds: pendingMarkStartSeconds,
      if (errorMessage != $none) #errorMessage: errorMessage,
    }),
  );
  @override
  VideoPlayerState $make(CopyWithData data) => VideoPlayerState(
    title: data.get(#title, or: $value.title),
    isInitializing: data.get(#isInitializing, or: $value.isInitializing),
    isPlaying: data.get(#isPlaying, or: $value.isPlaying),
    muted: data.get(#muted, or: $value.muted),
    volume: data.get(#volume, or: $value.volume),
    playbackRate: data.get(#playbackRate, or: $value.playbackRate),
    isHoldingFastForward: data.get(
      #isHoldingFastForward,
      or: $value.isHoldingFastForward,
    ),
    fitCover: data.get(#fitCover, or: $value.fitCover),
    showHud: data.get(#showHud, or: $value.showHud),
    isScrubbing: data.get(#isScrubbing, or: $value.isScrubbing),
    scrubProgress: data.get(#scrubProgress, or: $value.scrubProgress),
    durationSeconds: data.get(#durationSeconds, or: $value.durationSeconds),
    thumbnailBytes: data.get(#thumbnailBytes, or: $value.thumbnailBytes),
    trickplayPack: data.get(#trickplayPack, or: $value.trickplayPack),
    audioTracks: data.get(#audioTracks, or: $value.audioTracks),
    selectedAudioTrackId: data.get(
      #selectedAudioTrackId,
      or: $value.selectedAudioTrackId,
    ),
    tracks: data.get(#tracks, or: $value.tracks),
    primaryTrackId: data.get(#primaryTrackId, or: $value.primaryTrackId),
    secondaryTrackId: data.get(#secondaryTrackId, or: $value.secondaryTrackId),
    transcriptCues: data.get(#transcriptCues, or: $value.transcriptCues),
    clips: data.get(#clips, or: $value.clips),
    selectedClipId: data.get(#selectedClipId, or: $value.selectedClipId),
    pendingMarkStartSeconds: data.get(
      #pendingMarkStartSeconds,
      or: $value.pendingMarkStartSeconds,
    ),
    errorMessage: data.get(#errorMessage, or: $value.errorMessage),
  );

  @override
  VideoPlayerStateCopyWith<$R2, VideoPlayerState, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _VideoPlayerStateCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

