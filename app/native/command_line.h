// What is answered on the command line without opening a window.
//
// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

#ifndef COMMAND_LINE_H_
#define COMMAND_LINE_H_

#ifdef _WIN32
#include <windows.h>
#endif

#include <cctype>
#include <cstdio>
#include <filesystem>
#include <optional>
#include <string>
#include <vector>

namespace command_line {

constexpr char kName[] = "unitempo";
constexpr char kHelp[] =
    "schedule meetings across time zones in UTC, in your own calendar\n"
    "\n"
    "Usage: unitempo [FILE]...\n"
    "\n"
    "Options:\n"
    "  -h, --help     Print help\n"
    "  -V, --version  Print version\n";

// The name and the version, without the build number a store counts by.
inline std::string Version() {
  std::string version = FLUTTER_VERSION;
  return std::string(kName) + " " + version.substr(0, version.find('+'));
}

// Print to the terminal. A Windows application has no console to print to
// unless its output is redirected, and shows a message box.
inline void Say(const std::string& text, bool refused) {
#ifdef _WIN32
  HANDLE output =
      ::GetStdHandle(refused ? STD_ERROR_HANDLE : STD_OUTPUT_HANDLE);
  DWORD written = 0;
  if (output == nullptr || output == INVALID_HANDLE_VALUE ||
      !::WriteFile(output, text.data(), static_cast<DWORD>(text.size()),
                   &written, nullptr)) {
    ::MessageBoxA(nullptr, text.c_str(), kName, MB_OK);
  }
#else
  std::fputs(text.c_str(), refused ? stderr : stdout);
#endif
}

// Whether an argument is an option this program does not have: written as one,
// and the name of no file. GLib and GTK read a few of their own, and Windows
// starts a program with -Embedding when its notification is clicked.
inline bool IsUnknownOption(const std::string& argument) {
  if (argument.size() < 2 || argument[0] != '-') return false;
  if (argument[1] != '-' &&
      !std::isalpha(static_cast<unsigned char>(argument[1]))) {
    return false;
  }
  if (argument == "-Embedding" || argument.rfind("--gapplication-", 0) == 0 ||
      argument.rfind("--display", 0) == 0) {
    return false;
  }
  std::error_code error;
  return !std::filesystem::exists(std::filesystem::u8path(argument), error);
}

// Answer --help, --version or an option there is not, with the status to exit
// with. Nothing where a window is to open.
inline std::optional<int> Answer(const std::vector<std::string>& arguments) {
  for (const std::string& argument : arguments) {
    if (argument == "--") return std::nullopt;
    if (argument == "-h" || argument == "--help") {
      Say(Version() + ": " + kHelp, false);
      return 0;
    }
    if (argument == "-V" || argument == "--version") {
      Say(Version() + "\n", false);
      return 0;
    }
    if (IsUnknownOption(argument)) {
      Say(std::string(kName) + ": unknown option " + argument + "\nTry " +
              kName + " --help.\n",
          true);
      return 2;
    }
  }
  return std::nullopt;
}

}  // namespace command_line

#endif  // COMMAND_LINE_H_
