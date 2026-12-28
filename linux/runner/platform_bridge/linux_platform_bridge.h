#ifndef TAMALOCK_LINUX_PLATFORM_BRIDGE_H_
#define TAMALOCK_LINUX_PLATFORM_BRIDGE_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

#include <atomic>
#include <functional>
#include <memory>
#include <optional>
#include <string>
#include <vector>

#include "platform_bridge/linux_file_portals.h"
#include "platform_bridge/linux_media_metadata.h"
#include "platform_bridge/linux_secret_store.h"

namespace tamalock {

class LinuxMprisBridge;

// Unified Linux MethodChannel host implementing:
//   - Channel 1: `com.aokazenozomi.tamalock/platform`
//   - Channel 3: `com.aokazenozomi.tamalock/share_target`
class LinuxPlatformBridge {
 public:
  LinuxPlatformBridge(FlBinaryMessenger* messenger,
                      GtkWindow* window,
                      LinuxMprisBridge* mpris_bridge);
  ~LinuxPlatformBridge();

  LinuxPlatformBridge(const LinuxPlatformBridge&) = delete;
  LinuxPlatformBridge& operator=(const LinuxPlatformBridge&) = delete;

  // Emits `osSessionLocked` on `com.aokazenozomi.tamalock/platform`.
  void EmitOsSessionLocked();

  // Emits `remoteCommand` on `com.aokazenozomi.tamalock/platform`.
  void EmitRemoteCommand(const std::string& command,
                         std::optional<double> position_seconds);

  // Enqueues file paths received via `--save-files` or desktop file-open
  // (cold start or single-instance GApplication activation) for
  // `com.aokazenozomi.tamalock/share_target`.
  void EnqueueSharedFilePaths(std::vector<std::string> paths);

  // Optional callback invoked synchronously when a box locks (non-empty
  // |box_id|) or all boxes lock (empty |box_id|).
  void SetOnSessionLock(std::function<void(const std::string& box_id)> cb);

 private:
  static void OnPlatformMethodCall(FlMethodChannel* channel,
                                   FlMethodCall* method_call,
                                   gpointer user_data);
  static void OnShareTargetMethodCall(FlMethodChannel* channel,
                                      FlMethodCall* method_call,
                                      gpointer user_data);

  void HandlePlatformMethodCall(FlMethodCall* method_call);
  void HandleShareTargetMethodCall(FlMethodCall* method_call);

  void HandleGetEnvironment(FlMethodCall* method_call);
  void HandleBiometricSeedCreate(FlMethodCall* method_call, FlValue* args);
  void HandleBiometricSeedFetch(FlMethodCall* method_call, FlValue* args);
  void HandleBiometricSeedDelete(FlMethodCall* method_call, FlValue* args);
  void HandleGetBoxLabels(FlMethodCall* method_call);
  void HandleSetBoxLabel(FlMethodCall* method_call, FlValue* args);
  void HandleDeleteBoxLabel(FlMethodCall* method_call, FlValue* args);
  void HandleSyncSessionLock(FlMethodCall* method_call,
                             const std::string& box_id);
  void HandleUpdateNowPlaying(FlMethodCall* method_call, FlValue* args);
  void DeliverStagedSharedFiles(std::vector<StagedFileInfo> staged);

  FlMethodChannel* platform_channel_ = nullptr;
  FlMethodChannel* share_target_channel_ = nullptr;
  GtkWindow* window_ = nullptr;
  LinuxMprisBridge* mpris_bridge_ = nullptr;
  std::unique_ptr<LinuxFilePortals> file_portals_;
  std::shared_ptr<LinuxSecretStore> secret_store_;
  std::shared_ptr<std::atomic<bool>> alive_;

  bool share_target_ready_ = false;
  std::vector<StagedFileInfo> pending_shared_files_;
  std::function<void(const std::string& box_id)> on_session_lock_;
};

}  // namespace tamalock

#endif  // TAMALOCK_LINUX_PLATFORM_BRIDGE_H_
