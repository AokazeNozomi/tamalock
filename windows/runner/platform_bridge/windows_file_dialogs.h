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
#include <optional>
#include <set>
#include <string>
#include <vector>

#include "windows_bundle_transfer.h"

namespace tamalock {

// Win32 COM Common Item Dialog wrappers for Tamalock folder picking, file
// import, .tamalock bundle import/export, and decrypted file save/share.
// Non-dialog I/O, validation, and path hygiene delegate to
// WindowsBundleTransfer and WindowsPathGuard.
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

  // Forwarding wrapper for WindowsBundleTransfer::ExportBundleToDestination.
  static bool ExportBundleToDestination(
      const std::wstring& source_path,
      const std::wstring& dest_root,
      const std::wstring& suggested_name,
      const std::vector<std::wstring>& authorized_roots,
      const std::atomic<bool>* alive = nullptr);

  // UI-thread STA dialog phase for saving in-memory decrypted files.
  static std::optional<ShareDestination> PickShareDestinationForMemoryFiles(
      HWND owner_hwnd,
      const std::vector<MemoryFileToSave>& files);

  // Forwarding wrapper for
  // WindowsBundleTransfer::WriteDecryptedFilesToDestination.
  static bool WriteDecryptedFilesToDestination(
      const ShareDestination& destination,
      const std::vector<MemoryFileToSave>& files,
      const std::atomic<bool>* alive = nullptr);

  // UI-thread STA dialog phase for saving pre-decrypted staged files on disk.
  // Validates |cleanup_dir_path| as a non-reparse %TEMP%\tamalock_share_*
  // directory and every entry in |paths| as a non-reparse regular file inside
  // it before presenting the dialog.
  static std::optional<ShareDestination> PickShareDestinationForPaths(
      HWND owner_hwnd,
      const std::vector<std::wstring>& paths,
      const std::wstring& cleanup_dir_path);

  // Forwarding wrapper for WindowsBundleTransfer::CopyStagedFilesToDestination.
  static bool CopyStagedFilesToDestination(
      const ShareDestination& destination,
      const std::vector<std::wstring>& paths,
      const std::wstring& cleanup_dir_path,
      const std::atomic<bool>* alive = nullptr);

  // Forwarding wrappers for WindowsPathGuard helpers.
  static void CleanupShareTempDir(const std::wstring& cleanup_dir_path);
  static bool DeleteDirectoryRecursive(const std::wstring& dir_path);
  static void SweepStaleShareTempDirs(bool include_drag_dirs = true);
  static std::wstring SanitizeExportFileName(const std::wstring& raw_name);
  static std::wstring DeduplicateExportFileName(
      const std::wstring& sanitized,
      std::set<std::wstring>* used_lower);
  static std::wstring CreatePrivateDragStagingDir();
  static std::wstring CreatePrivateImportStagingDir();
  static void CleanupDragTempDir(const std::wstring& dir_path);
};

}  // namespace tamalock

#endif  // RUNNER_PLATFORM_BRIDGE_WINDOWS_FILE_DIALOGS_H_
