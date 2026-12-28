#include "flutter_window.h"

#include <algorithm>
#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {

// Windows 10 2004 起才有；旧系统会忽略。
#ifndef WDA_EXCLUDEFROMCAPTURE
#define WDA_EXCLUDEFROMCAPTURE 0x00000011
#endif

// 0xRRGGBB → COLORREF
COLORREF ToColorRef(int32_t rgb) {
  return RGB((rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF);
}

constexpr UINT kTrayMessage = WM_APP + 1;
constexpr UINT_PTR kQuitTimer = 1;
constexpr UINT kMenuOpen = 1;
constexpr UINT kMenuAction = 2;
constexpr UINT kMenuQuit = 3;

std::wstring ToWide(const std::string& text) {
  if (text.empty()) {
    return std::wstring();
  }
  const int size = static_cast<int>(text.size());
  const int length =
      ::MultiByteToWideChar(CP_UTF8, 0, text.data(), size, nullptr, 0);
  std::wstring wide(static_cast<size_t>(length), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, text.data(), size, wide.data(), length);
  return wide;
}

template <size_t N>
void CopyText(wchar_t (&target)[N], const std::wstring& text) {
  const size_t length = std::min(text.size(), N - 1);
  std::copy_n(text.data(), length, target);
  target[length] = L'\0';
}

template <typename T>
const T* Find(const flutter::EncodableMap& map, const char* key) {
  const auto it = map.find(flutter::EncodableValue(key));
  return it == map.end() ? nullptr : std::get_if<T>(&it->second);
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

  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "yuhai/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        HandleWindowCall(call, std::move(result));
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

void FlutterWindow::HandleWindowCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (call.method_name() == "setTheme") {
    const auto* args =
        std::get_if<flutter::EncodableMap>(call.arguments());
    const bool* dark = args ? Find<bool>(*args, "dark") : nullptr;
    const int32_t* bar = args ? Find<int32_t>(*args, "bar") : nullptr;
    const int32_t* text = args ? Find<int32_t>(*args, "text") : nullptr;
    if (!dark || !bar || !text) {
      result->Error("BAD_ARGS", "expected dark, bar, text");
      return;
    }
    SetChrome(*dark, ToColorRef(*bar), ToColorRef(*text));
    result->Success();
  } else if (call.method_name() == "setSecure") {
    // 账户密钥显示期间，截屏和录屏里看不到这个窗口。
    const bool* on = std::get_if<bool>(call.arguments());
    if (!on) {
      result->Error("BAD_ARGS", "expected bool");
      return;
    }
    ::SetWindowDisplayAffinity(GetHandle(),
                               *on ? WDA_EXCLUDEFROMCAPTURE : WDA_NONE);
    result->Success();
  } else if (call.method_name() == "setTray") {
    const auto* args =
        std::get_if<flutter::EncodableMap>(call.arguments());
    if (!args || !SetTray(*args)) {
      result->Error("BAD_ARGS", "expected status, action, on, keep");
      return;
    }
    result->Success();
  } else if (call.method_name() == "show") {
    Reveal(GetHandle());
    result->Success();
  } else if (call.method_name() == "quit") {
    result->Success();
    // 等这次调用收尾再关窗口，关的时候会把 Flutter 引擎一起释放。
    keep_running_ = false;
    ::PostMessageW(GetHandle(), WM_CLOSE, 0, 0);
  } else {
    result->NotImplemented();
  }
}

bool FlutterWindow::SetTray(const flutter::EncodableMap& args) {
  const auto* status = Find<std::string>(args, "status");
  const auto* action = Find<std::string>(args, "action");
  const bool* on = Find<bool>(args, "on");
  const bool* keep = Find<bool>(args, "keep");
  if (!status || !action || !on || !keep) {
    return false;
  }
  tray_action_ = ToWide(*action);
  keep_running_ = *keep;
  tray_.cbSize = sizeof(tray_);
  tray_.hWnd = GetHandle();
  tray_.uID = 1;
  tray_.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  tray_.uCallbackMessage = kTrayMessage;
  tray_.hIcon = static_cast<HICON>(::LoadImageW(
      ::GetModuleHandleW(nullptr),
      MAKEINTRESOURCEW(*on ? IDI_APP_ICON : IDI_TRAY_OFF), IMAGE_ICON,
      ::GetSystemMetrics(SM_CXSMICON), ::GetSystemMetrics(SM_CYSMICON),
      LR_SHARED));
  CopyText(tray_.szTip, L"\u5b87\u6d77VPN\uff1a" + ToWide(*status));
  ShowTrayIcon();
  if (!keep_running_ && hidden_) {
    // 「网络继续受保护」已经不成立，把那条提示收掉。
    NOTIFYICONDATAW hint = tray_;
    hint.uFlags = NIF_INFO;
    ::Shell_NotifyIconW(NIM_MODIFY, &hint);
  }
  // 窗口收着的时候连接自己断了：把窗口放回来，不然用户以为还受着保护。
  // 他自己在菜单里点的断开，就不打扰。
  if (!keep_running_ && hidden_) {
    if (!asked_from_menu_) {
      Reveal(GetHandle());
    }
    asked_from_menu_ = false;
  }
  return true;
}

void FlutterWindow::ShowTrayIcon() {
  if (tray_.hWnd == nullptr) {
    return;
  }
  tray_shown_ =
      ::Shell_NotifyIconW(tray_shown_ ? NIM_MODIFY : NIM_ADD, &tray_) != FALSE;
}

void FlutterWindow::RemoveTrayIcon() {
  if (tray_shown_) {
    ::Shell_NotifyIconW(NIM_DELETE, &tray_);
    tray_shown_ = false;
  }
}

void FlutterWindow::HideToTray(HWND window) {
  ::ShowWindow(window, SW_HIDE);
  hidden_ = true;
  if (hint_shown_) {
    return;
  }
  hint_shown_ = true;
  NOTIFYICONDATAW hint = tray_;
  hint.uFlags = NIF_INFO;
  hint.dwInfoFlags = NIIF_INFO;
  // 宇海VPN 还开着
  CopyText(hint.szInfoTitle, L"\u5b87\u6d77VPN \u8fd8\u5f00\u7740");
  // 网络继续受保护。点右下角的图标能打开，右键可以断开或退出。
  CopyText(hint.szInfo,
           L"\u7f51\u7edc\u7ee7\u7eed\u53d7\u4fdd\u62a4\u3002\u70b9\u53f3"
           L"\u4e0b\u89d2\u7684\u56fe\u6807\u80fd\u6253\u5f00\uff0c\u53f3"
           L"\u952e\u53ef\u4ee5\u65ad\u5f00\u6216\u9000\u51fa\u3002");
  ::Shell_NotifyIconW(NIM_MODIFY, &hint);
}

void FlutterWindow::Reveal(HWND window) {
  hidden_ = false;
  ::ShowWindow(window, ::IsIconic(window) ? SW_RESTORE : SW_SHOW);
  ::SetForegroundWindow(window);
}

void FlutterWindow::ShowTrayMenu(HWND window) {
  HMENU menu = ::CreatePopupMenu();
  if (menu == nullptr) {
    return;
  }
  // 第一行是状态，只看不点。
  ::AppendMenuW(menu, MF_STRING | MF_DISABLED, 0, tray_.szTip);
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  if (!tray_action_.empty()) {
    ::AppendMenuW(menu, MF_STRING, kMenuAction, tray_action_.c_str());
  }
  // 打开窗口
  ::AppendMenuW(menu, MF_STRING, kMenuOpen, L"\u6253\u5f00\u7a97\u53e3");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  // 断开并退出 / 退出
  ::AppendMenuW(menu, MF_STRING, kMenuQuit,
                keep_running_ ? L"\u65ad\u5f00\u5e76\u9000\u51fa"
                              : L"\u9000\u51fa");
  ::SetMenuDefaultItem(menu, kMenuOpen, FALSE);
  POINT at = {};
  ::GetCursorPos(&at);
  // 不先把窗口设成前台，点菜单外面菜单不会消失（Windows 的老规矩）。
  ::SetForegroundWindow(window);
  // 菜单从图标往上展开。
  const UINT picked = static_cast<UINT>(::TrackPopupMenuEx(
      menu,
      TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON | TPM_BOTTOMALIGN,
      at.x, at.y, window, nullptr));
  ::DestroyMenu(menu);
  switch (picked) {
    case kMenuOpen:
      Reveal(window);
      break;
    case kMenuAction:
      asked_from_menu_ = true;
      if (window_channel_) {
        window_channel_->InvokeMethod("trayAction", nullptr);
      }
      break;
    case kMenuQuit:
      AskToQuit(window);
      break;
  }
}

void FlutterWindow::AskToQuit(HWND window) {
  // 先让 App 断开隧道、放开网络，它做完会调 quit。万一它没有回应，8 秒后直接关。
  ::SetTimer(window, kQuitTimer, 8000, nullptr);
  if (window_channel_) {
    window_channel_->InvokeMethod("trayQuit", nullptr);
  }
}

void FlutterWindow::OnDestroy() {
  RemoveTrayIcon();
  window_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // 这几件要赶在 Flutter 前面处理。
  if (message == WM_CLOSE && keep_running_ && tray_shown_) {
    HideToTray(hwnd);
    return 0;
  }
  if (message == taskbar_created_ && taskbar_created_ != 0) {
    // 资源管理器重启过，图标要重新放一次。
    tray_shown_ = false;
    ShowTrayIcon();
    return 0;
  }
  if (message == quit_asked_ && quit_asked_ != 0) {
    // 正在卸载：和菜单里点「断开并退出」一样，先放开网络再关。
    AskToQuit(hwnd);
    return 0;
  }
  switch (message) {
    case kTrayMessage:
      if (lparam == WM_LBUTTONUP || lparam == NIN_BALLOONUSERCLICK) {
        Reveal(hwnd);
      } else if (lparam == WM_RBUTTONUP) {
        ShowTrayMenu(hwnd);
      }
      return 0;
    case WM_TIMER:
      if (wparam == kQuitTimer) {
        ::KillTimer(hwnd, kQuitTimer);
        keep_running_ = false;
        ::PostMessageW(hwnd, WM_CLOSE, 0, 0);
        return 0;
      }
      break;
    case WM_ENDSESSION:
      if (wparam) {
        // 关机，或者安装程序请 App 让位：马上退，不再收进右下角。
        keep_running_ = false;
        RemoveTrayIcon();
        if (lparam & ENDSESSION_CLOSEAPP) {
          ::PostMessageW(hwnd, WM_CLOSE, 0, 0);
        }
      }
      break;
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
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
