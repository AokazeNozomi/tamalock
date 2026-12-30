#include "platform_bridge/linux_drop_target.h"

#include <cmath>
#include <cstring>
#include <string>
#include <thread>
#include <utility>
#include <vector>

#include "platform_bridge/linux_main_loop_dispatch.h"
#include "platform_bridge/linux_media_metadata.h"
#include "platform_bridge/linux_outgoing_drag.h"

namespace tamalock {

namespace {

constexpr const char* kDesktopDropChannel =
    "com.aokazenozomi.tamalock/desktop_drop";
constexpr size_t kMaxDroppedFiles = 512;

}  // namespace

LinuxDropTarget::LinuxDropTarget(FlBinaryMessenger* messenger,
                                 GtkWidget* target_widget)
    : target_widget_(target_widget),
      alive_(std::make_shared<std::atomic<bool>>(true)) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  channel_ = fl_method_channel_new(messenger, kDesktopDropChannel,
                                   FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel_, OnMethodCall, this,
                                            nullptr);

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

    outgoing_drag_ =
        std::make_unique<LinuxOutgoingDrag>(channel_, target_widget_, alive_);
  }
}

LinuxDropTarget::~LinuxDropTarget() {
  if (alive_) {
    alive_->store(false);
  }
  outgoing_drag_.reset();
  if (channel_ != nullptr) {
    fl_method_channel_set_method_call_handler(channel_, nullptr, nullptr,
                                              nullptr);
  }
  if (target_widget_ != nullptr) {
    const gulong ids[] = {motion_handler_id_, leave_handler_id_,
                          data_handler_id_};
    for (gulong id : ids) {
      if (id != 0 && g_signal_handler_is_connected(target_widget_, id)) {
        g_signal_handler_disconnect(target_widget_, id);
      }
    }
    gtk_drag_dest_unset(target_widget_);
    g_object_unref(target_widget_);
    target_widget_ = nullptr;
  }
  g_clear_object(&channel_);
}

void LinuxDropTarget::CancelExternalDragsForBox(const std::string& box_id) {
  if (outgoing_drag_) {
    outgoing_drag_->CancelForBox(box_id);
  }
}

void LinuxDropTarget::CancelAllActiveExternalDrags() {
  if (outgoing_drag_) {
    outgoing_drag_->CancelAll();
  }
}

void LinuxDropTarget::OnMethodCall(FlMethodChannel* /*channel*/,
                                   FlMethodCall* method_call,
                                   gpointer user_data) {
  auto* self = static_cast<LinuxDropTarget*>(user_data);
  if (self == nullptr) return;
  const gchar* method = fl_method_call_get_name(method_call);
  if (std::strcmp(method, "startExternalDrag") == 0) {
    if (self->outgoing_drag_) {
      self->outgoing_drag_->StartExternalDrag(
          method_call, fl_method_call_get_args(method_call));
    } else {
      g_autoptr(FlValue) f = fl_value_new_bool(FALSE);
      fl_method_call_respond_success(method_call, f, nullptr);
    }
    return;
  }
  fl_method_call_respond_not_implemented(method_call, nullptr);
}

