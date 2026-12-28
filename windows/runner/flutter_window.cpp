#include "flutter_window.h"

#include <optional>
#include <utility>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             std::vector<std::wstring> initial_shared_files)
    : project_(project),
      initial_shared_files_(std::move(initial_shared_files)) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());

  HWND child_hwnd = flutter_controller_->view()->GetNativeWindow();
  SetChildContent(child_hwnd);

  flutter::BinaryMessenger* messenger =
      flutter_controller_->engine()->messenger();

  privacy_guard_ = std::make_unique<tamalock::WindowsPrivacyGuard>();
  privacy_guard_->Attach(GetHandle(), /*block_screen_capture=*/true);

  platform_bridge_ = std::make_unique<tamalock::WindowsPlatformBridge>(
      messenger, GetHandle(), privacy_guard_.get());

  drop_target_ =
      std::make_unique<tamalock::WindowsDropTarget>(messenger, GetHandle());
  if (!drop_target_->Attach(child_hwnd)) {
    drop_target_->Attach(GetHandle());
  }
  platform_bridge_->SetOnSessionLock([this](const std::string& box_id) {
    if (!drop_target_) {
      return;
    }
    if (box_id.empty()) {
      drop_target_->CancelAllActiveExternalDrags();
    } else {
      drop_target_->CancelExternalDragsForBox(box_id);
    }
  });

  ipc_share_ = std::make_unique<tamalock::WindowsIpcShare>(
      messenger, GetHandle(), std::move(initial_shared_files_));
  ipc_share_->Start();

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (ipc_share_) {
    ipc_share_->Stop();
    ipc_share_.reset();
  }
  if (platform_bridge_) {
    platform_bridge_->SetOnSessionLock(nullptr);
    platform_bridge_->Detach();
    platform_bridge_.reset();
  }
  if (drop_target_) {
    drop_target_->Detach();
    drop_target_.reset();
  }
  if (privacy_guard_) {
    privacy_guard_->Detach();
    privacy_guard_.reset();
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::OnSessionChange(WPARAM wparam, LPARAM lparam) noexcept {
  if (privacy_guard_) {
    privacy_guard_->HandleWindowMessage(WM_WTSSESSION_CHANGE, wparam, lparam);
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  if (message == WM_POWERBROADCAST && privacy_guard_) {
    privacy_guard_->HandleWindowMessage(message, wparam, lparam);
    return TRUE;
  }

  if (ipc_share_ && ipc_share_->HandleWindowMessage(message, wparam, lparam)) {
    return 0;
  }

  if (drop_target_ &&
      drop_target_->HandleWindowMessage(message, wparam, lparam)) {
    return 0;
  }

  if (platform_bridge_ &&
      platform_bridge_->HandleWindowMessage(message, wparam, lparam)) {
    return 0;
  }

  switch (message) {
    case WM_FONTCHANGE:
      if (flutter_controller_ && flutter_controller_->engine()) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
    default:
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
