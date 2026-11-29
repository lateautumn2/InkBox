cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Microsoft Edge WebView2 SDK & WIL (referencing autobcb/webview_win_floating)
set(INKBOX_NUGET_URL https://dist.nuget.org/win-x86-commandline/v5.10.0/nuget.exe)
set(INKBOX_NUGET_SHA256 852b71cc8c8c2d40d09ea49d321ff56fd2397b9d6ea9f96e532530307bbbafd3)
set(INKBOX_WEBVIEW2_VERSION "1.0.1418.22")
set(INKBOX_WIL_VERSION "1.0.220914.1")

find_program(INKBOX_NUGET nuget)
if(NOT INKBOX_NUGET)
  set(INKBOX_NUGET ${CMAKE_BINARY_DIR}/nuget.exe)
  if(NOT EXISTS ${INKBOX_NUGET})
    file(DOWNLOAD ${INKBOX_NUGET_URL} ${INKBOX_NUGET})
  endif()
  file(SHA256 ${INKBOX_NUGET} INKBOX_NUGET_DL_HASH)
  if(NOT INKBOX_NUGET_DL_HASH STREQUAL INKBOX_NUGET_SHA256)
    message(WARNING "WebView2 NuGet SHA256 mismatch; building without bundled WebView2 headers")
    set(INKBOX_NUGET "")
  endif()
endif()

if(INKBOX_NUGET)
  if(NOT EXISTS "${CMAKE_BINARY_DIR}/packages/Microsoft.Web.WebView2/build/native/Microsoft.Web.WebView2.targets")
    execute_process(
      COMMAND ${INKBOX_NUGET} install Microsoft.Windows.ImplementationLibrary -Version ${INKBOX_WIL_VERSION} -ExcludeVersion -OutputDirectory ${CMAKE_BINARY_DIR}/packages
      COMMAND ${INKBOX_NUGET} install Microsoft.Web.WebView2 -Version ${INKBOX_WEBVIEW2_VERSION} -ExcludeVersion -OutputDirectory ${CMAKE_BINARY_DIR}/packages
    )
  endif()
endif()

# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "flutter_window.cpp"
  "main.cpp"
  "source_webview_win.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the build version.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE "dwmapi.lib" "crypt32.lib" "shlwapi.lib")
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

if(INKBOX_NUGET)
  if(EXISTS "${CMAKE_BINARY_DIR}/packages/Microsoft.Web.WebView2/build/native/Microsoft.Web.WebView2.targets")
    target_link_libraries(${BINARY_NAME} PRIVATE "${CMAKE_BINARY_DIR}/packages/Microsoft.Web.WebView2/build/native/Microsoft.Web.WebView2.targets")
  endif()
  if(EXISTS "${CMAKE_BINARY_DIR}/packages/Microsoft.Windows.ImplementationLibrary/build/native/Microsoft.Windows.ImplementationLibrary.targets")
    target_link_libraries(${BINARY_NAME} PRIVATE "${CMAKE_BINARY_DIR}/packages/Microsoft.Windows.ImplementationLibrary/build/native/Microsoft.Windows.ImplementationLibrary.targets")
  endif()
endif()

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)
