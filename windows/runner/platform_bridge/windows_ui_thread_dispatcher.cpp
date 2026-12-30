#include "windows_ui_thread_dispatcher.h"

#include <utility>

namespace tamalock {

WindowsUiThreadDispatcher::WindowsUiThreadDispatcher(HWND target_hwnd,
                                                     UINT message_id)
    : alive_(target_hwnd != nullptr),
      hwnd_(target_hwnd),
      message_id_(message_id) {}

void WindowsUiThreadDispatcher::Attach(HWND target_hwnd) {
  std::lock_guard<std::mutex> lock(mutex_);
  hwnd_ = target_hwnd;
  alive_.store(target_hwnd != nullptr, std::memory_order_release);
}

void WindowsUiThreadDispatcher::Detach() {
  std::lock_guard<std::mutex> lock(mutex_);
  alive_.store(false, std::memory_order_release);
  hwnd_ = nullptr;
  queue_.clear();
}

bool WindowsUiThreadDispatcher::IsAlive() const {
  return alive_.load(std::memory_order_acquire);
}

const std::atomic<bool>* WindowsUiThreadDispatcher::alive_ptr() const {
  return &alive_;
}

bool WindowsUiThreadDispatcher::Post(std::function<void()> callback) {
  if (!callback) {
    return false;
  }
  HWND target_hwnd = nullptr;
  UINT message_id = 0;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!alive_.load(std::memory_order_acquire) || hwnd_ == nullptr ||
        message_id_ == 0) {
      return false;
    }
    queue_.push_back(std::move(callback));
    target_hwnd = hwnd_;
    message_id = message_id_;
  }
  return ::PostMessageW(target_hwnd, message_id, 0, 0) != FALSE;
}

bool WindowsUiThreadDispatcher::PostWake() {
  HWND target_hwnd = nullptr;
  UINT message_id = 0;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!alive_.load(std::memory_order_acquire) || hwnd_ == nullptr ||
        message_id_ == 0) {
      return false;
    }
    target_hwnd = hwnd_;
    message_id = message_id_;
  }
  return ::PostMessageW(target_hwnd, message_id, 0, 0) != FALSE;
}

void WindowsUiThreadDispatcher::Drain() {
  std::vector<std::function<void()>> batch;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!alive_.load(std::memory_order_acquire)) {
      return;
    }
    batch.swap(queue_);
  }
  for (auto& callback : batch) {
    if (!alive_.load(std::memory_order_acquire)) {
      break;
    }
    if (callback) {
      callback();
    }
  }
}

}  // namespace tamalock
