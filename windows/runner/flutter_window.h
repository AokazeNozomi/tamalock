#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>
#include <string>
#include <vector>

#include "platform_bridge/windows_drop_target.h"
#include "platform_bridge/windows_ipc_share.h"
#include "platform_bridge/windows_platform_bridge.h"
#include "platform_bridge/windows_privacy_guard.h"
#include "win32_window.h"

// A window that hosts a Flutter view and Tamalock's native Windows bridges.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(
      const flutter::DartProject& project,
      std::vector<std::wstring> initial_shared_files = {});
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  void OnSessionChange(WPARAM wparam, LPARAM lparam) noexcept override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // Files passed via `--save-files` on cold launch.
  std::vector<std::wstring> initial_shared_files_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Tamalock native Windows bridges (destroyed before flutter_controller_).
  std::unique_ptr<tamalock::WindowsPrivacyGuard> privacy_guard_;
  std::unique_ptr<tamalock::WindowsPlatformBridge> platform_bridge_;
  std::unique_ptr<tamalock::WindowsDropTarget> drop_target_;
  std::unique_ptr<tamalock::WindowsIpcShare> ipc_share_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
