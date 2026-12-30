#ifndef RUNNER_PLATFORM_BRIDGE_WINDOWS_OUTGOING_DRAG_H_
#define RUNNER_PLATFORM_BRIDGE_WINDOWS_OUTGOING_DRAG_H_

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#pragma warning(push)
#pragma warning(disable : 4201)
#include <objidl.h>
#pragma warning(pop)

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <atomic>
#include <memory>
#include <string>
#include <vector>

namespace tamalock {

// Builds a standard CF_HDROP / TYMED_HGLOBAL FORMATETC shared by incoming and
// outgoing OLE drag-and-drop handlers.
FORMATETC MakeHdropFormatEtc();

// Hosts outgoing OLE IDataObject/IDropSource DoDragDrop sessions on the UI
// thread, fulfills items sequentially into owner-only %TEMP%\tamalock_drag_*
// staging dirs, and manages grace-period and session-lock cleanup.
class WindowsOutgoingDrag {
 public:
  WindowsOutgoingDrag(HWND notify_hwnd, UINT_PTR cleanup_timer_id);
  ~WindowsOutgoingDrag();

  WindowsOutgoingDrag(const WindowsOutgoingDrag&) = delete;
  WindowsOutgoingDrag& operator=(const WindowsOutgoingDrag&) = delete;

  // Sets or clears the non-owning desktop_drop MethodChannel pointer.
  void SetChannel(
      flutter::MethodChannel<flutter::EncodableValue>* channel);

  // Resets alive state for a new attach cycle.
  void ResetAlive();

  // Revokes active drags, purges all staging dirs, stops the cleanup timer,
  // and clears the channel pointer.
  void Detach();

  // Handles the `startExternalDrag` method call from Dart.
  void HandleStartExternalDrag(
      const flutter::EncodableMap* args,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  // Processes WM_TIMER expirations for post-drop grace-period cleanups.
  void ProcessGraceCleanupTimer();

  // Immediately revokes active/pending outgoing drag sessions for |box_id|
  // (or all boxes) and purges owner-only %TEMP%\tamalock_drag_* staging dirs.
  void CancelForBox(const std::string& box_id);
  void CancelAll();

  // True while a modal OLE DoDragDrop initiated by this window is active.
  bool IsLocalDragActive() const;

 private:
  struct ActiveExternalDrag;
  struct GraceCleanupEntry;

  void FulfillNextDragItem(std::shared_ptr<ActiveExternalDrag> drag);
  void AbortActiveDrag(std::shared_ptr<ActiveExternalDrag> drag, bool rollback);
  void RunOleDoDragDrop(std::shared_ptr<ActiveExternalDrag> drag);
  void RearmGraceCleanupTimer();
  void EmitCancelExternalDrag(const std::string& drag_id, bool rollback);
  void EmitCommitExternalDrag(const std::string& drag_id,
                              const std::string& item_id,
                              const std::wstring& destination_path);

  const HWND notify_hwnd_ = nullptr;
  const UINT_PTR cleanup_timer_id_ = 0;
  flutter::MethodChannel<flutter::EncodableValue>* channel_ = nullptr;
  std::shared_ptr<std::atomic<bool>> alive_ =
      std::make_shared<std::atomic<bool>>(true);

  std::atomic<bool> local_drag_active_{false};
  std::shared_ptr<ActiveExternalDrag> active_drag_;
  std::vector<GraceCleanupEntry> pending_grace_cleanups_;
};

}  // namespace tamalock

#endif  // RUNNER_PLATFORM_BRIDGE_WINDOWS_OUTGOING_DRAG_H_
