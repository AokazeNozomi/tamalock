#include "my_application.h"

#include <flutter_linux/flutter_linux.h>

#include <cstring>
#include <optional>
#include <string>
#include <thread>
#include <utility>
#include <vector>

#include "flutter/generated_plugin_registrant.h"
#include "platform_bridge/linux_drop_target.h"
#include "platform_bridge/linux_file_portals.h"
#include "platform_bridge/linux_mpris_bridge.h"
#include "platform_bridge/linux_platform_bridge.h"
#include "platform_bridge/linux_privacy_guard.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  GtkWindow* window;
  tamalock::LinuxMprisBridge* mpris_bridge;
  tamalock::LinuxPlatformBridge* platform_bridge;
  tamalock::LinuxDropTarget* drop_target;
  tamalock::LinuxPrivacyGuard* privacy_guard;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static void teardown_bridges(MyApplication* self) {
  // Tear down in strict reverse dependency order so no callback can reach
  // a destroyed platform bridge.
  delete self->privacy_guard;
  self->privacy_guard = nullptr;

  if (self->platform_bridge != nullptr) {
    self->platform_bridge->SetOnSessionLock(nullptr);
  }
  delete self->drop_target;
  self->drop_target = nullptr;

  delete self->mpris_bridge;
  self->mpris_bridge = nullptr;

  delete self->platform_bridge;
  self->platform_bridge = nullptr;
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* /*self*/, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

static void on_window_destroy(GtkWidget* /*widget*/, gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  teardown_bridges(self);
  self->window = nullptr;
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  if (self->window != nullptr) {
    gtk_window_present(self->window);
    return;
  }

  std::thread([]() { tamalock::LinuxFilePortals::PurgeTempStaging(true); })
      .detach();

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;

  gtk_window_set_title(window, "Tamalock");
  gtk_window_set_default_size(window, 1180, 760);

  GdkGeometry min_hints{};
  min_hints.min_width = 420;
  min_hints.min_height = 600;
  gtk_window_set_geometry_hints(window, nullptr, &min_hints, GDK_HINT_MIN_SIZE);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders its first frame.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  g_signal_connect(window, "destroy", G_CALLBACK(on_window_destroy), self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  FlEngine* engine = fl_view_get_engine(view);
  FlBinaryMessenger* messenger = fl_engine_get_binary_messenger(engine);

  self->mpris_bridge = new tamalock::LinuxMprisBridge(
      window, [self](const std::string& command,
                     std::optional<double> position_seconds) {
        if (self->platform_bridge != nullptr) {
          self->platform_bridge->EmitRemoteCommand(command, position_seconds);
        }
      });

  self->platform_bridge =
      new tamalock::LinuxPlatformBridge(messenger, window, self->mpris_bridge);

  self->drop_target =
      new tamalock::LinuxDropTarget(messenger, GTK_WIDGET(view));
  self->platform_bridge->SetOnSessionLock([self](const std::string& box_id) {
    if (self->drop_target == nullptr) return;
    if (box_id.empty()) {
      self->drop_target->CancelAllActiveExternalDrags();
    } else {
      self->drop_target->CancelExternalDragsForBox(box_id);
    }
  });

  self->privacy_guard = new tamalock::LinuxPrivacyGuard([self]() {
    // Synchronously clear MPRIS2 metadata, revoke outgoing drags, and purge
    // ephemeral staging BEFORE notifying Dart so lock screens cannot display
    // sensitive titles and temp staging cannot linger.
    if (self->drop_target != nullptr) {
      self->drop_target->CancelAllActiveExternalDrags();
    }
    if (self->mpris_bridge != nullptr) {
      self->mpris_bridge->ClearNowPlaying();
    }
    tamalock::LinuxFilePortals::PurgeTempStaging(true);
    if (self->platform_bridge != nullptr) {
      self->platform_bridge->EmitOsSessionLocked();
    }
  });

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::command_line for single-instance `--save-files` IPC.
static gint my_application_command_line(GApplication* application,
                                        GApplicationCommandLine* command_line) {
  MyApplication* self = MY_APPLICATION(application);

  gint argc = 0;
  gchar** argv = g_application_command_line_get_arguments(command_line, &argc);

  std::vector<std::string> save_file_paths;
  std::vector<std::string> passthrough_args;
  bool collecting_save_files = false;
  bool end_of_options = false;

  for (gint i = 1; i < argc; ++i) {
    const char* arg = argv[i];
    if (arg == nullptr || arg[0] == '\0') continue;

    if (!end_of_options && std::strcmp(arg, "--") == 0) {
      end_of_options = true;
      continue;
    }

    if (!end_of_options && std::strcmp(arg, "--save-files") == 0) {
      collecting_save_files = true;
      continue;
    }

    if (!end_of_options && arg[0] == '-') {
      collecting_save_files = false;
      passthrough_args.emplace_back(arg);
      continue;
    }

    // Treat `--save-files` arguments, post-`--` arguments, and non-option
    // positional file/URI arguments (e.g. from desktop file associations) as
    // shared files to import.
    g_autoptr(GFile) file =
        g_application_command_line_create_file_for_arg(command_line, arg);
    if (file != nullptr) {
      g_autofree gchar* resolved = g_file_get_path(file);
      if (resolved != nullptr && resolved[0] != '\0') {
        save_file_paths.emplace_back(resolved);
        continue;
      }
    }
    if (!collecting_save_files) {
      passthrough_args.emplace_back(arg);
    }
  }
  g_strfreev(argv);

  if (self->window == nullptr) {
    g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
    gchar** dart_argv = g_new0(gchar*, passthrough_args.size() + 1);
    for (size_t i = 0; i < passthrough_args.size(); ++i) {
      dart_argv[i] = g_strdup(passthrough_args[i].c_str());
    }
    self->dart_entrypoint_arguments = dart_argv;
  }

  g_application_activate(application);

  if (!save_file_paths.empty() && self->platform_bridge != nullptr) {
    self->platform_bridge->EnqueueSharedFilePaths(std::move(save_file_paths));
  }

  return 0;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  teardown_bridges(self);
  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  teardown_bridges(self);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->command_line = my_application_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {
  self->dart_entrypoint_arguments = nullptr;
  self->window = nullptr;
  self->mpris_bridge = nullptr;
  self->platform_bridge = nullptr;
  self->drop_target = nullptr;
  self->privacy_guard = nullptr;
}

MyApplication* my_application_new() {
  // Set the program name to the application ID so GTK/Wayland/desktop
  // environments map the running process to com.aokazenozomi.tamalock.desktop.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(
      g_object_new(my_application_get_type(), "application-id", APPLICATION_ID,
                   "flags", G_APPLICATION_HANDLES_COMMAND_LINE, nullptr));
}
