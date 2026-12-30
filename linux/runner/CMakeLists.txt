cmake_minimum_required(VERSION 3.13)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME}
  "main.cc"
  "my_application.cc"
  "platform_bridge/linux_media_metadata.cc"
  "platform_bridge/linux_secret_store.cc"
  "platform_bridge/linux_main_loop_dispatch.cc"
  "platform_bridge/linux_path_guard.cc"
  "platform_bridge/linux_bundle_transfer.cc"
  "platform_bridge/linux_clipboard_importer.cc"
  "platform_bridge/linux_file_portals.cc"
  "platform_bridge/linux_outgoing_drag.cc"
  "platform_bridge/linux_drop_target.cc"
  "platform_bridge/linux_privacy_guard.cc"
  "platform_bridge/linux_mpris_bridge.cc"
  "platform_bridge/platform_apis.g.cc"
  "platform_bridge/linux_platform_bridge.cc"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Platform bridge modules use C++17 (std::optional, std::variant, structured
# bindings) while preserving -Wall -Werror from apply_standard_settings.
target_compile_features(${BINARY_NAME} PRIVATE cxx_std_17)

# Add preprocessor definitions for the application ID.
add_definitions(-DAPPLICATION_ID="${APPLICATION_ID}")

# Add dependency libraries. Add any application-specific dependencies here.
find_package(Threads REQUIRED)
target_link_libraries(${BINARY_NAME} PRIVATE flutter)
target_link_libraries(${BINARY_NAME} PRIVATE
  PkgConfig::GTK
  PkgConfig::GIO
  PkgConfig::GDK_PIXBUF
  Threads::Threads
)

if(LIBSECRET_FOUND)
  target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::LIBSECRET)
  target_compile_definitions(${BINARY_NAME} PRIVATE TAMALOCK_HAS_LIBSECRET=1)
else()
  target_compile_definitions(${BINARY_NAME} PRIVATE TAMALOCK_HAS_LIBSECRET=0)
endif()

target_include_directories(${BINARY_NAME} PRIVATE
  "${CMAKE_SOURCE_DIR}"
  "${CMAKE_CURRENT_SOURCE_DIR}"
)
