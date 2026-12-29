#include "platform_bridge/linux_platform_bridge.h"

#include <cerrno>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <fcntl.h>
#include <iterator>
#include <map>
#include <thread>
#include <unistd.h>
#include <utility>

#include "platform_bridge/linux_mpris_bridge.h"

namespace tamalock {

namespace {

constexpr const char* kPlatformChannel = "com.aokazenozomi.tamalock/platform";
constexpr const char* kShareTargetChannel =
    "com.aokazenozomi.tamalock/share_target";
constexpr size_t kMaxClipboardFiles = 512;
constexpr size_t kMaxClipboardImageBytes = 64U * 1024U * 1024U;

void RespondSuccess(FlMethodCall* call, FlValue* value) {
  g_autoptr(GError) error = nullptr;
  if (!fl_method_call_respond_success(call, value, &error)) {
    g_warning("Tamalock: respond_success(%s) failed: %s",
              fl_method_call_get_name(call),
              error ? error->message : "unknown");
  }
}

void RespondError(FlMethodCall* call,
                  const char* code,
                  const char* message) {
  g_autoptr(GError) error = nullptr;
  if (!fl_method_call_respond_error(call, code, message, nullptr, &error)) {
    g_warning("Tamalock: respond_error(%s) failed: %s",
              fl_method_call_get_name(call),
              error ? error->message : "unknown");
  }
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

bool LookupBoolArg(FlValue* args, const char* key, bool fallback) {
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
    return fallback;
  }
  FlValue* v = fl_value_lookup_string(args, key);
  if (v == nullptr || fl_value_get_type(v) != FL_VALUE_TYPE_BOOL) {
    return fallback;
  }
  return fl_value_get_bool(v) != FALSE;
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

struct EnvDispatch {
  FlMethodCall* call = nullptr;
  std::shared_ptr<std::atomic<bool>> alive;
  bool has_fingerprint = false;
  std::string local_boxes_path;
  std::string device_id;
};

gboolean DeliverEnvironmentOnMainLoop(gpointer user_data) {
  std::unique_ptr<EnvDispatch> d(static_cast<EnvDispatch*>(user_data));
  if (d->alive && d->alive->load()) {
    g_autoptr(FlValue) map = fl_value_new_map();
    fl_value_set_string_take(
        map, "biometryKind",
        fl_value_new_string(d->has_fingerprint ? "fingerprint" : "none"));
    fl_value_set_string_take(map, "isICloudAvailable",
                             fl_value_new_bool(FALSE));
    fl_value_set_string_take(map, "cloudSyncKind", fl_value_new_string("none"));
    fl_value_set_string_take(map, "localBoxesPath",
                             fl_value_new_string(d->local_boxes_path.c_str()));
    fl_value_set_string_take(map, "deviceId",
                             fl_value_new_string(d->device_id.c_str()));
    fl_value_set_string_take(map, "supportsSyncedFolderConfig",
                             fl_value_new_bool(TRUE));
    fl_value_set_string_take(map, "supportsPhotoLibrary",
                             fl_value_new_bool(FALSE));
    fl_value_set_string_take(map, "supportsDeletePhotoOriginals",
                             fl_value_new_bool(FALSE));
    fl_value_set_string_take(map, "supportsFoldPostures",
                             fl_value_new_bool(FALSE));
    fl_value_set_string_take(map, "supportsScreenCaptureBlock",
                             fl_value_new_bool(FALSE));
    fl_value_set_string_take(map, "supportsVisionOverlay",
                             fl_value_new_bool(FALSE));
    fl_value_set_string_take(map, "supportsNativePageLift",
                             fl_value_new_bool(FALSE));
    RespondSuccess(d->call, map);
  }
  g_object_unref(d->call);
  return G_SOURCE_REMOVE;
}

struct SeedDispatch {
  FlMethodCall* call = nullptr;
  std::shared_ptr<std::atomic<bool>> alive;
  BiometricSeedResult result;
};

gboolean DeliverBiometricSeedOnMainLoop(gpointer user_data) {
  std::unique_ptr<SeedDispatch> d(static_cast<SeedDispatch*>(user_data));
  if (d->alive && d->alive->load()) {
    if (d->result.ok && d->result.seed.size() == 96) {
      g_autoptr(FlValue) bytes =
          fl_value_new_uint8_list(d->result.seed.data(), d->result.seed.size());
      SecureZeroize(d->result.seed.data(), d->result.seed.size());
      RespondSuccess(d->call, bytes);
      // Zeroize the FlValue uint8_list buffer immediately after synchronous
      // binary messenger serialization.
      const size_t fl_len = fl_value_get_length(bytes);
      uint8_t* fl_buf = const_cast<uint8_t*>(fl_value_get_uint8_list(bytes));
      if (fl_buf != nullptr && fl_len > 0) {
        SecureZeroize(fl_buf, fl_len);
      }
    } else {
      const char* code = d->result.error_code.empty()
                             ? "biometric_auth_failed"
                             : d->result.error_code.c_str();
      const char* msg = d->result.error_message.empty()
                            ? "Biometric verification failed."
                            : d->result.error_message.c_str();
      RespondError(d->call, code, msg);
    }
  } else if (!d->result.seed.empty()) {
    SecureZeroize(d->result.seed.data(), d->result.seed.size());
  }
  g_object_unref(d->call);
  return G_SOURCE_REMOVE;
}

struct BoxLabelsDispatch {
  FlMethodCall* call = nullptr;
  std::shared_ptr<std::atomic<bool>> alive;
  std::map<std::string, std::string> labels;
};

gboolean DeliverBoxLabelsOnMainLoop(gpointer user_data) {
  std::unique_ptr<BoxLabelsDispatch> d(
      static_cast<BoxLabelsDispatch*>(user_data));
  if (d->alive && d->alive->load()) {
    g_autoptr(FlValue) map = fl_value_new_map();
    for (const auto& [id, name] : d->labels) {
      fl_value_set_string_take(map, id.c_str(),
                               fl_value_new_string(name.c_str()));
    }
    RespondSuccess(d->call, map);
  }
  g_object_unref(d->call);
  return G_SOURCE_REMOVE;
}

struct VoidDispatch {
  FlMethodCall* call = nullptr;
  std::shared_ptr<std::atomic<bool>> alive;
};

gboolean DeliverVoidOnMainLoop(gpointer user_data) {
  std::unique_ptr<VoidDispatch> d(static_cast<VoidDispatch*>(user_data));
  if (d->alive && d->alive->load()) {
    RespondSuccess(d->call, nullptr);
  }
  g_object_unref(d->call);
  return G_SOURCE_REMOVE;
}

std::string FormatClipboardTimestamp() {
  struct timespec ts {};
  clock_gettime(CLOCK_REALTIME, &ts);
  struct tm local_tm {};
  localtime_r(&ts.tv_sec, &local_tm);
  char date_buf[32] = {};
  strftime(date_buf, sizeof(date_buf), "%Y%m%d_%H%M%S", &local_tm);
  char full_buf[48] = {};
  snprintf(full_buf, sizeof(full_buf), "%s_%03ld", date_buf,
           static_cast<long>(ts.tv_nsec / 1000000L));
  return std::string(full_buf);
}

bool WriteFileStrictNewNoFollow(const std::string& path,
                                const uint8_t* data,
                                size_t len) {
  if (path.empty() || data == nullptr || len == 0) {
    return false;
  }
  const int fd = open(path.c_str(),
                      O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC,
                      0600);
  if (fd < 0) {
    return false;
  }
  size_t written_total = 0;
  bool ok = true;
  while (written_total < len) {
    const ssize_t n = write(fd, data + written_total, len - written_total);
    if (n < 0) {
      if (errno == EINTR) continue;
      ok = false;
      break;
    }
    if (n == 0) {
      ok = false;
      break;
    }
    written_total += static_cast<size_t>(n);
  }
  if (close(fd) != 0) {
    ok = false;
  }
  if (!ok) {
    unlink(path.c_str());
  }
  return ok;
}

constexpr uint64_t kMaxClipboardImagePixels = 40000000ULL;

struct StagedImportDispatch {
  FlMethodCall* call = nullptr;
  std::shared_ptr<std::atomic<bool>> alive;
  std::vector<StagedFileInfo> files;
};

gboolean DeliverStagedImportOnMainLoop(gpointer user_data) {
  std::unique_ptr<StagedImportDispatch> d(
      static_cast<StagedImportDispatch*>(user_data));
  if (d->alive && d->alive->load()) {
    g_autoptr(FlValue) list = StagedFilesToFlValue(d->files);
    RespondSuccess(d->call, list);
  }
  g_object_unref(d->call);
  return G_SOURCE_REMOVE;
}

struct ClipboardRequestCtx {
  std::shared_ptr<std::atomic<bool>> alive;
  FlMethodCall* call = nullptr;
};

void OnClipboardImageReceived(GtkClipboard* /*clip*/,
                              GdkPixbuf* pixbuf,
                              gpointer user_data) {
  std::unique_ptr<ClipboardRequestCtx> ctx(
      static_cast<ClipboardRequestCtx*>(user_data));
  if (!ctx->alive || !ctx->alive->load()) {
    g_object_unref(ctx->call);
    return;
  }
  if (pixbuf == nullptr) {
    g_autoptr(FlValue) empty = fl_value_new_list();
    RespondSuccess(ctx->call, empty);
    g_object_unref(ctx->call);
    return;
  }
  const int w = gdk_pixbuf_get_width(pixbuf);
  const int h = gdk_pixbuf_get_height(pixbuf);
  if (w <= 0 || h <= 0 ||
      static_cast<uint64_t>(w) >
          kMaxClipboardImagePixels / static_cast<uint64_t>(h)) {
    g_autoptr(FlValue) empty = fl_value_new_list();
    RespondSuccess(ctx->call, empty);
    g_object_unref(ctx->call);
    return;
  }

  // GTK owns the callback pixbuf argument; take our own ref for the worker.
  GdkPixbuf* owned = GDK_PIXBUF(g_object_ref(pixbuf));
  FlMethodCall* call_ref = ctx->call;
  ctx->call = nullptr;
  std::shared_ptr<std::atomic<bool>> alive = std::move(ctx->alive);
  std::thread([call_ref, alive = std::move(alive), owned]() {
    g_autoptr(GdkPixbuf) owned_pixbuf = owned;
    auto* d = new StagedImportDispatch();
    d->call = call_ref;
    d->alive = alive;

    if (alive->load()) {
      gchar* png_buf = nullptr;
      gsize png_len = 0;
      g_autoptr(GError) err = nullptr;
      const gboolean encoded = gdk_pixbuf_save_to_buffer(
          owned_pixbuf, &png_buf, &png_len, "png", &err,
          static_cast<const char*>(nullptr));
      if (encoded && png_buf != nullptr && png_len > 0 &&
          png_len <= kMaxClipboardImageBytes) {
        const std::string dir =
            LinuxFilePortals::CreatePrivateImportStagingDir();
        if (!dir.empty()) {
          const std::string path =
              dir + "/Pasted_" + FormatClipboardTimestamp() + ".png";
          const bool wrote = WriteFileStrictNewNoFollow(
              path, reinterpret_cast<const uint8_t*>(png_buf), png_len);
          SecureZeroize(png_buf, png_len);
          g_free(png_buf);
          png_buf = nullptr;

          if (wrote) {
            if (alive->load()) {
              StagedFileInfo info = ExtractStagedFileInfo(path);
              info.delete_after_import = true;
              d->files.push_back(std::move(info));
            } else {
              unlink(path.c_str());
              rmdir(dir.c_str());
            }
          } else {
            rmdir(dir.c_str());
          }
        }
      }
      if (png_buf != nullptr) {
        if (png_len > 0) {
          SecureZeroize(png_buf, png_len);
        }
        g_free(png_buf);
      }
    }
    g_idle_add(DeliverStagedImportOnMainLoop, d);
  }).detach();
}

void OnClipboardUrisReceived(GtkClipboard* clip,
                             gchar** uris,
                             gpointer user_data) {
  std::unique_ptr<ClipboardRequestCtx> ctx(
      static_cast<ClipboardRequestCtx*>(user_data));
  if (!ctx->alive || !ctx->alive->load()) {
    g_object_unref(ctx->call);
    return;
  }

  // GTK owns `uris` in GtkClipboardURIReceivedFunc — do NOT call g_strfreev.
  std::vector<std::string> paths;
  if (uris != nullptr) {
    for (size_t i = 0; uris[i] != nullptr && paths.size() < kMaxClipboardFiles;
         ++i) {
      gchar* filename = g_filename_from_uri(uris[i], nullptr, nullptr);
      if (filename != nullptr) {
        if (filename[0] != '\0') {
          paths.emplace_back(filename);
        }
        g_free(filename);
      }
    }
  }

  if (!paths.empty()) {
    FlMethodCall* call_ref = ctx->call;
    ctx->call = nullptr;
    std::shared_ptr<std::atomic<bool>> alive = std::move(ctx->alive);
    std::thread([call_ref, alive = std::move(alive),
                 paths = std::move(paths)]() {
      auto* d = new StagedImportDispatch();
      d->call = call_ref;
      d->alive = alive;
      if (alive->load()) {
        d->files = StagePathsForImport(paths);
      }
      g_idle_add(DeliverStagedImportOnMainLoop, d);
    }).detach();
    return;
  }

  if (clip != nullptr) {
    gtk_clipboard_request_image(clip, OnClipboardImageReceived, ctx.release());
    return;
  }

  g_autoptr(FlValue) empty = fl_value_new_list();
  RespondSuccess(ctx->call, empty);
  g_object_unref(ctx->call);
}

struct SharedFilesDispatch {
  LinuxPlatformBridge* bridge = nullptr;
  std::shared_ptr<std::atomic<bool>> alive;
  std::vector<StagedFileInfo> files;
};

}  // namespace

LinuxPlatformBridge::LinuxPlatformBridge(FlBinaryMessenger* messenger,
                                         GtkWindow* window,
                                         LinuxMprisBridge* mpris_bridge)
    : window_(window),
      mpris_bridge_(mpris_bridge),
      file_portals_(std::make_unique<LinuxFilePortals>()),
      secret_store_(std::make_shared<LinuxSecretStore>()),
      alive_(std::make_shared<std::atomic<bool>>(true)) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  platform_channel_ = fl_method_channel_new(messenger, kPlatformChannel,
                                            FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      platform_channel_, OnPlatformMethodCall, this, nullptr);

