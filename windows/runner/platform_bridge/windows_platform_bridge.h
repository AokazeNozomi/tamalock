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
#include <flutter/method_channel.h>

#include <atomic>
#include <cstdint>
#include <functional>
#include <map>
#include <memory>
#include <string>

#include "windows_hello_store.h"
#include "windows_privacy_guard.h"
#include "windows_smtc_bridge.h"

namespace tamalock {

// Implements the unified Tamalock native platform channel
// (`com.aokazenozomi.tamalock/platform`) on Windows, bridging Windows Hello/DPAPI,
// screen-capture & Win+L session-lock privacy guard, COM file dialogs, WIC/MF
// media metadata, SMTC Now Playing, and DPAPI-protected box labels/prefs.
class WindowsPlatformBridge {
 public:
  static constexpr UINT kMsgAsyncResultReady = WM_APP + 104;

  WindowsPlatformBridge(flutter::BinaryMessenger* messenger,
                        HWND owner_hwnd,
                        WindowsPrivacyGuard* privacy_guard);
  ~WindowsPlatformBridge();

  WindowsPlatformBridge(const WindowsPlatformBridge&) = delete;
  WindowsPlatformBridge& operator=(const WindowsPlatformBridge&) = delete;

  // Forwards custom WM_APP messages (such as async worker completions and SMTC
  // remote commands) on the UI thread. Returns true if handled.
  bool HandleWindowMessage(UINT message, WPARAM wparam, LPARAM lparam);

  // Tears down channel handlers, pending async results, and SMTC subscriptions
  // before window destroy.
  void Detach();

  // Optional callback invoked synchronously when a box locks (non-empty
  // |box_id|) or all boxes / OS session lock (empty |box_id|).
  void SetOnSessionLock(std::function<void(const std::string& box_id)> cb);

 private:
  struct AsyncWorkSharedState;

  enum class LoadStatus {
    kOk,
    kNotFound,
    kError,
  };

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  uint64_t RegisterPendingResult(
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  void CompletePendingAsyncResults();

  flutter::EncodableMap BuildEnvironment(bool hello_available) const;
  std::string LoadOrCreateDeviceId() const;

  LoadStatus LoadBoxLabels(std::map<std::string, std::string>* out_labels) const;
  bool SaveBoxLabels(const std::map<std::string, std::string>& labels) const;

  LoadStatus LoadPrefs(flutter::EncodableMap* out_prefs) const;
  bool SavePrefs(const flutter::EncodableMap& prefs) const;

  void EmitOsSessionLocked();
  void EmitRemoteCommand(const SmtcRemoteCommand& cmd);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  HWND owner_hwnd_ = nullptr;
  WindowsPrivacyGuard* privacy_guard_ = nullptr;  // Non-owning.
  std::shared_ptr<std::atomic<bool>> alive_ =
      std::make_shared<std::atomic<bool>>(true);
  std::shared_ptr<AsyncWorkSharedState> async_state_;
  uint64_t next_request_id_ = 1;
  std::map<uint64_t,
           std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>>
      pending_results_;

  std::wstring app_data_root_;
  std::wstring local_boxes_dir_;
  std::wstring keys_dir_;
  std::wstring device_id_path_;
  std::wstring labels_dpapi_path_;
  std::wstring prefs_json_path_;

  std::shared_ptr<WindowsHelloStore> hello_store_;
  std::unique_ptr<WindowsSmtcBridge> smtc_bridge_;
  std::function<void(const std::string& box_id)> on_session_lock_;
};

}  // namespace tamalock

#endif  // RUNNER_PLATFORM_BRIDGE_WINDOWS_PLATFORM_BRIDGE_H_
