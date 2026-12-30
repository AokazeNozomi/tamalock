#ifndef RUNNER_PLATFORM_BRIDGE_WINDOWS_BUNDLE_TRANSFER_H_
#define RUNNER_PLATFORM_BRIDGE_WINDOWS_BUNDLE_TRANSFER_H_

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

namespace tamalock {

struct MemoryFileToSave {
  std::wstring name;
  std::vector<uint8_t> bytes;
};

struct ShareDestination {
  bool is_single_file = false;
  std::wstring path;
};

// Worker-thread safe validation, atomic bundle export, and decrypted file
// transfer helpers backed by WindowsPathGuard.
class WindowsBundleTransfer {
 public:
  // Validates that |source_path| is a non-reparse direct *.tamalock child of
  // |authorized_roots| containing a regular non-reparse manifest.tml.
  static bool ValidateAuthorizedBundleSource(
      const std::wstring& source_path,
      const std::vector<std::wstring>& authorized_roots,
      std::wstring* out_canonical_source);

  // Atomically copies the allowlisted contents (manifest.tml <= 2 MiB plus
  // items, thumbs, subs, meta) of the validated .tamalock bundle at
  // |source_path| into <dest_root>\<suggested_name>.tamalock via a sibling
  // staging directory. Aborts and cleans up staging if |alive| becomes false.
  static bool ExportBundleToDestination(
      const std::wstring& source_path,
      const std::wstring& dest_root,
      const std::wstring& suggested_name,
      const std::vector<std::wstring>& authorized_roots,
      const std::atomic<bool>* alive = nullptr);

  // Writes in-memory decrypted files atomically to |destination| using sibling
  // temp files and MoveFileExW(..., MOVEFILE_REPLACE_EXISTING).
  static bool WriteDecryptedFilesToDestination(
      const ShareDestination& destination,
      const std::vector<MemoryFileToSave>& files,
      const std::atomic<bool>* alive = nullptr);

  // Copies pre-decrypted staged files atomically to |destination|. ALWAYS
  // recursively deletes |cleanup_dir_path| if it is a validated non-reparse
  // %TEMP%\tamalock_share_* staging directory.
  static bool CopyStagedFilesToDestination(
      const ShareDestination& destination,
      const std::vector<std::wstring>& paths,
      const std::wstring& cleanup_dir_path,
      const std::atomic<bool>* alive = nullptr);

  // Securely zeroizes all decrypted byte buffers in |files|.
  static void ZeroMemoryFiles(std::vector<MemoryFileToSave>* files);
};

}  // namespace tamalock

#endif  // RUNNER_PLATFORM_BRIDGE_WINDOWS_BUNDLE_TRANSFER_H_