  share_target_channel_ = fl_method_channel_new(messenger, kShareTargetChannel,
                                                FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      share_target_channel_, OnShareTargetMethodCall, this, nullptr);
}

LinuxPlatformBridge::~LinuxPlatformBridge() {
  if (alive_) {
    alive_->store(false);
  }
  if (file_portals_) {
    file_portals_->Shutdown();
    file_portals_.reset();
  }
  if (platform_channel_ != nullptr) {
    fl_method_channel_set_method_call_handler(platform_channel_, nullptr,
                                              nullptr, nullptr);
    g_clear_object(&platform_channel_);
  }
  if (share_target_channel_ != nullptr) {
    fl_method_channel_set_method_call_handler(share_target_channel_, nullptr,
                                              nullptr, nullptr);
    g_clear_object(&share_target_channel_);
  }
  on_session_lock_ = nullptr;
}

void LinuxPlatformBridge::SetOnSessionLock(
    std::function<void(const std::string& box_id)> cb) {
  on_session_lock_ = std::move(cb);
}

void LinuxPlatformBridge::EmitOsSessionLocked() {
  if (platform_channel_ == nullptr) return;
  fl_method_channel_invoke_method(platform_channel_, "osSessionLocked", nullptr,
                                  nullptr, nullptr, nullptr);
}

void LinuxPlatformBridge::EmitRemoteCommand(
    const std::string& command,
    std::optional<double> position_seconds) {
  if (platform_channel_ == nullptr) return;
  g_autoptr(FlValue) args = fl_value_new_map();
  fl_value_set_string_take(args, "command",
                           fl_value_new_string(command.c_str()));
  if (position_seconds.has_value()) {
    fl_value_set_string_take(args, "positionSeconds",
                             fl_value_new_float(*position_seconds));
  }
  fl_method_channel_invoke_method(platform_channel_, "remoteCommand", args,
                                  nullptr, nullptr, nullptr);
}

void LinuxPlatformBridge::EnqueueSharedFilePaths(
    std::vector<std::string> paths) {
  if (paths.empty()) return;

  LinuxPlatformBridge* bridge = this;
  std::shared_ptr<std::atomic<bool>> alive = alive_;
  std::thread([bridge, alive = std::move(alive),
               paths = std::move(paths)]() {
    auto* dispatch = new SharedFilesDispatch();
    dispatch->bridge = bridge;
    dispatch->alive = alive;
    if (alive->load()) {
      dispatch->files = StagePathsForImport(paths);
    }
    g_idle_add(
        [](gpointer user_data) -> gboolean {
          std::unique_ptr<SharedFilesDispatch> d(
              static_cast<SharedFilesDispatch*>(user_data));
          if (d->alive && d->alive->load() && d->bridge != nullptr &&
              !d->files.empty()) {
            d->bridge->DeliverStagedSharedFiles(std::move(d->files));
          }
          return G_SOURCE_REMOVE;
        },
        dispatch);
  }).detach();
}

void LinuxPlatformBridge::DeliverStagedSharedFiles(
    std::vector<StagedFileInfo> staged) {
  if (staged.empty()) return;
  if (share_target_ready_ && share_target_channel_ != nullptr) {
    g_autoptr(FlValue) args = fl_value_new_map();
    fl_value_set_string_take(args, "files", StagedFilesToFlValue(staged));
    fl_method_channel_invoke_method(share_target_channel_, "sharedFiles", args,
                                    nullptr, nullptr, nullptr);
  } else {
    pending_shared_files_.insert(pending_shared_files_.end(),
                                 std::make_move_iterator(staged.begin()),
                                 std::make_move_iterator(staged.end()));
  }
}

void LinuxPlatformBridge::OnPlatformMethodCall(FlMethodChannel* /*channel*/,
                                               FlMethodCall* method_call,
                                               gpointer user_data) {
  auto* self = static_cast<LinuxPlatformBridge*>(user_data);
  if (self != nullptr) {
    self->HandlePlatformMethodCall(method_call);
  }
}

void LinuxPlatformBridge::OnShareTargetMethodCall(FlMethodChannel* /*channel*/,
                                                  FlMethodCall* method_call,
                                                  gpointer user_data) {
  auto* self = static_cast<LinuxPlatformBridge*>(user_data);
  if (self != nullptr) {
    self->HandleShareTargetMethodCall(method_call);
  }
}

void LinuxPlatformBridge::HandleShareTargetMethodCall(
    FlMethodCall* method_call) {
  const gchar* method = fl_method_call_get_name(method_call);
  if (std::strcmp(method, "takePendingSharedFiles") == 0) {
    share_target_ready_ = true;
    g_autoptr(FlValue) list = StagedFilesToFlValue(pending_shared_files_);
    pending_shared_files_.clear();
    RespondSuccess(method_call, list);
    return;
  }
  fl_method_call_respond_not_implemented(method_call, nullptr);
}

void LinuxPlatformBridge::HandlePlatformMethodCall(FlMethodCall* method_call) {
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);

