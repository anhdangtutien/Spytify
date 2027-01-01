#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <shellapi.h>

#include <memory>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

  // Shows the window of the copy that is already running and passes it the
  // spytify:// link from this process's command line, if there is one. Returns
  // false when no such window is found.
  static bool ForwardToRunningInstance();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void ShowTrayIcon(HWND hwnd);
  void HideTrayIcon();
  // Hides the window and tells the app, so it can mute an open microphone.
  void HideToTray(HWND hwnd);
  void RestoreFromTray(HWND hwnd);
  // Asks the app to open its own menu. Falls back to the Windows one below when
  // the app can't, for example while it is still starting.
  void ShowTrayMenu(HWND hwnd);
  void ShowTrayContextMenu(HWND hwnd);
  void Quit(HWND hwnd);

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Native window controls & file dialogs used by the custom title bar.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      platform_channel_;

  NOTIFYICONDATAW tray_icon_{};
  bool tray_icon_visible_ = false;
  bool minimize_to_tray_ = false;
  bool vietnamese_ = false;
  bool force_exit_ = false;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
