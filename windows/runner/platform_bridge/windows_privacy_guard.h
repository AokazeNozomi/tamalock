#ifndef RUNNER_PLATFORM_BRIDGE_WINDOWS_PRIVACY_GUARD_H_
#define RUNNER_PLATFORM_BRIDGE_WINDOWS_PRIVACY_GUARD_H_

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <functional>

namespace tamalock {

// Manages OS-level screen-capture exclusion (SetWindowDisplayAffinity) and
// Windows Terminal Services session-lock monitoring (Win+L / WTS_SESSION_LOCK).
class WindowsPrivacyGuard {
 public:
  WindowsPrivacyGuard();
  ~WindowsPrivacyGuard();

  WindowsPrivacyGuard(const WindowsPrivacyGuard&) = delete;
  WindowsPrivacyGuard& operator=(const WindowsPrivacyGuard&) = delete;

  // Attaches to the top-level runner HWND, applies initial capture blocking,
  // and registers for WTS session-lock notifications.
  void Attach(HWND hwnd, bool block_screen_capture = true);

  // Unregisters WTS session notifications and detaches from the HWND.
  void Detach();

  // Sets or clears WDA_EXCLUDEFROMCAPTURE on the attached window.
  bool SetBlockScreenCapture(bool enabled);

  bool is_screen_capture_blocked() const { return screen_capture_blocked_; }

  // Sets the callback invoked on the UI thread when Windows locks the session.
  void SetOnSessionLocked(std::function<void()> callback);

  // Handles WM_WTSSESSION_CHANGE and WM_POWERBROADCAST messages forwarded from
  // the window procedure. Returns true if the message was handled.
  bool HandleWindowMessage(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  HWND hwnd_ = nullptr;
  bool wts_registered_ = false;
  bool screen_capture_blocked_ = false;
  std::function<void()> on_session_locked_;
};

}  // namespace tamalock

#endif  // RUNNER_PLATFORM_BRIDGE_WINDOWS_PRIVACY_GUARD_H_
