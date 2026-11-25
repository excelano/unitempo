// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"

namespace {

flutter::EncodableValue PathsValue(const std::vector<std::string>& paths) {
  flutter::EncodableList list;
  for (const auto& path : paths) {
    list.push_back(flutter::EncodableMap{
        {flutter::EncodableValue("path"), flutter::EncodableValue(path)}});
  }
  return flutter::EncodableValue(list);
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             std::vector<std::string> files)
    : project_(project), pending_(std::move(files)) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());

  files_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(),
      "com.excelano.unitempo/files",
      &flutter::StandardMethodCodec::GetInstance());
  files_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        if (call.method_name() == "take") {
          taken_ = true;
          result->Success(PathsValue(pending_));
          pending_.clear();
        } else {
          result->NotImplemented();
        }
      });

  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  files_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::Open(const std::vector<std::string>& paths) {
  if (paths.empty()) return;
  if (taken_ && files_) {
    files_->InvokeMethod("open",
                         std::make_unique<flutter::EncodableValue>(
                             PathsValue(paths)));
  } else {
    pending_.insert(pending_.end(), paths.begin(), paths.end());
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_COPYDATA) {
    const auto* data = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
    if (data->dwData == kOpenFilesMessage) {
      std::vector<std::string> paths;
      const char* bytes = static_cast<const char*>(data->lpData);
      std::string current;
      for (DWORD i = 0; i < data->cbData; i++) {
        if (bytes[i] == '\0') {
          if (!current.empty()) paths.push_back(current);
          current.clear();
        } else {
          current.push_back(bytes[i]);
        }
      }
      Open(paths);
      return TRUE;
    }
  }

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
