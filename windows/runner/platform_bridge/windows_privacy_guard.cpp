#include "windows_privacy_guard.h"

#include <wtsapi32.h>

#include <utility>

#ifndef WDA_NONE
#define WDA_NONE 0x00000000
#endif

#ifndef WDA_EXCLUDEFROMCAPTURE
#define WDA_EXCLUDEFROMCAPTURE 0x00000011
#endif

#ifndef PBT_APMSUSPEND
#define PBT_APMSUSPEND 0x0004
#endif

namespace tamalock {

WindowsPrivacyGuard::WindowsPrivacyGuard() = default;

WindowsPrivacyGuard::~WindowsPrivacyGuard() {
  Detach();
}

void WindowsPrivacyGuard::Attach(HWND hwnd, bool block_screen_capture) {
  Detach();
  hwnd_ = hwnd;
  if (hwnd_ == nullptr) {
    return;
  }

  SetBlockScreenCapture(block_screen_capture);

  if (::WTSRegisterSessionNotification(hwnd_, NOTIFY_FOR_THIS_SESSION) !=
      FALSE) {
    wts_registered_ = true;
  }
}

void WindowsPrivacyGuard::Detach() {
  if (wts_registered_ && hwnd_ != nullptr) {
    ::WTSUnRegisterSessionNotification(hwnd_);
    wts_registered_ = false;
  }
  screen_capture_blocked_ = false;
  hwnd_ = nullptr;
}

bool WindowsPrivacyGuard::SetBlockScreenCapture(bool enabled) {
  if (hwnd_ == nullptr) {
    return false;
  }
  const DWORD affinity = enabled ? WDA_EXCLUDEFROMCAPTURE : WDA_NONE;
  if (::SetWindowDisplayAffinity(hwnd_, affinity) != FALSE) {
    screen_capture_blocked_ = enabled;
    return true;
  }
  // Fallback for Windows 10 versions older than 2004 where
  // WDA_EXCLUDEFROMCAPTURE is unsupported: use WDA_MONITOR.
  if (enabled && ::SetWindowDisplayAffinity(hwnd_, WDA_MONITOR) != FALSE) {
    screen_capture_blocked_ = true;
    return true;
  }
  return false;
}

void WindowsPrivacyGuard::SetOnSessionLocked(std::function<void()> callback) {
  on_session_locked_ = std::move(callback);
}

bool WindowsPrivacyGuard::HandleWindowMessage(UINT message,
                                              WPARAM wparam,
                                              LPARAM lparam) {
  (void)lparam;
  if (message == WM_WTSSESSION_CHANGE) {
    if ((wparam == WTS_SESSION_LOCK ||
         wparam == WTS_CONSOLE_DISCONNECT ||
         wparam == WTS_REMOTE_DISCONNECT) &&
        on_session_locked_) {
      on_session_locked_();
    }
    return true;
  }
  if (message == WM_POWERBROADCAST) {
    if (wparam == PBT_APMSUSPEND && on_session_locked_) {
      on_session_locked_();
    }
    return true;
  }
  return false;
}

}  // namespace tamalock
