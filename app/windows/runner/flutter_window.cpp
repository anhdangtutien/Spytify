#include "flutter_window.h"

#include <optional>
#include <string>
#include <wrl/client.h>

#include <flutter_windows.h>
#include <mmsystem.h>
#include <shobjidl.h>
#include <windowsx.h>

#include "flutter/generated_plugin_registrant.h"
#include "remote_firewall.h"
#include "resource.h"
#include "utils.h"
#include <flutter/method_result_functions.h>
#include <flutter/standard_method_codec.h>

namespace {

constexpr UINT kTrayCallbackMsg = WM_APP + 42;
constexpr UINT kTrayIconId = 1;
constexpr UINT kTrayMenuOpen = 1001;
constexpr UINT kTrayMenuExit = 1002;
constexpr UINT kTrayMenuTogglePause = 1003;
constexpr UINT kTrayMenuPrev = 1004;
constexpr UINT kTrayMenuNext = 1005;

// Marks a WM_COPYDATA message as a link from a second launch of this app.
constexpr ULONG_PTR kOpenLinkMagic = 0x53505931;
constexpr DWORD kMaxLinkBytes = 4096;

RECT g_saved_window_rect{};
bool g_saved_window_rect_valid = false;
bool g_floating_mini = false;
POINT g_mini_position{};
bool g_mini_position_valid = false;

// Size of the pinned player in physical pixels. Keep in step with
// kMiniPlayerSize in lib/widgets/mini_player.dart.
SIZE MiniPlayerSize(HMONITOR monitor) {
  const int dpi = static_cast<int>(FlutterDesktopGetDpiForMonitor(monitor));
  return SIZE{MulDiv(420, dpi, 96), MulDiv(124, dpi, 96)};
}

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) {
    return std::string();
  }
  const int size = WideCharToMultiByte(CP_UTF8, 0, wide.data(),
                                       static_cast<int>(wide.size()), nullptr,
                                       0, nullptr, nullptr);
  if (size <= 0) {
    return std::string();
  }
  std::string out(static_cast<size_t>(size), '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()),
                      out.data(), size, nullptr, nullptr);
  return out;
}

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) {
    return std::wstring();
  }
  const int size = MultiByteToWideChar(CP_UTF8, 0, utf8.data(),
                                       static_cast<int>(utf8.size()), nullptr,
                                       0);
  if (size <= 0) {
    return std::wstring();
  }
  std::wstring out(static_cast<size_t>(size), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                      out.data(), size);
  return out;
}

