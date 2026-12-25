#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter_windows.h>
#include <windows.h>

#include <algorithm>
#include <cmath>

#include "flutter_window.h"
#include "utils.h"

namespace {

// Computes a centered 2:3 portrait paper-reading window sized to the primary
// monitor's work area (matching an A4 academic paper without awkward horizontal
// empty margins).
void ComputePortraitReadingWindow(Win32Window::Point* out_origin,
                                  Win32Window::Size* out_size) {
  constexpr double kPaperAspect = 0.67;  // ~2:3 portrait reading proportion
  POINT pt{0, 0};
  HMONITOR monitor = ::MonitorFromPoint(pt, MONITOR_DEFAULTTOPRIMARY);
  MONITORINFO mi{};
  mi.cbSize = sizeof(MONITORINFO);

  UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  double scale = dpi > 0 ? (dpi / 96.0) : 1.0;

  if (!::GetMonitorInfo(monitor, &mi)) {
    *out_origin = Win32Window::Point(80, 40);
    *out_size = Win32Window::Size(660, 980);
    return;
  }

  const double work_w = (mi.rcWork.right - mi.rcWork.left) / scale;
  const double work_h = (mi.rcWork.bottom - mi.rcWork.top) / scale;
  const double work_left = mi.rcWork.left / scale;
  const double work_top = mi.rcWork.top / scale;

  const double max_h = std::max(580.0, work_h - 24.0);
  const double target_h = std::clamp(work_h * 0.90, 660.0, std::min(1060.0, max_h));
  const double max_w = std::max(500.0, work_w - 40.0);
  const double target_w =
      std::clamp(std::round(target_h * kPaperAspect), 560.0, std::min(820.0, max_w));

  const int origin_x = std::max(
      0, static_cast<int>(std::round(work_left + (work_w - target_w) * 0.5)));
  const int origin_y = std::max(
      0, static_cast<int>(std::round(work_top + (work_h - target_h) * 0.5)));

  *out_origin = Win32Window::Point(static_cast<unsigned int>(origin_x),
                                   static_cast<unsigned int>(origin_y));
  *out_size = Win32Window::Size(static_cast<unsigned int>(target_w),
                                static_cast<unsigned int>(target_h));
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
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
  Win32Window::Point origin(80, 40);
  Win32Window::Size size(660, 980);
  ComputePortraitReadingWindow(&origin, &size);
  if (!window.Create(L"RosePDF", origin, size)) {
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
