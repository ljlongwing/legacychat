#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <shobjidl.h>
#include <windows.h>

#include <string>

#include "flutter_window.h"
#include "utils.h"

// Data lives in %APPDATA%\<CompanyName>\<ProductName> (Runner.rc). Builds
// before the LegacyChat rename used chat.fluffy\fluffychat, shared with the
// official FluffyChat: move it once so logins and keys carry over.
static bool MigrateDataFolder() {
  wchar_t appdata[MAX_PATH];
  if (!::GetEnvironmentVariable(L"APPDATA", appdata, MAX_PATH)) return true;
  const std::wstring base(appdata);
  const std::wstring from = base + L"\\chat.fluffy\\fluffychat";
  const std::wstring parent = base + L"\\io.github.ljlongwing";
  const std::wstring to = parent + L"\\LegacyChat";
  if (::GetFileAttributes(to.c_str()) != INVALID_FILE_ATTRIBUTES) return true;
  if (::GetFileAttributes(from.c_str()) == INVALID_FILE_ATTRIBUTES) return true;
  ::CreateDirectory(parent.c_str(), nullptr);
  return ::MoveFileEx(from.c_str(), to.c_str(), 0) != 0;
}

extern bool g_start_hidden;  // win32_window.cpp

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // LJ fork: single instance. A second launch brings back the running
  // window (which may be hidden in the tray) and exits.
  g_start_hidden = command_line && wcsstr(command_line, L"--hidden");
  ::CreateMutex(nullptr, TRUE, L"LegacyChat-single-instance");
  if (::GetLastError() == ERROR_ALREADY_EXISTS) {
    if (HWND existing =
            ::FindWindow(L"FLUTTER_RUNNER_WIN32_WINDOW", L"LegacyChat");
        existing && !g_start_hidden) {
      // Same as the tray's Open (keeps a maximized window maximized).
      ::AllowSetForegroundWindow(ASFW_ANY);
      ::SendMessage(existing, WM_COMMAND, 1001 /* kTrayOpen */, 0);
    }
    return EXIT_SUCCESS;
  }

  // Own taskbar identity (the official FluffyChat uses im.fluffychat.app);
  // must match AppConfig.appId (the notification registration).
  ::SetCurrentProcessExplicitAppUserModelID(L"io.github.ljlongwing.legacychat");

  // Starting without the old data would look like being signed out.
  if (!MigrateDataFolder()) {
    ::MessageBox(nullptr,
                 L"LegacyChat needs to move its data from the old FluffyChat "
                 L"folder, but a file there is in use.\n\nClose FluffyChat "
                 L"(also in the tray) and start LegacyChat again.",
                 L"LegacyChat", MB_OK | MB_ICONINFORMATION);
    return EXIT_FAILURE;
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
  Win32Window::Size size(864, 720);
  if (!window.CreateAndShow(L"LegacyChat", origin, size)) {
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
