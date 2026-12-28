#include "platform_bridge/linux_drop_target.h"

#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstring>
#include <set>
#include <string>
#include <thread>
#include <utility>
#include <vector>

#include "platform_bridge/linux_file_portals.h"
#include "platform_bridge/linux_media_metadata.h"
#include "platform_bridge/linux_secret_store.h"

namespace tamalock {

namespace {

constexpr const char* kDesktopDropChannel =
    "com.aokazenozomi.tamalock/desktop_drop";
constexpr size_t kMaxOutgoingDragItems = 64;
constexpr guint kDragGraceCleanupSeconds = 15;
constexpr size_t kMaxPreviewBytes = 8 * 1024 * 1024 + 64;
constexpr uint64_t kMaxPreviewPixels = 16ULL * 1024ULL * 1024ULL;

struct PreviewSizeState {
  bool rejected = false;
};

const char* SniffRasterPreviewType(const uint8_t* raw, size_t len) {
  if (raw == nullptr || len < 12) return nullptr;
  // PNG: 89 50 4E 47 0D 0A 1A 0A
  if (raw[0] == 0x89 && raw[1] == 0x50 && raw[2] == 0x4E && raw[3] == 0x47 &&
      raw[4] == 0x0D && raw[5] == 0x0A && raw[6] == 0x1A && raw[7] == 0x0A) {
    return "png";
  }
  // JPEG: FF D8 FF
  if (raw[0] == 0xFF && raw[1] == 0xD8 && raw[2] == 0xFF) {
    return "jpeg";
  }
  // WebP: RIFF....WEBP
  if (raw[0] == 'R' && raw[1] == 'I' && raw[2] == 'F' && raw[3] == 'F' &&
      raw[8] == 'W' && raw[9] == 'E' && raw[10] == 'B' && raw[11] == 'P') {
    return "webp";
  }
  return nullptr;
}

void OnPreviewSizePrepared(GdkPixbufLoader* loader,
                           gint width,
                           gint height,
                           gpointer user_data) {
  auto* state = static_cast<PreviewSizeState*>(user_data);
  if (loader == nullptr || state == nullptr) return;
  if (width <= 0 || height <= 0 ||
      static_cast<uint64_t>(width) * static_cast<uint64_t>(height) >
          kMaxPreviewPixels) {
    state->rejected = true;
    gdk_pixbuf_loader_set_size(loader, 1, 1);
    return;
  }
  constexpr int kMaxDim = 96;
  if (width > kMaxDim || height > kMaxDim) {
    const double scale =
        static_cast<double>(kMaxDim) / std::max(width, height);
    const int tw = std::max(1, static_cast<int>(std::round(width * scale)));
    const int th = std::max(1, static_cast<int>(std::round(height * scale)));
    gdk_pixbuf_loader_set_size(loader, tw, th);
  }
}

std::string ToLowerAscii(std::string s) {
  std::transform(s.begin(), s.end(), s.begin(), [](unsigned char c) {
    return static_cast<char>(std::tolower(c));
  });
  return s;
}

std::string LookupStringArg(FlValue* args, const char* key) {
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
    return "";
  }
  FlValue* v = fl_value_lookup_string(args, key);
  if (v == nullptr || fl_value_get_type(v) != FL_VALUE_TYPE_STRING) {
    return "";
  }
  const gchar* s = fl_value_get_string(v);
  return s ? std::string(s) : std::string();
}

double LookupDoubleArg(FlValue* args, const char* key, double fallback) {
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
    return fallback;
  }
  FlValue* v = fl_value_lookup_string(args, key);
  if (v == nullptr) return fallback;
  if (fl_value_get_type(v) == FL_VALUE_TYPE_FLOAT) {
    return fl_value_get_float(v);
  }
  if (fl_value_get_type(v) == FL_VALUE_TYPE_INT) {
    return static_cast<double>(fl_value_get_int(v));
  }
  return fallback;
}

