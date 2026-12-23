#ifndef RUNNER_PLATFORM_BRIDGE_WINDOWS_SMTC_BRIDGE_H_
#define RUNNER_PLATFORM_BRIDGE_WINDOWS_SMTC_BRIDGE_H_

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <cstdint>
#include <functional>
#include <memory>
#include <optional>
#include <string>
#include <vector>

namespace tamalock {

struct NowPlayingInfo {
  std::string title;
  std::string artist;
  double duration_seconds = 0.0;
  double position_seconds = 0.0;
  bool is_playing = false;
  double playback_rate = 1.0;
  std::vector<uint8_t> artwork_bytes;
};

struct SmtcRemoteCommand {
  std::string command;
  std::optional<double> position_seconds;
};

struct SmtcSharedQueueState;

// Bridges Tamalock audio playback state to Windows System Media Transport
// Controls (SMTC) via WinRT ISystemMediaTransportControlsInterop, and safely
// dispatches hardware media key / seek callbacks back to the UI thread.
class WindowsSmtcBridge {
 public:
  static constexpr UINT kMsgRemoteCommand = WM_APP + 102;

  using RemoteCommandCallback =
      std::function<void(const SmtcRemoteCommand& cmd)>;

  WindowsSmtcBridge();
  ~WindowsSmtcBridge();

  WindowsSmtcBridge(const WindowsSmtcBridge&) = delete;
  WindowsSmtcBridge& operator=(const WindowsSmtcBridge&) = delete;

  // Initializes SMTC for |hwnd|. Safe no-op if WinRT SMTC is unavailable.
  void Attach(HWND hwnd, RemoteCommandCallback callback);

  // Unregisters SMTC event handlers and releases all COM objects.
  void Detach();

  // Updates Windows Now Playing metadata, playback state, and timeline.
  void UpdateNowPlaying(const NowPlayingInfo& info);

  // Clears Now Playing metadata and disables SMTC controls.
  void ClearNowPlaying();

  // Handles kMsgRemoteCommand posted to the UI thread by SMTC callbacks.
  bool HandleWindowMessage(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  struct Impl;

  RemoteCommandCallback callback_;
  std::shared_ptr<SmtcSharedQueueState> queue_state_;
  std::unique_ptr<Impl> impl_;
};

}  // namespace tamalock

#endif  // RUNNER_PLATFORM_BRIDGE_WINDOWS_SMTC_BRIDGE_H_
