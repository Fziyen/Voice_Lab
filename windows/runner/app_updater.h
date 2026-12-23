#ifndef RUNNER_APP_UPDATER_H_
#define RUNNER_APP_UPDATER_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>

// Updates the Windows app through WinSparkle, from the list on voicelab.site.
// WinSparkle never checks on its own: the app asks, after the user agreed to it
// or pressed "Check for updates".
class AppUpdater {
 public:
  AppUpdater(flutter::BinaryMessenger* messenger, HWND window);
  ~AppUpdater();

  AppUpdater(const AppUpdater&) = delete;
  AppUpdater& operator=(const AppUpdater&) = delete;

 private:
  bool Start();

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  bool started_ = false;
};

#endif  // RUNNER_APP_UPDATER_H_
