#include "flutter_window.h"

#include <dwmapi.h>
#include <optional>

#include "flutter/generated_plugin_registrant.h"

#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif

#ifndef DWMWA_WINDOW_CORNER_PREFERENCE
#define DWMWA_WINDOW_CORNER_PREFERENCE 33
#endif

#ifndef DWMWA_BORDER_COLOR
#define DWMWA_BORDER_COLOR 34
#endif

#ifndef DWMWA_CAPTION_COLOR
#define DWMWA_CAPTION_COLOR 35
#endif

#ifndef DWMWA_TEXT_COLOR
#define DWMWA_TEXT_COLOR 36
#endif

namespace {

COLORREF RgbHexToColorRef(uint32_t rgb) {
  BYTE r = static_cast<BYTE>((rgb >> 16) & 0xFF);
  BYTE g = static_cast<BYTE>((rgb >> 8) & 0xFF);
  BYTE b = static_cast<BYTE>(rgb & 0xFF);
  return RGB(r, g, b);
}

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  int len = ::MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                  static_cast<int>(utf8.size()), nullptr, 0);
  if (len <= 0) return std::wstring();
  std::wstring out(static_cast<size_t>(len), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                        static_cast<int>(utf8.size()), out.data(), len);
  return out;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

void FlutterWindow::ApplyTitleBarTheme(bool is_dark, uint32_t caption_rgb,
                                       uint32_t text_rgb) {
  HWND hwnd = GetHandle();
  if (!hwnd) return;
  BOOL dark = is_dark ? TRUE : FALSE;
  ::DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE, &dark,
                          sizeof(dark));
  DWORD corner_pref = 2;  // DWMWCP_ROUND (Windows 11 rounded corners)
  ::DwmSetWindowAttribute(hwnd, DWMWA_WINDOW_CORNER_PREFERENCE, &corner_pref,
                          sizeof(corner_pref));
  COLORREF caption = RgbHexToColorRef(caption_rgb);
  COLORREF text = RgbHexToColorRef(text_rgb);
  ::DwmSetWindowAttribute(hwnd, DWMWA_CAPTION_COLOR, &caption, sizeof(caption));
  ::DwmSetWindowAttribute(hwnd, DWMWA_TEXT_COLOR, &text, sizeof(text));
  COLORREF border = RgbHexToColorRef(is_dark ? 0x16395C : 0xDCD6C8);
  ::DwmSetWindowAttribute(hwnd, DWMWA_BORDER_COLOR, &border, sizeof(border));
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  // Match default Light Prussian Blossom archival paper immediately on launch.
  ApplyTitleBarTheme(false, 0xECE9E1, 0x102A43);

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

  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "rosepdf/window",
          &flutter::StandardMethodCodec::GetInstance());

  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "setTitleBarTheme") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (args) {
            bool is_dark = false;
            uint32_t caption_rgb = 0xECE9E1;
            uint32_t text_rgb = 0x102A43;
            auto it_dark = args->find(flutter::EncodableValue("isDark"));
            if (it_dark != args->end()) {
              if (const auto* b = std::get_if<bool>(&it_dark->second)) {
                is_dark = *b;
              }
            }
            auto it_cap = args->find(flutter::EncodableValue("captionRgb"));
            if (it_cap != args->end()) {
              if (const auto* v = std::get_if<int32_t>(&it_cap->second)) {
                caption_rgb = static_cast<uint32_t>(*v);
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&it_cap->second)) {
                caption_rgb = static_cast<uint32_t>(*v64);
              }
            }
            auto it_txt = args->find(flutter::EncodableValue("textRgb"));
            if (it_txt != args->end()) {
              if (const auto* v = std::get_if<int32_t>(&it_txt->second)) {
                text_rgb = static_cast<uint32_t>(*v);
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&it_txt->second)) {
                text_rgb = static_cast<uint32_t>(*v64);
              }
            }
            ApplyTitleBarTheme(is_dark, caption_rgb, text_rgb);
          }
          result->Success();
        } else if (call.method_name() == "setWindowTitle") {
          if (const auto* title = std::get_if<std::string>(call.arguments())) {
            HWND hwnd = GetHandle();
            if (hwnd) {
              ::SetWindowTextW(hwnd, Utf8ToWide(*title).c_str());
            }
          }
          result->Success();
        } else {
          result->NotImplemented();
        }
      });

  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  window_channel_.reset();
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
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
