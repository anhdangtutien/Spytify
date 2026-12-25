#include "my_application.h"

#include <flutter_linux/flutter_linux.h>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  GtkWindow* window;
  FlMethodChannel* channel;
  // Size to restore when the floating mini player closes.
  int saved_width;
  int saved_height;
  gboolean saved_maximized;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

constexpr int kMiniWidth = 420;
constexpr int kMiniHeight = 124;

// Shows the system file dialog and returns the chosen path, or null.
static FlValue* pick_path(MyApplication* self, GtkFileChooserAction action,
                          const char* title, const char* filter_name,
                          const char* mime_type) {
  g_autoptr(GtkFileChooserNative) dialog = gtk_file_chooser_native_new(
      title, self->window, action, nullptr, nullptr);
  if (mime_type != nullptr) {
    GtkFileFilter* filter = gtk_file_filter_new();
    gtk_file_filter_set_name(filter, filter_name);
    gtk_file_filter_add_mime_type(filter, mime_type);
    gtk_file_chooser_add_filter(GTK_FILE_CHOOSER(dialog), filter);
  }
  if (gtk_native_dialog_run(GTK_NATIVE_DIALOG(dialog)) != GTK_RESPONSE_ACCEPT) {
    return fl_value_new_null();
  }
  g_autofree gchar* path =
      gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(dialog));
  return path != nullptr ? fl_value_new_string(path) : fl_value_new_null();
}

static void enter_mini(MyApplication* self) {
  self->saved_maximized = gtk_window_is_maximized(self->window);
  if (self->saved_maximized) {
    gtk_window_unmaximize(self->window);
  } else {
    gtk_window_get_size(self->window, &self->saved_width, &self->saved_height);
  }
  gtk_window_set_decorated(self->window, FALSE);
  gtk_window_set_keep_above(self->window, TRUE);
  gtk_window_resize(self->window, kMiniWidth, kMiniHeight);
}

static void exit_mini(MyApplication* self) {
  gtk_window_set_keep_above(self->window, FALSE);
  gtk_window_set_decorated(self->window, TRUE);
  gtk_window_resize(self->window, self->saved_width, self->saved_height);
  if (self->saved_maximized) {
    gtk_window_maximize(self->window);
  }
}

static void drag_window(MyApplication* self) {
  GdkSeat* seat = gdk_display_get_default_seat(gdk_display_get_default());
  gint x = 0;
  gint y = 0;
  gdk_device_get_position(gdk_seat_get_pointer(seat), nullptr, &x, &y);
  gtk_window_begin_move_drag(self->window, GDK_BUTTON_PRIMARY, x, y,
                             gtk_get_current_event_time());
}

// Handles the calls made by `lib/platform/win32_bridge.dart`.
static void method_call_cb(FlMethodChannel* channel, FlMethodCall* call,
                           gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  const gchar* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  const bool vi = args != nullptr &&
                  fl_value_get_type(args) == FL_VALUE_TYPE_BOOL &&
                  fl_value_get_bool(args);
  g_autoptr(FlValue) result = nullptr;

  if (strcmp(method, "pickAudioFile") == 0) {
    result = pick_path(self, GTK_FILE_CHOOSER_ACTION_OPEN,
                       vi ? "Chọn file nhạc" : "Choose a music file",
                       vi ? "File nhạc" : "Music files", "audio/*");
  } else if (strcmp(method, "pickImageFile") == 0) {
    result = pick_path(self, GTK_FILE_CHOOSER_ACTION_OPEN,
                       vi ? "Chọn ảnh" : "Choose an image",
                       vi ? "Ảnh" : "Images", "image/*");
  } else if (strcmp(method, "pickFolder") == 0) {
    result = pick_path(self, GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER,
                       vi ? "Chọn thư mục nhạc" : "Choose a music folder",
                       nullptr, nullptr);
  } else if (strcmp(method, "windowEnterFloatingMini") == 0) {
    enter_mini(self);
  } else if (strcmp(method, "windowExitFloatingMini") == 0) {
    exit_mini(self);
  } else if (strcmp(method, "windowDrag") == 0) {
    drag_window(self);
  } else if (strcmp(method, "windowMinimize") == 0 ||
             strcmp(method, "windowHideToTray") == 0) {
    gtk_window_iconify(self->window);
  } else if (strcmp(method, "windowClose") == 0) {
    fl_method_call_respond_success(call, nullptr, nullptr);
    gtk_window_close(self->window);
    return;
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  fl_method_call_respond_success(call, result, nullptr);
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  // A second launch only brings the running window to the front.
  if (self->window != nullptr) {
    gtk_window_present(self->window);
    return;
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;
  self->saved_width = 1440;
  self->saved_height = 900;
  gtk_window_set_default_size(window, self->saved_width, self->saved_height);
  gtk_window_set_title(window, "Spytify");
  g_autofree gchar* exe = g_file_read_link("/proc/self/exe", nullptr);
  if (exe != nullptr) {
    g_autofree gchar* dir = g_path_get_dirname(exe);
    g_autofree gchar* icon =
        g_build_filename(dir, "data", "spytify.png", nullptr);
    gtk_window_set_icon_from_file(window, icon, nullptr);
  }

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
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
  self->channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "spytify/platform", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->channel, method_call_cb,
                                            self, nullptr);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::open: a `spytify://` link opened while the app runs.
static void my_application_open(GApplication* application, GFile** files,
                                gint n_files, const gchar* hint) {
  MyApplication* self = MY_APPLICATION(application);
  g_application_activate(application);
  for (gint i = 0; i < n_files && self->channel != nullptr; i++) {
    g_autofree gchar* uri = g_file_get_uri(files[i]);
    g_autoptr(FlValue) link = fl_value_new_string(uri);
    fl_method_channel_invoke_method(self->channel, "openLink", link, nullptr,
                                    nullptr, nullptr);
  }
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  const char* link = self->dart_entrypoint_arguments[0];
  if (g_application_get_is_remote(application) && link != nullptr &&
      g_str_has_prefix(link, "spytify://")) {
    // The running copy opens the link; this one exits.
    g_autoptr(GFile) file = g_file_new_for_uri(link);
    GFile* files[] = {file};
    g_application_open(application, files, 1, "");
  } else {
    g_application_activate(application);
  }
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_object(&self->channel);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->open = my_application_open;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_HANDLES_OPEN, nullptr));
}
