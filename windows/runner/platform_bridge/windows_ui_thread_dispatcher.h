#ifndef RUNNER_PLATFORM_BRIDGE_WINDOWS_UI_THREAD_DISPATCHER_H_
#define RUNNER_PLATFORM_BRIDGE_WINDOWS_UI_THREAD_DISPATCHER_H_

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <atomic>
#include <functional>
#include <memory>
#include <mutex>
#include <vector>

namespace tamalock {

// Thread-safe UI-thread callback and wake-up marshaler backed by PostMessageW.
// Held via std::shared_ptr so detached background threads can safely call
// Post() or PostWake() after Detach() without touching destroyed owner state.
class WindowsUiThreadDispatcher final {
 public:
  WindowsUiThreadDispatcher(HWND target_hwnd, UINT message_id);
  ~WindowsUiThreadDispatcher() = default;

  WindowsUiThreadDispatcher(const WindowsUiThreadDispatcher&) = delete;
  WindowsUiThreadDispatcher& operator=(const WindowsUiThreadDispatcher&) =
      delete;

  // Attaches or re-attaches to |target_hwnd| and marks the dispatcher alive.
  void Attach(HWND target_hwnd);

  // Marks the dispatcher dead, clears the target HWND, and drops queued tasks.
  void Detach();

  // Returns whether the dispatcher is currently attached and alive.
  bool IsAlive() const;

  // Returns a pointer to the internal alive flag for worker cancellation checks.
  // Valid for the lifetime of this WindowsUiThreadDispatcher instance.
  const std::atomic<bool>* alive_ptr() const;

  // Posts |message_id| and enqueues |callback| for execution during Drain().
  // Returns false without enqueueing |callback| if detached or PostMessageW fails.
  bool Post(std::function<void()> callback);

  // Posts |message_id| to the target HWND without enqueueing a callback.
  // Returns false if detached or PostMessageW fails.
  bool PostWake();

  // Drains and invokes all queued callbacks on the UI thread.
  // Safe if a callback invokes Detach() or destroys the owner mid-drain.
  void Drain();

 private:
  std::atomic<bool> alive_{false};
  std::mutex mutex_;
  HWND hwnd_ = nullptr;
  const UINT message_id_ = 0;
  std::vector<std::function<void()>> queue_;
};

}  // namespace tamalock

#endif  // RUNNER_PLATFORM_BRIDGE_WINDOWS_UI_THREAD_DISPATCHER_H_
