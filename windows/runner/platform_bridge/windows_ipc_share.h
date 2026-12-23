#ifndef RUNNER_PLATFORM_BRIDGE_WINDOWS_IPC_SHARE_H_
#define RUNNER_PLATFORM_BRIDGE_WINDOWS_IPC_SHARE_H_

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
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace tamalock {

// Manages single-instance user-SID-scoped named pipe IPC
// (\\.\pipe\com.aokazenozomi.tamalock.ipc.<SID>), --save-files CLI parsing from
// Windows Explorer "Save to Tamalock", and the
// com.aokazenozomi.tamalock/share_target Flutter MethodChannel.
class WindowsIpcShare {
 public:
  static constexpr UINT kMsgSharedFilesReady = WM_APP + 101;
  static constexpr UINT kMsgInspectResultReady = WM_APP + 105;
  static constexpr const wchar_t* kPipeNamePrefix =
      L"\\\\.\\pipe\\com.aokazenozomi.tamalock.ipc.";

  // Returns the current user's SID-scoped named pipe path, or empty on failure.
  static std::wstring GetPipeName();

  // Extracts file paths passed after `--save-files` on the process command line.
  static std::vector<std::wstring> ExtractSaveFilesFromCommandLine();

  // If a primary Tamalock instance owned by the current user is already
  // listening on the user's scoped pipe, verifies the server's owner SID,
  // forwards |file_paths|, and returns true so the secondary process can exit.
  static bool TryForwardSaveFilesToExistingInstance(
      const std::vector<std::wstring>& file_paths);

  WindowsIpcShare(flutter::BinaryMessenger* messenger,
                  HWND owner_hwnd,
                  std::vector<std::wstring> initial_files);
  ~WindowsIpcShare();

  WindowsIpcShare(const WindowsIpcShare&) = delete;
  WindowsIpcShare& operator=(const WindowsIpcShare&) = delete;

  // Starts the background overlapped named-pipe listener thread.
  void Start();

  // Signals the listener thread to exit and joins it cleanly.
  void Stop();

  // Handles kMsgSharedFilesReady and kMsgInspectResultReady on the UI thread.
  bool HandleWindowMessage(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  struct InspectSharedState;

  void PipeServerLoop();
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  void DispatchInspectAsync(std::vector<std::wstring> paths,
                            uint64_t request_id);
  void CompletePendingInspections();
  static flutter::EncodableList InspectPathsToEncodableList(
      const std::vector<std::wstring>& paths,
      const std::atomic<bool>* alive = nullptr);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  HWND owner_hwnd_ = nullptr;
  HANDLE stop_event_ = nullptr;
  std::thread listener_thread_;

  std::shared_ptr<InspectSharedState> inspect_state_;
  uint64_t next_request_id_ = 1;
  std::map<uint64_t,
           std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>>
      pending_results_;

  std::mutex queue_mutex_;
  std::vector<std::wstring> pending_startup_paths_;
  std::vector<std::wstring> incoming_pipe_paths_;
  bool dart_ready_ = false;
};

}  // namespace tamalock

#endif  // RUNNER_PLATFORM_BRIDGE_WINDOWS_IPC_SHARE_H_
