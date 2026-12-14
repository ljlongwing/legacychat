#include "win32_window.h"

#include <dwmapi.h>
#include <shellapi.h>
#include <flutter_windows.h>

#include "resource.h"

// Set by main() for --hidden (Start minimized): start in the tray.
bool g_start_hidden = false;

namespace {

// LJ fork: dark title bar when Windows apps use dark mode (as in Flutter's
// current runner template). 20 = DWMWA_USE_IMMERSIVE_DARK_MODE.
constexpr DWORD kDwmUseImmersiveDarkMode = 20;

void UpdateTitleBarTheme(HWND window) {
  DWORD light = 1;
  DWORD size = sizeof(light);
  RegGetValue(HKEY_CURRENT_USER,
              L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
              L"AppsUseLightTheme", RRF_RT_REG_DWORD, nullptr, &light, &size);
  BOOL dark = light == 0;
  DwmSetWindowAttribute(window, kDwmUseImmersiveDarkMode, &dark, sizeof(dark));
}

// LJ fork: remember window position/size (incl. which monitor) across runs.
constexpr const wchar_t kPlacementKey[] = L"Software\\FluffyChat-LJ";

// Off until the saved placement is applied, so window creation can't
// overwrite it; off while dragging, to save once at the end.
bool g_save_placement = false;
// The hidden start skipped a saved maximized state; apply it on first show.
static bool g_show_maximized = false;
bool g_in_size_move = false;

void SaveWindowPlacement(HWND window) {
  if (!g_save_placement) return;
  WINDOWPLACEMENT wp = {sizeof(wp)};
  if (!GetWindowPlacement(window, &wp)) return;
  RegSetKeyValue(HKEY_CURRENT_USER, kPlacementKey, L"WindowPlacement",
                 REG_BINARY, &wp, sizeof(wp));
}

void RestoreWindowPlacement(HWND window) {
  WINDOWPLACEMENT wp = {};
  DWORD size = sizeof(wp);
  if (RegGetValue(HKEY_CURRENT_USER, kPlacementKey, L"WindowPlacement",
                  RRF_RT_REG_BINARY, nullptr, &wp, &size) != ERROR_SUCCESS ||
      size != sizeof(wp) || wp.length != sizeof(wp)) {
    return;
  }
  // Skip if that monitor is gone, so the window never opens off-screen.
  if (MonitorFromRect(&wp.rcNormalPosition, MONITOR_DEFAULTTONULL) == nullptr) {
    return;
  }
  if (g_start_hidden) {
    g_show_maximized = wp.showCmd == SW_SHOWMAXIMIZED;
    wp.showCmd = SW_HIDE;
  } else if (wp.showCmd != SW_SHOWMAXIMIZED) {
    wp.showCmd = SW_SHOWNORMAL;
  }
  SetWindowPlacement(window, &wp);
}

// LJ fork: system tray icon. Closing the window hides it to the tray;
// clicking the icon brings it back, its menu has Open and Quit.
constexpr UINT kTrayMessage = WM_APP + 1;
constexpr UINT kTrayOpen = 1001;
constexpr UINT kTrayQuit = 1002;
const UINT kTaskbarCreated = RegisterWindowMessage(L"TaskbarCreated");

// The icon at the size Windows wants, so it never scales the 32px default
// (the .ico has hand-made small sizes). Shared handles: never destroyed.
HICON AppIcon(int metric) {
  const int size = GetSystemMetrics(metric);
  return static_cast<HICON>(LoadImage(GetModuleHandle(nullptr),
                                      MAKEINTRESOURCE(IDI_APP_ICON), IMAGE_ICON,
                                      size, size, LR_SHARED));
}

constexpr UINT_PTR kIconRefreshTimer = 0x4C43;

// Fresh (non-shared) handles, so the taskbar sees a real change.
void RefreshWindowIcons(HWND window) {
  static HICON big_icon = nullptr, small_icon = nullptr;
  HICON old_big = big_icon, old_small = small_icon;
  auto load = [](int metric) {
    const int size = GetSystemMetrics(metric);
    return static_cast<HICON>(LoadImage(GetModuleHandle(nullptr),
                                        MAKEINTRESOURCE(IDI_APP_ICON),
                                        IMAGE_ICON, size, size, 0));
  };
  big_icon = load(SM_CXICON);
  small_icon = load(SM_CXSMICON);
  SendMessage(window, WM_SETICON, ICON_BIG, reinterpret_cast<LPARAM>(big_icon));
  SendMessage(window, WM_SETICON, ICON_SMALL, reinterpret_cast<LPARAM>(small_icon));
  if (old_big) DestroyIcon(old_big);
  if (old_small) DestroyIcon(old_small);
}

void SetTrayIcon(HWND window, bool add) {
  NOTIFYICONDATA nid = {sizeof(nid)};
  nid.hWnd = window;
  nid.uID = 1;
  if (add) {
    nid.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
    nid.uCallbackMessage = kTrayMessage;
    nid.hIcon = AppIcon(SM_CXSMICON);
    wcscpy_s(nid.szTip, L"LegacyChat");
  }
  Shell_NotifyIcon(add ? NIM_ADD : NIM_DELETE, &nid);
}

void ShowFromTray(HWND window) {
  if (g_show_maximized) {
    g_show_maximized = false;
    ShowWindow(window, SW_SHOWMAXIMIZED);
  } else {
    ShowWindow(window, IsIconic(window) ? SW_RESTORE : SW_SHOW);
  }
  SetForegroundWindow(window);
}

}  // namespace

