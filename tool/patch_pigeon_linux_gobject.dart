import 'dart:io';

/// Deterministic post-Pigeon patcher for `linux/runner/platform_bridge/platform_apis.g.cc`.
///
/// Pigeon v32's GObject codegen allocates `uint8_t*` buffers with `malloc` in
/// `*_new` without freeing them in `*_dispose`, and
/// `tamalock_pigeon_host_decrypted_file_new` lacks a null/zero-length guard.
/// Run this script immediately after `dart run pigeon --input pigeons/platform_apis.dart`.
void main() {
  final file = File('linux/runner/platform_bridge/platform_apis.g.cc');
  if (!file.existsSync()) {
    stderr.writeln('Missing ${file.path}');
    exit(1);
  }
  var content = file.readAsStringSync();

  const replacements = <(String, String, String)>[
    (
      'HostStagedImportFile dispose frees thumbnail_bytes',
      '''
static void tamalock_pigeon_host_staged_import_file_dispose(GObject* object) {
  TamalockPigeonHostStagedImportFile* self = TAMALOCK_PIGEON_HOST_STAGED_IMPORT_FILE(object);
  g_clear_pointer(&self->path, g_free);
  g_clear_pointer(&self->name, g_free);
  g_clear_pointer(&self->kind, g_free);
  g_clear_pointer(&self->mime_type, g_free);
  g_clear_pointer(&self->asset_id, g_free);
  g_clear_pointer(&self->width, g_free);
  g_clear_pointer(&self->height, g_free);
  g_clear_pointer(&self->duration_seconds, g_free);
  G_OBJECT_CLASS(tamalock_pigeon_host_staged_import_file_parent_class)->dispose(object);
}''',
      '''
static void tamalock_pigeon_host_staged_import_file_dispose(GObject* object) {
  TamalockPigeonHostStagedImportFile* self = TAMALOCK_PIGEON_HOST_STAGED_IMPORT_FILE(object);
  g_clear_pointer(&self->path, g_free);
  g_clear_pointer(&self->name, g_free);
  g_clear_pointer(&self->kind, g_free);
  g_clear_pointer(&self->mime_type, g_free);
  g_clear_pointer(&self->asset_id, g_free);
  g_clear_pointer(&self->width, g_free);
  g_clear_pointer(&self->height, g_free);
  g_clear_pointer(&self->duration_seconds, g_free);
  g_clear_pointer(&self->thumbnail_bytes, free);
  self->thumbnail_bytes_length = 0;
  G_OBJECT_CLASS(tamalock_pigeon_host_staged_import_file_parent_class)->dispose(object);
}''',
    ),
    (
      'HostStagedImportFile new guards zero-length thumbnail_bytes',
      '''
  if (thumbnail_bytes != nullptr) {
    self->thumbnail_bytes = static_cast<uint8_t*>(memcpy(malloc(thumbnail_bytes_length), thumbnail_bytes, thumbnail_bytes_length));
    self->thumbnail_bytes_length = thumbnail_bytes_length;
  }''',
      '''
  if (thumbnail_bytes != nullptr && thumbnail_bytes_length > 0) {
    self->thumbnail_bytes = static_cast<uint8_t*>(memcpy(malloc(thumbnail_bytes_length), thumbnail_bytes, thumbnail_bytes_length));
    self->thumbnail_bytes_length = thumbnail_bytes_length;
  }''',
    ),
    (
      'HostDecryptedFile dispose zeroizes and frees bytes',
      '''
static void tamalock_pigeon_host_decrypted_file_dispose(GObject* object) {
  TamalockPigeonHostDecryptedFile* self = TAMALOCK_PIGEON_HOST_DECRYPTED_FILE(object);
  g_clear_pointer(&self->name, g_free);
  G_OBJECT_CLASS(tamalock_pigeon_host_decrypted_file_parent_class)->dispose(object);
}''',
      '''
static void tamalock_pigeon_host_decrypted_file_dispose(GObject* object) {
  TamalockPigeonHostDecryptedFile* self = TAMALOCK_PIGEON_HOST_DECRYPTED_FILE(object);
  g_clear_pointer(&self->name, g_free);
  if (self->bytes != nullptr && self->bytes_length > 0) {
    volatile uint8_t* p = self->bytes;
    for (size_t i = 0; i < self->bytes_length; ++i) {
      p[i] = 0;
    }
  }
  g_clear_pointer(&self->bytes, free);
  self->bytes_length = 0;
  G_OBJECT_CLASS(tamalock_pigeon_host_decrypted_file_parent_class)->dispose(object);
}''',
    ),
    (
      'HostDecryptedFile new guards nullptr and zero-length bytes',
      '''
  self->bytes = static_cast<uint8_t*>(memcpy(malloc(bytes_length), bytes, bytes_length));
  self->bytes_length = bytes_length;''',
      '''
  if (bytes != nullptr && bytes_length > 0) {
    self->bytes = static_cast<uint8_t*>(memcpy(malloc(bytes_length), bytes, bytes_length));
    self->bytes_length = bytes_length;
  }
  else {
    self->bytes = nullptr;
    self->bytes_length = 0;
  }''',
    ),
    (
      'HostDecryptedFile to_list avoids passing nullptr to fl_value_new_uint8_list',
      '''
static FlValue* tamalock_pigeon_host_decrypted_file_to_list(TamalockPigeonHostDecryptedFile* self) {
  FlValue* values = fl_value_new_list();
  fl_value_append_take(values, fl_value_new_string(self->name));
  fl_value_append_take(values, fl_value_new_uint8_list(self->bytes, self->bytes_length));
  return values;
}''',
      '''
static FlValue* tamalock_pigeon_host_decrypted_file_to_list(TamalockPigeonHostDecryptedFile* self) {
  FlValue* values = fl_value_new_list();
  fl_value_append_take(values, fl_value_new_string(self->name));
  static const uint8_t kEmpty = 0;
  fl_value_append_take(values, fl_value_new_uint8_list(self->bytes != nullptr ? self->bytes : &kEmpty, self->bytes_length));
  return values;
}''',
    ),
    (
      'HostNowPlayingMetadata dispose frees artwork_bytes',
      '''
static void tamalock_pigeon_host_now_playing_metadata_dispose(GObject* object) {
  TamalockPigeonHostNowPlayingMetadata* self = TAMALOCK_PIGEON_HOST_NOW_PLAYING_METADATA(object);
  g_clear_pointer(&self->title, g_free);
  g_clear_pointer(&self->artist, g_free);
  G_OBJECT_CLASS(tamalock_pigeon_host_now_playing_metadata_parent_class)->dispose(object);
}''',
      '''
static void tamalock_pigeon_host_now_playing_metadata_dispose(GObject* object) {
  TamalockPigeonHostNowPlayingMetadata* self = TAMALOCK_PIGEON_HOST_NOW_PLAYING_METADATA(object);
  g_clear_pointer(&self->title, g_free);
  g_clear_pointer(&self->artist, g_free);
  g_clear_pointer(&self->artwork_bytes, free);
  self->artwork_bytes_length = 0;
  G_OBJECT_CLASS(tamalock_pigeon_host_now_playing_metadata_parent_class)->dispose(object);
}''',
    ),
    (
      'HostNowPlayingMetadata new guards zero-length artwork_bytes',
      '''
  if (artwork_bytes != nullptr) {
    self->artwork_bytes = static_cast<uint8_t*>(memcpy(malloc(artwork_bytes_length), artwork_bytes, artwork_bytes_length));
    self->artwork_bytes_length = artwork_bytes_length;
  }''',
      '''
  if (artwork_bytes != nullptr && artwork_bytes_length > 0) {
    self->artwork_bytes = static_cast<uint8_t*>(memcpy(malloc(artwork_bytes_length), artwork_bytes, artwork_bytes_length));
    self->artwork_bytes_length = artwork_bytes_length;
  }''',
    ),
  ];

  for (final (label, target, replacement) in replacements) {
    if (content.contains(replacement)) {
      stdout.writeln('Already patched: $label');
      continue;
    }
    final count = target.allMatches(content).length;
    if (count != 1) {
      stderr.writeln(
        'Patch anchor mismatch for "$label": expected 1 occurrence, found $count',
      );
      exit(1);
    }
    content = content.replaceFirst(target, replacement);
    stdout.writeln('Patched: $label');
  }

  file.writeAsStringSync(content);
}
