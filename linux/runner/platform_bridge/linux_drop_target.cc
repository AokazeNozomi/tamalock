#include "platform_bridge/linux_drop_target.h"

#include <string>
#include <thread>
#include <utility>
#include <vector>

#include "platform_bridge/linux_media_metadata.h"

namespace tamalock {

namespace {

constexpr const char* kDesktopDropChannel =
    "com.aokazenozomi.tamalock/desktop_drop";

struct DroppedFilesDispatch {
  FlMethodChannel* channel = nullptr;
  std::shared_ptr<std::atomic<bool>> alive;
  std::vector<StagedFileInfo> files;
};

gboolean DeliverDroppedFilesOnMainLoop(gpointer user_data) {
  std::unique_ptr<DroppedFilesDispatch> dispatch(
      static_cast<DroppedFilesDispatch*>(user_data));
  if (dispatch->alive && dispatch->alive->load() &&
      dispatch->channel != nullptr && !dispatch->files.empty()) {
    g_autoptr(FlValue) args = fl_value_new_map();
    fl_value_set_string_take(args, "files",
                             StagedFilesToFlValue(dispatch->files));
    fl_method_channel_invoke_method(dispatch->channel, "filesDropped", args,
                                    nullptr, nullptr, nullptr);
  }
  if (dispatch->channel != nullptr) {
    g_object_unref(dispatch->channel);
  }
  return G_SOURCE_REMOVE;
}

}  // namespace

LinuxDropTarget::LinuxDropTarget(FlBinaryMessenger* messenger,
                                 GtkWidget* target_widget)
    : target_widget_(target_widget),
      alive_(std::make_shared<std::atomic<bool>>(true)) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  channel_ = fl_method_channel_new(messenger, kDesktopDropChannel,
                                   FL_METHOD_CODEC(codec));

  if (target_widget_ != nullptr) {
    g_object_ref(target_widget_);
    static const GtkTargetEntry kTargets[] = {
        {const_cast<gchar*>("text/uri-list"), 0, 0},
    };
    gtk_drag_dest_set(target_widget_, GTK_DEST_DEFAULT_DROP, kTargets, 1,
                      GDK_ACTION_COPY);

    motion_handler_id_ = g_signal_connect(
        target_widget_, "drag-motion", G_CALLBACK(OnDragMotion), this);
    leave_handler_id_ = g_signal_connect(
        target_widget_, "drag-leave", G_CALLBACK(OnDragLeave), this);
    data_handler_id_ =
        g_signal_connect(target_widget_, "drag-data-received",
                         G_CALLBACK(OnDragDataReceived), this);
  }
}

LinuxDropTarget::~LinuxDropTarget() {
  if (alive_) {
    alive_->store(false);
  }
  if (target_widget_ != nullptr) {
    if (motion_handler_id_ != 0 &&
        g_signal_handler_is_connected(target_widget_, motion_handler_id_)) {
      g_signal_handler_disconnect(target_widget_, motion_handler_id_);
    }
    if (leave_handler_id_ != 0 &&
        g_signal_handler_is_connected(target_widget_, leave_handler_id_)) {
      g_signal_handler_disconnect(target_widget_, leave_handler_id_);
    }
    if (data_handler_id_ != 0 &&
        g_signal_handler_is_connected(target_widget_, data_handler_id_)) {
      g_signal_handler_disconnect(target_widget_, data_handler_id_);
    }
    gtk_drag_dest_unset(target_widget_);
    g_object_unref(target_widget_);
    target_widget_ = nullptr;
  }
  g_clear_object(&channel_);
}

gboolean LinuxDropTarget::OnDragMotion(GtkWidget* widget,
                                       GdkDragContext* context,
                                       gint /*x*/,
                                       gint /*y*/,
                                       guint time,
                                       gpointer user_data) {
  auto* self = static_cast<LinuxDropTarget*>(user_data);
  if (self == nullptr || widget == nullptr || context == nullptr) {
    return FALSE;
  }
  const GdkAtom target = gtk_drag_dest_find_target(widget, context, nullptr);
  if (target == GDK_NONE) {
    gdk_drag_status(context, static_cast<GdkDragAction>(0), time);
    self->EmitDragExited();
    return FALSE;
  }
  gdk_drag_status(context, GDK_ACTION_COPY, time);
  self->EmitDragEntered();
  return TRUE;
}

void LinuxDropTarget::OnDragLeave(GtkWidget* /*widget*/,
                                  GdkDragContext* /*context*/,
                                  guint /*time*/,
                                  gpointer user_data) {
  auto* self = static_cast<LinuxDropTarget*>(user_data);
  if (self != nullptr) {
    self->EmitDragExited();
  }
}

void LinuxDropTarget::OnDragDataReceived(GtkWidget* /*widget*/,
                                         GdkDragContext* context,
                                         gint /*x*/,
                                         gint /*y*/,
                                         GtkSelectionData* selection_data,
                                         guint /*info*/,
                                         guint time,
                                         gpointer user_data) {
  auto* self = static_cast<LinuxDropTarget*>(user_data);
  if (self == nullptr) {
    gtk_drag_finish(context, FALSE, FALSE, time);
    return;
  }

  self->is_dragging_ = false;
  std::vector<std::string> paths;

  if (selection_data != nullptr &&
      gtk_selection_data_get_length(selection_data) > 0) {
    gchar** uris = gtk_selection_data_get_uris(selection_data);
    if (uris != nullptr) {
      for (gsize i = 0; uris[i] != nullptr; ++i) {
        g_autoptr(GError) err = nullptr;
        g_autofree gchar* filename =
            g_filename_from_uri(uris[i], nullptr, &err);
        if (filename != nullptr && filename[0] != '\0') {
          paths.emplace_back(filename);
        }
      }
      g_strfreev(uris);
    }
  }

  const gboolean success = !paths.empty() ? TRUE : FALSE;
  gtk_drag_finish(context, success, FALSE, time);

  if (paths.empty() || self->channel_ == nullptr) {
    return;
  }

  FlMethodChannel* channel_ref = FL_METHOD_CHANNEL(g_object_ref(self->channel_));
  std::shared_ptr<std::atomic<bool>> alive = self->alive_;
  std::thread([channel_ref, alive = std::move(alive),
               paths = std::move(paths)]() {
    auto* dispatch = new DroppedFilesDispatch();
    dispatch->channel = channel_ref;
    dispatch->alive = alive;
    dispatch->files = StagePathsForImport(paths);
    g_idle_add(DeliverDroppedFilesOnMainLoop, dispatch);
  }).detach();
}

void LinuxDropTarget::EmitDragEntered() {
  if (is_dragging_ || channel_ == nullptr) return;
  is_dragging_ = true;
  fl_method_channel_invoke_method(channel_, "dragEntered", nullptr, nullptr,
                                  nullptr, nullptr);
}

void LinuxDropTarget::EmitDragExited() {
  if (!is_dragging_ || channel_ == nullptr) return;
  is_dragging_ = false;
  fl_method_channel_invoke_method(channel_, "dragExited", nullptr, nullptr,
                                  nullptr, nullptr);
}

}  // namespace tamalock