std::optional<std::string> ShowNativePicker(HWND owner, int kind,
                                            bool vietnamese) {
  Microsoft::WRL::ComPtr<IFileOpenDialog> dialog;
  if (FAILED(CoCreateInstance(CLSID_FileOpenDialog, nullptr,
                              CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dialog)))) {
    return std::nullopt;
  }
  DWORD options = 0;
  if (FAILED(dialog->GetOptions(&options))) {
    return std::nullopt;
  }
  options |= FOS_FORCEFILESYSTEM | FOS_PATHMUSTEXIST;
  const bool folder = kind == 0;
  if (folder) {
    options |= FOS_PICKFOLDERS;
  } else {
    options |= FOS_FILEMUSTEXIST;
  }
  dialog->SetOptions(options);
  if (folder) {
    dialog->SetTitle(vietnamese ? L"Chọn thư mục nhạc" : L"Choose a music folder");
  } else if (kind == 2) {
    dialog->SetTitle(vietnamese ? L"Chọn ảnh" : L"Choose a picture");
    const COMDLG_FILTERSPEC kImageTypes[] = {
        {vietnamese ? L"File ảnh" : L"Pictures", L"*.png;*.jpg;*.jpeg;*.webp;*.bmp;*.gif"},
        {vietnamese ? L"Tất cả file" : L"All files", L"*.*"},
    };
    dialog->SetFileTypes(2, kImageTypes);
    dialog->SetFileTypeIndex(1);
  } else {
    dialog->SetTitle(vietnamese ? L"Chọn file nhạc" : L"Choose a music file");
    const COMDLG_FILTERSPEC kAudioTypes[] = {
        {vietnamese ? L"File âm thanh" : L"Audio files", L"*.mp3;*.flac;*.wav;*.ogg;*.m4a;*.aac;*.opus;*.wma;*.mp4"},
        {vietnamese ? L"Tất cả file" : L"All files", L"*.*"},
    };
    dialog->SetFileTypes(2, kAudioTypes);
    dialog->SetFileTypeIndex(1);
  }
  if (FAILED(dialog->Show(owner))) {
    return std::nullopt;
  }
  Microsoft::WRL::ComPtr<IShellItem> item;
  if (FAILED(dialog->GetResult(&item)) || !item) {
    return std::nullopt;
  }
  PWSTR raw_path = nullptr;
  if (FAILED(item->GetDisplayName(SIGDN_FILESYSPATH, &raw_path)) ||
      raw_path == nullptr) {
    return std::nullopt;
  }
  std::wstring path(raw_path);
  CoTaskMemFree(raw_path);
  return WideToUtf8(path);
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::ForwardToRunningInstance() {
  // The first copy may still be creating its window.
  HWND target = nullptr;
  for (int attempt = 0; attempt < 20 && !target; ++attempt) {
    if (attempt > 0) Sleep(100);
    target = FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"Spytify");
  }
  if (!target) {
    return false;
  }

  std::string link;
  for (const std::string& argument : GetCommandLineArguments()) {
    if (argument.rfind("spytify://", 0) == 0 &&
        argument.size() <= kMaxLinkBytes) {
      link = argument;
      break;
    }
  }

  DWORD process_id = 0;
  GetWindowThreadProcessId(target, &process_id);
  AllowSetForegroundWindow(process_id);

  COPYDATASTRUCT data{};
  data.dwData = kOpenLinkMagic;
  data.cbData = static_cast<DWORD>(link.size());
  data.lpData = link.empty() ? nullptr : link.data();
  SendMessageTimeoutW(target, WM_COPYDATA, 0, reinterpret_cast<LPARAM>(&data),
                      SMTO_ABORTIFHUNG, 5000, nullptr);
  return true;
}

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
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  platform_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "spytify/platform",
          &flutter::StandardMethodCodec::GetInstance());
  platform_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& method = call.method_name();
        HWND hwnd = GetHandle();
        if (method == "windowDrag") {
          if (hwnd) {
            ReleaseCapture();
            PostMessage(hwnd, WM_SYSCOMMAND, SC_MOVE | 0x0002, 0);
          }
          result->Success();
        } else if (method == "windowStartResize") {
          if (hwnd && !IsZoomed(hwnd)) {
            WPARAM hit = 0;
            if (const auto* edge =
                    std::get_if<std::string>(call.arguments())) {
              if (*edge == "left") hit = HTLEFT;
              else if (*edge == "right") hit = HTRIGHT;
              else if (*edge == "top") hit = HTTOP;
              else if (*edge == "bottom") hit = HTBOTTOM;
              else if (*edge == "topLeft") hit = HTTOPLEFT;
              else if (*edge == "topRight") hit = HTTOPRIGHT;
              else if (*edge == "bottomLeft") hit = HTBOTTOMLEFT;
              else if (*edge == "bottomRight") hit = HTBOTTOMRIGHT;
            }
            if (hit != 0) {
              ReleaseCapture();
              PostMessage(hwnd, WM_NCLBUTTONDOWN, hit, 0);
            }
          }
          result->Success();
        } else if (method == "windowMinimize") {
          if (hwnd) {
            ShowWindow(hwnd, SW_MINIMIZE);
          }
          result->Success();
        } else if (method == "setLanguage") {
          const bool* vietnamese = std::get_if<bool>(call.arguments());
          vietnamese_ = vietnamese != nullptr && *vietnamese;
          result->Success();
        } else if (method == "windowSetMinimizeToTray") {
          if (const auto* enabled = std::get_if<bool>(call.arguments())) {
            minimize_to_tray_ = *enabled;
          }
          result->Success();
        } else if (method == "windowHideToTray") {
          if (hwnd) {
            HideToTray(hwnd);
          }
          result->Success();
        } else if (method == "windowShow") {
          if (hwnd) {
            RestoreFromTray(hwnd);
          }
          result->Success();
        } else if (method == "windowQuit") {
          result->Success();
          if (hwnd) {
            Quit(hwnd);
          }
        } else if (method == "windowToggleMaximize") {
          if (hwnd) {
            if (IsZoomed(hwnd)) {
              ShowWindow(hwnd, SW_RESTORE);
            } else {
              ShowWindow(hwnd, SW_MAXIMIZE);
            }
          }
          result->Success(flutter::EncodableValue(hwnd && IsZoomed(hwnd) != 0));
        } else if (method == "windowIsMaximized") {
          result->Success(flutter::EncodableValue(hwnd && IsZoomed(hwnd) != 0));
        } else if (method == "windowClose") {
          if (hwnd) {
            PostMessage(hwnd, WM_CLOSE, 0, 0);
          }
          result->Success();
        } else if (method == "pickAudioFile" || method == "pickFolder" ||
                   method == "pickImageFile") {
          const int pickerKind = method == "pickFolder" ? 0
                                 : method == "pickImageFile" ? 2
                                                              : 1;
          const bool* vietnamese = std::get_if<bool>(call.arguments());
          const std::optional<std::string> path = ShowNativePicker(
              hwnd, pickerKind, vietnamese != nullptr && *vietnamese);
          if (path.has_value()) {
            result->Success(flutter::EncodableValue(path.value()));
          } else {
            result->Success(flutter::EncodableValue());
          }
        } else if (method == "windowEnterFloatingMini") {
          if (hwnd) {
            if (IsZoomed(hwnd)) {
              ShowWindow(hwnd, SW_RESTORE);
            }
            GetWindowRect(hwnd, &g_saved_window_rect);
            g_saved_window_rect_valid = true;
            g_floating_mini = true;
            // Return to where the player was left, unless that screen is gone.
            HMONITOR monitor =
                g_mini_position_valid
                    ? MonitorFromPoint(g_mini_position, MONITOR_DEFAULTTONULL)
                    : nullptr;
            const bool reuse_position = monitor != nullptr;
            if (!monitor) {
              monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
            }
            const SIZE size = MiniPlayerSize(monitor);
            MONITORINFO monitor_info{};
            monitor_info.cbSize = sizeof(monitor_info);
            GetMonitorInfo(monitor, &monitor_info);
            const RECT& work = monitor_info.rcWork;
            const int margin = size.cy / 5;
            POINT origin{work.right - size.cx - margin,
                         work.bottom - size.cy - margin};
            if (reuse_position) {
              origin = g_mini_position;
            }
            SetWindowPos(hwnd, HWND_TOPMOST, origin.x, origin.y, size.cx,
                         size.cy, SWP_SHOWWINDOW);
          }
          result->Success();
        } else if (method == "windowExitFloatingMini") {
          if (hwnd) {
            RECT mini_rect{};
            if (g_floating_mini && GetWindowRect(hwnd, &mini_rect)) {
              g_mini_position = POINT{mini_rect.left, mini_rect.top};
              g_mini_position_valid = true;
            }
            g_floating_mini = false;
            if (g_saved_window_rect_valid) {
              SetWindowPos(hwnd, HWND_NOTOPMOST, g_saved_window_rect.left,
                           g_saved_window_rect.top,
                           g_saved_window_rect.right - g_saved_window_rect.left,
                           g_saved_window_rect.bottom - g_saved_window_rect.top,
                           SWP_SHOWWINDOW);
            } else {
              SetWindowPos(hwnd, HWND_NOTOPMOST, 0, 0, 0, 0,
                           SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
            }
          }
          result->Success();
        } else if (method == "playWavFile") {
          if (const auto* path = std::get_if<std::string>(call.arguments())) {
            const std::wstring wpath = Utf8ToWide(*path);
            if (!wpath.empty()) {
              PlaySoundW(wpath.c_str(), nullptr,
                         SND_FILENAME | SND_ASYNC | SND_NODEFAULT);
            }
          }
          result->Success();
        } else if (method == "playRingtoneMp3") {
          mciSendStringW(L"stop spytify_ringtone", nullptr, 0, nullptr);
          mciSendStringW(L"close spytify_ringtone", nullptr, 0, nullptr);
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            std::string path_str;
            bool loop = true;
            int volume = 950;
            auto path_it = args->find(flutter::EncodableValue("path"));
            if (path_it != args->end()) {
              if (const auto* s = std::get_if<std::string>(&path_it->second)) {
                path_str = *s;
              }
            }
            auto loop_it = args->find(flutter::EncodableValue("loop"));
            if (loop_it != args->end()) {
              if (const auto* b = std::get_if<bool>(&loop_it->second)) {
                loop = *b;
              }
            }
            auto vol_it = args->find(flutter::EncodableValue("volume"));
            if (vol_it != args->end()) {
              if (const auto* v = std::get_if<int32_t>(&vol_it->second)) {
                volume = *v;
              }
            }
            if (volume < 0) volume = 0;
            if (volume > 1000) volume = 1000;
            const std::wstring wpath = Utf8ToWide(path_str);
            if (!wpath.empty()) {
              const std::wstring open_cmd =
                  L"open \"" + wpath + L"\" type mpegvideo alias spytify_ringtone";
              if (mciSendStringW(open_cmd.c_str(), nullptr, 0, nullptr) == 0) {
                const std::wstring vol_cmd =
                    L"setaudio spytify_ringtone volume to " +
                    std::to_wstring(volume);
                mciSendStringW(vol_cmd.c_str(), nullptr, 0, nullptr);
                const std::wstring play_cmd =
                    loop ? L"play spytify_ringtone repeat"
                         : L"play spytify_ringtone from 0";
                mciSendStringW(play_cmd.c_str(), nullptr, 0, nullptr);
              }
            }
          }
          result->Success();
        } else if (method == "stopRingtoneMp3") {
          mciSendStringW(L"stop spytify_ringtone", nullptr, 0, nullptr);
          mciSendStringW(L"close spytify_ringtone", nullptr, 0, nullptr);
          result->Success();
        } else if (method == "remoteFirewallAllowed") {
          result->Success(flutter::EncodableValue(IsRemoteAllowedByFirewall()));
        } else if (method == "remoteFirewallAllow") {
          result->Success(
              flutter::EncodableValue(RequestRemoteFirewallRule(hwnd)));
        } else {
          result->NotImplemented();
        }
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  if (HWND hwnd = GetHandle()) {
    ShowTrayIcon(hwnd);
  }

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::ShowTrayIcon(HWND hwnd) {
  if (tray_icon_visible_) return;
  ZeroMemory(&tray_icon_, sizeof(tray_icon_));
  tray_icon_.cbSize = sizeof(tray_icon_);
  tray_icon_.hWnd = hwnd;
  tray_icon_.uID = kTrayIconId;
  tray_icon_.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  tray_icon_.uCallbackMessage = kTrayCallbackMsg;
  tray_icon_.hIcon =
      LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  wcscpy_s(tray_icon_.szTip, L"Spytify");
  if (Shell_NotifyIconW(NIM_ADD, &tray_icon_)) {
    tray_icon_visible_ = true;
  }
}

