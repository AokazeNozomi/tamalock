#include "platform_bridge/linux_media_metadata.h"

#include <dirent.h>
#include <gdk-pixbuf/gdk-pixbuf.h>
#include <gio/gio.h>
#include <sys/stat.h>

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstring>
#include <unordered_set>

namespace tamalock {

namespace {

constexpr int64_t kMaxFullDecodePixels = 40000000;  // 40 MP OOM guard
constexpr int64_t kMaxImageFileBytes = 256LL * 1024LL * 1024LL;
constexpr size_t kMaxCollectedFiles = 512;

std::string ToLowerAscii(std::string value) {
  std::transform(value.begin(), value.end(), value.begin(), [](unsigned char c) {
    return static_cast<char>(std::tolower(c));
  });
  return value;
}

std::string BasenameOf(const std::string& path) {
  if (path.empty()) return "";
  std::string trimmed = path;
  while (trimmed.size() > 1 && trimmed.back() == '/') {
    trimmed.pop_back();
  }
  const size_t pos = trimmed.find_last_of('/');
  if (pos == std::string::npos) return trimmed;
  return trimmed.substr(pos + 1);
}

std::string ExtensionOf(const std::string& path) {
  const std::string base = BasenameOf(path);
  const size_t dot = base.find_last_of('.');
  if (dot == std::string::npos || dot == 0 || dot + 1 >= base.size()) {
    return "";
  }
  return ToLowerAscii(base.substr(dot + 1));
}

bool EndsWithTamalockBundleExt(const std::string& path) {
  return ExtensionOf(path) == "tamalock";
}

std::string FallbackMimeForExt(const std::string& ext) {
  if (ext == "cbz") return "application/vnd.comicbook+zip";
  if (ext == "cbr") return "application/vnd.comicbook-rar";
  if (ext == "cb7") return "application/x-cb7";
  if (ext == "pdf") return "application/pdf";

  if (ext == "jpg" || ext == "jpeg") return "image/jpeg";
  if (ext == "png") return "image/png";
  if (ext == "webp") return "image/webp";
  if (ext == "gif") return "image/gif";
  if (ext == "heic") return "image/heic";
  if (ext == "heif") return "image/heif";
  if (ext == "avif") return "image/avif";
  if (ext == "bmp") return "image/bmp";
  if (ext == "tif" || ext == "tiff") return "image/tiff";

  if (ext == "mp4" || ext == "m4v") return "video/mp4";
  if (ext == "mov") return "video/quicktime";
  if (ext == "mkv") return "video/x-matroska";
  if (ext == "webm") return "video/webm";
  if (ext == "avi") return "video/x-msvideo";
  if (ext == "ts" || ext == "mts" || ext == "m2ts") return "video/mp2t";
  if (ext == "ogv") return "video/ogg";
  if (ext == "mpg" || ext == "mpeg") return "video/mpeg";

  if (ext == "mp3") return "audio/mpeg";
  if (ext == "m4a" || ext == "aac" || ext == "alac") return "audio/mp4";
  if (ext == "flac") return "audio/flac";
  if (ext == "wav") return "audio/wav";
  if (ext == "ogg") return "audio/ogg";
  if (ext == "opus") return "audio/opus";
  if (ext == "aif" || ext == "aiff") return "audio/aiff";

  if (ext == "ass" || ext == "ssa") return "text/x-ssa";
  if (ext == "srt") return "application/x-subrip";
  if (ext == "vtt") return "text/vtt";
  if (ext == "lrc" || ext == "txt") return "text/plain";

  return "";
}

void CollectRegularFilesRecursive(const std::string& dir_path,
                                  int depth,
                                  std::vector<std::string>* out) {
  if (depth > 32 || out->size() >= kMaxCollectedFiles) return;
  DIR* dir = opendir(dir_path.c_str());
  if (!dir) return;

  std::vector<std::string> entries;
  while (struct dirent* ent = readdir(dir)) {
    const char* name = ent->d_name;
    if (std::strcmp(name, ".") == 0 || std::strcmp(name, "..") == 0) {
      continue;
    }
    if (name[0] == '.') {
      continue;  // Skip hidden files/directories.
    }
    entries.emplace_back(name);
  }
  closedir(dir);

  std::sort(entries.begin(), entries.end());
  for (const std::string& name : entries) {
    if (out->size() >= kMaxCollectedFiles) break;
    std::string child = dir_path;
    if (!child.empty() && child.back() != '/') child.push_back('/');
    child += name;

    struct stat st {};
    if (lstat(child.c_str(), &st) != 0) continue;
    if (S_ISLNK(st.st_mode)) continue;  // Never follow symlinks.
    if (S_ISREG(st.st_mode)) {
      out->push_back(std::move(child));
    } else if (S_ISDIR(st.st_mode) && !EndsWithTamalockBundleExt(child)) {
      CollectRegularFilesRecursive(child, depth + 1, out);
    }
  }
}

void ExtractPhotoMetadata(const std::string& path,
                          int max_thumbnail_dim,
                          StagedFileInfo* info) {
  struct stat st {};
  if (lstat(path.c_str(), &st) != 0 || !S_ISREG(st.st_mode) ||
      st.st_size <= 0 || st.st_size > kMaxImageFileBytes) {
    return;
  }

  gint raw_width = 0;
  gint raw_height = 0;
  GdkPixbufFormat* format =
      gdk_pixbuf_get_file_info(path.c_str(), &raw_width, &raw_height);
  if (format == nullptr || raw_width <= 0 || raw_height <= 0) {
    return;
  }

  const int64_t total_pixels =
      static_cast<int64_t>(raw_width) * static_cast<int64_t>(raw_height);
  g_autoptr(GError) error = nullptr;
  g_autoptr(GdkPixbuf) loaded = nullptr;

  if (total_pixels > kMaxFullDecodePixels) {
    loaded = gdk_pixbuf_new_from_file_at_scale(
        path.c_str(), max_thumbnail_dim, max_thumbnail_dim, TRUE, &error);
    if (!loaded) return;

    const gchar* orientation = gdk_pixbuf_get_option(loaded, "orientation");
    bool swaps_axes = false;
    if (orientation != nullptr) {
      if (std::strcmp(orientation, "5") == 0 ||
          std::strcmp(orientation, "6") == 0 ||
          std::strcmp(orientation, "7") == 0 ||
          std::strcmp(orientation, "8") == 0) {
        swaps_axes = true;
      }
    }
    info->width = swaps_axes ? raw_height : raw_width;
    info->height = swaps_axes ? raw_width : raw_height;

    g_autoptr(GdkPixbuf) oriented =
        gdk_pixbuf_apply_embedded_orientation(loaded);
    GdkPixbuf* thumb_src = oriented ? oriented : loaded;

    gchar* jpeg_buf = nullptr;
    gsize jpeg_size = 0;
    g_autoptr(GError) save_err = nullptr;
    if (gdk_pixbuf_save_to_buffer(thumb_src, &jpeg_buf, &jpeg_size, "jpeg",
                                  &save_err, "quality", "78",
                                  static_cast<const char*>(nullptr)) &&
        jpeg_buf != nullptr && jpeg_size > 0) {
      info->thumbnail_bytes.assign(
          reinterpret_cast<const uint8_t*>(jpeg_buf),
          reinterpret_cast<const uint8_t*>(jpeg_buf) + jpeg_size);
    }
    g_free(jpeg_buf);
    return;
  }

  loaded = gdk_pixbuf_new_from_file(path.c_str(), &error);
  if (!loaded) return;

  g_autoptr(GdkPixbuf) oriented = gdk_pixbuf_apply_embedded_orientation(loaded);
  GdkPixbuf* source = oriented ? oriented : loaded;

  const gint width = gdk_pixbuf_get_width(source);
  const gint height = gdk_pixbuf_get_height(source);
  if (width <= 0 || height <= 0) return;

  info->width = width;
  info->height = height;

  g_autoptr(GdkPixbuf) scaled = nullptr;
  GdkPixbuf* thumb_src = source;
  const gint max_side = std::max(width, height);
  if (max_side > max_thumbnail_dim && max_thumbnail_dim > 0) {
    const double scale =
        static_cast<double>(max_thumbnail_dim) / static_cast<double>(max_side);
    const gint target_w =
        std::max<gint>(1, static_cast<gint>(std::lround(width * scale)));
    const gint target_h =
        std::max<gint>(1, static_cast<gint>(std::lround(height * scale)));
    scaled = gdk_pixbuf_scale_simple(source, target_w, target_h,
                                     GDK_INTERP_BILINEAR);
    if (scaled) {
      thumb_src = scaled;
    }
  }

  gchar* jpeg_buf = nullptr;
  gsize jpeg_size = 0;
  g_autoptr(GError) save_err = nullptr;
  if (gdk_pixbuf_save_to_buffer(thumb_src, &jpeg_buf, &jpeg_size, "jpeg",
                                &save_err, "quality", "78",
                                static_cast<const char*>(nullptr)) &&
      jpeg_buf != nullptr && jpeg_size > 0) {
    info->thumbnail_bytes.assign(
        reinterpret_cast<const uint8_t*>(jpeg_buf),
        reinterpret_cast<const uint8_t*>(jpeg_buf) + jpeg_size);
  }
  g_free(jpeg_buf);
}

}  // namespace

std::pair<std::string, std::string> InferKindAndMime(const std::string& path) {
  static const std::unordered_set<std::string> kComicExts = {"cbz", "cbr",
                                                             "cb7", "pdf"};
  static const std::unordered_set<std::string> kPhotoExts = {
      "jpg", "jpeg", "png", "heic", "heif", "webp",
      "gif", "bmp",  "tif", "tiff", "avif"};
  static const std::unordered_set<std::string> kVideoExts = {
      "mp4", "mov", "m4v", "mkv",  "webm", "avi",
      "ts",  "mts", "m2ts", "mpg", "mpeg", "ogv"};
  static const std::unordered_set<std::string> kAudioExts = {
      "mp3", "m4a", "flac", "wav", "ogg", "opus",
      "aac", "alac", "aif", "aiff", "wma"};

  const std::string ext = ExtensionOf(path);
  std::string kind = "file";
  if (kComicExts.count(ext) > 0) {
    kind = "comic";
  } else if (kPhotoExts.count(ext) > 0) {
    kind = "photo";
  } else if (kVideoExts.count(ext) > 0) {
    kind = "video";
  } else if (kAudioExts.count(ext) > 0) {
    kind = "audio";
  }

  std::string mime = FallbackMimeForExt(ext);
  if (mime.empty()) {
    gboolean uncertain = FALSE;
    g_autofree gchar* content_type =
        g_content_type_guess(path.c_str(), nullptr, 0, &uncertain);
    if (content_type != nullptr) {
      g_autofree gchar* guessed_mime =
          g_content_type_get_mime_type(content_type);
      if (guessed_mime != nullptr && guessed_mime[0] != '\0') {
        mime = guessed_mime;
      }
    }
  }
  if (mime.empty()) {
    mime = "application/octet-stream";
  }

  // Refine kind from GIO MIME type if extension wasn't in our known sets.
  if (kind == "file") {
    if (mime == "application/pdf" || mime == "application/vnd.comicbook+zip" ||
        mime == "application/vnd.comicbook-rar" ||
        mime == "application/x-cb7") {
      kind = "comic";
    } else if (mime.rfind("image/", 0) == 0) {
      kind = "photo";
    } else if (mime.rfind("video/", 0) == 0) {
      kind = "video";
    } else if (mime.rfind("audio/", 0) == 0) {
      kind = "audio";
    }
  }

  return {kind, mime};
}

StagedFileInfo ExtractStagedFileInfo(const std::string& path,
                                     int max_thumbnail_dim) {
  StagedFileInfo info;
  info.path = path;
  info.name = BasenameOf(path);
  auto [kind, mime] = InferKindAndMime(path);
  info.kind = std::move(kind);
  info.mime_type = std::move(mime);
  info.delete_after_import = false;

  if (info.kind == "photo") {
    ExtractPhotoMetadata(path, max_thumbnail_dim, &info);
  }
  return info;
}

std::vector<StagedFileInfo> StagePathsForImport(
    const std::vector<std::string>& input_paths) {
  std::vector<std::string> regular_files;
  for (const std::string& raw : input_paths) {
    if (regular_files.size() >= kMaxCollectedFiles) break;
    if (raw.empty()) continue;
    struct stat st {};
    if (lstat(raw.c_str(), &st) != 0) continue;
    if (S_ISLNK(st.st_mode)) continue;  // Reject symlinks.
    if (S_ISREG(st.st_mode)) {
      regular_files.push_back(raw);
    } else if (S_ISDIR(st.st_mode) && !EndsWithTamalockBundleExt(raw)) {
      CollectRegularFilesRecursive(raw, 0, &regular_files);
    }
  }

  std::vector<StagedFileInfo> staged;
  staged.reserve(regular_files.size());
  for (const std::string& file_path : regular_files) {
    staged.push_back(ExtractStagedFileInfo(file_path, 480));
  }
  return staged;
}

FlValue* StagedFilesToFlValue(const std::vector<StagedFileInfo>& files) {
  g_autoptr(FlValue) list = fl_value_new_list();
  for (const StagedFileInfo& item : files) {
    g_autoptr(FlValue) map = fl_value_new_map();
    fl_value_set_string_take(map, "path",
                             fl_value_new_string(item.path.c_str()));
    fl_value_set_string_take(map, "name",
                             fl_value_new_string(item.name.c_str()));
    fl_value_set_string_take(map, "kind",
                             fl_value_new_string(item.kind.c_str()));
    fl_value_set_string_take(map, "mimeType",
                             fl_value_new_string(item.mime_type.c_str()));
    fl_value_set_string_take(
        map, "deleteAfterImport",
        fl_value_new_bool(item.delete_after_import ? TRUE : FALSE));

    if (item.width.has_value()) {
      fl_value_set_string_take(
          map, "width", fl_value_new_int(static_cast<int64_t>(*item.width)));
    }
    if (item.height.has_value()) {
      fl_value_set_string_take(
          map, "height", fl_value_new_int(static_cast<int64_t>(*item.height)));
    }
    if (item.duration_seconds.has_value()) {
      fl_value_set_string_take(map, "durationSeconds",
                               fl_value_new_float(*item.duration_seconds));
    }
    if (!item.thumbnail_bytes.empty()) {
      fl_value_set_string_take(
          map, "thumbnailBytes",
          fl_value_new_uint8_list(item.thumbnail_bytes.data(),
                                  item.thumbnail_bytes.size()));
    }
    fl_value_append_take(list, g_steal_pointer(&map));
  }
  return g_steal_pointer(&list);
}

std::string SanitizeExportFilename(const std::string& raw_name,
                                   const std::string& fallback) {
  std::string base = BasenameOf(raw_name);
  std::string out;
  out.reserve(base.size());
  for (unsigned char c : base) {
    if (c < 0x20 || c == 0x7f || c == '/' || c == '\\' || c == ':' ||
        c == '*' || c == '?' || c == '"' || c == '<' || c == '>' || c == '|') {
      out.push_back('_');
    } else {
      out.push_back(static_cast<char>(c));
    }
  }
  // Trim leading/trailing whitespace and dots.
  while (!out.empty() && (out.front() == ' ' || out.front() == '.')) {
    out.erase(out.begin());
  }
  while (!out.empty() && out.back() == ' ') {
    out.pop_back();
  }
  if (out.empty() || out == "." || out == "..") {
    return fallback;
  }
  if (out.size() > 200) {
    out.resize(200);
  }
  return out;
}

}  // namespace tamalock
