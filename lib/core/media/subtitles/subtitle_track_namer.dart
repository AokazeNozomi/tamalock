/// Derives a human-readable track label from a sidecar subtitle filename
/// (e.g. `ep01.en.ass` -> `English`, `ep01.signs.ass` -> `Signs & Songs`).
String inferSubtitleTrackLabel(String subtitleName, {String? videoName}) {
  final subStem = _stemOf(subtitleName);
  final videoStem = videoName == null ? '' : _stemOf(videoName);
  var suffix = subStem;
  if (videoStem.isNotEmpty &&
      subStem.toLowerCase().startsWith('${videoStem.toLowerCase()}.')) {
    suffix = subStem.substring(videoStem.length + 1);
  } else if (videoStem.isNotEmpty &&
      subStem.toLowerCase() == videoStem.toLowerCase()) {
    return 'Sidecar';
  } else {
    final dot = subStem.lastIndexOf('.');
    if (dot > 0 && dot < subStem.length - 1) {
      final mapped = _languageName(subStem.substring(dot + 1));
      if (mapped != null) return mapped;
    }
  }

  final clean = suffix.trim();
  if (clean.isEmpty) return 'Sidecar';
  return _languageName(clean) ?? clean;
}

String _stemOf(String filename) {
  final dot = filename.lastIndexOf('.');
  return dot > 0 ? filename.substring(0, dot) : filename;
}

String? _languageName(String token) => switch (token.toLowerCase()) {
  'en' || 'eng' || 'english' => 'English',
  'en-cc' || 'en_cc' || 'sdh' => 'English (CC)',
  'signs' || 'songs' || 'signs_songs' => 'Signs & Songs',
  'ja' || 'jp' || 'jpn' || 'japanese' => 'Japanese',
  'es' || 'spa' || 'spanish' => 'Spanish',
  'fr' || 'fre' || 'fra' => 'French',
  'de' || 'ger' || 'deu' => 'German',
  'ko' || 'kor' || 'korean' => 'Korean',
  'zh' || 'chi' || 'zho' || 'chinese' => 'Chinese',
  _ => null,
};