void FlutterWindow::HideTrayIcon() {
  if (!tray_icon_visible_) return;
  Shell_NotifyIconW(NIM_DELETE, &tray_icon_);
  tray_icon_visible_ = false;
}

void FlutterWindow::HideToTray(HWND hwnd) {
  ShowTrayIcon(hwnd);
  ShowWindow(hwnd, SW_HIDE);
  if (platform_channel_) {
    platform_channel_->InvokeMethod(
        "trayAction",
        std::make_unique<flutter::EncodableValue>(std::string("hidden")));
  }
}

void FlutterWindow::RestoreFromTray(HWND hwnd) {
  ShowWindow(hwnd, SW_SHOW);
  if (IsIconic(hwnd)) {
    ShowWindow(hwnd, SW_RESTORE);
  }
  SetForegroundWindow(hwnd);
}

void FlutterWindow::Quit(HWND hwnd) {
  force_exit_ = true;
  HideTrayIcon();
  PostMessage(hwnd, WM_CLOSE, 0, 0);
}

void FlutterWindow::ShowTrayMenu(HWND hwnd) {
  if (!platform_channel_) {
    ShowTrayContextMenu(hwnd);
    return;
  }
  auto fall_back = [this, hwnd]() {
    if (IsWindow(hwnd)) ShowTrayContextMenu(hwnd);
  };
  platform_channel_->InvokeMethod(
      "trayMenu", nullptr,
      std::make_unique<flutter::MethodResultFunctions<flutter::EncodableValue>>(
          [fall_back](const flutter::EncodableValue* opened) {
            const bool* ok = opened ? std::get_if<bool>(opened) : nullptr;
            if (!ok || !*ok) fall_back();
          },
          [fall_back](const std::string&, const std::string&,
                      const flutter::EncodableValue*) { fall_back(); },
          fall_back));
}

