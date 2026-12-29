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
#include "platform_bridge/platform_apis.g.h"

namespace tamalock {

class LinuxMprisBridge;

// Unified Linux platform host implementing:
//   - Pigeon v32 APIs: VaultEnvironmentApi, BiometricKeystoreApi,
//     MediaImportApi, SystemIntegrationApi, and NativeHostEventsApi sender
//   - Legacy MethodChannel: `com.aokazenozomi.tamalock/share_target`
class LinuxPlatformBridge {
 public:
  LinuxPlatformBridge(FlBinaryMessenger* messenger,
                      GtkWindow* window,
                      LinuxMprisBridge* mpris_bridge);
  ~LinuxPlatformBridge();

  LinuxPlatformBridge(const LinuxPlatformBridge&) = delete;
  LinuxPlatformBridge& operator=(const LinuxPlatformBridge&) = delete;

  // Emits `NativeHostEventsApi.onOsSessionLocked`.
  void EmitOsSessionLocked();

  // Emits `NativeHostEventsApi.onRemoteCommand`.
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
  static void OnShareTargetMethodCall(FlMethodChannel* channel,
                                      FlMethodCall* method_call,
                                      gpointer user_data);

  // Pigeon v32 VTable trampolines.
  static void OnGetEnvironment(
      TamalockPigeonVaultEnvironmentApiResponseHandle* response_handle,
      gpointer user_data);

  static void OnCreateSeed96(
      const gchar* account,
      TamalockPigeonBiometricKeystoreApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnFetchSeed96(
      const gchar* account,
      const gchar* reason,
      TamalockPigeonBiometricKeystoreApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnDeleteSeed96(
      const gchar* account,
      TamalockPigeonBiometricKeystoreApiResponseHandle* response_handle,
      gpointer user_data);

  static void OnPickPhotos(
      gboolean delete_originals,
      TamalockPigeonMediaImportApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnCaptureFromCamera(
      TamalockPigeonMediaImportApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnDeletePhotoAssets(
      FlValue* asset_ids,
      TamalockPigeonMediaImportApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnPickFiles(
      gboolean allow_multiple,
      TamalockPigeonMediaImportApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnReadClipboardForImport(
      TamalockPigeonMediaImportApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnPickBundle(
      TamalockPigeonMediaImportApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnPickSyncedFolder(
      TamalockPigeonMediaImportApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnExportBundle(
      const gchar* source_path,
      const gchar* suggested_name,
      const gchar* authorized_synced_root,
      TamalockPigeonMediaImportApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnShareDecryptedFiles(
      FlValue* files,
      TamalockPigeonMediaImportApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnShareStagedFiles(
      FlValue* paths,
      const gchar* cleanup_dir_path,
      TamalockPigeonMediaImportApiResponseHandle* response_handle,
      gpointer user_data);

  static void OnSyncDomains(
      FlValue* boxes,
      TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnListUnlockedSessionBoxIds(
      TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnSyncSessionUnlock(
      const gchar* box_id,
      const gchar* box_name,
      const uint8_t* master_key_bytes,
      size_t master_key_bytes_length,
      TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnSyncSessionLock(
      const gchar* box_id,
      const gchar* box_name,
      TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnSyncSessionLockAll(
      FlValue* boxes,
      TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnGetBoxLabels(
      TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnReadLegacyBoxLabelsJson(
      TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnSetBoxLabel(
      const gchar* box_id,
      const gchar* name,
      TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnDeleteBoxLabel(
      const gchar* box_id,
      TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnSyncHostPreferences(
      TamalockPigeonHostSyncedPreferences* prefs,
      TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnSetBlockScreenCapture(
      gboolean enabled,
      TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnUpdateNowPlaying(
      TamalockPigeonHostNowPlayingMetadata* metadata,
      TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
      gpointer user_data);
  static void OnClearNowPlaying(
      TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
      gpointer user_data);

  void HandleShareTargetMethodCall(FlMethodCall* method_call);

  void HandleGetEnvironment(
      TamalockPigeonVaultEnvironmentApiResponseHandle* response_handle);
  void HandleBiometricSeedCreate(
      const std::string& account,
      TamalockPigeonBiometricKeystoreApiResponseHandle* response_handle);
  void HandleBiometricSeedFetch(
      const std::string& account,
      const std::string& reason,
      TamalockPigeonBiometricKeystoreApiResponseHandle* response_handle);
  void HandleBiometricSeedDelete(
      const std::string& account,
      TamalockPigeonBiometricKeystoreApiResponseHandle* response_handle);
  void HandleExportBundle(
      const gchar* source_path,
      const gchar* suggested_name,
      const gchar* authorized_synced_root,
      TamalockPigeonMediaImportApiResponseHandle* response_handle);
  void HandleReadClipboardForImport(
      TamalockPigeonMediaImportApiResponseHandle* response_handle);
  void HandleShareDecryptedFiles(
      FlValue* files,
      TamalockPigeonMediaImportApiResponseHandle* response_handle);
  void HandleShareStagedFiles(
      FlValue* paths,
      const gchar* cleanup_dir_path,
      TamalockPigeonMediaImportApiResponseHandle* response_handle);
  void HandleSyncSessionLock(
      const std::string& box_id,
      void (*respond)(TamalockPigeonSystemIntegrationApiResponseHandle*),
      TamalockPigeonSystemIntegrationApiResponseHandle* response_handle);
  void HandleReadLegacyBoxLabelsJson(
      TamalockPigeonSystemIntegrationApiResponseHandle* response_handle);
  void HandleUpdateNowPlaying(
      TamalockPigeonHostNowPlayingMetadata* metadata,
      TamalockPigeonSystemIntegrationApiResponseHandle* response_handle);
  void DeliverStagedSharedFiles(std::vector<StagedFileInfo> staged);

  FlBinaryMessenger* messenger_ = nullptr;
  TamalockPigeonNativeHostEventsApi* events_api_ = nullptr;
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
