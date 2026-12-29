// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'audio_playback_model.dart';

class AudioQueueEntryMapper extends ClassMapperBase<AudioQueueEntry> {
  AudioQueueEntryMapper._();

  static AudioQueueEntryMapper? _instance;
  static AudioQueueEntryMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AudioQueueEntryMapper._());
      VaultItemMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'AudioQueueEntry';

  static String _$boxId(AudioQueueEntry v) => v.boxId;
  static const Field<AudioQueueEntry, String> _f$boxId = Field(
    'boxId',
    _$boxId,
  );
  static VaultItem _$item(AudioQueueEntry v) => v.item;
  static const Field<AudioQueueEntry, VaultItem> _f$item = Field(
    'item',
    _$item,
  );

  @override
  final MappableFields<AudioQueueEntry> fields = const {
    #boxId: _f$boxId,
    #item: _f$item,
  };

  static AudioQueueEntry _instantiate(DecodingData data) {
    return AudioQueueEntry(boxId: data.dec(_f$boxId), item: data.dec(_f$item));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin AudioQueueEntryMappable {
  AudioQueueEntryCopyWith<AudioQueueEntry, AudioQueueEntry, AudioQueueEntry>
  get copyWith =>
      _AudioQueueEntryCopyWithImpl<AudioQueueEntry, AudioQueueEntry>(
        this as AudioQueueEntry,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return AudioQueueEntryMapper.ensureInitialized().stringifyValue(
      this as AudioQueueEntry,
    );
  }

  @override
  bool operator ==(Object other) {
    return AudioQueueEntryMapper.ensureInitialized().equalsValue(
      this as AudioQueueEntry,
      other,
    );
  }

  @override
  int get hashCode {
    return AudioQueueEntryMapper.ensureInitialized().hashValue(
      this as AudioQueueEntry,
    );
  }
}

extension AudioQueueEntryValueCopy<$R, $Out>
    on ObjectCopyWith<$R, AudioQueueEntry, $Out> {
  AudioQueueEntryCopyWith<$R, AudioQueueEntry, $Out> get $asAudioQueueEntry =>
      $base.as((v, t, t2) => _AudioQueueEntryCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class AudioQueueEntryCopyWith<$R, $In extends AudioQueueEntry, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  VaultItemCopyWith<$R, VaultItem, VaultItem> get item;
  $R call({String? boxId, VaultItem? item});
  AudioQueueEntryCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _AudioQueueEntryCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, AudioQueueEntry, $Out>
    implements AudioQueueEntryCopyWith<$R, AudioQueueEntry, $Out> {
  _AudioQueueEntryCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<AudioQueueEntry> $mapper =
      AudioQueueEntryMapper.ensureInitialized();
  @override
  VaultItemCopyWith<$R, VaultItem, VaultItem> get item =>
      $value.item.copyWith.$chain((v) => call(item: v));
  @override
  $R call({String? boxId, VaultItem? item}) => $apply(
    FieldCopyWithData({
      if (boxId != null) #boxId: boxId,
      if (item != null) #item: item,
    }),
  );
  @override
  AudioQueueEntry $make(CopyWithData data) => AudioQueueEntry(
    boxId: data.get(#boxId, or: $value.boxId),
    item: data.get(#item, or: $value.item),
  );

  @override
  AudioQueueEntryCopyWith<$R2, AudioQueueEntry, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _AudioQueueEntryCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class AudioPlaybackStateMapper extends ClassMapperBase<AudioPlaybackState> {
  AudioPlaybackStateMapper._();

  static AudioPlaybackStateMapper? _instance;
  static AudioPlaybackStateMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AudioPlaybackStateMapper._());
      AudioQueueEntryMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'AudioPlaybackState';

  static List<AudioQueueEntry> _$queue(AudioPlaybackState v) => v.queue;
  static const Field<AudioPlaybackState, List<AudioQueueEntry>> _f$queue =
      Field('queue', _$queue, opt: true, def: const []);
  static int _$currentIndex(AudioPlaybackState v) => v.currentIndex;
  static const Field<AudioPlaybackState, int> _f$currentIndex = Field(
    'currentIndex',
    _$currentIndex,
    opt: true,
    def: -1,
  );
  static bool _$isLoading(AudioPlaybackState v) => v.isLoading;
  static const Field<AudioPlaybackState, bool> _f$isLoading = Field(
    'isLoading',
    _$isLoading,
    opt: true,
    def: false,
  );
  static bool _$isPlaying(AudioPlaybackState v) => v.isPlaying;
  static const Field<AudioPlaybackState, bool> _f$isPlaying = Field(
    'isPlaying',
    _$isPlaying,
    opt: true,
    def: false,
  );
  static bool _$muted(AudioPlaybackState v) => v.muted;
  static const Field<AudioPlaybackState, bool> _f$muted = Field(
    'muted',
    _$muted,
    opt: true,
    def: false,
  );
  static double _$durationSeconds(AudioPlaybackState v) => v.durationSeconds;
  static const Field<AudioPlaybackState, double> _f$durationSeconds = Field(
    'durationSeconds',
    _$durationSeconds,
    opt: true,
    def: 0.0,
  );
  static double _$playbackRate(AudioPlaybackState v) => v.playbackRate;
  static const Field<AudioPlaybackState, double> _f$playbackRate = Field(
    'playbackRate',
    _$playbackRate,
    opt: true,
    def: 1.0,
  );
  static AudioRepeatMode _$repeatMode(AudioPlaybackState v) => v.repeatMode;
  static const Field<AudioPlaybackState, AudioRepeatMode> _f$repeatMode = Field(
    'repeatMode',
    _$repeatMode,
    opt: true,
    def: AudioRepeatMode.off,
  );
  static bool _$shuffleEnabled(AudioPlaybackState v) => v.shuffleEnabled;
  static const Field<AudioPlaybackState, bool> _f$shuffleEnabled = Field(
    'shuffleEnabled',
    _$shuffleEnabled,
    opt: true,
    def: false,
  );
  static Uint8List? _$artworkBytes(AudioPlaybackState v) => v.artworkBytes;
  static const Field<AudioPlaybackState, Uint8List> _f$artworkBytes = Field(
    'artworkBytes',
    _$artworkBytes,
    opt: true,
  );
  static List<double> _$waveformBars(AudioPlaybackState v) => v.waveformBars;
  static const Field<AudioPlaybackState, List<double>> _f$waveformBars = Field(
    'waveformBars',
    _$waveformBars,
    opt: true,
    def: const [],
  );
  static List<CaptionTrackOption> _$tracks(AudioPlaybackState v) => v.tracks;
  static const Field<AudioPlaybackState, List<CaptionTrackOption>> _f$tracks =
      Field('tracks', _$tracks, opt: true, def: const []);
  static String? _$primaryTrackId(AudioPlaybackState v) => v.primaryTrackId;
  static const Field<AudioPlaybackState, String> _f$primaryTrackId = Field(
    'primaryTrackId',
    _$primaryTrackId,
    opt: true,
  );
  static String? _$secondaryTrackId(AudioPlaybackState v) => v.secondaryTrackId;
  static const Field<AudioPlaybackState, String> _f$secondaryTrackId = Field(
    'secondaryTrackId',
    _$secondaryTrackId,
    opt: true,
  );
  static List<MediaTranscriptCue> _$cues(AudioPlaybackState v) => v.cues;
  static const Field<AudioPlaybackState, List<MediaTranscriptCue>> _f$cues =
      Field('cues', _$cues, opt: true, def: const []);
  static List<MediaClipBookmark> _$clips(AudioPlaybackState v) => v.clips;
  static const Field<AudioPlaybackState, List<MediaClipBookmark>> _f$clips =
      Field('clips', _$clips, opt: true, def: const []);
  static String? _$selectedClipId(AudioPlaybackState v) => v.selectedClipId;
  static const Field<AudioPlaybackState, String> _f$selectedClipId = Field(
    'selectedClipId',
    _$selectedClipId,
    opt: true,
  );
  static double? _$pendingMarkStartSeconds(AudioPlaybackState v) =>
      v.pendingMarkStartSeconds;
  static const Field<AudioPlaybackState, double> _f$pendingMarkStartSeconds =
      Field('pendingMarkStartSeconds', _$pendingMarkStartSeconds, opt: true);
  static String? _$errorMessage(AudioPlaybackState v) => v.errorMessage;
  static const Field<AudioPlaybackState, String> _f$errorMessage = Field(
    'errorMessage',
    _$errorMessage,
    opt: true,
  );

  @override
  final MappableFields<AudioPlaybackState> fields = const {
    #queue: _f$queue,
    #currentIndex: _f$currentIndex,
    #isLoading: _f$isLoading,
    #isPlaying: _f$isPlaying,
    #muted: _f$muted,
    #durationSeconds: _f$durationSeconds,
    #playbackRate: _f$playbackRate,
    #repeatMode: _f$repeatMode,
    #shuffleEnabled: _f$shuffleEnabled,
    #artworkBytes: _f$artworkBytes,
    #waveformBars: _f$waveformBars,
    #tracks: _f$tracks,
    #primaryTrackId: _f$primaryTrackId,
    #secondaryTrackId: _f$secondaryTrackId,
    #cues: _f$cues,
    #clips: _f$clips,
    #selectedClipId: _f$selectedClipId,
    #pendingMarkStartSeconds: _f$pendingMarkStartSeconds,
    #errorMessage: _f$errorMessage,
  };

  static AudioPlaybackState _instantiate(DecodingData data) {
    return AudioPlaybackState(
      queue: data.dec(_f$queue),
      currentIndex: data.dec(_f$currentIndex),
      isLoading: data.dec(_f$isLoading),
      isPlaying: data.dec(_f$isPlaying),
      muted: data.dec(_f$muted),
      durationSeconds: data.dec(_f$durationSeconds),
      playbackRate: data.dec(_f$playbackRate),
      repeatMode: data.dec(_f$repeatMode),
      shuffleEnabled: data.dec(_f$shuffleEnabled),
      artworkBytes: data.dec(_f$artworkBytes),
      waveformBars: data.dec(_f$waveformBars),
      tracks: data.dec(_f$tracks),
      primaryTrackId: data.dec(_f$primaryTrackId),
      secondaryTrackId: data.dec(_f$secondaryTrackId),
      cues: data.dec(_f$cues),
      clips: data.dec(_f$clips),
      selectedClipId: data.dec(_f$selectedClipId),
      pendingMarkStartSeconds: data.dec(_f$pendingMarkStartSeconds),
      errorMessage: data.dec(_f$errorMessage),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin AudioPlaybackStateMappable {
  AudioPlaybackStateCopyWith<
    AudioPlaybackState,
    AudioPlaybackState,
    AudioPlaybackState
  >
  get copyWith =>
      _AudioPlaybackStateCopyWithImpl<AudioPlaybackState, AudioPlaybackState>(
        this as AudioPlaybackState,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return AudioPlaybackStateMapper.ensureInitialized().stringifyValue(
      this as AudioPlaybackState,
    );
  }

  @override
  bool operator ==(Object other) {
    return AudioPlaybackStateMapper.ensureInitialized().equalsValue(
      this as AudioPlaybackState,
      other,
    );
  }

  @override
  int get hashCode {
    return AudioPlaybackStateMapper.ensureInitialized().hashValue(
      this as AudioPlaybackState,
    );
  }
}

extension AudioPlaybackStateValueCopy<$R, $Out>
    on ObjectCopyWith<$R, AudioPlaybackState, $Out> {
  AudioPlaybackStateCopyWith<$R, AudioPlaybackState, $Out>
  get $asAudioPlaybackState => $base.as(
    (v, t, t2) => _AudioPlaybackStateCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class AudioPlaybackStateCopyWith<
  $R,
  $In extends AudioPlaybackState,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<
    $R,
    AudioQueueEntry,
    AudioQueueEntryCopyWith<$R, AudioQueueEntry, AudioQueueEntry>
  >
  get queue;
  ListCopyWith<$R, double, ObjectCopyWith<$R, double, double>> get waveformBars;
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
  get cues;
  ListCopyWith<
    $R,
    MediaClipBookmark,
    ObjectCopyWith<$R, MediaClipBookmark, MediaClipBookmark>
  >
  get clips;
  $R call({
    List<AudioQueueEntry>? queue,
    int? currentIndex,
    bool? isLoading,
    bool? isPlaying,
    bool? muted,
    double? durationSeconds,
    double? playbackRate,
    AudioRepeatMode? repeatMode,
    bool? shuffleEnabled,
    Uint8List? artworkBytes,
    List<double>? waveformBars,
    List<CaptionTrackOption>? tracks,
    String? primaryTrackId,
    String? secondaryTrackId,
    List<MediaTranscriptCue>? cues,
    List<MediaClipBookmark>? clips,
    String? selectedClipId,
    double? pendingMarkStartSeconds,
    String? errorMessage,
  });
  AudioPlaybackStateCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _AudioPlaybackStateCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, AudioPlaybackState, $Out>
    implements AudioPlaybackStateCopyWith<$R, AudioPlaybackState, $Out> {
  _AudioPlaybackStateCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<AudioPlaybackState> $mapper =
      AudioPlaybackStateMapper.ensureInitialized();
  @override
  ListCopyWith<
    $R,
    AudioQueueEntry,
    AudioQueueEntryCopyWith<$R, AudioQueueEntry, AudioQueueEntry>
  >
  get queue => ListCopyWith(
    $value.queue,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(queue: v),
  );
  @override
  ListCopyWith<$R, double, ObjectCopyWith<$R, double, double>>
  get waveformBars => ListCopyWith(
    $value.waveformBars,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(waveformBars: v),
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
  get cues => ListCopyWith(
    $value.cues,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(cues: v),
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
    List<AudioQueueEntry>? queue,
    int? currentIndex,
    bool? isLoading,
    bool? isPlaying,
    bool? muted,
    double? durationSeconds,
    double? playbackRate,
    AudioRepeatMode? repeatMode,
    bool? shuffleEnabled,
    Object? artworkBytes = $none,
    List<double>? waveformBars,
    List<CaptionTrackOption>? tracks,
    Object? primaryTrackId = $none,
    Object? secondaryTrackId = $none,
    List<MediaTranscriptCue>? cues,
    List<MediaClipBookmark>? clips,
    Object? selectedClipId = $none,
    Object? pendingMarkStartSeconds = $none,
    Object? errorMessage = $none,
  }) => $apply(
    FieldCopyWithData({
      if (queue != null) #queue: queue,
      if (currentIndex != null) #currentIndex: currentIndex,
      if (isLoading != null) #isLoading: isLoading,
      if (isPlaying != null) #isPlaying: isPlaying,
      if (muted != null) #muted: muted,
      if (durationSeconds != null) #durationSeconds: durationSeconds,
      if (playbackRate != null) #playbackRate: playbackRate,
      if (repeatMode != null) #repeatMode: repeatMode,
      if (shuffleEnabled != null) #shuffleEnabled: shuffleEnabled,
      if (artworkBytes != $none) #artworkBytes: artworkBytes,
      if (waveformBars != null) #waveformBars: waveformBars,
      if (tracks != null) #tracks: tracks,
      if (primaryTrackId != $none) #primaryTrackId: primaryTrackId,
      if (secondaryTrackId != $none) #secondaryTrackId: secondaryTrackId,
      if (cues != null) #cues: cues,
      if (clips != null) #clips: clips,
      if (selectedClipId != $none) #selectedClipId: selectedClipId,
      if (pendingMarkStartSeconds != $none)
        #pendingMarkStartSeconds: pendingMarkStartSeconds,
      if (errorMessage != $none) #errorMessage: errorMessage,
    }),
  );
  @override
  AudioPlaybackState $make(CopyWithData data) => AudioPlaybackState(
    queue: data.get(#queue, or: $value.queue),
    currentIndex: data.get(#currentIndex, or: $value.currentIndex),
    isLoading: data.get(#isLoading, or: $value.isLoading),
    isPlaying: data.get(#isPlaying, or: $value.isPlaying),
    muted: data.get(#muted, or: $value.muted),
    durationSeconds: data.get(#durationSeconds, or: $value.durationSeconds),
    playbackRate: data.get(#playbackRate, or: $value.playbackRate),
    repeatMode: data.get(#repeatMode, or: $value.repeatMode),
    shuffleEnabled: data.get(#shuffleEnabled, or: $value.shuffleEnabled),
    artworkBytes: data.get(#artworkBytes, or: $value.artworkBytes),
    waveformBars: data.get(#waveformBars, or: $value.waveformBars),
    tracks: data.get(#tracks, or: $value.tracks),
    primaryTrackId: data.get(#primaryTrackId, or: $value.primaryTrackId),
    secondaryTrackId: data.get(#secondaryTrackId, or: $value.secondaryTrackId),
    cues: data.get(#cues, or: $value.cues),
    clips: data.get(#clips, or: $value.clips),
    selectedClipId: data.get(#selectedClipId, or: $value.selectedClipId),
    pendingMarkStartSeconds: data.get(
      #pendingMarkStartSeconds,
      or: $value.pendingMarkStartSeconds,
    ),
    errorMessage: data.get(#errorMessage, or: $value.errorMessage),
  );

  @override
  AudioPlaybackStateCopyWith<$R2, AudioPlaybackState, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _AudioPlaybackStateCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

