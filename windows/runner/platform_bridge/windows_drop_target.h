#ifndef RUNNER_PLATFORM_BRIDGE_WINDOWS_DROP_TARGET_H_
#define RUNNER_PLATFORM_BRIDGE_WINDOWS_DROP_TARGET_H_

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
#include <condition_variable>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace tamalock {

class OleDropTargetImpl;

// Registers a native Win32 OLE IDropTarget on the Flutter HWND, offloads
// directory expansion and WIC/MF metadata inspection to a worker thread, and
// emits dragEntered, dragExited, and filesDropped events over
// com.aokazenozomi.tamalock/desktop_drop on the UI thread.
class WindowsDropTarget {
 public:
  static constexpr UINT kMsgDropInspectReady = WM_APP + 103;

  WindowsDropTarget(flutter::BinaryMessenger* messenger, HWND notify_hwnd);
  ~WindowsDropTarget();

  WindowsDropTarget(const WindowsDropTarget&) = delete;
  WindowsDropTarget& operator=(const WindowsDropTarget&) = delete;

  // Calls RegisterDragDrop on |hwnd|. Requires OleInitialize on the UI thread.
  bool Attach(HWND hwnd);

  // Calls RevokeDragDrop, stops the inspection worker, and releases COM state.
  void Detach();

  // Handles kMsgDropInspectReady on the UI thread.
  bool HandleWindowMessage(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  friend class OleDropTargetImpl;

  void EmitDragEntered();
  void EmitDragExited();
  void EnqueueDroppedPaths(std::vector<std::wstring> raw_paths);
  void WorkerLoop();

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  const HWND notify_hwnd_ = nullptr;
  HWND target_hwnd_ = nullptr;
  OleDropTargetImpl* com_target_ = nullptr;

  std::atomic<bool> stop_requested_{false};
  std::mutex worker_mutex_;
  std::condition_variable worker_cv_;
  bool stop_worker_ = false;
  std::vector<std::vector<std::wstring>> pending_jobs_;
  std::vector<flutter::EncodableList> completed_batches_;
  std::thread worker_thread_;
};

}  // namespace tamalock

#endif  // RUNNER_PLATFORM_BRIDGE_WINDOWS_DROP_TARGET_H_
