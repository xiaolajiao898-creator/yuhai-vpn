#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <shellapi.h>

#include <memory>
#include <string>

#include "win32_window.h"

// Posted by `yuhai_vpn.exe --quit`, which the uninstaller runs.
constexpr const wchar_t kQuitMessage[] = L"YuhaiVPN.Quit";

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // "yuhai/window": title-bar colours and hiding secrets from screen capture.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_channel_;

  void HandleWindowCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  // The icon next to the clock. While the tunnel is up, closing the window
  // only hides it; the icon shows the state and can disconnect or quit.
  bool SetTray(const flutter::EncodableMap& args);
  void ShowTrayIcon();
  void RemoveTrayIcon();
  void ShowTrayMenu(HWND window);
  void HideToTray(HWND window);
  void Reveal(HWND window);
  void AskToQuit(HWND window);

  NOTIFYICONDATAW tray_ = {};
  bool tray_shown_ = false;
  bool keep_running_ = false;
  bool hint_shown_ = false;
  bool hidden_ = false;
  bool asked_from_menu_ = false;
  std::wstring tray_action_;
  const UINT taskbar_created_ = ::RegisterWindowMessageW(L"TaskbarCreated");
  const UINT quit_asked_ = ::RegisterWindowMessageW(kQuitMessage);
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
