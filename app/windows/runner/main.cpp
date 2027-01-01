// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <shellapi.h>

#include <string>
#include <vector>

#include "../../native/command_line.h"
#include "flutter_window.h"
#include "utils.h"

namespace {

std::vector<std::string> OpenedPaths() {
  std::vector<std::string> paths;
  int argc;
  wchar_t** argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  if (argv == nullptr) return paths;
  for (int i = 1; i < argc; i++) {
    wchar_t full[MAX_PATH * 4];
    DWORD length = ::GetFullPathNameW(argv[i], MAX_PATH * 4, full, nullptr);
    paths.push_back(Utf8FromUtf16(
        length > 0 && length < MAX_PATH * 4 ? full : argv[i]));
  }
  ::LocalFree(argv);
  return paths;
}

bool HandToRunningWindow(const std::vector<std::string>& paths) {
  HWND window = nullptr;
  for (int tries = 0; tries < 100 && window == nullptr; tries++) {
    window = ::FindWindowW(kUnitempoWindowClass, nullptr);
    if (window == nullptr) ::Sleep(100);
  }
  if (window == nullptr) return false;
  if (::IsIconic(window)) ::ShowWindow(window, SW_RESTORE);
  ::SetForegroundWindow(window);
  std::string data;
  for (const auto& path : paths) {
    data.append(path);
    data.push_back('\0');
  }
  COPYDATASTRUCT message{kOpenFilesMessage, static_cast<DWORD>(data.size()),
                         data.data()};
  ::SendMessageW(window, WM_COPYDATA, 0,
                 reinterpret_cast<LPARAM>(&message));
  return true;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *, _In_ int show_command) {
  if (auto status = command_line::Answer(GetCommandLineArguments())) {
    return *status;
  }

  std::vector<std::string> paths = OpenedPaths();

  if (::GetEnvironmentVariableW(L"UNITEMPO_NON_UNIQUE", nullptr, 0) == 0) {
    ::CreateMutexW(nullptr, FALSE, L"Local\\com.excelano.unitempo");
    if (::GetLastError() == ERROR_ALREADY_EXISTS &&
        HandToRunningWindow(paths)) {
      return EXIT_SUCCESS;
    }
  }

  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  FlutterWindow window(project, std::move(paths));
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Unitempo", origin, size)) {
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
