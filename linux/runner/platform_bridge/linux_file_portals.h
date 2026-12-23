#ifndef TAMALOCK_LINUX_FILE_PORTALS_H_
#define TAMALOCK_LINUX_FILE_PORTALS_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

#include <cstdint>
#include <functional>
#include <map>
#include <memory>
#include <string>
#include <vector>

namespace tamalock {

struct DecryptedFilePayload {
  std::string name;
  std::vector<uint8_t> bytes;
};

struct PortalRuntimeState;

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
  void PickSyncedFolder(GtkWindow* parent, FlMethodCall* method_call);

  // Opens a native / XDG Desktop Portal file picker and returns StagedImportFile
  // maps with GdkPixbuf EXIF-oriented dimensions and bounded 480px thumbnails.
  void PickFiles(GtkWindow* parent,
                 bool allow_multiple,
                 FlMethodCall* method_call);

  // Opens a native / XDG Desktop Portal folder picker to select an existing
  // .tamalock bundle directory.
  void PickBundle(GtkWindow* parent, FlMethodCall* method_call);

  // Opens a folder picker and atomically copies a .tamalock bundle (rejecting
  // symlinks and self-overwrite/self-nesting) to <dest>/<suggestedName>.tamalock.
  void ExportBundle(GtkWindow* parent,
                    std::string source_path,
                    std::string suggested_name,
                    FlMethodCall* method_call);

  // Presents a SAVE (single file) or SELECT_FOLDER (multiple files) portal
  // dialog to export decrypted bytes, zeroizing in-memory buffers on completion
  // or shutdown.
  void ShareDecryptedFiles(GtkWindow* parent,
                           std::vector<DecryptedFilePayload> files,
                           FlMethodCall* method_call);

  // Presents a SAVE / SELECT_FOLDER portal dialog for pre-decrypted staged
  // files and guarantees recursive deletion of cleanup_dir_path in all outcomes
  // (including app shutdown while the dialog is open).
  void ShareStagedFiles(GtkWindow* parent,
                        std::vector<std::string> paths,
                        std::string cleanup_dir_path,
                        FlMethodCall* method_call);

  // Best-effort cleanup of current-user-owned tamalock_* ephemeral staging
  // entries in tmpdir. Safe to run on a background worker thread.
  static void PurgeTempStaging();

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
