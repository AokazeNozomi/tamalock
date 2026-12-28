#ifndef RUNNER_PLATFORM_BRIDGE_WINDOWS_FILE_DIALOGS_H_
#define RUNNER_PLATFORM_BRIDGE_WINDOWS_FILE_DIALOGS_H_

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <atomic>
#include <cstdint>
#include <optional>
#include <set>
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

// Win32 COM Common Item Dialog wrappers for Tamalock folder picking, file
// import, .tamalock bundle import/export, and decrypted file save/share.
class WindowsFileDialogs {
 public:
  // Opens a folder picker for selecting a cross-platform Synced Folder.
  static std::optional<std::wstring> PickSyncedFolder(HWND owner_hwnd);

  // Opens a file picker (single or multi-select) for vault import.
  static std::vector<std::wstring> PickFiles(HWND owner_hwnd,
                                             bool allow_multiple);

  // Opens a folder picker for selecting an existing .tamalock bundle directory.
  static std::optional<std::wstring> PickBundle(HWND owner_hwnd);

  // UI-thread STA dialog phase: validates |source_path| is a non-reparse
  // direct *.tamalock child of |authorized_roots| and prompts for a
  // destination directory for exporting a .tamalock bundle.
  static std::optional<std::wstring> PickExportBundleDestination(
      HWND owner_hwnd,
      const std::wstring& source_path,
      const std::vector<std::wstring>& authorized_roots);

  // Worker-thread file I/O phase: atomically copies the allowlisted contents
  // of the validated .tamalock bundle at |source_path| into
  // <dest_root>\<suggested_name>.tamalock via a sibling staging directory.
  // Aborts and cleans up staging if |alive| becomes false.
  static bool ExportBundleToDestination(
      const std::wstring& source_path,
      const std::wstring& dest_root,
      const std::wstring& suggested_name,
      const std::vector<std::wstring>& authorized_roots,
      const std::atomic<bool>* alive = nullptr);

  // Prompts for a destination directory and atomically copies the validated
  // .tamalock bundle directory at |source_path| to
  // <dest>\<suggested_name>.tamalock.
  static bool ExportBundle(HWND owner_hwnd,
                           const std::wstring& source_path,
                           const std::wstring& suggested_name,
                           const std::vector<std::wstring>& authorized_roots);

  // UI-thread STA dialog phase for saving in-memory decrypted files.
  static std::optional<ShareDestination> PickShareDestinationForMemoryFiles(
      HWND owner_hwnd,
      const std::vector<MemoryFileToSave>& files);

  // Worker-thread file I/O phase for writing in-memory decrypted files to
  // |destination|. Aborts cleanly between files if |alive| becomes false.
  static bool WriteDecryptedFilesToDestination(
      const ShareDestination& destination,
      const std::vector<MemoryFileToSave>& files,
      const std::atomic<bool>* alive = nullptr);

  // Saves in-memory decrypted files using IFileSaveDialog (single file) or
  // IFileOpenDialog(FOS_PICKFOLDERS) (multiple files).
  static bool ShareDecryptedFiles(HWND owner_hwnd,
                                  const std::vector<MemoryFileToSave>& files);

  // UI-thread STA dialog phase for saving pre-decrypted staged files on disk.
  // Validates |cleanup_dir_path| as a non-reparse %TEMP%\tamalock_share_*
  // directory and every entry in |paths| as a non-reparse regular file inside
  // it before presenting the dialog.
  static std::optional<ShareDestination> PickShareDestinationForPaths(
      HWND owner_hwnd,
      const std::vector<std::wstring>& paths,
      const std::wstring& cleanup_dir_path);

  // Worker-thread file I/O phase for copying pre-decrypted staged files to
  // |destination|. ALWAYS recursively deletes |cleanup_dir_path| if it is a
  // validated non-reparse %TEMP%\tamalock_share_* staging directory.
  static bool CopyStagedFilesToDestination(
      const ShareDestination& destination,
      const std::vector<std::wstring>& paths,
      const std::wstring& cleanup_dir_path,
      const std::atomic<bool>* alive = nullptr);

  // Saves pre-decrypted staged files on disk using IFileSaveDialog (single
  // file) or IFileOpenDialog(FOS_PICKFOLDERS) (multiple files), and ALWAYS
  // recursively deletes |cleanup_dir_path| if it is a validated non-reparse
  // %TEMP%\tamalock_share_* staging directory.
  static bool ShareStagedFiles(HWND owner_hwnd,
                               const std::vector<std::wstring>& paths,
                               const std::wstring& cleanup_dir_path);

  // Validates |cleanup_dir_path| as a non-reparse %TEMP%\tamalock_share_*
  // directory and recursively deletes it.
  static void CleanupShareTempDir(const std::wstring& cleanup_dir_path);

  // Recursively deletes a directory and its contents without following reparse
  // points (rejects root reparse points).
  static bool DeleteDirectoryRecursive(const std::wstring& dir_path);

  // Removes any stale %TEMP%\tamalock_share_* directories left behind by a
  // previous crash or session lock.
  static void SweepStaleShareTempDirs(bool include_drag_dirs = true);

  // Sanitizes an untrusted export filename for Windows (illegal chars, leading/
  // trailing dots/spaces, DOS reserved names, and UTF-16 length <= 180).
  static std::wstring SanitizeExportFileName(const std::wstring& raw_name);

  // Deduplicates a sanitized export filename case-insensitively while keeping
  // total length <= 180 UTF-16 code units.
  static std::wstring DeduplicateExportFileName(
      const std::wstring& sanitized,
      std::set<std::wstring>* used_lower);

  // Creates an owner-only DACL staging directory at %TEMP%\tamalock_drag_<hex>
  // for OLE external drag-out, failing closed on DACL or reparse-point errors.
  static std::wstring CreatePrivateDragStagingDir();

  // Validates |dir_path| as a non-reparse %TEMP%\tamalock_drag_* leaf directory
  // and recursively deletes it without following reparse points.
  static void CleanupDragTempDir(const std::wstring& dir_path);
};

}  // namespace tamalock

#endif  // RUNNER_PLATFORM_BRIDGE_WINDOWS_FILE_DIALOGS_H_