  if (std::strcmp(method, "getEnvironment") == 0) {
    HandleGetEnvironment(method_call);
    return;
  }
  if (std::strcmp(method, "biometricSeedCreate") == 0) {
    HandleBiometricSeedCreate(method_call, args);
    return;
  }
  if (std::strcmp(method, "biometricSeedFetch") == 0) {
    HandleBiometricSeedFetch(method_call, args);
    return;
  }
  if (std::strcmp(method, "biometricSeedDelete") == 0) {
    HandleBiometricSeedDelete(method_call, args);
    return;
  }
  if (std::strcmp(method, "getBoxLabels") == 0) {
    HandleGetBoxLabels(method_call);
    return;
  }
  if (std::strcmp(method, "setBoxLabel") == 0) {
    HandleSetBoxLabel(method_call, args);
    return;
  }
  if (std::strcmp(method, "deleteBoxLabel") == 0) {
    HandleDeleteBoxLabel(method_call, args);
    return;
  }
  if (std::strcmp(method, "getPrefs") == 0) {
    g_autoptr(FlValue) prefs = secret_store_->GetPrefs();
    RespondSuccess(method_call, prefs);
    return;
  }
  if (std::strcmp(method, "setPref") == 0) {
    const std::string key = LookupStringArg(args, "key");
    if (key.empty()) {
      RespondError(method_call, "invalid_argument", "Missing pref key.");
      return;
    }
    FlValue* val = (args != nullptr &&
                    fl_value_get_type(args) == FL_VALUE_TYPE_MAP)
                       ? fl_value_lookup_string(args, "value")
                       : nullptr;
    if (!secret_store_->SetPref(key, val)) {
      RespondError(method_call, "pref_write_failed",
                   "Failed to persist preference.");
      return;
    }
    RespondSuccess(method_call, nullptr);
    return;
  }
  if (std::strcmp(method, "setBlockScreenCapture") == 0) {
    RespondSuccess(method_call, nullptr);
    return;
  }
  if (std::strcmp(method, "pickSyncedFolder") == 0) {
    file_portals_->PickSyncedFolder(window_, method_call);
    return;
  }
  if (std::strcmp(method, "pickPhotos") == 0) {
    g_autoptr(FlValue) empty = fl_value_new_list();
    RespondSuccess(method_call, empty);
    return;
  }
  if (std::strcmp(method, "deletePhotoAssets") == 0) {
    g_autoptr(FlValue) f = fl_value_new_bool(FALSE);
    RespondSuccess(method_call, f);
    return;
  }
  if (std::strcmp(method, "pickFiles") == 0) {
    const bool allow_multiple = LookupBoolArg(args, "allowMultiple", true);
    file_portals_->PickFiles(window_, allow_multiple, method_call);
    return;
  }
  if (std::strcmp(method, "readClipboardForImport") == 0) {
    GtkClipboard* clip = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
    if (clip == nullptr) {
      g_autoptr(FlValue) empty = fl_value_new_list();
      RespondSuccess(method_call, empty);
      return;
    }

    // Async request avoids spinning a nested GMainLoop (no UAF on window close
    // and no re-entrancy into HandlePlatformMethodCall).
    auto* ctx = new ClipboardRequestCtx{
        alive_,
        FL_METHOD_CALL(g_object_ref(method_call)),
    };
    gtk_clipboard_request_uris(clip, OnClipboardUrisReceived, ctx);
    return;
  }
  if (std::strcmp(method, "pickBundle") == 0) {
    file_portals_->PickBundle(window_, method_call);
    return;
  }
  if (std::strcmp(method, "exportBundle") == 0) {
    const std::string source_path = LookupStringArg(args, "sourcePath");
    const std::string suggested_name = LookupStringArg(args, "suggestedName");
    if (source_path.empty() || suggested_name.empty()) {
      RespondError(method_call, "invalid_argument",
                   "Missing exportBundle args.");
      return;
    }
    std::vector<std::string> authorized_roots;
    const std::string local_boxes = secret_store_->GetLocalBoxesPath();
    if (!local_boxes.empty()) {
      authorized_roots.push_back(local_boxes);
    }
    g_autoptr(FlValue) prefs = secret_store_->GetPrefs();
    const std::string synced_folder =
        LookupStringArg(prefs, "pref.syncedFolderPath");
    if (!synced_folder.empty()) {
      authorized_roots.push_back(synced_folder);
    }
    file_portals_->ExportBundle(window_, source_path, suggested_name,
                                std::move(authorized_roots), method_call);
    return;
  }
  if (std::strcmp(method, "shareDecryptedFiles") == 0) {
    std::vector<DecryptedFilePayload> files;
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* raw_files = fl_value_lookup_string(args, "files");
      if (raw_files != nullptr &&
          fl_value_get_type(raw_files) == FL_VALUE_TYPE_LIST) {
        const size_t n = fl_value_get_length(raw_files);
        for (size_t i = 0; i < n; ++i) {
          FlValue* entry = fl_value_get_list_value(raw_files, i);
          if (entry == nullptr ||
              fl_value_get_type(entry) != FL_VALUE_TYPE_MAP) {
            continue;
          }
          const std::string name = LookupStringArg(entry, "name");
          FlValue* bytes_val = fl_value_lookup_string(entry, "bytes");
          if (bytes_val == nullptr ||
              fl_value_get_type(bytes_val) != FL_VALUE_TYPE_UINT8_LIST) {
            continue;
          }
          const uint8_t* ptr = fl_value_get_uint8_list(bytes_val);
          const size_t len = fl_value_get_length(bytes_val);
          DecryptedFilePayload payload;
          payload.name = name;
          if (ptr != nullptr && len > 0) {
            payload.bytes.assign(ptr, ptr + len);
          }
          files.push_back(std::move(payload));
        }
      }
    }
    file_portals_->ShareDecryptedFiles(window_, std::move(files), method_call);
    return;
  }
  if (std::strcmp(method, "shareStagedFiles") == 0) {
    std::vector<std::string> paths;
    const std::string cleanup_dir = LookupStringArg(args, "cleanupDirPath");
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* raw_paths = fl_value_lookup_string(args, "paths");
      if (raw_paths != nullptr &&
          fl_value_get_type(raw_paths) == FL_VALUE_TYPE_LIST) {
        const size_t n = fl_value_get_length(raw_paths);
        for (size_t i = 0; i < n; ++i) {
          FlValue* p = fl_value_get_list_value(raw_paths, i);
          if (p != nullptr && fl_value_get_type(p) == FL_VALUE_TYPE_STRING) {
            paths.emplace_back(fl_value_get_string(p));
          }
        }
      }
    }
    file_portals_->ShareStagedFiles(window_, std::move(paths), cleanup_dir,
                                    method_call);
    return;
  }
  if (std::strcmp(method, "updateNowPlaying") == 0) {
    HandleUpdateNowPlaying(method_call, args);
    return;
  }
  if (std::strcmp(method, "clearNowPlaying") == 0) {
    if (mpris_bridge_ != nullptr) {
      mpris_bridge_->ClearNowPlaying();
    }
    RespondSuccess(method_call, nullptr);
    return;
  }

  // Session lock hooks: synchronously clear Now Playing and revoke drags.
  if (std::strcmp(method, "syncSessionLock") == 0 ||
      std::strcmp(method, "syncSessionLockAll") == 0) {
    const std::string box_id = (std::strcmp(method, "syncSessionLock") == 0)
                                   ? LookupStringArg(args, "boxId")
                                   : "";
    HandleSyncSessionLock(method_call, box_id);
    return;
  }

  if (std::strcmp(method, "openComicSession") == 0 ||
      std::strcmp(method, "readComicPage") == 0) {
    fl_method_call_respond_not_implemented(method_call, nullptr);
    return;
  }

  // Clean no-ops / unsupported Apple-only bridges.
  if (std::strcmp(method, "syncDomains") == 0 ||
      std::strcmp(method, "syncSessionUnlock") == 0 ||
      std::strcmp(method, "listUnlockedSessionBoxIds") == 0 ||
      std::strcmp(method, "setPageContextMenus") == 0 ||
      std::strcmp(method, "visionDismissOverlay") == 0 ||
      std::strcmp(method, "pdfOpenFromBytes") == 0 ||
      std::strcmp(method, "pdfRenderPage") == 0 ||
      std::strcmp(method, "pdfClose") == 0 ||
      std::strcmp(method, "closeComicSession") == 0) {
    RespondSuccess(method_call, nullptr);
    return;
  }

  if (std::strcmp(method, "visionIsSupported") == 0 ||
      std::strcmp(method, "showDictionaryLookup") == 0) {
    g_autoptr(FlValue) f = fl_value_new_bool(FALSE);
    RespondSuccess(method_call, f);
    return;
  }
  if (std::strcmp(method, "visionPresentOverlay") == 0) {
    g_autoptr(FlValue) s = fl_value_new_string("unsupported");
    RespondSuccess(method_call, s);
    return;
  }
  if (std::strcmp(method, "visionDetectCapabilities") == 0) {
    g_autoptr(FlValue) caps = fl_value_new_map();
    fl_value_set_string_take(caps, "hasSubject", fl_value_new_bool(FALSE));
    fl_value_set_string_take(caps, "hasText", fl_value_new_bool(FALSE));
    RespondSuccess(method_call, caps);
    return;
  }

  fl_method_call_respond_not_implemented(method_call, nullptr);
}

