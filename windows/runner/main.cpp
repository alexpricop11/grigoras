#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <memory>
#include <algorithm>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  const auto launch_arguments = GetCommandLineArguments();
  const bool alarm_wakeup = std::find(launch_arguments.begin(), launch_arguments.end(), "--alarm-wakeup") != launch_arguments.end();
  // Hold the mutex for the entire process lifetime, before starting Dart or
  // loading user data. A second launch only brings the existing window forward.
  ::SetLastError(ERROR_SUCCESS);
  HANDLE mutex = ::CreateMutexW(nullptr, FALSE, L"Local\\Grigoras.Desktop.Primary.v1");
  const DWORD mutex_status = ::GetLastError();
  if (mutex == nullptr) {
    ::MessageBoxW(nullptr, L"Grigora\u0219 nu poate verifica dac\u0103 aplica\u021bia ruleaz\u0103 deja.",
                  L"Grigora\u0219", MB_OK | MB_ICONERROR);
    return EXIT_FAILURE;
  }
  std::unique_ptr<void, decltype(&::CloseHandle)> instance_guard(mutex, &::CloseHandle);
  if (mutex_status == ERROR_ALREADY_EXISTS) {
    if (alarm_wakeup) return EXIT_SUCCESS;
    ::EnumWindows([](HWND hwnd, LPARAM) -> BOOL {
      if (::GetPropW(hwnd, L"Grigoras.PrimaryWindow") == nullptr) return TRUE;
      ::ShowWindow(hwnd, ::IsIconic(hwnd) ? SW_RESTORE : SW_SHOW);
      ::SetForegroundWindow(hwnd);
      return FALSE;
    }, 0);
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
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"grigoras", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);
  ::SetPropW(window.GetHandle(), L"Grigoras.PrimaryWindow", reinterpret_cast<HANDLE>(1));

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
