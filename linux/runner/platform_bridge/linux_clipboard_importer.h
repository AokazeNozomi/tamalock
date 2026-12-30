#ifndef TAMALOCK_LINUX_CLIPBOARD_IMPORTER_H_
#define TAMALOCK_LINUX_CLIPBOARD_IMPORTER_H_

#include <atomic>
#include <memory>

#include "platform_bridge/platform_apis.g.h"

namespace tamalock {

// Asynchronous GTK3 clipboard reader for MediaImportApi.readClipboardForImport.
// Uses gtk_clipboard_request_uris / gtk_clipboard_request_image (no nested
// GMainLoop) and stages pasted images into opaque `<uuid>.png` files inside an
// owner-only `tamalock_stage_*` directory.
class LinuxClipboardImporter {
 public:
  LinuxClipboardImporter() = delete;

  static void ReadForImport(
      std::shared_ptr<std::atomic<bool>> alive,
      TamalockPigeonMediaImportApiResponseHandle* response_handle);
};

}  // namespace tamalock

#endif  // TAMALOCK_LINUX_CLIPBOARD_IMPORTER_H_