void LinuxPlatformBridge::HandleGetEnvironment(FlMethodCall* method_call) {
  FlMethodCall* call_ref = FL_METHOD_CALL(g_object_ref(method_call));
  std::shared_ptr<LinuxSecretStore> store = secret_store_;
  std::shared_ptr<std::atomic<bool>> alive = alive_;

  std::thread([call_ref, store = std::move(store), alive = std::move(alive)]() {
    auto* d = new EnvDispatch();
    d->call = call_ref;
    d->alive = alive;
    if (alive->load()) {
      d->local_boxes_path = store->GetLocalBoxesPath();
      d->device_id = store->GetOrCreateDeviceId();
      d->has_fingerprint = store->HasEnrolledFingerprint();
    }
    g_idle_add(DeliverEnvironmentOnMainLoop, d);
  }).detach();
}

void LinuxPlatformBridge::HandleBiometricSeedCreate(FlMethodCall* method_call,
                                                    FlValue* args) {
  const std::string account = LookupStringArg(args, "account");
  FlMethodCall* call_ref = FL_METHOD_CALL(g_object_ref(method_call));
  std::shared_ptr<LinuxSecretStore> store = secret_store_;
  std::shared_ptr<std::atomic<bool>> alive = alive_;

  std::thread([call_ref, store = std::move(store), alive = std::move(alive),
               account]() {
    auto* d = new SeedDispatch();
    d->call = call_ref;
    d->alive = alive;
    if (alive->load()) {
      d->result = store->CreateBiometricSeed(account);
    }
    g_idle_add(DeliverBiometricSeedOnMainLoop, d);
  }).detach();
}

