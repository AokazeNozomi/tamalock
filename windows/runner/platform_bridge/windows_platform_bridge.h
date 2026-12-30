#ifndef RUNNER_PLATFORM_BRIDGE_WINDOWS_PLATFORM_BRIDGE_H_
#define RUNNER_PLATFORM_BRIDGE_WINDOWS_PLATFORM_BRIDGE_H_

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>

#include <atomic>
#include <cstdint>
#include <functional>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <variant>
#include <vector>

#include "platform_apis.g.h"
#include "windows_hello_store.h"
#include "windows_privacy_guard.h"
#include "windows_smtc_bridge.h"
#include "windows_ui_thread_dispatcher.h"

namespace tamalock {

// Implements Tamalock's Pigeon host APIs on Windows, bridging Windows
// Hello/DPAPI, screen-capture & Win+L session-lock privacy guard, COM file
// dialogs, WIC/MF media metadata, and SMTC Now Playing.
class WindowsPlatformBridge : public tamalock_pigeon::VaultEnvironmentApi,
                              public tamalock_pigeon::BiometricKeystoreApi,
                              public tamalock_pigeon::MediaImportApi,
                              public tamalock_pigeon::SystemIntegrationApi {
 public:
  static constexpr UINT kMsgAsyncResultReady = WM_APP + 104;

  WindowsPlatformBridge(flutter::BinaryMessenger* messenger,
                        HWND owner_hwnd,
                        WindowsPrivacyGuard* privacy_guard);
  ~WindowsPlatformBridge() override;

  WindowsPlatformBridge(const WindowsPlatformBridge&) = delete;
  WindowsPlatformBridge& operator=(const WindowsPlatformBridge&) = delete;

  // Forwards custom WM_APP messages (such as async worker completions and SMTC
  // remote commands) on the UI thread. Returns true if handled.
  bool HandleWindowMessage(UINT message, WPARAM wparam, LPARAM lparam);

  // Tears down Pigeon handlers, pending async results, and SMTC subscriptions
  // before window destroy.
  void Detach();

  // Optional callback invoked synchronously when a box locks (non-empty
  // |box_id|) or all boxes / OS session lock (empty |box_id|).
  void SetOnSessionLock(std::function<void(const std::string& box_id)> cb);

  // VaultEnvironmentApi
  void GetEnvironment(
      std::function<
          void(tamalock_pigeon::ErrorOr<tamalock_pigeon::HostVaultEnvironment>
                   reply)> result) override;

  // BiometricKeystoreApi
  void CreateSeed96(
      const std::string& account,
      std::function<
          void(tamalock_pigeon::ErrorOr<std::vector<uint8_t>> reply)> result)
      override;
  void FetchSeed96(
      const std::string& account,
      const std::string& reason,
      std::function<
          void(tamalock_pigeon::ErrorOr<std::vector<uint8_t>> reply)> result)
      override;
  void DeleteSeed96(
      const std::string& account,
      std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
          result) override;

  // MediaImportApi
  void PickPhotos(
      bool delete_originals,
      std::function<
          void(tamalock_pigeon::ErrorOr<flutter::EncodableList> reply)> result)
      override;
  void CaptureFromCamera(
      std::function<
          void(tamalock_pigeon::ErrorOr<flutter::EncodableList> reply)> result)
      override;
  void DeletePhotoAssets(
      const flutter::EncodableList& asset_ids,
      std::function<void(tamalock_pigeon::ErrorOr<bool> reply)> result)
      override;
  void PickFiles(
      bool allow_multiple,
      std::function<
          void(tamalock_pigeon::ErrorOr<flutter::EncodableList> reply)> result)
      override;
  void ReadClipboardForImport(
      std::function<
          void(tamalock_pigeon::ErrorOr<flutter::EncodableList> reply)> result)
      override;
  void PickBundle(
      std::function<
          void(tamalock_pigeon::ErrorOr<std::optional<std::string>> reply)>
          result) override;
  void PickSyncedFolder(
      std::function<
          void(tamalock_pigeon::ErrorOr<std::optional<std::string>> reply)>
          result) override;
  void ExportBundle(
      const std::string& source_path,
      const std::string& suggested_name,
      const std::string* authorized_synced_root,
      std::function<void(tamalock_pigeon::ErrorOr<bool> reply)> result)
      override;
  void ShareDecryptedFiles(
      const flutter::EncodableList& files,
      std::function<void(tamalock_pigeon::ErrorOr<bool> reply)> result)
      override;
  void ShareStagedFiles(
      const flutter::EncodableList& paths,
      const std::string& cleanup_dir_path,
      std::function<void(tamalock_pigeon::ErrorOr<bool> reply)> result)
      override;

  // SystemIntegrationApi
  void SyncDomains(
      const flutter::EncodableList& boxes,
      std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
          result) override;
  void ListUnlockedSessionBoxIds(
      std::function<void(
          tamalock_pigeon::ErrorOr<std::optional<flutter::EncodableList>>
              reply)> result) override;
  void SyncSessionUnlock(
      const std::string& box_id,
      const std::string& box_name,
      const std::vector<uint8_t>& master_key_bytes,
      std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
          result) override;
  void SyncSessionLock(
      const std::string& box_id,
      const std::string& box_name,
      std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
          result) override;
  void SyncSessionLockAll(
      const flutter::EncodableList& boxes,
      std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
          result) override;
  void GetBoxLabels(
      std::function<
          void(tamalock_pigeon::ErrorOr<flutter::EncodableMap> reply)> result)
      override;
  void ReadLegacyBoxLabelsJson(
      std::function<
          void(tamalock_pigeon::ErrorOr<std::optional<std::string>> reply)>
          result) override;
  void SetBoxLabel(
      const std::string& box_id,
      const std::string& name,
      std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
          result) override;
  void DeleteBoxLabel(
      const std::string& box_id,
      std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
          result) override;
  void SyncHostPreferences(
      const tamalock_pigeon::HostSyncedPreferences& prefs,
      std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
          result) override;
  void UpdateNowPlaying(
      const tamalock_pigeon::HostNowPlayingMetadata& metadata,
      std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
          result) override;
  void ClearNowPlaying(
      std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
          result) override;

 private:
  using PendingAsyncCallback =
      std::variant<std::function<void(tamalock_pigeon::ErrorOr<bool>)>,
                   std::function<void(
                       tamalock_pigeon::ErrorOr<flutter::EncodableList>)>>;
  using AsyncWorkPayload = std::variant<bool, flutter::EncodableList>;

  struct PendingResultsState {
    std::mutex mutex;
    uint64_t next_request_id = 1;
    std::map<uint64_t, PendingAsyncCallback> map;
  };

  uint64_t RegisterPendingResult(PendingAsyncCallback callback);
  static void ErasePendingResult(
      const std::shared_ptr<PendingResultsState>& state,
      uint64_t request_id);
  void CompletePendingResult(uint64_t request_id, AsyncWorkPayload payload);

  tamalock_pigeon::HostVaultEnvironment BuildEnvironment(
      bool hello_available) const;
  std::string LoadOrCreateDeviceId() const;

  void EmitOsSessionLocked();
  void EmitRemoteCommand(const SmtcRemoteCommand& cmd);

  flutter::BinaryMessenger* messenger_ = nullptr;  // Non-owning.
  std::unique_ptr<tamalock_pigeon::NativeHostEventsApi> events_api_;
  HWND owner_hwnd_ = nullptr;
  WindowsPrivacyGuard* privacy_guard_ = nullptr;  // Non-owning.
  std::shared_ptr<std::atomic<bool>> alive_ =
      std::make_shared<std::atomic<bool>>(true);
  std::shared_ptr<WindowsUiThreadDispatcher> dispatcher_;
  std::shared_ptr<PendingResultsState> pending_results_ =
      std::make_shared<PendingResultsState>();

  std::wstring app_data_root_;
  std::wstring local_boxes_dir_;
  std::wstring keys_dir_;
  std::wstring device_id_path_;

  std::shared_ptr<WindowsHelloStore> hello_store_;
  std::unique_ptr<WindowsSmtcBridge> smtc_bridge_;
  std::function<void(const std::string& box_id)> on_session_lock_;
};

}  // namespace tamalock

#endif  // RUNNER_PLATFORM_BRIDGE_WINDOWS_PLATFORM_BRIDGE_H_