void FlutterWindow::ShowTrayContextMenu(HWND hwnd) {
  HMENU menu = CreatePopupMenu();
  if (!menu) return;
  AppendMenuW(menu, MF_STRING, kTrayMenuOpen, vietnamese_ ? L"Hi\u1ec7n Spytify" : L"Open Spytify");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kTrayMenuTogglePause,
              vietnamese_ ? L"T\u1ea1m d\u1eebng / Ph\u00e1t ti\u1ebfp" : L"Pause / Resume");
  AppendMenuW(menu, MF_STRING, kTrayMenuPrev, vietnamese_ ? L"B\u00e0i tr\u01b0\u1edbc \u0111\u00f3" : L"Previous song");
  AppendMenuW(menu, MF_STRING, kTrayMenuNext, vietnamese_ ? L"B\u00e0i ti\u1ebfp theo" : L"Next song");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kTrayMenuExit, vietnamese_ ? L"Tho\u00e1t \u1ee9ng d\u1ee5ng" : L"Quit");
  POINT pt{};
  GetCursorPos(&pt);
  SetForegroundWindow(hwnd);
  const UINT cmd = TrackPopupMenu(
      menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON, pt.x, pt.y, 0,
      hwnd, nullptr);
  PostMessage(hwnd, WM_NULL, 0, 0);
  DestroyMenu(menu);
  if (cmd == kTrayMenuOpen) {
    RestoreFromTray(hwnd);
  } else if (cmd == kTrayMenuTogglePause && platform_channel_) {
    platform_channel_->InvokeMethod(
        "trayAction",
        std::make_unique<flutter::EncodableValue>(std::string("togglePause")));
  } else if (cmd == kTrayMenuPrev && platform_channel_) {
    platform_channel_->InvokeMethod(
        "trayAction",
        std::make_unique<flutter::EncodableValue>(std::string("prev")));
  } else if (cmd == kTrayMenuNext && platform_channel_) {
    platform_channel_->InvokeMethod(
        "trayAction",
        std::make_unique<flutter::EncodableValue>(std::string("next")));
  } else if (cmd == kTrayMenuExit) {
    Quit(hwnd);
  }
}

