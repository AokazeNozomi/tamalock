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
// directory expansion and WIC/MF metadata inspection to a worker thread, emits
// coordinate-aware dragEntered, dragUpdated, dragExited, and filesDropped
// events, and hosts deadlock-free OLE DoDragDrop external drag-out over
// com.aokazenozomi.tamalock/desktop_drop on the UI thread.
class WindowsDropTarget {
 public:
  static constexpr UINT kMsgDropInspectReady = WM_APP + 103;
  static constexpr UINT_PTR kTimerDragCleanup = 0x544D;

  WindowsDropTarget(flutter::BinaryMessenger* messenger, HWND notify_hwnd);
  ~WindowsDropTarget();

  WindowsDropTarget(const WindowsDropTarget&) = delete;
  WindowsDropTarget& operator=(const WindowsDropTarget&) = delete;

  // Calls RegisterDragDrop on |hwnd|. Requires OleInitialize on the UI thread.
  bool Attach(HWND hwnd);

  // Calls RevokeDragDrop, stops the inspection worker, revokes active drags,
  // deletes ephemeral staging dirs, and releases COM state.
  void Detach();

  // Handles kMsgDropInspectReady and WM_TIMER drag cleanups on the UI thread.
  bool HandleWindowMessage(UINT message, WPARAM wparam, LPARAM lparam);

  // Immediately revokes active/pending outgoing drag sessions for |box_id|
  // (or all boxes) and purges owner-only %TEMP%\tamalock_drag_* staging dirs.
  void CancelExternalDragsForBox(const std::string& box_id);
  void CancelAllActiveExternalDrags();

 private:
  friend class OleDropTargetImpl;
  struct PendingDropJob;
  struct CompletedDropBatch;
  struct ActiveExternalDrag;
  struct GraceCleanupEntry;

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  void HandleStartExternalDrag(
      const flutter::EncodableMap* args,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  void FulfillNextDragItem(std::shared_ptr<ActiveExternalDrag> drag);
  void AbortActiveDrag(std::shared_ptr<ActiveExternalDrag> drag, bool rollback);
  void RunOleDoDragDrop(std::shared_ptr<ActiveExternalDrag> drag);
  void ProcessGraceCleanupTimer();
  void RearmGraceCleanupTimer();
  void EmitCancelExternalDrag(const std::string& drag_id, bool rollback);
  void EmitCommitExternalDrag(const std::string& drag_id,
                              const std::string& item_id,
                              const std::wstring& destination_path);

  void EmitDragEntered(double x, double y);
  void EmitDragUpdated(double x, double y);
  void EmitDragExited();
  void EnqueueDroppedPaths(std::vector<std::wstring> raw_paths,
                           bool has_position,
                           double x,
                           double y);
  void WorkerLoop();

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  const HWND notify_hwnd_ = nullptr;
  HWND target_hwnd_ = nullptr;
  OleDropTargetImpl* com_target_ = nullptr;
  std::shared_ptr<std::atomic<bool>> alive_ =
      std::make_shared<std::atomic<bool>>(true);

  std::atomic<bool> local_drag_active_{false};
  std::shared_ptr<ActiveExternalDrag> active_drag_;
  std::vector<GraceCleanupEntry> pending_grace_cleanups_;
  double last_drag_x_ = -1000.0;
  double last_drag_y_ = -1000.0;

  std::atomic<bool> stop_requested_{false};
  std::mutex worker_mutex_;
  std::condition_variable worker_cv_;
  bool stop_worker_ = false;
  std::vector<PendingDropJob> pending_jobs_;
  std::vector<CompletedDropBatch> completed_batches_;
  std::thread worker_thread_;
};

}  // namespace tamalock

#endif  // RUNNER_PLATFORM_BRIDGE_WINDOWS_DROP_TARGET_H_
