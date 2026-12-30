#ifndef RUNNER_PLATFORM_BRIDGE_WINDOWS_CLIPBOARD_IMPORTER_H_
#define RUNNER_PLATFORM_BRIDGE_WINDOWS_CLIPBOARD_IMPORTER_H_

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <atomic>
#include <cstdint>
#include <string>
#include <vector>

#include "windows_media_metadata.h"

namespace tamalock {

// Captured clipboard payload moved from the UI thread (OpenClipboard) to a
// worker thread for encoding, opaque staging, and metadata inspection.
struct ClipboardPayload {
  enum class Kind {
    kNone,
    kFiles,
    kPngBytes,
    kDibBytes,
  };

  Kind kind = Kind::kNone;
  std::vector<std::wstring> paths;
  std::vector<uint8_t> bytes;

  ClipboardPayload() = default;
  ~ClipboardPayload();

  ClipboardPayload(const ClipboardPayload&) = delete;
  ClipboardPayload& operator=(const ClipboardPayload&) = delete;

  ClipboardPayload(ClipboardPayload&& other) noexcept;
  ClipboardPayload& operator=(ClipboardPayload&& other) noexcept;
};

// Reads clipboard files or images (PNG / CF_DIBV5 / CF_DIB) on the UI thread
// and materializes image payloads into owner-only %TEMP%\tamalock_stage_*
// directories using opaque <uuid>.png staging paths on a worker thread.
class WindowsClipboardImporter {
 public:
  // UI-thread phase: opens the clipboard owned by |owner_hwnd| and copies out
  // file paths or raw PNG/DIB image bytes.
  static ClipboardPayload CaptureFromClipboard(HWND owner_hwnd);

  // Worker-thread phase (requires COM MTA initialized by caller): writes any
  // image bytes to an opaque <uuid>.png staging path, zeroizes temporary
  // plaintext buffers, and inspects metadata via WIC/MF.
  static std::vector<StagedFileMetadata> MaterializeAndInspect(
      ClipboardPayload payload,
      const std::atomic<bool>* alive = nullptr);
};

}  // namespace tamalock

#endif  // RUNNER_PLATFORM_BRIDGE_WINDOWS_CLIPBOARD_IMPORTER_H_
