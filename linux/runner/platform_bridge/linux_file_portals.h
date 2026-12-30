#ifndef TAMALOCK_LINUX_FILE_PORTALS_H_
#define TAMALOCK_LINUX_FILE_PORTALS_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

#include <cstdint>
#include <functional>
#include <map>
#include <memory>
#include <set>
#include <string>
#include <vector>

#include "platform_bridge/linux_media_metadata.h"
#include "platform_bridge/platform_apis.g.h"

namespace tamalock {

struct DecryptedFilePayload {
  std::string name;
  std::vector<uint8_t> bytes;
};

struct PortalRuntimeState;

// Converts a vector of StagedFileInfo structs into a newly allocated FlValue
// list of TamalockPigeonHostStagedImportFile custom objects for Pigeon
// MediaImportApi responses. Caller owns the returned FlValue* (use
// g_autoptr(FlValue)).
FlValue* StagedFilesToPigeonFlValue(const std::vector<StagedFileInfo>& files);

// Owns and tracks active GTK3 native / XDG Desktop Portal file dialogs,
// pending share cleanup directories, and in-memory decrypted export payloads
// so teardown cleanly destroys open dialogs, zeroizes sensitive buffers,
// removes ephemeral share directories, and suppresses stale method responses.
class LinuxFilePortals {
 public:
  LinuxFilePortals();
  ~LinuxFilePortals();

  LinuxFilePortals(const LinuxFilePortals&) = delete;
  LinuxFilePortals& operator=(const LinuxFilePortals&) = delete;

  // Destroys any open dialogs, zeroizes pending decrypted buffers, synchronously
  // deletes any tracked `tamalock_share_*` directories, and suppresses future
  // main-loop method call responses. Safe to call multiple times.
  void Shutdown();

  // Opens a native / XDG Desktop Portal folder picker for Synced Folder config.
  void PickSyncedFolder(
      GtkWindow* parent,
      TamalockPigeonMediaImportApiResponseHandle* response_handle);

  // Opens a native / XDG Desktop Portal file picker and returns
  // HostStagedImportFile DTOs with GdkPixbuf EXIF-oriented dimensions and
  // bounded 480px thumbnails.
  void PickFiles(GtkWindow* parent,
                 bool allow_multiple,
                 TamalockPigeonMediaImportApiResponseHandle* response_handle);

  // Opens a native / XDG Desktop Portal folder picker to select an existing
  // .tamalock bundle directory.
  void PickBundle(GtkWindow* parent,
                  TamalockPigeonMediaImportApiResponseHandle* response_handle);

  // Opens a folder picker and atomically copies the allowlisted contents of a
  // validated .tamalock bundle (direct *.tamalock child of |authorized_roots|,
  // rejecting symlinks and self-overwrite/self-nesting) to
  // <dest>/<suggestedName>.tamalock.
  void ExportBundle(
      GtkWindow* parent,
      std::string source_path,
      std::string suggested_name,
      std::vector<std::string> authorized_roots,
      TamalockPigeonMediaImportApiResponseHandle* response_handle);

  // Presents a SAVE (single file) or SELECT_FOLDER (multiple files) portal
  // dialog to export decrypted bytes, zeroizing in-memory buffers on completion
  // or shutdown.
  void ShareDecryptedFiles(
      GtkWindow* parent,
      std::vector<DecryptedFilePayload> files,
      TamalockPigeonMediaImportApiResponseHandle* response_handle);

  // Presents a SAVE / SELECT_FOLDER portal dialog for pre-decrypted staged
  // files and guarantees recursive deletion of cleanup_dir_path in all outcomes
  // (including app shutdown while the dialog is open).
  void ShareStagedFiles(
      GtkWindow* parent,
      std::vector<std::string> paths,
      std::string cleanup_dir_path,
      TamalockPigeonMediaImportApiResponseHandle* response_handle);

  // Best-effort cleanup of current-user-owned tamalock_* ephemeral staging
  // entries in tmpdir. Safe to run on a background worker thread.
  static void PurgeTempStaging(bool include_drag_dirs = true);

  // Creates an owner-only (0700) staging directory at
  // `<tmp_dir>/tamalock_drag_<32-hex>`, verifying !S_ISLNK and st_uid == euid.
  static std::string CreatePrivateDragStagingDir();

  // Creates an owner-only (0700) staging directory at
  // `<tmp_dir>/tamalock_stage_<32-hex>`, verifying !S_ISLNK and st_uid == euid.
  static std::string CreatePrivateImportStagingDir();

  // Recursively deletes |dir_path| without following symlinks, verifying it is
  // an owner-owned non-symlink `tamalock_drag_*` leaf inside `g_get_tmp_dir()`.
  static void CleanupDragTempDir(const std::string& dir_path);

  // UTF-8-safe export filename sanitizer (<= 180 UTF-8 bytes) and
  // budget-aware case-insensitive deduplicator.
  static std::string SanitizeExportName(const std::string& raw,
                                        const std::string& fallback);
  static std::string DeduplicateExportName(const std::string& base,
                                           std::set<std::string>* used_lower);

  // Internal helpers for dialog response callbacks.
  bool UntrackDialog(GtkNativeDialog* native);

 private:
  struct ActiveDialog {
    GtkFileChooserNative* dialog = nullptr;
    gulong response_handler_id = 0;
    std::function<void()> abort_and_destroy;
  };

  void TrackDialog(GtkFileChooserNative* dialog,
                   gulong response_handler_id,
                   std::function<void()> abort_and_destroy);

  std::shared_ptr<PortalRuntimeState> state_;
  std::map<GtkNativeDialog*, ActiveDialog> active_dialogs_;
};

}  // namespace tamalock

#endif  // TAMALOCK_LINUX_FILE_PORTALS_H_