gboolean LinuxDropTarget::OnDragMotion(GtkWidget* widget,
                                       GdkDragContext* context,
                                       gint x,
                                       gint y,
                                       guint time,
                                       gpointer user_data) {
  auto* self = static_cast<LinuxDropTarget*>(user_data);
  if (self == nullptr || widget == nullptr || context == nullptr) {
    return FALSE;
  }
  if (self->outgoing_drag_ && self->outgoing_drag_->IsLocalDragActive()) {
    gdk_drag_status(context, static_cast<GdkDragAction>(0), time);
    return FALSE;
  }
  const GdkAtom target = gtk_drag_dest_find_target(widget, context, nullptr);
  if (target == GDK_NONE) {
    gdk_drag_status(context, static_cast<GdkDragAction>(0), time);
    self->EmitDragExited();
    return FALSE;
  }
  gdk_drag_status(context, GDK_ACTION_COPY, time);
  if (!self->is_dragging_) {
    self->EmitDragEntered(static_cast<double>(x), static_cast<double>(y));
  } else {
    self->EmitDragUpdated(static_cast<double>(x), static_cast<double>(y));
  }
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
                                         gint x,
                                         gint y,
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
  self->last_drag_x_ = -1000.0;
  self->last_drag_y_ = -1000.0;
  std::vector<std::string> paths;

  const bool local_drag =
      self->outgoing_drag_ && self->outgoing_drag_->IsLocalDragActive();
  if (!local_drag && selection_data != nullptr &&
      gtk_selection_data_get_length(selection_data) > 0) {
    gchar** uris = gtk_selection_data_get_uris(selection_data);
    if (uris != nullptr) {
      for (gsize i = 0; uris[i] != nullptr && paths.size() < kMaxDroppedFiles;
           ++i) {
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
    self->EmitDragExited();
    return;
  }

  UniqueGObject<FlMethodChannel> channel(
      FL_METHOD_CHANNEL(g_object_ref(self->channel_)));
  std::shared_ptr<std::atomic<bool>> alive = self->alive_;
  const double drop_x = static_cast<double>(x);
  const double drop_y = static_cast<double>(y);
  std::thread([channel = std::move(channel), alive = std::move(alive),
               paths = std::move(paths), drop_x, drop_y]() mutable {
    std::vector<StagedFileInfo> files = StagePathsForImport(paths);
    LinuxMainLoopDispatch::PostIfAlive(
        alive, [channel = std::move(channel), files = std::move(files), drop_x,
                drop_y]() mutable {
          if (files.empty()) {
            fl_method_channel_invoke_method(channel.get(), "dragExited",
                                            nullptr, nullptr, nullptr, nullptr);
          } else {
            g_autoptr(FlValue) args = fl_value_new_map();
            fl_value_set_string_take(args, "files",
                                     StagedFilesToFlValue(files));
            fl_value_set_string_take(args, "x", fl_value_new_float(drop_x));
            fl_value_set_string_take(args, "y", fl_value_new_float(drop_y));
            fl_method_channel_invoke_method(channel.get(), "filesDropped", args,
                                            nullptr, nullptr, nullptr);
          }
        });
  }).detach();
}

void LinuxDropTarget::EmitDragEntered(double x, double y) {
  if (channel_ == nullptr) return;
  is_dragging_ = true;
  last_drag_x_ = x;
  last_drag_y_ = y;
  g_autoptr(FlValue) args = fl_value_new_map();
  fl_value_set_string_take(args, "x", fl_value_new_float(x));
  fl_value_set_string_take(args, "y", fl_value_new_float(y));
  fl_method_channel_invoke_method(channel_, "dragEntered", args, nullptr,
                                  nullptr, nullptr);
}

void LinuxDropTarget::EmitDragUpdated(double x, double y) {
  if (channel_ == nullptr) return;
  if (std::fabs(x - last_drag_x_) < 1.0 && std::fabs(y - last_drag_y_) < 1.0) {
    return;
  }
  last_drag_x_ = x;
  last_drag_y_ = y;
  g_autoptr(FlValue) args = fl_value_new_map();
  fl_value_set_string_take(args, "x", fl_value_new_float(x));
  fl_value_set_string_take(args, "y", fl_value_new_float(y));
  fl_method_channel_invoke_method(channel_, "dragUpdated", args, nullptr,
                                  nullptr, nullptr);
}

void LinuxDropTarget::EmitDragExited() {
  if (!is_dragging_ || channel_ == nullptr) return;
  is_dragging_ = false;
  last_drag_x_ = -1000.0;
  last_drag_y_ = -1000.0;
  fl_method_channel_invoke_method(channel_, "dragExited", nullptr, nullptr,
                                  nullptr, nullptr);
}

}  // namespace tamalock
