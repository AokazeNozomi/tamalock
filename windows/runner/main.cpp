#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <ole2.h>
#include <windows.h>

#pragma warning(push)
#pragma warning(disable : 4201 4265 4458 4996)
#include <roapi.h>
#pragma warning(pop)

#include <string>
#include <utility>
#include <vector>

#include "flutter_window.h"
#include "platform_bridge/windows_ipc_share.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t* command_line, _In_ int show_command) {
  // Forward `--save-files <paths...>` from Explorer context menu to any
  // already-running Tamalock instance over the local named pipe.
  std::vector<std::wstring> initial_shared_files =
      tamalock::WindowsIpcShare::ExtractSaveFilesFromCommandLine();
  if (!initial_shared_files.empty() &&
      tamalock::WindowsIpcShare::TryForwardSaveFilesToExistingInstance(
          initial_shared_files)) {
    return EXIT_SUCCESS;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Disable Impeller on Windows unless explicitly overridden via
  // FLUTTER_ENGINE_SWITCHES. On Flutter 3.50 Windows, Impeller's OpenGLESSDF
  // backend collides with media_kit_libs_windows_video's bundled ANGLE
  // (libEGL/libGLESv2/d3dcompiler_47), causing startup crashes in D3DCompile2
  // and shutdown deadlocks in FlutterDesktopViewControllerDestroy.
  const DWORD existing_switches =
      ::GetEnvironmentVariableW(L"FLUTTER_ENGINE_SWITCHES", nullptr, 0);
  if (existing_switches == 0 && ::GetLastError() == ERROR_ENVVAR_NOT_FOUND) {
    ::SetEnvironmentVariableW(L"FLUTTER_ENGINE_SWITCHES", L"1");
    ::SetEnvironmentVariableW(L"FLUTTER_ENGINE_SWITCH_1",
                              L"enable-impeller=false");
  }

  // Initialize OLE (STA COM + drag-and-drop) required for RegisterDragDrop,
  // Common Item Dialogs, WIC, and WinRT interop.
  const HRESULT ole_hr = ::OleInitialize(nullptr);
  const bool ole_initialized = SUCCEEDED(ole_hr);

  // Initialize WinRT (STA) for the full lifetime of the UI thread so SMTC and
  // Windows Hello interop never tear down the WinRT apartment during
  // WM_DESTROY while FlutterDesktopViewControllerDestroy is still running.
  const HRESULT ro_hr = ::RoInitialize(RO_INIT_SINGLETHREADED);
  const bool ro_initialized = (ro_hr == S_OK || ro_hr == S_FALSE);

  int exit_code = EXIT_SUCCESS;
  {
    flutter::DartProject project(L"data");
    // Also disable Impeller via DartProject so Release builds (where Flutter's
    // GetSwitchesFromEnvironment() is compiled out) stay on Skia, while still
    // allowing Debug/Profile callers to override via FLUTTER_ENGINE_SWITCHES.
    project.set_impeller_switch(flutter::ImpellerSwitch::Disabled);

    std::vector<std::string> command_line_arguments = GetCommandLineArguments();
    project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

    FlutterWindow window(project, std::move(initial_shared_files));
    Win32Window::Point origin(10, 10);
    Win32Window::Size size(1280, 720);
    if (!window.Create(L"Tamalock", origin, size)) {
      exit_code = EXIT_FAILURE;
    } else {
      window.SetQuitOnClose(true);

      ::MSG msg;
      while (::GetMessage(&msg, nullptr, 0, 0)) {
        ::TranslateMessage(&msg);
        ::DispatchMessage(&msg);
      }
    }
  }

  if (ro_initialized) {
    ::RoUninitialize();
  }
  if (ole_initialized) {
    ::OleUninitialize();
  }
  return exit_code;
}
