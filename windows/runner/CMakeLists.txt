cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "flutter_window.cpp"
  "main.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "platform_bridge/platform_apis.g.cc"
  "platform_bridge/windows_bundle_transfer.cpp"
  "platform_bridge/windows_clipboard_importer.cpp"
  "platform_bridge/windows_drop_target.cpp"
  "platform_bridge/windows_file_dialogs.cpp"
  "platform_bridge/windows_hello_store.cpp"
  "platform_bridge/windows_ipc_share.cpp"
  "platform_bridge/windows_media_metadata.cpp"
  "platform_bridge/windows_outgoing_drag.cpp"
  "platform_bridge/windows_path_guard.cpp"
  "platform_bridge/windows_platform_bridge.cpp"
  "platform_bridge/windows_privacy_guard.cpp"
  "platform_bridge/windows_smtc_bridge.cpp"
  "platform_bridge/windows_ui_thread_dispatcher.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Pigeon's generated C++ source includes unused static internal helpers
# (PigeonInternalDeepEquals, PigeonInternalDeepHash, PigeonInternalToString)
# that trigger C4505 under /W4 /WX.
set_source_files_properties("platform_bridge/platform_apis.g.cc"
  PROPERTIES COMPILE_OPTIONS "/wd4505")

# Add preprocessor definitions for the build version.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "WIN32_LEAN_AND_MEAN" "NOMINMAX")

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE
  "ole32.lib"
  "oleaut32.lib"
  "uuid.lib"
  "advapi32.lib"
  "shell32.lib"
  "shlwapi.lib"
  "crypt32.lib"
  "bcrypt.lib"
  "dwmapi.lib"
  "wtsapi32.lib"
  "windowscodecs.lib"
  "mfplat.lib"
  "mfreadwrite.lib"
  "mfuuid.lib"
  "propsys.lib"
  "runtimeobject.lib"
)
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)
