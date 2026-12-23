#include "app_updater.h"

#include <flutter/standard_method_codec.h>
#include <winsparkle.h>

#include <string>
#include <variant>

namespace {

constexpr char kFeedUrl[] = "https://www.voicelab.site/updates/windows.xml";
constexpr char kPublicKey[] = "m5SnoLS5m9mrPS4T2/xtk/tMLp8vZYNg7xnzMlmlcJs=";

#define WIDEN_(text) L##text
#define WIDEN(text) WIDEN_(text)
#define TEXT_OF_(value) #value
#define TEXT_OF(value) TEXT_OF_(value)

constexpr wchar_t kVersion[] = WIDEN(TEXT_OF(FLUTTER_VERSION_MAJOR)) L"."
    WIDEN(TEXT_OF(FLUTTER_VERSION_MINOR)) L"."
    WIDEN(TEXT_OF(FLUTTER_VERSION_PATCH));
constexpr wchar_t kBuild[] = WIDEN(TEXT_OF(FLUTTER_VERSION_BUILD));

// WinSparkle calls back on its own threads, so they only post to this window.
HWND g_window = nullptr;

int __cdecl CanShutDown() { return TRUE; }

void __cdecl ShutDown() { ::PostMessage(g_window, WM_CLOSE, 0, 0); }

// Installs the downloaded .msi with only a progress bar, since the user already
// agreed to the update, and has it open Voice Lab again afterwards.
int __cdecl RunInstaller(const wchar_t* installer) {
  wchar_t folder[MAX_PATH];
  const UINT length = ::GetSystemDirectoryW(folder, MAX_PATH);
  if (length == 0 || length >= MAX_PATH) return WINSPARKLE_RETURN_ERROR;
  const std::wstring program = std::wstring(folder) + L"\\msiexec.exe";
  std::wstring command = L"\"" + program + L"\" /i \"" + installer +
                         L"\" /passive /norestart OPENAFTERUPDATE=1";

  STARTUPINFOW startup = {};
  startup.cb = sizeof(startup);
  PROCESS_INFORMATION process = {};
  if (!::CreateProcessW(program.c_str(), command.data(), nullptr, nullptr,
                        FALSE, 0, nullptr, folder, &startup, &process)) {
    return WINSPARKLE_RETURN_ERROR;
  }
  ::CloseHandle(process.hThread);
  ::CloseHandle(process.hProcess);
  return 1;
}

}  // namespace

AppUpdater::AppUpdater(flutter::BinaryMessenger* messenger, HWND window) {
  g_window = window;
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "voice_lab/updates",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() != "check") {
      result->NotImplemented();
      return;
    }
    if (!Start()) {
      result->Error("updater", "The updater could not start.");
      return;
    }
    // A quiet check only shows something when there is an update.
    const auto* quietly = std::get_if<bool>(call.arguments());
    if (quietly && *quietly) {
      win_sparkle_check_update_without_ui();
    } else {
      win_sparkle_check_update_with_ui();
    }
    result->Success();
  });
}

AppUpdater::~AppUpdater() {
  if (started_) win_sparkle_cleanup();
}

bool AppUpdater::Start() {
  if (started_) return true;
  // Without a valid key WinSparkle would accept unsigned updates.
  if (!win_sparkle_set_eddsa_public_key(kPublicKey)) return false;
  win_sparkle_set_appcast_url(kFeedUrl);
  win_sparkle_set_app_details(L"Voice Lab", L"Voice Lab", kVersion);
  win_sparkle_set_app_build_version(kBuild);
  win_sparkle_set_automatic_check_for_updates(0);
  win_sparkle_set_can_shutdown_callback(CanShutDown);
  win_sparkle_set_shutdown_request_callback(ShutDown);
  win_sparkle_set_user_run_installer_callback(RunInstaller);
  win_sparkle_init();
  started_ = true;
  return true;
}
