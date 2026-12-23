#ifndef TAMALOCK_LINUX_MEDIA_METADATA_H_
#define TAMALOCK_LINUX_MEDIA_METADATA_H_

#include <flutter_linux/flutter_linux.h>

#include <cstdint>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace tamalock {

struct StagedFileInfo {
  std::string path;
  std::string name;
  std::string kind;
  std::string mime_type;
  std::optional<int> width;
  std::optional<int> height;
  std::optional<double> duration_seconds;
  std::vector<uint8_t> thumbnail_bytes;
  bool delete_after_import = false;
};

// Classifies a file extension into Tamalock wire kind ("photo", "video",
// "audio", "comic", "file") and MIME type.
std::pair<std::string, std::string> InferKindAndMime(const std::string& path);

// Extracts EXIF-oriented dimensions and a bounded JPEG thumbnail via GdkPixbuf
// for supported photo formats. Safe to call from a background worker thread.
StagedFileInfo ExtractStagedFileInfo(const std::string& path,
                                     int max_thumbnail_dim = 480);

// Recursively expands paths (skipping symlinks and hidden dotfiles, treating
// .tamalock directories as opaque bundles rather than expanding them) and
// extracts metadata for each regular file. Safe to call from a worker thread.
std::vector<StagedFileInfo> StagePathsForImport(
    const std::vector<std::string>& input_paths);

// Converts a vector of StagedFileInfo structs into a newly allocated FlValue
// list of maps matching StagedImportFile.fromMap in Dart.
// Caller owns the returned FlValue* (use g_autoptr(FlValue)).
FlValue* StagedFilesToFlValue(const std::vector<StagedFileInfo>& files);

// Sanitizes a filename for export/save dialogs by stripping path separators,
// control characters, and traversal segments.
std::string SanitizeExportFilename(const std::string& raw_name,
                                   const std::string& fallback = "item");

}  // namespace tamalock

#endif  // TAMALOCK_LINUX_MEDIA_METADATA_H_
