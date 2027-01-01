// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

#include "../../native/command_line.h"
#include "my_application.h"

int main(int argc, char** argv) {
  if (auto status = command_line::Answer({argv + 1, argv + argc})) {
    return *status;
  }
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
