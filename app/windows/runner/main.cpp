#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "remote_firewall.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Elevated copy started by RequestRemoteFirewallRule. It never opens a window.
  if (command_line && ::wcscmp(command_line, kAllowRemoteFlag) == 0) {
    if (FAILED(::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED))) {
      return EXIT_FAILURE;
    }
    const bool added = AddRemoteFirewallRule();
    ::CoUninitialize();
    return added ? EXIT_SUCCESS : EXIT_FAILURE;
  }

  // Only one copy runs at a time. A second launch, for example from a
  // spytify:// link, hands its link to the running window and exits.
  HANDLE instance_mutex =
      ::CreateMutexW(nullptr, FALSE, L"Local\\SpytifySingleInstance");
  if (instance_mutex && ::GetLastError() == ERROR_ALREADY_EXISTS &&
      FlutterWindow::ForwardToRunningInstance()) {
    return EXIT_SUCCESS;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(80, 48);
  // Create() shrinks this to the work area on smaller screens.
  Win32Window::Size size(1440, 900);
  if (!window.Create(L"Spytify", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
