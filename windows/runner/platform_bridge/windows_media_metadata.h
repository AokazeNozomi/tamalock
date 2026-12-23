#ifndef RUNNER_PLATFORM_BRIDGE_WINDOWS_MEDIA_METADATA_H_
#define RUNNER_PLATFORM_BRIDGE_WINDOWS_MEDIA_METADATA_H_

#include <flutter/encodable_value.h>

#include <cstdint>
#include <optional>
#include <string>
#include <vector>

namespace tamalock {

// Represents a file inspected for import into a Tamalock vault, matching
// Dart's StagedImportFile.fromMap contract.
struct StagedFileMetadata {
  std::string path;
  std::string name;
  std::string kind;
  std::string mime_type;
  std::optional<int32_t> width;
  std::optional<int32_t> height;
  std::optional<double> duration_seconds;
  std::vector<uint8_t> thumbnail_bytes;
  bool delete_after_import = false;
};

// Classifies file extensions and extracts WIC photo dimensions/thumbnails and
// Media Foundation video/audio durations and video frame thumbnails.
class WindowsMediaMetadata {
 public:
  // Inspects a file on disk and returns its StagedFileMetadata.
  static StagedFileMetadata InspectFile(const std::wstring& file_path);

  // Converts StagedFileMetadata to a Flutter EncodableMap matching
  // StagedImportFile.fromMap.
  static flutter::EncodableMap ToEncodableMap(const StagedFileMetadata& meta);

  // Classifies a filename into Tamalock kind ("photo", "video", "audio",
  // "comic", "file") and MIME type.
  static void ClassifyFileName(const std::wstring& file_name,
                               std::string* out_kind,
                               std::string* out_mime_type);
};

}  // namespace tamalock

#endif  // RUNNER_PLATFORM_BRIDGE_WINDOWS_MEDIA_METADATA_H_
