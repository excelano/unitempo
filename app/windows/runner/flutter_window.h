// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>
#include <string>
#include <vector>

#include "win32_window.h"

inline constexpr ULONG_PTR kOpenFilesMessage = 0x556e6974;

class FlutterWindow : public Win32Window {
 public:
  FlutterWindow(const flutter::DartProject& project,
                std::vector<std::string> files);
  virtual ~FlutterWindow();

 protected:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void Open(const std::vector<std::string>& paths);

  flutter::DartProject project_;
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> files_;
  std::vector<std::string> pending_;
  bool taken_ = false;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