bool IsDirectChildNonSymlink(const std::string& parent_dir,
                             const std::string& child_path) {
  if (parent_dir.empty() || child_path.empty()) return false;
  struct stat parent_st {};
  struct stat child_st {};
  if (lstat(parent_dir.c_str(), &parent_st) != 0 ||
      lstat(child_path.c_str(), &child_st) != 0 ||
      S_ISLNK(parent_st.st_mode) || S_ISLNK(child_st.st_mode) ||
      !S_ISDIR(parent_st.st_mode) || child_st.st_uid != geteuid()) {
    return false;
  }
  std::string norm_parent = parent_dir;
  while (norm_parent.size() > 1 && norm_parent.back() == '/') {
    norm_parent.pop_back();
  }
  if (child_path.size() <= norm_parent.size() + 1) return false;
  if (child_path.compare(0, norm_parent.size(), norm_parent) != 0 ||
      child_path[norm_parent.size()] != '/') {
    return false;
  }
  const std::string leaf = child_path.substr(norm_parent.size() + 1);
  return !leaf.empty() && leaf.find('/') == std::string::npos && leaf != "." &&
         leaf != "..";
}

GdkPixbuf* DecodeBoundedPreviewPixbuf(FlValue* preview_val) {
  if (preview_val == nullptr ||
      fl_value_get_type(preview_val) != FL_VALUE_TYPE_UINT8_LIST) {
    return nullptr;
  }
  const size_t len = fl_value_get_length(preview_val);
  const uint8_t* raw = fl_value_get_uint8_list(preview_val);
  if (raw == nullptr || len == 0) return nullptr;

  struct ScopedRawWipe {
    uint8_t* ptr;
    size_t len;
    ~ScopedRawWipe() { SecureZeroize(ptr, len); }
  } wipe_guard{const_cast<uint8_t*>(raw), len};

  if (len > kMaxPreviewBytes) {
    return nullptr;
  }
  const char* image_type = SniffRasterPreviewType(raw, len);
  if (image_type == nullptr) {
    return nullptr;
  }

  GdkPixbuf* result = nullptr;
  GError* err = nullptr;
  GdkPixbufLoader* loader = gdk_pixbuf_loader_new_with_type(image_type, &err);
  if (loader != nullptr) {
    PreviewSizeState size_state;
    const gulong sig_id = g_signal_connect(
        loader, "size-prepared", G_CALLBACK(OnPreviewSizePrepared),
        &size_state);
    constexpr size_t kChunkBytes = 16 * 1024;
    gboolean wrote = TRUE;
    size_t offset = 0;
    while (offset < len && wrote && !size_state.rejected) {
      const size_t chunk = std::min(kChunkBytes, len - offset);
      wrote = gdk_pixbuf_loader_write(loader, raw + offset, chunk, &err);
      offset += chunk;
    }
    const gboolean closed = (wrote && !size_state.rejected)
                                ? gdk_pixbuf_loader_close(loader, &err)
                                : FALSE;
    if (sig_id != 0 && g_signal_handler_is_connected(loader, sig_id)) {
      g_signal_handler_disconnect(loader, sig_id);
    }
    if (wrote && closed && !size_state.rejected) {
      GdkPixbuf* decoded = gdk_pixbuf_loader_get_pixbuf(loader);
      if (decoded != nullptr) {
        const int w = gdk_pixbuf_get_width(decoded);
        const int h = gdk_pixbuf_get_height(decoded);
        if (w > 0 && h > 0) {
          constexpr int kMaxDim = 96;
          if (w > kMaxDim || h > kMaxDim) {
            const double scale =
                static_cast<double>(kMaxDim) / std::max(w, h);
            const int tw = std::max(1, static_cast<int>(std::round(w * scale)));
            const int th = std::max(1, static_cast<int>(std::round(h * scale)));
            result = gdk_pixbuf_scale_simple(decoded, tw, th,
                                             GDK_INTERP_BILINEAR);
          } else {
            result = GDK_PIXBUF(g_object_ref(decoded));
          }
        }
      }
    }
    g_object_unref(loader);
  }
  if (err != nullptr) g_error_free(err);
  return result;
}

