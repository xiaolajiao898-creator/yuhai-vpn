#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

namespace {
constexpr const wchar_t kWindowTitle[] = L"\u5b87\u6d77VPN";
constexpr const wchar_t kWindowClass[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

// 卸载程序用 --quit 调用：请开着的那个 App（可能收在右下角）断开、恢复网络，
// 然后退出，最多等 12 秒。没开着就什么也不做。
int AskRunningAppToQuit() {
  HWND running = ::FindWindowW(kWindowClass, kWindowTitle);
  if (running == nullptr) {
    return EXIT_SUCCESS;
  }
  DWORD pid = 0;
  ::GetWindowThreadProcessId(running, &pid);
  HANDLE process = ::OpenProcess(SYNCHRONIZE, FALSE, pid);
  ::PostMessageW(running, ::RegisterWindowMessageW(kQuitMessage), 0, 0);
  if (process != nullptr) {
    ::WaitForSingleObject(process, 12000);
    ::CloseHandle(process);
  }
  return EXIT_SUCCESS;
}
}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  if (command_line != nullptr && ::wcscmp(command_line, L"--quit") == 0) {
    return AskRunningAppToQuit();
  }

  // 同时只开一个：两个窗口一起管同一条隧道会互相打架。
  // 再次双击图标时，把已经开着的那个窗口叫到前面。
  HANDLE instance_lock =
      ::CreateMutexW(nullptr, TRUE, L"Local\\YuhaiVPN.SingleInstance");
  const DWORD lock_error = ::GetLastError();
  if (lock_error == ERROR_ALREADY_EXISTS ||
      (instance_lock == nullptr && lock_error == ERROR_ACCESS_DENIED)) {
    HWND running =
        ::FindWindowW(kWindowClass, kWindowTitle);
    if (running != nullptr) {
      // 可能是最小化了，也可能收在右下角。
      ::ShowWindow(running, ::IsIconic(running) ? SW_RESTORE : SW_SHOW);
      ::SetForegroundWindow(running);
    }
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
  // 左侧导航、连接、线路三栏刚好放下，注册页的三个输入框也不用滚动。
  // 窗口拖窄后会换成和手机一样的界面。
  Win32Window::Size size(1080, 740);
  if (!window.Create(kWindowTitle, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  if (instance_lock != nullptr) {
    ::ReleaseMutex(instance_lock);
    ::CloseHandle(instance_lock);
  }
  return EXIT_SUCCESS;
}