void FlutterWindow::OnDestroy() {
  mciSendStringW(L"stop spytify_ringtone", nullptr, 0, nullptr);
  mciSendStringW(L"close spytify_ringtone", nullptr, 0, nullptr);
  HideTrayIcon();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Custom frameless caption handling must run before Flutter's message
  // dispatch so the embedder cannot swallow WM_NCCALCSIZE / WM_NCHITTEST.
  if (message == WM_NCCALCSIZE) {
    if (wparam) {
      if (IsZoomed(hwnd)) {
        auto* params = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam);
        const int frame_x =
            GetSystemMetrics(SM_CXSIZEFRAME) +
            GetSystemMetrics(SM_CXPADDEDBORDER);
        const int frame_y =
            GetSystemMetrics(SM_CYSIZEFRAME) +
            GetSystemMetrics(SM_CXPADDEDBORDER);
        params->rgrc[0].left += frame_x;
        params->rgrc[0].right -= frame_x;
        params->rgrc[0].top += frame_y;
        params->rgrc[0].bottom -= frame_y;
      }
      return 0;
    }
  } else if (message == WM_NCHITTEST) {
    POINT pt{GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
    ScreenToClient(hwnd, &pt);
    RECT rc{};
    GetClientRect(hwnd, &rc);
    if (!IsZoomed(hwnd)) {
      constexpr int kResizeBorder = 8;
      const bool left = pt.x < kResizeBorder;
      const bool right = pt.x >= rc.right - kResizeBorder;
      const bool top = pt.y < kResizeBorder;
      const bool bottom = pt.y >= rc.bottom - kResizeBorder;
      if (top && left) return HTTOPLEFT;
      if (top && right) return HTTOPRIGHT;
      if (bottom && left) return HTBOTTOMLEFT;
      if (bottom && right) return HTBOTTOMRIGHT;
      if (left) return HTLEFT;
      if (right) return HTRIGHT;
      if (top) return HTTOP;
      if (bottom) return HTBOTTOM;
    }
    return HTCLIENT;
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_COPYDATA: {
      const auto* data = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
      if (!data || data->dwData != kOpenLinkMagic) {
        break;
      }
      RestoreFromTray(hwnd);
      if (data->lpData && data->cbData > 0 && data->cbData <= kMaxLinkBytes &&
          platform_channel_) {
        platform_channel_->InvokeMethod(
            "openLink",
            std::make_unique<flutter::EncodableValue>(std::string(
                static_cast<const char*>(data->lpData), data->cbData)));
      }
      return TRUE;
    }
    case kTrayCallbackMsg: {
      if (lparam == WM_LBUTTONUP || lparam == WM_LBUTTONDBLCLK) {
        RestoreFromTray(hwnd);
      } else if (lparam == WM_RBUTTONUP || lparam == WM_CONTEXTMENU) {
        ShowTrayMenu(hwnd);
      }
      return 0;
    }
    case WM_CLOSE: {
      if (minimize_to_tray_ && !force_exit_) {
        HideToTray(hwnd);
        return 0;
      }
      HideTrayIcon();
      break;
    }
    case WM_GETMINMAXINFO: {
      MINMAXINFO* info = reinterpret_cast<MINMAXINFO*>(lparam);
      HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
      MONITORINFO monitor_info{};
      monitor_info.cbSize = sizeof(monitor_info);
      if (monitor && GetMonitorInfo(monitor, &monitor_info)) {
        info->ptMaxPosition.x =
            monitor_info.rcWork.left - monitor_info.rcMonitor.left;
        info->ptMaxPosition.y =
            monitor_info.rcWork.top - monitor_info.rcMonitor.top;
        info->ptMaxSize.x =
            monitor_info.rcWork.right - monitor_info.rcWork.left;
        info->ptMaxSize.y =
            monitor_info.rcWork.bottom - monitor_info.rcWork.top;
      }
      if (g_floating_mini) {
        const SIZE size = MiniPlayerSize(monitor);
        info->ptMinTrackSize = POINT{size.cx, size.cy};
        info->ptMaxTrackSize = info->ptMinTrackSize;
      } else {
        // The layout needs 1040 x 640 logical pixels, so scale with the
        // display, but never ask for more than the screen can show.
        const int dpi =
            static_cast<int>(FlutterDesktopGetDpiForMonitor(monitor));
        info->ptMinTrackSize.x = MulDiv(1040, dpi, 96);
        info->ptMinTrackSize.y = MulDiv(640, dpi, 96);
        if (info->ptMaxSize.x > 0 &&
            info->ptMinTrackSize.x > info->ptMaxSize.x) {
          info->ptMinTrackSize.x = info->ptMaxSize.x;
        }
        if (info->ptMaxSize.y > 0 &&
            info->ptMinTrackSize.y > info->ptMaxSize.y) {
          info->ptMinTrackSize.y = info->ptMaxSize.y;
        }
      }
      return 0;
    }
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