void LinuxPlatformBridge::HandleBiometricSeedFetch(FlMethodCall* method_call,
                                                   FlValue* args) {
  const std::string account = LookupStringArg(args, "account");
  const std::string reason = LookupStringArg(args, "reason");
  FlMethodCall* call_ref = FL_METHOD_CALL(g_object_ref(method_call));
  std::shared_ptr<LinuxSecretStore> store = secret_store_;
  std::shared_ptr<std::atomic<bool>> alive = alive_;

  std::thread([call_ref, store = std::move(store), alive = std::move(alive),
               account, reason]() {
    auto* d = new SeedDispatch();
    d->call = call_ref;
    d->alive = alive;
    if (alive->load()) {
      d->result = store->FetchBiometricSeed(account, reason);
    }
    g_idle_add(DeliverBiometricSeedOnMainLoop, d);
  }).detach();
}

void LinuxPlatformBridge::HandleBiometricSeedDelete(FlMethodCall* method_call,
                                                    FlValue* args) {
  const std::string account = LookupStringArg(args, "account");
  if (account.empty()) {
    RespondSuccess(method_call, nullptr);
    return;
  }

  FlMethodCall* call_ref = FL_METHOD_CALL(g_object_ref(method_call));
  std::shared_ptr<LinuxSecretStore> store = secret_store_;
  std::shared_ptr<std::atomic<bool>> alive = alive_;

  std::thread([call_ref, store = std::move(store), alive = std::move(alive),
               account]() {
    if (alive->load()) {
      store->DeleteBiometricSeed(account);
    }
    auto* d = new VoidDispatch{call_ref, alive};
    g_idle_add(DeliverVoidOnMainLoop, d);
  }).detach();
}

