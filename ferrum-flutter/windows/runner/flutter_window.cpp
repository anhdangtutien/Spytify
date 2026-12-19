#include "flutter_window.h"

#include <optional>
#include <string>
#include <wrl/client.h>

#include <shobjidl.h>
#include <windowsx.h>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"
#include <flutter/standard_method_codec.h>

namespace {

constexpr UINT kTrayCallbackMsg = WM_APP + 42;
constexpr UINT kTrayIconId = 1;
constexpr UINT kTrayMenuOpen = 1001;
constexpr UINT kTrayMenuExit = 1002;

RECT g_saved_window_rect{};
bool g_saved_window_rect_valid = false;
bool g_floating_mini = false;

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

std::optional<std::string> ShowNativePicker(HWND owner, int kind) {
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
    dialog->SetTitle(L"Chọn thư mục nhạc");
  } else if (kind == 2) {
    dialog->SetTitle(L"Chọn ảnh đại diện");
    const COMDLG_FILTERSPEC kImageTypes[] = {
        {L"File ảnh", L"*.png;*.jpg;*.jpeg;*.webp;*.bmp;*.gif"},
        {L"Tất cả file", L"*.*"},
    };
    dialog->SetFileTypes(2, kImageTypes);
    dialog->SetFileTypeIndex(1);
  } else {
    dialog->SetTitle(L"Chọn file nhạc");
    const COMDLG_FILTERSPEC kAudioTypes[] = {
        {L"File âm thanh", L"*.mp3;*.flac;*.wav;*.ogg;*.m4a;*.aac;*.opus;*.wma"},
        {L"Tất cả file", L"*.*"},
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
        } else if (method == "windowSetMinimizeToTray") {
          if (const auto* enabled = std::get_if<bool>(call.arguments())) {
            minimize_to_tray_ = *enabled;
          }
          result->Success();
        } else if (method == "windowHideToTray") {
          if (hwnd) {
            ShowTrayIcon(hwnd);
            ShowWindow(hwnd, SW_HIDE);
          }
          result->Success();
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
          const std::optional<std::string> path =
              ShowNativePicker(hwnd, pickerKind);
          if (path.has_value()) {
            result->Success(flutter::EncodableValue(path.value()));
          } else {
            result->Success(flutter::EncodableValue());
          }
        } else if (method == "windowEnterFloatingMini") {
          if (hwnd) {
            GetWindowRect(hwnd, &g_saved_window_rect);
            g_saved_window_rect_valid = true;
            g_floating_mini = true;
            SetWindowPos(hwnd, HWND_TOPMOST, g_saved_window_rect.left,
                         g_saved_window_rect.top, 420, 160, SWP_SHOWWINDOW);
          }
          result->Success();
        } else if (method == "windowExitFloatingMini") {
          if (hwnd) {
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
        } else {
          result->NotImplemented();
        }
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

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
  wcscpy_s(tray_icon_.szTip, L"Spytify Ferrum");
  if (Shell_NotifyIconW(NIM_ADD, &tray_icon_)) {
    tray_icon_visible_ = true;
  }
}

void FlutterWindow::HideTrayIcon() {
  if (!tray_icon_visible_) return;
  Shell_NotifyIconW(NIM_DELETE, &tray_icon_);
  tray_icon_visible_ = false;
}

void FlutterWindow::RestoreFromTray(HWND hwnd) {
  ShowWindow(hwnd, SW_SHOW);
  ShowWindow(hwnd, SW_RESTORE);
  SetForegroundWindow(hwnd);
}

void FlutterWindow::ShowTrayContextMenu(HWND hwnd) {
  HMENU menu = CreatePopupMenu();
  if (!menu) return;
  AppendMenuW(menu, MF_STRING, kTrayMenuOpen, L"M\u1edf Spytify Ferrum");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kTrayMenuExit, L"Tho\u00e1t ho\u00e0n to\u00e0n");
  POINT pt{};
  GetCursorPos(&pt);
  SetForegroundWindow(hwnd);
  const UINT cmd = TrackPopupMenu(
      menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON, pt.x, pt.y, 0,
      hwnd, nullptr);
  DestroyMenu(menu);
  if (cmd == kTrayMenuOpen) {
    RestoreFromTray(hwnd);
  } else if (cmd == kTrayMenuExit) {
    force_exit_ = true;
    HideTrayIcon();
    PostMessage(hwnd, WM_CLOSE, 0, 0);
  }
}

void FlutterWindow::OnDestroy() {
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
    case kTrayCallbackMsg: {
      if (lparam == WM_LBUTTONUP || lparam == WM_LBUTTONDBLCLK) {
        RestoreFromTray(hwnd);
      } else if (lparam == WM_RBUTTONUP || lparam == WM_CONTEXTMENU) {
        ShowTrayContextMenu(hwnd);
      }
      return 0;
    }
    case WM_CLOSE: {
      if (minimize_to_tray_ && !force_exit_) {
        ShowTrayIcon(hwnd);
        ShowWindow(hwnd, SW_HIDE);
        return 0;
      }
      HideTrayIcon();
      break;
    }
    case WM_SYSCOMMAND: {
      if ((wparam & 0xFFF0) == SC_MINIMIZE) {
        ShowTrayIcon(hwnd);
        ShowWindow(hwnd, SW_HIDE);
        return 0;
      }
      break;
    }
    case WM_GETMINMAXINFO: {
      MINMAXINFO* info = reinterpret_cast<MINMAXINFO*>(lparam);
      info->ptMinTrackSize.x = g_floating_mini ? 320 : 1100;
      info->ptMinTrackSize.y = g_floating_mini ? 110 : 700;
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
      return 0;
    }
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
