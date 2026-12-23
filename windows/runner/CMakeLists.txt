cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# WinSparkle, which updates the app. The hash pins the official release.
include(FetchContent)
if(POLICY CMP0135)
  cmake_policy(SET CMP0135 NEW)
endif()
FetchContent_Declare(winsparkle
  URL "https://github.com/vslavik/winsparkle/releases/download/v0.9.4/WinSparkle-0.9.4.zip"
  URL_HASH SHA256=6037df37fc263bd1650a1c4949681a9d40ffe991d01f35892a406cb5d103c976
)
FetchContent_MakeAvailable(winsparkle)
file(GLOB WINSPARKLE_DIR "${winsparkle_SOURCE_DIR}/WinSparkle-*")
if(NOT WINSPARKLE_DIR)
  set(WINSPARKLE_DIR "${winsparkle_SOURCE_DIR}")
endif()
# The app's folder is only known one level up, which copies this there.
set(WINSPARKLE_DLL "${WINSPARKLE_DIR}/x64/Release/WinSparkle.dll" PARENT_SCOPE)

add_executable(${BINARY_NAME} WIN32
  "app_updater.cpp"
  "flutter_window.cpp"
  "main.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

apply_standard_settings(${BINARY_NAME})

target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE "dwmapi.lib")
target_link_libraries(${BINARY_NAME} PRIVATE "${WINSPARKLE_DIR}/x64/Release/WinSparkle.lib")
target_include_directories(${BINARY_NAME} PRIVATE "${WINSPARKLE_DIR}/include")
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

add_dependencies(${BINARY_NAME} flutter_assemble)