namespace {

constexpr const wchar_t kWindowClassName[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

// The number of Win32Window objects that currently exist.
static int g_active_window_count = 0;

using EnableNonClientDpiScaling = BOOL __stdcall(HWND hwnd);

// Scale helper to convert logical scaler values to physical using passed in
// scale factor
int Scale(int source, double scale_factor) {
  return static_cast<int>(source * scale_factor);
}

// Dynamically loads the |EnableNonClientDpiScaling| from the User32 module.
// This API is only needed for PerMonitor V1 awareness mode.
void EnableFullDpiSupportIfAvailable(HWND hwnd) {
  HMODULE user32_module = LoadLibraryA("User32.dll");
  if (!user32_module) {
    return;
  }
  auto enable_non_client_dpi_scaling =
      reinterpret_cast<EnableNonClientDpiScaling*>(
          GetProcAddress(user32_module, "EnableNonClientDpiScaling"));
  if (enable_non_client_dpi_scaling != nullptr) {
    enable_non_client_dpi_scaling(hwnd);
    FreeLibrary(user32_module);
  }
}

}  // namespace

// Manages the Win32Window's window class registration.
class WindowClassRegistrar {
 public:
  ~WindowClassRegistrar() = default;

  // Returns the singleton registar instance.
  static WindowClassRegistrar* GetInstance() {
    if (!instance_) {
      instance_ = new WindowClassRegistrar();
    }
    return instance_;
  }

  // Returns the name of the window class, registering the class if it hasn't
  // previously been registered.
  const wchar_t* GetWindowClass();

  // Unregisters the window class. Should only be called if there are no
  // instances of the window.
  void UnregisterWindowClass();

 private:
  WindowClassRegistrar() = default;

  static WindowClassRegistrar* instance_;