void LinuxPlatformBridge::HandleGetBoxLabels(FlMethodCall* method_call) {
  FlMethodCall* call_ref = FL_METHOD_CALL(g_object_ref(method_call));
  std::shared_ptr<LinuxSecretStore> store = secret_store_;
  std::shared_ptr<std::atomic<bool>> alive = alive_;

  std::thread([call_ref, store = std::move(store), alive = std::move(alive)]() {
    auto* d = new BoxLabelsDispatch();
    d->call = call_ref;
    d->alive = alive;
    if (alive->load()) {
      d->labels = store->GetBoxLabels();
    }
    g_idle_add(DeliverBoxLabelsOnMainLoop, d);
  }).detach();
}

void LinuxPlatformBridge::HandleSetBoxLabel(FlMethodCall* method_call,
                                            FlValue* args) {
  const std::string box_id = LookupStringArg(args, "boxId");
  const std::string name = LookupStringArg(args, "name");
  if (box_id.empty() || name.empty()) {
    RespondError(method_call, "invalid_argument", "Missing box label args.");
    return;
  }

  FlMethodCall* call_ref = FL_METHOD_CALL(g_object_ref(method_call));
  std::shared_ptr<LinuxSecretStore> store = secret_store_;
  std::shared_ptr<std::atomic<bool>> alive = alive_;

  std::thread([call_ref, store = std::move(store), alive = std::move(alive),
               box_id, name]() {
    if (alive->load()) {
      store->SetBoxLabel(box_id, name);
    }
    auto* d = new VoidDispatch{call_ref, alive};
    g_idle_add(DeliverVoidOnMainLoop, d);
  }).detach();
}