struct DroppedFilesDispatch {
  FlMethodChannel* channel = nullptr;
  std::shared_ptr<std::atomic<bool>> alive;
  std::vector<StagedFileInfo> files;
  bool has_position = false;
  double x = 0.0;
  double y = 0.0;
};

gboolean DeliverDroppedFilesOnMainLoop(gpointer user_data) {
  std::unique_ptr<DroppedFilesDispatch> dispatch(
      static_cast<DroppedFilesDispatch*>(user_data));
  if (dispatch->alive && dispatch->alive->load() &&
      dispatch->channel != nullptr) {
    if (dispatch->files.empty()) {
      fl_method_channel_invoke_method(dispatch->channel, "dragExited", nullptr,
                                      nullptr, nullptr, nullptr);
    } else {
      g_autoptr(FlValue) args = fl_value_new_map();
      fl_value_set_string_take(args, "files",
                               StagedFilesToFlValue(dispatch->files));
      if (dispatch->has_position) {
        fl_value_set_string_take(args, "x", fl_value_new_float(dispatch->x));
        fl_value_set_string_take(args, "y", fl_value_new_float(dispatch->y));
      }
      fl_method_channel_invoke_method(dispatch->channel, "filesDropped", args,
                                      nullptr, nullptr, nullptr);
    }
  }
  if (dispatch->channel != nullptr) {
    g_object_unref(dispatch->channel);
  }
  return G_SOURCE_REMOVE;
}

}  // namespace

struct LinuxDropTarget::ActiveExternalDrag {
  struct ItemSpec {
    std::string id;
    std::string dest_path;
  };

  std::string drag_id;
  std::string box_id;
  std::string staging_dir;
  double origin_x = 0.0;
  double origin_y = 0.0;
  std::vector<ItemSpec> items;
  std::vector<std::string> staged_paths;
  size_t next_index = 0;
  std::atomic<bool> revoked{false};
  bool data_delivered = false;
  bool cancel_emitted = false;
  bool response_sent = false;
  FlMethodCall* pending_call = nullptr;
  GdkPixbuf* preview_pixbuf = nullptr;
  GdkDragContext* drag_context = nullptr;

  ~ActiveExternalDrag() {
    if (pending_call != nullptr) {
      g_object_unref(pending_call);
      pending_call = nullptr;
    }
    if (preview_pixbuf != nullptr) {
      g_object_unref(preview_pixbuf);
      preview_pixbuf = nullptr;
    }
    if (drag_context != nullptr) {
      g_object_unref(drag_context);
      drag_context = nullptr;
    }
  }
};

struct LinuxDropTarget::GraceCleanupEntry {
  LinuxDropTarget* owner = nullptr;
  std::shared_ptr<std::atomic<bool>> alive;
  std::string drag_id;
  std::string box_id;
  std::string staging_dir;
  guint timer_id = 0;
};

namespace {

struct FulfillCallbackData {
  LinuxDropTarget* owner = nullptr;
  std::shared_ptr<std::atomic<bool>> alive;
  std::shared_ptr<LinuxDropTarget::ActiveExternalDrag> drag;
};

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
    data_get_handler_id_ = g_signal_connect(
        target_widget_, "drag-data-get", G_CALLBACK(OnDragDataGet), this);
    drag_end_handler_id_ = g_signal_connect(
        target_widget_, "drag-end", G_CALLBACK(OnDragEnd), this);
    drag_failed_handler_id_ = g_signal_connect(
        target_widget_, "drag-failed", G_CALLBACK(OnDragFailed), this);
  }
}