  bool class_registered_ = false;
};

WindowClassRegistrar* WindowClassRegistrar::instance_ = nullptr;

const wchar_t* WindowClassRegistrar::GetWindowClass() {
  if (!class_registered_) {
    WNDCLASS window_class{};
    window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
    window_class.lpszClassName = kWindowClassName;
    window_class.style = CS_HREDRAW | CS_VREDRAW;
    window_class.cbClsExtra = 0;
    window_class.cbWndExtra = 0;
    window_class.hInstance = GetModuleHandle(nullptr);
    window_class.hIcon =
        LoadIcon(window_class.hInstance, MAKEINTRESOURCE(IDI_APP_ICON));
    window_class.hbrBackground = 0;
    window_class.lpszMenuName = nullptr;
    window_class.lpfnWndProc = Win32Window::WndProc;
    RegisterClass(&window_class);
    class_registered_ = true;
  }
  return kWindowClassName;
}

void WindowClassRegistrar::UnregisterWindowClass() {
  UnregisterClass(kWindowClassName, nullptr);
  class_registered_ = false;
}

Win32Window::Win32Window() {
  ++g_active_window_count;
}

Win32Window::~Win32Window() {
  --g_active_window_count;
  Destroy();
}

bool Win32Window::CreateAndShow(const std::wstring& title,
                                const Point& origin,
                                const Size& size) {
  Destroy();

  const wchar_t* window_class =
      WindowClassRegistrar::GetInstance()->GetWindowClass();

  const POINT target_point = {static_cast<LONG>(origin.x),
                              static_cast<LONG>(origin.y)};
  HMONITOR monitor = MonitorFromPoint(target_point, MONITOR_DEFAULTTONEAREST);
  UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  double scale_factor = dpi / 96.0;

  HWND window = CreateWindow(
      window_class, title.c_str(),
      WS_OVERLAPPEDWINDOW | (g_start_hidden ? 0 : WS_VISIBLE),
      Scale(origin.x, scale_factor), Scale(origin.y, scale_factor),
      Scale(size.width, scale_factor), Scale(size.height, scale_factor),
      nullptr, nullptr, GetModuleHandle(nullptr), this);

  if (!window) {
    return false;
  }

  UpdateTitleBarTheme(window);
  RestoreWindowPlacement(window);
  g_save_placement = true;
  SetTrayIcon(window, true);
  return OnCreate();
}

// Called by FlutterWindow before plugins see the message: window_manager
// swallows WM_EXITSIZEMOVE, so a drag was never saved.
void Win32Window::TrackPlacement(HWND hwnd, UINT message) {
  switch (message) {
    case WM_ENTERSIZEMOVE:
      g_in_size_move = true;
      break;
    case WM_EXITSIZEMOVE:
      g_in_size_move = false;
      SaveWindowPlacement(hwnd);
      break;
    // Maximize, snap and Win+Shift+Arrow don't go through a drag; save those
    // too (the installer kills the app, so WM_CLOSE never comes).
    case WM_WINDOWPOSCHANGED:
      if (!g_in_size_move && IsWindowVisible(hwnd) && !IsIconic(hwnd)) {
        SaveWindowPlacement(hwnd);
      }
      break;
  }
}

// static
LRESULT CALLBACK Win32Window::WndProc(HWND const window,
                                      UINT const message,
                                      WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  if (message == WM_NCCREATE) {
    auto window_struct = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(window, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(window_struct->lpCreateParams));

    auto that = static_cast<Win32Window*>(window_struct->lpCreateParams);
    EnableFullDpiSupportIfAvailable(window);
    that->window_handle_ = window;
  } else if (Win32Window* that = GetThisFromHandle(window)) {
    if (message == WM_CREATE) {
      // Icons go on before WS_VISIBLE shows the window: Windows 11 23H2
      // keeps a blank taskbar button if they arrive after it exists.
      SendMessage(window, WM_SETICON, ICON_BIG,
                  reinterpret_cast<LPARAM>(AppIcon(SM_CXICON)));
      SendMessage(window, WM_SETICON, ICON_SMALL,
                  reinterpret_cast<LPARAM>(AppIcon(SM_CXSMICON)));
    }
    return that->MessageHandler(window, message, wparam, lparam);
  }

  return DefWindowProc(window, message, wparam, lparam);
}

LRESULT
Win32Window::MessageHandler(HWND hwnd,
                            UINT const message,
                            WPARAM const wparam,
                            LPARAM const lparam) noexcept {
  if (message == kTaskbarCreated) {
    SetTrayIcon(hwnd, true);  // Explorer restarted and dropped the icon.
    return 0;
  }
  switch (message) {

    // The taskbar sometimes draws the button before the icon lookup finishes
    // and leaves it blank until clicked; re-sending the icon a moment after
    // every show makes it redraw.
    case WM_SHOWWINDOW:
      if (wparam) {
        SetTimer(hwnd, kIconRefreshTimer, 1500, nullptr);
      }
      break;

    case WM_TIMER:
      if (wparam == kIconRefreshTimer) {
        KillTimer(hwnd, kIconRefreshTimer);
        RefreshWindowIcons(hwnd);
        return 0;
      }
      break;

    case WM_CLOSE: {
      SaveWindowPlacement(hwnd);
      // Settings → "Close button hides to tray" (CloseToTray, default on).
      DWORD to_tray = 1;
      DWORD size = sizeof(to_tray);
      RegGetValue(HKEY_CURRENT_USER, kPlacementKey, L"CloseToTray",
                  RRF_RT_REG_DWORD, nullptr, &to_tray, &size);
      if (to_tray == 0) {
        DestroyWindow(hwnd);  // same as the tray's Quit
        return 0;
      }
      ShowWindow(hwnd, SW_HIDE);
      return 0;
    }

    case kTrayMessage:
      if (lparam == WM_LBUTTONUP || lparam == WM_LBUTTONDBLCLK) {
        ShowFromTray(hwnd);
      } else if (lparam == WM_RBUTTONUP) {
        HMENU menu = CreatePopupMenu();
        AppendMenu(menu, MF_STRING, kTrayOpen, L"Open LegacyChat");
        AppendMenu(menu, MF_STRING, kTrayQuit, L"Quit");
        POINT cursor;
        GetCursorPos(&cursor);
        SetForegroundWindow(hwnd);  // so the menu closes on outside click
        TrackPopupMenu(menu, TPM_RIGHTBUTTON, cursor.x, cursor.y, 0, hwnd,
                       nullptr);
        DestroyMenu(menu);
      }
      return 0;

    case WM_COMMAND:
      if (LOWORD(wparam) == kTrayOpen) {
        ShowFromTray(hwnd);
        return 0;
      }
      if (LOWORD(wparam) == kTrayQuit) {
        DestroyWindow(hwnd);
        return 0;
      }
      break;

    case WM_DESTROY:
      SetTrayIcon(hwnd, false);
      SaveWindowPlacement(hwnd);
      window_handle_ = nullptr;
      Destroy();
      if (quit_on_close_) {
        PostQuitMessage(0);
      }
      return 0;

    case WM_DPICHANGED: {
      auto newRectSize = reinterpret_cast<RECT*>(lparam);
      LONG newWidth = newRectSize->right - newRectSize->left;
      LONG newHeight = newRectSize->bottom - newRectSize->top;

      SetWindowPos(hwnd, nullptr, newRectSize->left, newRectSize->top, newWidth,
                   newHeight, SWP_NOZORDER | SWP_NOACTIVATE);

      return 0;
    }
    case WM_SIZE: {
      RECT rect = GetClientArea();
      if (child_content_ != nullptr) {
        // Size and position the child window.
        MoveWindow(child_content_, rect.left, rect.top, rect.right - rect.left,
                   rect.bottom - rect.top, TRUE);
      }
      return 0;
    }

    case WM_SETTINGCHANGE:
    case WM_DWMCOLORIZATIONCOLORCHANGED:
      UpdateTitleBarTheme(hwnd);
      break;

    case WM_ACTIVATE:
      if (child_content_ != nullptr) {
        SetFocus(child_content_);
      }
      return 0;
  }

  return DefWindowProc(window_handle_, message, wparam, lparam);
}

void Win32Window::Destroy() {
  OnDestroy();

  if (window_handle_) {
    DestroyWindow(window_handle_);
    window_handle_ = nullptr;
  }
  if (g_active_window_count == 0) {
    WindowClassRegistrar::GetInstance()->UnregisterWindowClass();
  }
}

Win32Window* Win32Window::GetThisFromHandle(HWND const window) noexcept {
  return reinterpret_cast<Win32Window*>(
      GetWindowLongPtr(window, GWLP_USERDATA));
}

void Win32Window::SetChildContent(HWND content) {
  child_content_ = content;
  SetParent(content, window_handle_);
  RECT frame = GetClientArea();

  MoveWindow(content, frame.left, frame.top, frame.right - frame.left,
             frame.bottom - frame.top, true);

  SetFocus(child_content_);
}

RECT Win32Window::GetClientArea() {
  RECT frame;
  GetClientRect(window_handle_, &frame);
  return frame;
}

HWND Win32Window::GetHandle() {
  return window_handle_;
}

void Win32Window::SetQuitOnClose(bool quit_on_close) {
  quit_on_close_ = quit_on_close;
}

bool Win32Window::OnCreate() {
  // No-op; provided for subclasses.
  return true;
}

void Win32Window::OnDestroy() {
  // No-op; provided for subclasses.
}