void LinuxPlatformBridge::HandleDeleteBoxLabel(FlMethodCall* method_call,
                                               FlValue* args) {
  const std::string box_id = LookupStringArg(args, "boxId");
  if (box_id.empty()) {
    RespondSuccess(method_call, nullptr);
    return;
  }

  FlMethodCall* call_ref = FL_METHOD_CALL(g_object_ref(method_call));
  std::shared_ptr<LinuxSecretStore> store = secret_store_;
  std::shared_ptr<std::atomic<bool>> alive = alive_;

  std::thread([call_ref, store = std::move(store), alive = std::move(alive),
               box_id]() {
    if (alive->load()) {
      store->DeleteBoxLabel(box_id);
    }
    auto* d = new VoidDispatch{call_ref, alive};
    g_idle_add(DeliverVoidOnMainLoop, d);
  }).detach();
}

void LinuxPlatformBridge::HandleSyncSessionLock(FlMethodCall* method_call,
                                                const std::string& box_id) {
  if (on_session_lock_) {
    on_session_lock_(box_id);
  }
  if (mpris_bridge_ != nullptr) {
    mpris_bridge_->ClearNowPlaying();
  }

  const bool include_drag_dirs = box_id.empty();
  FlMethodCall* call_ref = FL_METHOD_CALL(g_object_ref(method_call));
  std::shared_ptr<std::atomic<bool>> alive = alive_;

  std::thread([call_ref, alive = std::move(alive), include_drag_dirs]() {
    LinuxFilePortals::PurgeTempStaging(include_drag_dirs);
    auto* d = new VoidDispatch{call_ref, alive};
    g_idle_add(DeliverVoidOnMainLoop, d);
  }).detach();
}

void LinuxPlatformBridge::HandleUpdateNowPlaying(FlMethodCall* method_call,
                                                 FlValue* args) {
  if (mpris_bridge_ != nullptr) {
    NowPlayingState state;
    state.title = LookupStringArg(args, "title");
    state.artist = LookupStringArg(args, "artist");
    state.duration_seconds = LookupDoubleArg(args, "durationSeconds", 0.0);
    state.position_seconds = LookupDoubleArg(args, "positionSeconds", 0.0);
    state.is_playing = LookupBoolArg(args, "isPlaying", false);
    state.playback_rate = LookupDoubleArg(args, "playbackRate", 1.0);
    mpris_bridge_->UpdateNowPlaying(state);
  }
  RespondSuccess(method_call, nullptr);
}

}  // namespace tamalock