LinuxDropTarget::~LinuxDropTarget() {
  if (alive_) {
    alive_->store(false);
  }
  CancelAllActiveExternalDrags();
  if (channel_ != nullptr) {
    fl_method_channel_set_method_call_handler(channel_, nullptr, nullptr,
                                              nullptr);
  }
  if (target_widget_ != nullptr) {
    const gulong ids[] = {motion_handler_id_,  leave_handler_id_,
                          data_handler_id_,    data_get_handler_id_,
                          drag_end_handler_id_, drag_failed_handler_id_};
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

void LinuxDropTarget::OnMethodCall(FlMethodChannel* /*channel*/,
                                   FlMethodCall* method_call,
                                   gpointer user_data) {
  auto* self = static_cast<LinuxDropTarget*>(user_data);
  if (self == nullptr) return;
  const gchar* method = fl_method_call_get_name(method_call);
  if (std::strcmp(method, "startExternalDrag") == 0) {
    self->HandleStartExternalDrag(method_call,
                                  fl_method_call_get_args(method_call));
    return;
  }
  fl_method_call_respond_not_implemented(method_call, nullptr);
}

bool LinuxDropTarget::IsPrimaryMouseButtonPressed() const {
  if (target_widget_ == nullptr) return false;
  GdkWindow* gdk_win = gtk_widget_get_window(target_widget_);
  GdkDisplay* display = gtk_widget_get_display(target_widget_);
  if (gdk_win == nullptr || display == nullptr) return false;
  GdkSeat* seat = gdk_display_get_default_seat(display);
  if (seat == nullptr) return false;
  GdkDevice* pointer = gdk_seat_get_pointer(seat);
  if (pointer == nullptr) return false;
  GdkModifierType mask = static_cast<GdkModifierType>(0);
  gdk_window_get_device_position(gdk_win, pointer, nullptr, nullptr, &mask);
  return (mask & GDK_BUTTON1_MASK) != 0;
}

void LinuxDropTarget::HandleStartExternalDrag(FlMethodCall* method_call,
                                              FlValue* args) {
  FlValue* preview_val =
      (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP)
          ? fl_value_lookup_string(args, "previewPng")
          : nullptr;
  GdkPixbuf* preview_pixbuf = DecodeBoundedPreviewPixbuf(preview_val);

  if (args == nullptr || target_widget_ == nullptr || channel_ == nullptr ||
      active_drag_ != nullptr || !IsPrimaryMouseButtonPressed()) {
    if (preview_pixbuf != nullptr) g_object_unref(preview_pixbuf);
    g_autoptr(FlValue) f = fl_value_new_bool(FALSE);
    fl_method_call_respond_success(method_call, f, nullptr);
    return;
  }

  const std::string drag_id = LookupStringArg(args, "dragId");
  const std::string box_id = ToLowerAscii(LookupStringArg(args, "boxId"));
  FlValue* raw_items = fl_value_lookup_string(args, "items");
  if (drag_id.empty() || box_id.empty() || raw_items == nullptr ||
      fl_value_get_type(raw_items) != FL_VALUE_TYPE_LIST) {
    if (preview_pixbuf != nullptr) g_object_unref(preview_pixbuf);
    g_autoptr(FlValue) f = fl_value_new_bool(FALSE);
    fl_method_call_respond_success(method_call, f, nullptr);
    return;
  }
  const size_t count = fl_value_get_length(raw_items);
  if (count == 0 || count > kMaxOutgoingDragItems) {
    if (preview_pixbuf != nullptr) g_object_unref(preview_pixbuf);
    g_autoptr(FlValue) f = fl_value_new_bool(FALSE);
    fl_method_call_respond_success(method_call, f, nullptr);
    return;
  }

  const std::string staging_dir =
      LinuxFilePortals::CreatePrivateDragStagingDir();
  if (staging_dir.empty()) {
    if (preview_pixbuf != nullptr) g_object_unref(preview_pixbuf);
    g_autoptr(FlValue) f = fl_value_new_bool(FALSE);
    fl_method_call_respond_success(method_call, f, nullptr);
    return;
  }

  auto drag = std::make_shared<ActiveExternalDrag>();
  drag->drag_id = drag_id;
  drag->box_id = box_id;
  drag->staging_dir = staging_dir;
  drag->origin_x = LookupDoubleArg(args, "x", 0.0);
  drag->origin_y = LookupDoubleArg(args, "y", 0.0);
  drag->pending_call = FL_METHOD_CALL(g_object_ref(method_call));
  drag->preview_pixbuf = preview_pixbuf;

  std::set<std::string> used_names;
  for (size_t i = 0; i < count; ++i) {
    FlValue* entry = fl_value_get_list_value(raw_items, i);
    if (entry == nullptr || fl_value_get_type(entry) != FL_VALUE_TYPE_MAP) {
      continue;
    }
    const std::string item_id = LookupStringArg(entry, "id");
    const std::string raw_name = LookupStringArg(entry, "name");
    if (item_id.empty()) continue;
    const std::string safe_name =
        LinuxFilePortals::SanitizeExportName(raw_name, "item");
    const std::string unique_name =
        LinuxFilePortals::DeduplicateExportName(safe_name, &used_names);
    ActiveExternalDrag::ItemSpec spec;
    spec.id = item_id;
    spec.dest_path = staging_dir + "/" + unique_name;
    drag->items.push_back(std::move(spec));
  }

  if (drag->items.empty()) {
    LinuxFilePortals::CleanupDragTempDir(staging_dir);
    g_autoptr(FlValue) f = fl_value_new_bool(FALSE);
    fl_method_call_respond_success(method_call, f, nullptr);
    return;
  }

  active_drag_ = drag;
  FulfillNextDragItem(drag);
}

void LinuxDropTarget::FulfillNextDragItem(
    std::shared_ptr<ActiveExternalDrag> drag) {
  if (!drag) return;
  if (!alive_ || !alive_->load() || drag->revoked.load() ||
      channel_ == nullptr || !IsPrimaryMouseButtonPressed()) {
    AbortActiveDrag(drag, /*rollback=*/true);
    return;
  }
  if (drag->next_index >= drag->items.size()) {
    BeginGtkDrag(drag);
    return;
  }

  const auto& spec = drag->items[drag->next_index];
  g_autoptr(FlValue) args = fl_value_new_map();
  fl_value_set_string_take(args, "dragId",
                           fl_value_new_string(drag->drag_id.c_str()));
  fl_value_set_string_take(args, "itemId",
                           fl_value_new_string(spec.id.c_str()));
  fl_value_set_string_take(args, "destinationPath",
                           fl_value_new_string(spec.dest_path.c_str()));

  auto* cb_data = new FulfillCallbackData{this, alive_, drag};
  fl_method_channel_invoke_method(channel_, "fulfillExternalDragItem", args,
                                  nullptr, OnFulfillItemComplete, cb_data);
}

void LinuxDropTarget::OnFulfillItemComplete(GObject* source_object,
                                            GAsyncResult* res,
                                            gpointer user_data) {
  std::unique_ptr<FulfillCallbackData> data(
      static_cast<FulfillCallbackData*>(user_data));
  g_autoptr(GError) err = nullptr;
  g_autoptr(FlMethodResponse) response =
      fl_method_channel_invoke_method_finish(FL_METHOD_CHANNEL(source_object),
                                             res, &err);
  if (!data->alive || !data->alive->load() || data->owner == nullptr ||
      data->owner->active_drag_ != data->drag) {
    return;
  }

  bool ok = false;
  if (err == nullptr && response != nullptr &&
      FL_IS_METHOD_SUCCESS_RESPONSE(response)) {
    FlValue* val = fl_method_success_response_get_result(
        FL_METHOD_SUCCESS_RESPONSE(response));
    ok = (val != nullptr && fl_value_get_type(val) == FL_VALUE_TYPE_BOOL &&
          fl_value_get_bool(val) != FALSE);
  }
  if (!ok || data->drag->revoked.load() ||
      !data->owner->IsPrimaryMouseButtonPressed()) {
    data->owner->AbortActiveDrag(data->drag, /*rollback=*/true);
    return;
  }

  const std::string dest_path =
      data->drag->items[data->drag->next_index].dest_path;
  if (!IsDirectChildNonSymlink(data->drag->staging_dir, dest_path)) {
    data->owner->AbortActiveDrag(data->drag, /*rollback=*/true);
    return;
  }
  data->drag->staged_paths.push_back(dest_path);
  data->drag->next_index++;
  data->owner->FulfillNextDragItem(data->drag);
}

void LinuxDropTarget::BeginGtkDrag(std::shared_ptr<ActiveExternalDrag> drag) {
  if (!drag) return;
  for (const auto& path : drag->staged_paths) {
    if (!IsDirectChildNonSymlink(drag->staging_dir, path)) {
      AbortActiveDrag(drag, /*rollback=*/true);
      return;
    }
  }
  if (drag->staged_paths.empty() || drag->revoked.load() ||
      target_widget_ == nullptr || !IsPrimaryMouseButtonPressed()) {
    AbortActiveDrag(drag, /*rollback=*/true);
    return;
  }

  static const GtkTargetEntry kTargets[] = {
      {const_cast<gchar*>("text/uri-list"), 0, 0},
  };
  GtkTargetList* target_list = gtk_target_list_new(kTargets, 1);
  local_drag_active_ = true;
  GdkDragContext* context = gtk_drag_begin_with_coordinates(
      target_widget_, target_list, GDK_ACTION_COPY, 1, nullptr,
      static_cast<gint>(drag->origin_x), static_cast<gint>(drag->origin_y));
  gtk_target_list_unref(target_list);

  if (context == nullptr) {
    local_drag_active_ = false;
    AbortActiveDrag(drag, /*rollback=*/true);
    return;
  }

  drag->drag_context = GDK_DRAG_CONTEXT(g_object_ref(context));
  if (drag->preview_pixbuf != nullptr) {
    gtk_drag_set_icon_pixbuf(context, drag->preview_pixbuf,
                             gdk_pixbuf_get_width(drag->preview_pixbuf) / 2,
                             gdk_pixbuf_get_height(drag->preview_pixbuf) / 2);
  } else {
    gtk_drag_set_icon_name(context, "text-x-generic", 16, 16);
  }

  if (drag->pending_call != nullptr && !drag->response_sent) {
    drag->response_sent = true;
    g_autoptr(FlValue) t = fl_value_new_bool(TRUE);
    fl_method_call_respond_success(drag->pending_call, t, nullptr);
  }
}

void LinuxDropTarget::AbortActiveDrag(std::shared_ptr<ActiveExternalDrag> drag,
                                      bool rollback) {
  if (!drag) return;
  drag->revoked.store(true);
  local_drag_active_ = false;
  if (active_drag_ == drag) {
    active_drag_.reset();
  }
  if (drag->drag_context != nullptr && alive_ && alive_->load()) {
    GdkDragContext* ctx = GDK_DRAG_CONTEXT(g_object_ref(drag->drag_context));
    gtk_drag_cancel(ctx);
    g_object_unref(ctx);
  }
  LinuxFilePortals::CleanupDragTempDir(drag->staging_dir);
  if (drag->pending_call != nullptr && !drag->response_sent) {
    drag->response_sent = true;
    g_autoptr(FlValue) f = fl_value_new_bool(FALSE);
    fl_method_call_respond_success(drag->pending_call, f, nullptr);
  }
  if (!drag->cancel_emitted) {
    drag->cancel_emitted = true;
    EmitCancelExternalDrag(drag->drag_id, rollback);
  }
}

void LinuxDropTarget::DestroyGraceCleanupHolder(gpointer user_data) {
  delete static_cast<std::shared_ptr<GraceCleanupEntry>*>(user_data);
}

gboolean LinuxDropTarget::OnGraceCleanupTimer(gpointer user_data) {
  const auto& entry = *static_cast<std::shared_ptr<GraceCleanupEntry>*>(
      user_data);
  entry->timer_id = 0;
  LinuxFilePortals::CleanupDragTempDir(entry->staging_dir);
  if (entry->alive && entry->alive->load() && entry->owner != nullptr) {
    auto& list = entry->owner->pending_grace_cleanups_;
    list.erase(std::remove(list.begin(), list.end(), entry), list.end());
    entry->owner->EmitCancelExternalDrag(entry->drag_id, /*rollback=*/false);
  }
  return G_SOURCE_REMOVE;
}

void LinuxDropTarget::CancelExternalDragsForBox(const std::string& box_id) {
  const std::string lower_box = ToLowerAscii(box_id);
  if (lower_box.empty()) return;
  if (active_drag_ && active_drag_->box_id == lower_box) {
    AbortActiveDrag(active_drag_, /*rollback=*/true);
  }
  auto it = pending_grace_cleanups_.begin();
  while (it != pending_grace_cleanups_.end()) {
    if ((*it)->box_id == lower_box) {
      auto entry = *it;
      it = pending_grace_cleanups_.erase(it);
      if (entry->timer_id != 0) {
        g_source_remove(entry->timer_id);
        entry->timer_id = 0;
      }
      LinuxFilePortals::CleanupDragTempDir(entry->staging_dir);
      EmitCancelExternalDrag(entry->drag_id, /*rollback=*/false);
    } else {
      ++it;
    }
  }
}

void LinuxDropTarget::CancelAllActiveExternalDrags() {
  if (active_drag_) {
    AbortActiveDrag(active_drag_, /*rollback=*/true);
  }
  auto entries = std::move(pending_grace_cleanups_);
  pending_grace_cleanups_.clear();
  for (const auto& entry : entries) {
    if (entry->timer_id != 0) {
      g_source_remove(entry->timer_id);
      entry->timer_id = 0;
    }
    LinuxFilePortals::CleanupDragTempDir(entry->staging_dir);
    EmitCancelExternalDrag(entry->drag_id, /*rollback=*/false);
  }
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
  if (self->local_drag_active_) {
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

  if (!self->local_drag_active_ && selection_data != nullptr &&
      gtk_selection_data_get_length(selection_data) > 0) {
    gchar** uris = gtk_selection_data_get_uris(selection_data);
    if (uris != nullptr) {
      for (gsize i = 0; uris[i] != nullptr && paths.size() < 512; ++i) {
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

  FlMethodChannel* channel_ref =
      FL_METHOD_CHANNEL(g_object_ref(self->channel_));
  std::shared_ptr<std::atomic<bool>> alive = self->alive_;
  const double drop_x = static_cast<double>(x);
  const double drop_y = static_cast<double>(y);
  std::thread([channel_ref, alive = std::move(alive),
               paths = std::move(paths), drop_x, drop_y]() {
    auto* dispatch = new DroppedFilesDispatch();
    dispatch->channel = channel_ref;
    dispatch->alive = alive;
    dispatch->files = StagePathsForImport(paths);
    dispatch->has_position = true;
    dispatch->x = drop_x;
    dispatch->y = drop_y;
    g_idle_add(DeliverDroppedFilesOnMainLoop, dispatch);
  }).detach();
}

void LinuxDropTarget::OnDragDataGet(GtkWidget* /*widget*/,
                                    GdkDragContext* context,
                                    GtkSelectionData* selection_data,
                                    guint /*info*/,
                                    guint /*time*/,
                                    gpointer user_data) {
  auto* self = static_cast<LinuxDropTarget*>(user_data);
  if (self == nullptr || !self->active_drag_ ||
      self->active_drag_->drag_context != context ||
      self->active_drag_->revoked.load()) {
    return;
  }
  std::vector<gchar*> uri_ptrs;
  uri_ptrs.reserve(self->active_drag_->staged_paths.size() + 1);
  for (const auto& path : self->active_drag_->staged_paths) {
    if (!IsDirectChildNonSymlink(self->active_drag_->staging_dir, path)) {
      continue;
    }
    gchar* uri = g_filename_to_uri(path.c_str(), nullptr, nullptr);
    if (uri != nullptr) {
      uri_ptrs.push_back(uri);
    }
  }
  if (uri_ptrs.empty()) return;
  uri_ptrs.push_back(nullptr);
  if (gtk_selection_data_set_uris(selection_data, uri_ptrs.data())) {
    self->active_drag_->data_delivered = true;
  }
  for (gchar* p : uri_ptrs) {
    g_free(p);
  }
}

void LinuxDropTarget::OnDragEnd(GtkWidget* /*widget*/,
                                GdkDragContext* context,
                                gpointer user_data) {
  auto* self = static_cast<LinuxDropTarget*>(user_data);
  if (self == nullptr) return;
  self->local_drag_active_ = false;
  auto drag = self->active_drag_;
  if (!drag || drag->drag_context != context) return;
  self->active_drag_.reset();

  if (!drag->data_delivered || drag->revoked.load()) {
    LinuxFilePortals::CleanupDragTempDir(drag->staging_dir);
    if (!drag->cancel_emitted) {
      drag->cancel_emitted = true;
      self->EmitCancelExternalDrag(drag->drag_id, /*rollback=*/true);
    }
    return;
  }

  for (size_t i = 0; i < drag->staged_paths.size() && i < drag->items.size();
       ++i) {
    self->EmitCommitExternalDrag(drag->drag_id, drag->items[i].id,
                                 drag->staged_paths[i]);
  }

  auto entry = std::make_shared<GraceCleanupEntry>();
  entry->owner = self;
  entry->alive = self->alive_;
  entry->drag_id = drag->drag_id;
  entry->box_id = drag->box_id;
  entry->staging_dir = drag->staging_dir;
  auto* holder = new std::shared_ptr<GraceCleanupEntry>(entry);
  entry->timer_id = g_timeout_add_seconds_full(
      G_PRIORITY_DEFAULT, kDragGraceCleanupSeconds, OnGraceCleanupTimer, holder,
      DestroyGraceCleanupHolder);
  self->pending_grace_cleanups_.push_back(std::move(entry));
}

gboolean LinuxDropTarget::OnDragFailed(GtkWidget* /*widget*/,
                                       GdkDragContext* context,
                                       GtkDragResult /*result*/,
                                       gpointer user_data) {
  auto* self = static_cast<LinuxDropTarget*>(user_data);
  if (self != nullptr && self->active_drag_ &&
      self->active_drag_->drag_context == context) {
    self->AbortActiveDrag(self->active_drag_, /*rollback=*/true);
  }
  return TRUE;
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

void LinuxDropTarget::EmitCancelExternalDrag(const std::string& drag_id,
                                             bool rollback) {
  if (channel_ == nullptr || drag_id.empty()) return;
  g_autoptr(FlValue) args = fl_value_new_map();
  fl_value_set_string_take(args, "dragId",
                           fl_value_new_string(drag_id.c_str()));
  if (rollback) {
    fl_value_set_string_take(args, "rollback", fl_value_new_bool(TRUE));
  }
  fl_method_channel_invoke_method(channel_, "cancelExternalDragSession", args,
                                  nullptr, nullptr, nullptr);
}

void LinuxDropTarget::EmitCommitExternalDrag(
    const std::string& drag_id,
    const std::string& item_id,
    const std::string& destination_path) {
  if (channel_ == nullptr || drag_id.empty() || item_id.empty()) return;
  g_autoptr(FlValue) args = fl_value_new_map();
  fl_value_set_string_take(args, "dragId",
                           fl_value_new_string(drag_id.c_str()));
  fl_value_set_string_take(args, "itemId",
                           fl_value_new_string(item_id.c_str()));
  fl_value_set_string_take(args, "destinationPath",
                           fl_value_new_string(destination_path.c_str()));
  fl_method_channel_invoke_method(channel_, "commitExternalDragItem", args,
                                  nullptr, nullptr, nullptr);
}

}  // namespace tamalock
