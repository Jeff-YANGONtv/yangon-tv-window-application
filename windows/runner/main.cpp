#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

namespace {
constexpr wchar_t kWindowTitle[] = L"Yangon TV";
constexpr int kInitialWidth = 1280;
constexpr int kInitialHeight = 800;
}

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t* command_line, _In_ int show_command) {
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");
  std::vector<std::string> command_line_arguments = GetCommandLineArguments();
  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(kInitialWidth, kInitialHeight);
  if (!window.Create(kWindowTitle, origin, size)) {
    ::CoUninitialize();
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  // Equivalent to Android FLAG_SECURE: ask Windows not to include this HWND in
  // system capture, screenshots, and common recording APIs. This is best effort
  // and may be unavailable on older Windows versions or some capture drivers.
  if (window.GetHandle() != nullptr) {
    ::SetWindowDisplayAffinity(window.GetHandle(), WDA_EXCLUDEFROMCAPTURE);
  }

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
