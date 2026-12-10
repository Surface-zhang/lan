#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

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

  // Fall back to the Skia backend. The Impeller OpenGL ES backend was seen
  // to SIGSEGV on this machine while the window sat idle (twice, ~15 min and
  // ~1.5 min in, with no Windows Error Reporting entry). Skia is slower on
  // wide blur effects but has been stable, so stability wins here.
  project.set_impeller_switch(flutter::ImpellerSwitch::Disabled);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);

  // Center the initial window and keep it fully inside the work area:
  // on high-DPI screens the preferred logical size can be larger than the
  // desktop, which used to push the right edge (and the window buttons)
  // off-screen.
  RECT work_area{};
  if (::SystemParametersInfoW(SPI_GETWORKAREA, 0, &work_area, 0)) {
    UINT dpi = ::GetDpiForSystem();
    if (dpi == 0) dpi = 96;
    const double scale = static_cast<double>(dpi) / 96.0;
    const int work_w =
        static_cast<int>((work_area.right - work_area.left) / scale);
    const int work_h =
        static_cast<int>((work_area.bottom - work_area.top) / scale);
    const int max_w = work_w > 16 ? work_w - 16 : work_w;
    const int max_h = work_h > 16 ? work_h - 16 : work_h;
    if (static_cast<int>(size.width) > max_w) {
      size.width = static_cast<unsigned int>(max_w);
    }
    if (static_cast<int>(size.height) > max_h) {
      size.height = static_cast<unsigned int>(max_h);
    }
    const int ox = static_cast<int>(work_area.left / scale) +
                   (work_w - static_cast<int>(size.width)) / 2;
    const int oy = static_cast<int>(work_area.top / scale) +
                   (work_h - static_cast<int>(size.height)) / 2;
    origin.x = static_cast<unsigned int>(ox < 0 ? 0 : ox);
    origin.y = static_cast<unsigned int>(oy < 0 ? 0 : oy);
  }

  if (!window.Create(L"lan", origin, size)) {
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
