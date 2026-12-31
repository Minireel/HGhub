#include "flutter_window.h"

#include <optional>
#include <algorithm>
#include <dwmapi.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"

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

  HWND hwnd = GetHandle();
  MARGINS margins{-1, -1, -1, -1};
  DwmExtendFrameIntoClientArea(hwnd, &margins);
  const int acrylic = 3;  // DWMSBT_TRANSIENTWINDOW
  DwmSetWindowAttribute(hwnd, 38, &acrylic, sizeof(acrylic));
  MONITORINFO monitor{sizeof(MONITORINFO)};
  GetMonitorInfo(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &monitor);
  RECT work = monitor.rcWork;
  int width = std::min<int>(frame.right, work.right - work.left);
  int height = std::min<int>(frame.bottom, work.bottom - work.top);
  SetWindowPos(hwnd, nullptr, (work.left + work.right - width) / 2,
               (work.top + work.bottom - height) / 2, width, height,
               SWP_NOZORDER | SWP_FRAMECHANGED);
  flutter::MethodChannel<flutter::EncodableValue> channel(
      flutter_controller_->engine()->messenger(), "hghub/window",
      &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([this, hwnd](const auto& call, auto result) {
    const auto& name = call.method_name();
    if (name == "waitForWindow") {
      if (IsWindowVisible(hwnd)) {
        result->Success();
      } else {
        shown_ = std::move(result);
      }
      return;
    }
    constexpr auto key = L"Software\\HGhub\\FlutterPreview";
    if (name == "readDark" || name == "dark") {
      DWORD value = 0;
      LSTATUS status;
      if (name == "readDark") {
        DWORD size = sizeof(value);
        status = RegGetValueW(HKEY_CURRENT_USER, key, L"Dark", RRF_RT_REG_DWORD,
                              nullptr, &value, &size);
        if (status == ERROR_FILE_NOT_FOUND) status = ERROR_SUCCESS;
      } else {
        value = std::get<bool>(*call.arguments()) ? 1 : 0;
        status = RegSetKeyValueW(HKEY_CURRENT_USER, key, L"Dark", REG_DWORD,
                                 &value, sizeof(value));
      }
      if (status != ERROR_SUCCESS) {
        result->Error("theme", std::to_string(status));
        return;
      }
      BOOL dark = value != 0;
      DwmSetWindowAttribute(hwnd, 20, &dark, sizeof(dark));
      result->Success(flutter::EncodableValue(dark != FALSE));
      return;
    } else if (name == "close") {
      PostMessage(hwnd, WM_CLOSE, 0, 0);
    } else if (name == "minimize") {
      ShowWindow(hwnd, SW_MINIMIZE);
    } else if (name == "maximize") {
      ShowWindow(hwnd, IsZoomed(hwnd) ? SW_RESTORE : SW_MAXIMIZE);
    } else if (name == "drag" || name == "resize") {
      ReleaseCapture();
      int hit = name == "drag" ? HTCAPTION : std::get<int>(*call.arguments());
      PostMessage(hwnd, WM_NCLBUTTONDOWN, hit, GetMessagePos());
    } else if (name == "fullscreen") {
      fullscreen_ = !fullscreen_;
      if (fullscreen_) {
        placement_.length = sizeof(placement_);
        GetWindowPlacement(hwnd, &placement_);
        MONITORINFO info{sizeof(MONITORINFO)};
        GetMonitorInfo(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &info);
        RECT r = info.rcMonitor;
        SetWindowLong(hwnd, GWL_STYLE, GetWindowLong(hwnd, GWL_STYLE) & ~WS_OVERLAPPEDWINDOW);
        SetWindowPos(hwnd, HWND_TOP, r.left, r.top, r.right-r.left, r.bottom-r.top, SWP_FRAMECHANGED);
      } else {
        SetWindowLong(hwnd, GWL_STYLE, GetWindowLong(hwnd, GWL_STYLE) | (WS_POPUP | WS_THICKFRAME | WS_MINIMIZEBOX | WS_MAXIMIZEBOX));
        SetWindowPlacement(hwnd, &placement_);
        SetWindowPos(hwnd, nullptr, 0, 0, 0, 0, SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER);
      }
    } else {
      result->NotImplemented();
      return;
    }
    result->Success();
  });
  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
    if (shown_) {
      shown_->Success();
      shown_.reset();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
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
    case WM_NCCALCSIZE:
      if (wparam && IsZoomed(hwnd) && !fullscreen_) {
        MONITORINFO info{sizeof(MONITORINFO)};
        GetMonitorInfo(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &info);
        reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam)->rgrc[0] = info.rcWork;
      }
      return 0;
    case WM_GETMINMAXINFO: {
      auto limits = reinterpret_cast<MINMAXINFO*>(lparam);
      int dpi = GetDpiForWindow(hwnd);
      limits->ptMinTrackSize = {MulDiv(850, dpi, 96), MulDiv(550, dpi, 96)};
      return 0;
    }
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
