// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

#include "my_application.h"

#include <flutter_linux/flutter_linux.h>

#include "flutter/generated_plugin_registrant.h"

// The channel that hands opened invitation files to Dart. "take" returns
// the files opened so far, each as {"path": ...}, and from then on each
// later file arrives as an "open" call with the same list.
static constexpr char kFilesChannel[] = "com.excelano.unitempo/files";

struct _MyApplication {
  GtkApplication parent_instance;
  GtkWindow* window;
  FlMethodChannel* files;
  // Paths opened before Dart asked for them.
  GPtrArray* pending;
  gboolean dart_ready;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static FlValue* paths_value(GPtrArray* paths) {
  FlValue* list = fl_value_new_list();
  for (guint i = 0; i < paths->len; i++) {
    FlValue* item = fl_value_new_map();
    fl_value_set_string_take(
        item, "path",
        fl_value_new_string(static_cast<const char*>(paths->pdata[i])));
    fl_value_append_take(list, item);
  }
  return list;
}

static void files_call_cb(FlMethodChannel* channel,
                          FlMethodCall* method_call,
                          gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  g_autoptr(FlMethodResponse) response = nullptr;
  if (g_strcmp0(fl_method_call_get_name(method_call), "take") == 0) {
    g_autoptr(FlValue) result = paths_value(self->pending);
    g_ptr_array_set_size(self->pending, 0);
    self->dart_ready = TRUE;
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(method_call, response, nullptr);
}

// The desktop's colour scheme, read through the XDG settings portal: GTK 3
// draws the window's title bar dark only when asked for its dark variant.
static void apply_color_scheme(GVariant* value) {
  if (value == nullptr || !g_variant_is_of_type(value, G_VARIANT_TYPE_UINT32)) {
    return;
  }
  GtkSettings* settings = gtk_settings_get_default();
  g_autofree gchar* theme = nullptr;
  g_object_get(settings, "gtk-theme-name", &theme, nullptr);
  if (theme != nullptr && g_str_has_suffix(theme, "-dark")) {
    g_autofree gchar* light =
        g_strndup(theme, strlen(theme) - strlen("-dark"));
    g_object_set(settings, "gtk-theme-name", light, nullptr);
  }
  g_object_set(settings, "gtk-application-prefer-dark-theme",
               g_variant_get_uint32(value) == 1, nullptr);
}

static void color_scheme_changed_cb(GDBusConnection* connection,
                                    const gchar* sender,
                                    const gchar* path,
                                    const gchar* interface,
                                    const gchar* signal,
                                    GVariant* parameters,
                                    gpointer user_data) {
  const gchar* name_space = nullptr;
  const gchar* key = nullptr;
  g_autoptr(GVariant) value = nullptr;
  g_variant_get(parameters, "(&s&sv)", &name_space, &key, &value);
  if (g_strcmp0(name_space, "org.freedesktop.appearance") == 0 &&
      g_strcmp0(key, "color-scheme") == 0) {
    apply_color_scheme(value);
  }
}

static void follow_color_scheme() {
  GDBusConnection* bus = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
  if (bus == nullptr) return;
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
      bus, "org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop",
      "org.freedesktop.portal.Settings", "ReadOne",
      g_variant_new("(ss)", "org.freedesktop.appearance", "color-scheme"),
      G_VARIANT_TYPE("(v)"), G_DBUS_CALL_FLAGS_NONE, 1000, nullptr, nullptr);
  if (reply != nullptr) {
    g_autoptr(GVariant) value = nullptr;
    g_variant_get(reply, "(v)", &value);
    apply_color_scheme(value);
  }
  g_dbus_connection_signal_subscribe(
      bus, "org.freedesktop.portal.Desktop", "org.freedesktop.portal.Settings",
      "SettingChanged", "/org/freedesktop/portal/desktop", nullptr,
      G_DBUS_SIGNAL_FLAGS_NONE, color_scheme_changed_cb, nullptr, nullptr);
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate: opens the window, or brings the open
// one to the front when Unitempo is started again.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  if (self->window != nullptr) {
    gtk_window_present(self->window);
    return;
  }

  follow_color_scheme();
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;
  gtk_window_set_default_size(window, 1280, 720);
  gtk_window_set_title(window, "Unitempo");
  g_autofree gchar* exe = g_file_read_link("/proc/self/exe", nullptr);
  g_autofree gchar* dir = exe != nullptr ? g_path_get_dirname(exe) : nullptr;
  g_autofree gchar* icon =
      dir != nullptr
          ? g_build_filename(dir, "data", "com.excelano.unitempo.png", nullptr)
          : nullptr;
  if (icon == nullptr ||
      !gtk_window_set_icon_from_file(window, icon, nullptr)) {
    gtk_window_set_icon_name(window, "com.excelano.unitempo");
  }

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->files = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)), kFilesChannel,
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->files, files_call_cb, self,
                                            nullptr);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::open: files opened with Unitempo, in this
// process or handed over by a second one started to open them.
static void my_application_open(GApplication* application,
                                GFile** files,
                                gint n_files,
                                const gchar* hint) {
  MyApplication* self = MY_APPLICATION(application);
  g_autoptr(GPtrArray) opened = g_ptr_array_new_with_free_func(g_free);
  for (gint i = 0; i < n_files; i++) {
    gchar* path = g_file_get_path(files[i]);
    if (path != nullptr) g_ptr_array_add(opened, path);
  }
  my_application_activate(application);
  if (self->dart_ready) {
    g_autoptr(FlValue) args = paths_value(opened);
    fl_method_channel_invoke_method(self->files, "open", args, nullptr,
                                    nullptr, nullptr);
  } else {
    for (guint i = 0; i < opened->len; i++) {
      g_ptr_array_add(self->pending,
                      g_strdup(static_cast<const char*>(opened->pdata[i])));
    }
  }
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_object(&self->files);
  g_clear_pointer(&self->pending, g_ptr_array_unref);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->open = my_application_open;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {
  self->pending = g_ptr_array_new_with_free_func(g_free);
}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file.
  g_set_prgname(APPLICATION_ID);

  // One Unitempo per session, so a file opened while it runs goes to its
  // window. UNITEMPO_NON_UNIQUE runs a separate copy, as the headless test
  // runs beside a desktop one do.
  GApplicationFlags flags = G_APPLICATION_HANDLES_OPEN;
  if (g_getenv("UNITEMPO_NON_UNIQUE") != nullptr) {
    flags = static_cast<GApplicationFlags>(flags | G_APPLICATION_NON_UNIQUE);
  }
  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     flags, nullptr));
}
