#include "platform_bridge/linux_platform_bridge.h"

#include <cerrno>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <fcntl.h>
#include <iterator>
#include <thread>
#include <unistd.h>
#include <utility>

#include "platform_bridge/linux_mpris_bridge.h"

namespace tamalock {

namespace {

constexpr const char* kShareTargetChannel =
    "com.aokazenozomi.tamalock/share_target";
constexpr size_t kMaxClipboardFiles = 512;
constexpr size_t kMaxClipboardImageBytes = 64U * 1024U * 1024U;
constexpr uint64_t kMaxClipboardImagePixels = 40000000ULL;

// Pigeon v32 Linux *_dispose unconditionally invokes user_data_free_func when
// user_data != nullptr, so passing nullptr crashes with SIGSEGV on teardown.
void NoOpDestroy(gpointer /*user_data*/) {}

void OnRemoteCommandFinished(GObject* source_object,
                             GAsyncResult* result,
                             gpointer /*user_data*/) {
  g_autoptr(TamalockPigeonNativeHostEventsApiOnRemoteCommandResponse) resp =
      tamalock_pigeon_native_host_events_api_on_remote_command_finish(
          TAMALOCK_PIGEON_NATIVE_HOST_EVENTS_API(source_object), result,
          nullptr);
  (void)resp;
}

void OnOsSessionLockedFinished(GObject* source_object,
                               GAsyncResult* result,
                               gpointer /*user_data*/) {
  g_autoptr(TamalockPigeonNativeHostEventsApiOnOsSessionLockedResponse) resp =
      tamalock_pigeon_native_host_events_api_on_os_session_locked_finish(
          TAMALOCK_PIGEON_NATIVE_HOST_EVENTS_API(source_object), result,
          nullptr);
  (void)resp;
}

void RespondMethodSuccess(FlMethodCall* call, FlValue* value) {
  g_autoptr(GError) error = nullptr;
  if (!fl_method_call_respond_success(call, value, &error)) {
    g_warning("Tamalock: respond_success(%s) failed: %s",
              fl_method_call_get_name(call),
              error ? error->message : "unknown");
  }
}

struct EnvDispatch {
  TamalockPigeonVaultEnvironmentApiResponseHandle* response_handle = nullptr;
  std::shared_ptr<std::atomic<bool>> alive;
  bool has_fingerprint = false;
  std::string local_boxes_path;
  std::string device_id;
};

gboolean DeliverEnvironmentOnMainLoop(gpointer user_data) {
  std::unique_ptr<EnvDispatch> d(static_cast<EnvDispatch*>(user_data));
  if (d->alive && d->alive->load()) {
    gboolean t = TRUE;
    gboolean f = FALSE;
    g_autoptr(TamalockPigeonHostVaultEnvironment) env =
        tamalock_pigeon_host_vault_environment_new(
            /*biometry_kind=*/d->has_fingerprint ? "fingerprint" : "none",
            /*is_i_cloud_available=*/FALSE,
            /*local_boxes_path=*/d->local_boxes_path.c_str(),
            /*icloud_boxes_path=*/nullptr,
            /*synced_boxes_path=*/nullptr,
            /*device_id=*/d->device_id.c_str(),
            /*cloud_sync_kind=*/"none",
            /*supports_synced_folder_config=*/&t,
            /*supports_photo_library=*/&f,
            /*supports_camera=*/&f,
            /*supports_delete_photo_originals=*/&f,
            /*supports_fold_postures=*/&f,
            /*supports_screen_capture_block=*/&f,
            /*supports_vision_overlay=*/&f,
            /*supports_native_page_lift=*/&f);
    tamalock_pigeon_vault_environment_api_respond_get_environment(
        d->response_handle, env);
  }
  g_object_unref(d->response_handle);
  return G_SOURCE_REMOVE;
}

using SeedRespondOkFn = void (*)(
    TamalockPigeonBiometricKeystoreApiResponseHandle*, const uint8_t*, size_t);
using SeedRespondErrFn = void (*)(
    TamalockPigeonBiometricKeystoreApiResponseHandle*,
    const gchar*,
    const gchar*,
    FlValue*);

struct SeedDispatch {
  TamalockPigeonBiometricKeystoreApiResponseHandle* response_handle = nullptr;
  std::shared_ptr<std::atomic<bool>> alive;
  SeedRespondOkFn respond_ok = nullptr;
  SeedRespondErrFn respond_err = nullptr;
  BiometricSeedResult result;
};

gboolean DeliverBiometricSeedOnMainLoop(gpointer user_data) {
  std::unique_ptr<SeedDispatch> d(static_cast<SeedDispatch*>(user_data));
  if (d->alive && d->alive->load()) {
    if (d->result.ok && d->result.seed.size() == 96) {
      d->respond_ok(d->response_handle, d->result.seed.data(),
                    d->result.seed.size());
      SecureZeroize(d->result.seed.data(), d->result.seed.size());
    } else {
      const char* code = d->result.error_code.empty()
                             ? "biometric_auth_failed"
                             : d->result.error_code.c_str();
      const char* msg = d->result.error_message.empty()
                            ? "Biometric verification failed."
                            : d->result.error_message.c_str();
      d->respond_err(d->response_handle, code, msg, nullptr);
    }
  } else if (!d->result.seed.empty()) {
    SecureZeroize(d->result.seed.data(), d->result.seed.size());
  }
  g_object_unref(d->response_handle);
  return G_SOURCE_REMOVE;
}

struct DeleteSeedDispatch {
  TamalockPigeonBiometricKeystoreApiResponseHandle* response_handle = nullptr;
  std::shared_ptr<std::atomic<bool>> alive;
};

gboolean DeliverDeleteSeedOnMainLoop(gpointer user_data) {
  std::unique_ptr<DeleteSeedDispatch> d(
      static_cast<DeleteSeedDispatch*>(user_data));
  if (d->alive && d->alive->load()) {
    tamalock_pigeon_biometric_keystore_api_respond_delete_seed96(
        d->response_handle);
  }
  g_object_unref(d->response_handle);
  return G_SOURCE_REMOVE;
}

using SystemVoidRespondFn =
    void (*)(TamalockPigeonSystemIntegrationApiResponseHandle*);

struct SystemVoidDispatch {
  TamalockPigeonSystemIntegrationApiResponseHandle* response_handle = nullptr;
  std::shared_ptr<std::atomic<bool>> alive;
  SystemVoidRespondFn respond = nullptr;
};

struct LegacyLabelsDispatch {
  TamalockPigeonSystemIntegrationApiResponseHandle* response_handle = nullptr;
  std::shared_ptr<std::atomic<bool>> alive;
  std::optional<std::string> json;
};

gboolean DeliverLegacyLabelsOnMainLoop(gpointer user_data) {
  std::unique_ptr<LegacyLabelsDispatch> d(
      static_cast<LegacyLabelsDispatch*>(user_data));
  if (d->alive && d->alive->load()) {
    tamalock_pigeon_system_integration_api_respond_read_legacy_box_labels_json(
        d->response_handle, d->json.has_value() ? d->json->c_str() : nullptr);
  }
  if (d->json.has_value() && !d->json->empty()) {
    SecureZeroize(d->json->data(), d->json->size());
  }
  g_object_unref(d->response_handle);
  return G_SOURCE_REMOVE;
}

gboolean DeliverSystemVoidOnMainLoop(gpointer user_data) {
  std::unique_ptr<SystemVoidDispatch> d(
      static_cast<SystemVoidDispatch*>(user_data));
  if (d->alive && d->alive->load() && d->respond != nullptr) {
    d->respond(d->response_handle);
  }
  g_object_unref(d->response_handle);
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

struct ClipboardImportDispatch {
  TamalockPigeonMediaImportApiResponseHandle* response_handle = nullptr;
  std::shared_ptr<std::atomic<bool>> alive;
  std::vector<StagedFileInfo> files;
};

gboolean DeliverClipboardImportOnMainLoop(gpointer user_data) {
  std::unique_ptr<ClipboardImportDispatch> d(
      static_cast<ClipboardImportDispatch*>(user_data));
  if (d->alive && d->alive->load()) {
    g_autoptr(FlValue) list = StagedFilesToPigeonFlValue(d->files);
    tamalock_pigeon_media_import_api_respond_read_clipboard_for_import(
        d->response_handle, list);
  }
  g_object_unref(d->response_handle);
  return G_SOURCE_REMOVE;
}

struct ClipboardRequestCtx {
  std::shared_ptr<std::atomic<bool>> alive;
  TamalockPigeonMediaImportApiResponseHandle* response_handle = nullptr;
};

void OnClipboardImageReceived(GtkClipboard* /*clip*/,
                              GdkPixbuf* pixbuf,
                              gpointer user_data) {
  std::unique_ptr<ClipboardRequestCtx> ctx(
      static_cast<ClipboardRequestCtx*>(user_data));
  if (!ctx->alive || !ctx->alive->load()) {
    g_object_unref(ctx->response_handle);
    return;
  }
  if (pixbuf == nullptr) {
    g_autoptr(FlValue) empty = fl_value_new_list();
    tamalock_pigeon_media_import_api_respond_read_clipboard_for_import(
        ctx->response_handle, empty);
    g_object_unref(ctx->response_handle);
    return;
  }
  const int w = gdk_pixbuf_get_width(pixbuf);
  const int h = gdk_pixbuf_get_height(pixbuf);
  if (w <= 0 || h <= 0 ||
      static_cast<uint64_t>(w) >
          kMaxClipboardImagePixels / static_cast<uint64_t>(h)) {
    g_autoptr(FlValue) empty = fl_value_new_list();
    tamalock_pigeon_media_import_api_respond_read_clipboard_for_import(
        ctx->response_handle, empty);
    g_object_unref(ctx->response_handle);
    return;
  }

  // GTK owns the callback pixbuf argument; take our own ref for the worker.
  GdkPixbuf* owned = GDK_PIXBUF(g_object_ref(pixbuf));
  TamalockPigeonMediaImportApiResponseHandle* handle = ctx->response_handle;
  ctx->response_handle = nullptr;
  std::shared_ptr<std::atomic<bool>> alive = std::move(ctx->alive);
  std::thread([handle, alive = std::move(alive), owned]() {
    g_autoptr(GdkPixbuf) owned_pixbuf = owned;
    auto* d = new ClipboardImportDispatch();
    d->response_handle = handle;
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
    g_idle_add(DeliverClipboardImportOnMainLoop, d);
  }).detach();
}

void OnClipboardUrisReceived(GtkClipboard* clip,
                             gchar** uris,
                             gpointer user_data) {
  std::unique_ptr<ClipboardRequestCtx> ctx(
      static_cast<ClipboardRequestCtx*>(user_data));
  if (!ctx->alive || !ctx->alive->load()) {
    g_object_unref(ctx->response_handle);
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
    TamalockPigeonMediaImportApiResponseHandle* handle = ctx->response_handle;
    ctx->response_handle = nullptr;
    std::shared_ptr<std::atomic<bool>> alive = std::move(ctx->alive);
    std::thread([handle, alive = std::move(alive),
                 paths = std::move(paths)]() {
      auto* d = new ClipboardImportDispatch();
      d->response_handle = handle;
      d->alive = alive;
      if (alive->load()) {
        d->files = StagePathsForImport(paths);
      }
      g_idle_add(DeliverClipboardImportOnMainLoop, d);
    }).detach();
    return;
  }

  if (clip != nullptr) {
    gtk_clipboard_request_image(clip, OnClipboardImageReceived, ctx.release());
    return;
  }

  g_autoptr(FlValue) empty = fl_value_new_list();
  tamalock_pigeon_media_import_api_respond_read_clipboard_for_import(
      ctx->response_handle, empty);
  g_object_unref(ctx->response_handle);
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
    : messenger_(messenger != nullptr
                     ? FL_BINARY_MESSENGER(g_object_ref(messenger))
                     : nullptr),
      window_(window),
      mpris_bridge_(mpris_bridge),
      file_portals_(std::make_unique<LinuxFilePortals>()),
      secret_store_(std::make_shared<LinuxSecretStore>()),
      alive_(std::make_shared<std::atomic<bool>>(true)) {
  if (messenger_ != nullptr) {
    static const TamalockPigeonVaultEnvironmentApiVTable
        kVaultEnvironmentVTable = {
            /*get_environment=*/&LinuxPlatformBridge::OnGetEnvironment,
        };
    tamalock_pigeon_vault_environment_api_set_method_handlers(
        messenger_, nullptr, &kVaultEnvironmentVTable, this, NoOpDestroy);

    static const TamalockPigeonBiometricKeystoreApiVTable
        kBiometricKeystoreVTable = {
            /*create_seed96=*/&LinuxPlatformBridge::OnCreateSeed96,
            /*fetch_seed96=*/&LinuxPlatformBridge::OnFetchSeed96,
            /*delete_seed96=*/&LinuxPlatformBridge::OnDeleteSeed96,
        };
    tamalock_pigeon_biometric_keystore_api_set_method_handlers(
        messenger_, nullptr, &kBiometricKeystoreVTable, this, NoOpDestroy);

    static const TamalockPigeonMediaImportApiVTable kMediaImportVTable = {
        /*pick_photos=*/&LinuxPlatformBridge::OnPickPhotos,
        /*capture_from_camera=*/&LinuxPlatformBridge::OnCaptureFromCamera,
        /*delete_photo_assets=*/&LinuxPlatformBridge::OnDeletePhotoAssets,
        /*pick_files=*/&LinuxPlatformBridge::OnPickFiles,
        /*read_clipboard_for_import=*/
        &LinuxPlatformBridge::OnReadClipboardForImport,
        /*pick_bundle=*/&LinuxPlatformBridge::OnPickBundle,
        /*pick_synced_folder=*/&LinuxPlatformBridge::OnPickSyncedFolder,
        /*export_bundle=*/&LinuxPlatformBridge::OnExportBundle,
        /*share_decrypted_files=*/&LinuxPlatformBridge::OnShareDecryptedFiles,
        /*share_staged_files=*/&LinuxPlatformBridge::OnShareStagedFiles,
    };
    tamalock_pigeon_media_import_api_set_method_handlers(
        messenger_, nullptr, &kMediaImportVTable, this, NoOpDestroy);

    static const TamalockPigeonSystemIntegrationApiVTable
        kSystemIntegrationVTable = {
            /*sync_domains=*/&LinuxPlatformBridge::OnSyncDomains,
            /*list_unlocked_session_box_ids=*/
            &LinuxPlatformBridge::OnListUnlockedSessionBoxIds,
            /*sync_session_unlock=*/&LinuxPlatformBridge::OnSyncSessionUnlock,
            /*sync_session_lock=*/&LinuxPlatformBridge::OnSyncSessionLock,
            /*sync_session_lock_all=*/
            &LinuxPlatformBridge::OnSyncSessionLockAll,
            /*get_box_labels=*/&LinuxPlatformBridge::OnGetBoxLabels,
            /*read_legacy_box_labels_json=*/
            &LinuxPlatformBridge::OnReadLegacyBoxLabelsJson,
            /*set_box_label=*/&LinuxPlatformBridge::OnSetBoxLabel,
            /*delete_box_label=*/&LinuxPlatformBridge::OnDeleteBoxLabel,
            /*sync_host_preferences=*/
            &LinuxPlatformBridge::OnSyncHostPreferences,
            /*set_block_screen_capture=*/
            &LinuxPlatformBridge::OnSetBlockScreenCapture,
            /*update_now_playing=*/&LinuxPlatformBridge::OnUpdateNowPlaying,
            /*clear_now_playing=*/&LinuxPlatformBridge::OnClearNowPlaying,
        };
    tamalock_pigeon_system_integration_api_set_method_handlers(
        messenger_, nullptr, &kSystemIntegrationVTable, this, NoOpDestroy);

    events_api_ =
        tamalock_pigeon_native_host_events_api_new(messenger_, nullptr);

    g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
    share_target_channel_ = fl_method_channel_new(
        messenger_, kShareTargetChannel, FL_METHOD_CODEC(codec));
    fl_method_channel_set_method_call_handler(
        share_target_channel_, OnShareTargetMethodCall, this, nullptr);
  }
}

LinuxPlatformBridge::~LinuxPlatformBridge() {
  if (alive_) {
    alive_->store(false);
  }
  if (secret_store_) {
    secret_store_->Shutdown();
  }
  if (file_portals_) {
    file_portals_->Shutdown();
    file_portals_.reset();
  }
  if (messenger_ != nullptr) {
    tamalock_pigeon_vault_environment_api_clear_method_handlers(messenger_,
                                                                nullptr);
    tamalock_pigeon_biometric_keystore_api_clear_method_handlers(messenger_,
                                                                 nullptr);
    tamalock_pigeon_media_import_api_clear_method_handlers(messenger_, nullptr);
    tamalock_pigeon_system_integration_api_clear_method_handlers(messenger_,
                                                                 nullptr);
  }
  g_clear_object(&events_api_);
  if (share_target_channel_ != nullptr) {
    fl_method_channel_set_method_call_handler(share_target_channel_, nullptr,
                                              nullptr, nullptr);
    g_clear_object(&share_target_channel_);
  }
  g_clear_object(&messenger_);
  on_session_lock_ = nullptr;
}

void LinuxPlatformBridge::SetOnSessionLock(
    std::function<void(const std::string& box_id)> cb) {
  on_session_lock_ = std::move(cb);
}

void LinuxPlatformBridge::EmitOsSessionLocked() {
  if (events_api_ == nullptr) return;
  tamalock_pigeon_native_host_events_api_on_os_session_locked(
      events_api_, nullptr, OnOsSessionLockedFinished, nullptr);
}

void LinuxPlatformBridge::EmitRemoteCommand(
    const std::string& command,
    std::optional<double> position_seconds) {
  if (events_api_ == nullptr) return;
  double pos_val = 0.0;
  double* pos_ptr = nullptr;
  if (position_seconds.has_value()) {
    pos_val = *position_seconds;
    pos_ptr = &pos_val;
  }
  tamalock_pigeon_native_host_events_api_on_remote_command(
      events_api_, command.c_str(), pos_ptr, nullptr, OnRemoteCommandFinished,
      nullptr);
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
    RespondMethodSuccess(method_call, list);
    return;
  }
  fl_method_call_respond_not_implemented(method_call, nullptr);
}

// ---------------------------------------------------------------------------
// Pigeon v32 VTable trampolines
// ---------------------------------------------------------------------------

void LinuxPlatformBridge::OnGetEnvironment(
    TamalockPigeonVaultEnvironmentApiResponseHandle* response_handle,
    gpointer user_data) {
  static_cast<LinuxPlatformBridge*>(user_data)->HandleGetEnvironment(
      response_handle);
}

void LinuxPlatformBridge::OnCreateSeed96(
    const gchar* account,
    TamalockPigeonBiometricKeystoreApiResponseHandle* response_handle,
    gpointer user_data) {
  static_cast<LinuxPlatformBridge*>(user_data)->HandleBiometricSeedCreate(
      account != nullptr ? std::string(account) : std::string(),
      response_handle);
}

void LinuxPlatformBridge::OnFetchSeed96(
    const gchar* account,
    const gchar* reason,
    TamalockPigeonBiometricKeystoreApiResponseHandle* response_handle,
    gpointer user_data) {
  static_cast<LinuxPlatformBridge*>(user_data)->HandleBiometricSeedFetch(
      account != nullptr ? std::string(account) : std::string(),
      reason != nullptr ? std::string(reason) : std::string(), response_handle);
}

void LinuxPlatformBridge::OnDeleteSeed96(
    const gchar* account,
    TamalockPigeonBiometricKeystoreApiResponseHandle* response_handle,
    gpointer user_data) {
  static_cast<LinuxPlatformBridge*>(user_data)->HandleBiometricSeedDelete(
      account != nullptr ? std::string(account) : std::string(),
      response_handle);
}

void LinuxPlatformBridge::OnPickPhotos(
    gboolean /*delete_originals*/,
    TamalockPigeonMediaImportApiResponseHandle* response_handle,
    gpointer /*user_data*/) {
  g_autoptr(FlValue) empty = fl_value_new_list();
  tamalock_pigeon_media_import_api_respond_pick_photos(response_handle, empty);
}

void LinuxPlatformBridge::OnCaptureFromCamera(
    TamalockPigeonMediaImportApiResponseHandle* response_handle,
    gpointer /*user_data*/) {
  g_autoptr(FlValue) empty = fl_value_new_list();
  tamalock_pigeon_media_import_api_respond_capture_from_camera(response_handle,
                                                               empty);
}

void LinuxPlatformBridge::OnDeletePhotoAssets(
    FlValue* /*asset_ids*/,
    TamalockPigeonMediaImportApiResponseHandle* response_handle,
    gpointer /*user_data*/) {
  tamalock_pigeon_media_import_api_respond_delete_photo_assets(response_handle,
                                                               FALSE);
}

void LinuxPlatformBridge::OnPickFiles(
    gboolean allow_multiple,
    TamalockPigeonMediaImportApiResponseHandle* response_handle,
    gpointer user_data) {
  auto* self = static_cast<LinuxPlatformBridge*>(user_data);
  self->file_portals_->PickFiles(self->window_, allow_multiple != FALSE,
                                 response_handle);
}

void LinuxPlatformBridge::OnReadClipboardForImport(
    TamalockPigeonMediaImportApiResponseHandle* response_handle,
    gpointer user_data) {
  static_cast<LinuxPlatformBridge*>(user_data)->HandleReadClipboardForImport(
      response_handle);
}

void LinuxPlatformBridge::OnPickBundle(
    TamalockPigeonMediaImportApiResponseHandle* response_handle,
    gpointer user_data) {
  auto* self = static_cast<LinuxPlatformBridge*>(user_data);
  self->file_portals_->PickBundle(self->window_, response_handle);
}

void LinuxPlatformBridge::OnPickSyncedFolder(
    TamalockPigeonMediaImportApiResponseHandle* response_handle,
    gpointer user_data) {
  auto* self = static_cast<LinuxPlatformBridge*>(user_data);
  self->file_portals_->PickSyncedFolder(self->window_, response_handle);
}

void LinuxPlatformBridge::OnExportBundle(
    const gchar* source_path,
    const gchar* suggested_name,
    const gchar* authorized_synced_root,
    TamalockPigeonMediaImportApiResponseHandle* response_handle,
    gpointer user_data) {
  static_cast<LinuxPlatformBridge*>(user_data)->HandleExportBundle(
      source_path, suggested_name, authorized_synced_root, response_handle);
}

void LinuxPlatformBridge::OnShareDecryptedFiles(
    FlValue* files,
    TamalockPigeonMediaImportApiResponseHandle* response_handle,
    gpointer user_data) {
  static_cast<LinuxPlatformBridge*>(user_data)->HandleShareDecryptedFiles(
      files, response_handle);
}

void LinuxPlatformBridge::OnShareStagedFiles(
    FlValue* paths,
    const gchar* cleanup_dir_path,
    TamalockPigeonMediaImportApiResponseHandle* response_handle,
    gpointer user_data) {
  static_cast<LinuxPlatformBridge*>(user_data)->HandleShareStagedFiles(
      paths, cleanup_dir_path, response_handle);
}

void LinuxPlatformBridge::OnSyncDomains(
    FlValue* /*boxes*/,
    TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
    gpointer /*user_data*/) {
  tamalock_pigeon_system_integration_api_respond_sync_domains(response_handle);
}

void LinuxPlatformBridge::OnListUnlockedSessionBoxIds(
    TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
    gpointer /*user_data*/) {
  tamalock_pigeon_system_integration_api_respond_list_unlocked_session_box_ids(
      response_handle, nullptr);
}

void LinuxPlatformBridge::OnSyncSessionUnlock(
    const gchar* /*box_id*/,
    const gchar* /*box_name*/,
    const uint8_t* master_key_bytes,
    size_t master_key_bytes_length,
    TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
    gpointer /*user_data*/) {
  // Defense-in-depth: wipe the decoded master-key buffer even though Linux
  // does not retain session keys in native code.
  if (master_key_bytes != nullptr && master_key_bytes_length > 0) {
    SecureZeroize(const_cast<uint8_t*>(master_key_bytes),
                  master_key_bytes_length);
  }
  tamalock_pigeon_system_integration_api_respond_sync_session_unlock(
      response_handle);
}

void LinuxPlatformBridge::OnSyncSessionLock(
    const gchar* box_id,
    const gchar* /*box_name*/,
    TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
    gpointer user_data) {
  static_cast<LinuxPlatformBridge*>(user_data)->HandleSyncSessionLock(
      box_id != nullptr ? std::string(box_id) : std::string(),
      tamalock_pigeon_system_integration_api_respond_sync_session_lock,
      response_handle);
}

void LinuxPlatformBridge::OnSyncSessionLockAll(
    FlValue* /*boxes*/,
    TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
    gpointer user_data) {
  static_cast<LinuxPlatformBridge*>(user_data)->HandleSyncSessionLock(
      std::string(),
      tamalock_pigeon_system_integration_api_respond_sync_session_lock_all,
      response_handle);
}

void LinuxPlatformBridge::OnGetBoxLabels(
    TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
    gpointer /*user_data*/) {
  g_autoptr(FlValue) empty = fl_value_new_map();
  tamalock_pigeon_system_integration_api_respond_get_box_labels(response_handle,
                                                                empty);
}

void LinuxPlatformBridge::OnReadLegacyBoxLabelsJson(
    TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
    gpointer user_data) {
  static_cast<LinuxPlatformBridge*>(user_data)->HandleReadLegacyBoxLabelsJson(
      response_handle);
}

void LinuxPlatformBridge::HandleReadLegacyBoxLabelsJson(
    TamalockPigeonSystemIntegrationApiResponseHandle* response_handle) {
  auto* handle_ref = TAMALOCK_PIGEON_SYSTEM_INTEGRATION_API_RESPONSE_HANDLE(
      g_object_ref(response_handle));
  std::shared_ptr<LinuxSecretStore> store = secret_store_;
  std::shared_ptr<std::atomic<bool>> alive = alive_;

  std::thread([handle_ref, store = std::move(store),
               alive = std::move(alive)]() {
    auto* d = new LegacyLabelsDispatch();
    d->response_handle = handle_ref;
    d->alive = alive;
    if (alive->load()) {
      d->json = store->ReadLegacyBoxLabelsJson();
    }
    g_idle_add(DeliverLegacyLabelsOnMainLoop, d);
  }).detach();
}

void LinuxPlatformBridge::OnSetBoxLabel(
    const gchar* /*box_id*/,
    const gchar* /*name*/,
    TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
    gpointer /*user_data*/) {
  tamalock_pigeon_system_integration_api_respond_set_box_label(response_handle);
}

void LinuxPlatformBridge::OnDeleteBoxLabel(
    const gchar* /*box_id*/,
    TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
    gpointer /*user_data*/) {
  tamalock_pigeon_system_integration_api_respond_delete_box_label(
      response_handle);
}

void LinuxPlatformBridge::OnSyncHostPreferences(
    TamalockPigeonHostSyncedPreferences* /*prefs*/,
    TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
    gpointer /*user_data*/) {
  tamalock_pigeon_system_integration_api_respond_sync_host_preferences(
      response_handle);
}

void LinuxPlatformBridge::OnSetBlockScreenCapture(
    gboolean /*enabled*/,
    TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
    gpointer /*user_data*/) {
  tamalock_pigeon_system_integration_api_respond_set_block_screen_capture(
      response_handle);
}

void LinuxPlatformBridge::OnUpdateNowPlaying(
    TamalockPigeonHostNowPlayingMetadata* metadata,
    TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
    gpointer user_data) {
  static_cast<LinuxPlatformBridge*>(user_data)->HandleUpdateNowPlaying(
      metadata, response_handle);
}

void LinuxPlatformBridge::OnClearNowPlaying(
    TamalockPigeonSystemIntegrationApiResponseHandle* response_handle,
    gpointer user_data) {
  auto* self = static_cast<LinuxPlatformBridge*>(user_data);
  if (self->mpris_bridge_ != nullptr) {
    self->mpris_bridge_->ClearNowPlaying();
  }
  tamalock_pigeon_system_integration_api_respond_clear_now_playing(
      response_handle);
}

// ---------------------------------------------------------------------------
// Domain handlers
// ---------------------------------------------------------------------------

void LinuxPlatformBridge::HandleGetEnvironment(
    TamalockPigeonVaultEnvironmentApiResponseHandle* response_handle) {
  auto* handle_ref = TAMALOCK_PIGEON_VAULT_ENVIRONMENT_API_RESPONSE_HANDLE(
      g_object_ref(response_handle));
  std::shared_ptr<LinuxSecretStore> store = secret_store_;
  std::shared_ptr<std::atomic<bool>> alive = alive_;

  std::thread([handle_ref, store = std::move(store),
               alive = std::move(alive)]() {
    auto* d = new EnvDispatch();
    d->response_handle = handle_ref;
    d->alive = alive;
    if (alive->load()) {
      d->local_boxes_path = store->GetLocalBoxesPath();
      d->device_id = store->GetOrCreateDeviceId();
      d->has_fingerprint = store->HasEnrolledFingerprint();
    }
    g_idle_add(DeliverEnvironmentOnMainLoop, d);
  }).detach();
}

void LinuxPlatformBridge::HandleBiometricSeedCreate(
    const std::string& account,
    TamalockPigeonBiometricKeystoreApiResponseHandle* response_handle) {
  auto* handle_ref = TAMALOCK_PIGEON_BIOMETRIC_KEYSTORE_API_RESPONSE_HANDLE(
      g_object_ref(response_handle));
  std::shared_ptr<LinuxSecretStore> store = secret_store_;
  std::shared_ptr<std::atomic<bool>> alive = alive_;

  std::thread([handle_ref, store = std::move(store), alive = std::move(alive),
               account]() {
    auto* d = new SeedDispatch();
    d->response_handle = handle_ref;
    d->alive = alive;
    d->respond_ok =
        tamalock_pigeon_biometric_keystore_api_respond_create_seed96;
    d->respond_err =
        tamalock_pigeon_biometric_keystore_api_respond_error_create_seed96;
    if (alive->load()) {
      d->result = store->CreateBiometricSeed(account);
    }
    g_idle_add(DeliverBiometricSeedOnMainLoop, d);
  }).detach();
}

void LinuxPlatformBridge::HandleBiometricSeedFetch(
    const std::string& account,
    const std::string& reason,
    TamalockPigeonBiometricKeystoreApiResponseHandle* response_handle) {
  auto* handle_ref = TAMALOCK_PIGEON_BIOMETRIC_KEYSTORE_API_RESPONSE_HANDLE(
      g_object_ref(response_handle));
  std::shared_ptr<LinuxSecretStore> store = secret_store_;
  std::shared_ptr<std::atomic<bool>> alive = alive_;

  std::thread([handle_ref, store = std::move(store), alive = std::move(alive),
               account, reason]() {
    auto* d = new SeedDispatch();
    d->response_handle = handle_ref;
    d->alive = alive;
    d->respond_ok = tamalock_pigeon_biometric_keystore_api_respond_fetch_seed96;
    d->respond_err =
        tamalock_pigeon_biometric_keystore_api_respond_error_fetch_seed96;
    if (alive->load()) {
      d->result = store->FetchBiometricSeed(account, reason);
    }
    g_idle_add(DeliverBiometricSeedOnMainLoop, d);
  }).detach();
}

void LinuxPlatformBridge::HandleBiometricSeedDelete(
    const std::string& account,
    TamalockPigeonBiometricKeystoreApiResponseHandle* response_handle) {
  if (account.empty()) {
    tamalock_pigeon_biometric_keystore_api_respond_delete_seed96(
        response_handle);
    return;
  }

  auto* handle_ref = TAMALOCK_PIGEON_BIOMETRIC_KEYSTORE_API_RESPONSE_HANDLE(
      g_object_ref(response_handle));
  std::shared_ptr<LinuxSecretStore> store = secret_store_;
  std::shared_ptr<std::atomic<bool>> alive = alive_;

  std::thread([handle_ref, store = std::move(store), alive = std::move(alive),
               account]() {
    if (alive->load()) {
      store->DeleteBiometricSeed(account);
    }
    auto* d = new DeleteSeedDispatch{handle_ref, alive};
    g_idle_add(DeliverDeleteSeedOnMainLoop, d);
  }).detach();
}

void LinuxPlatformBridge::HandleExportBundle(
    const gchar* source_path,
    const gchar* suggested_name,
    const gchar* authorized_synced_root,
    TamalockPigeonMediaImportApiResponseHandle* response_handle) {
  if (source_path == nullptr || source_path[0] == '\0' ||
      suggested_name == nullptr || suggested_name[0] == '\0') {
    tamalock_pigeon_media_import_api_respond_error_export_bundle(
        response_handle, "invalid_argument", "Missing exportBundle args.",
        nullptr);
    return;
  }

  std::vector<std::string> authorized_roots;
  const std::string local_boxes = secret_store_->GetLocalBoxesPath();
  if (!local_boxes.empty()) {
    authorized_roots.push_back(local_boxes);
  }
  if (authorized_synced_root != nullptr && authorized_synced_root[0] != '\0') {
    authorized_roots.emplace_back(authorized_synced_root);
  }

  file_portals_->ExportBundle(window_, std::string(source_path),
                              std::string(suggested_name),
                              std::move(authorized_roots), response_handle);
}

void LinuxPlatformBridge::HandleReadClipboardForImport(
    TamalockPigeonMediaImportApiResponseHandle* response_handle) {
  GtkClipboard* clip = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
  if (clip == nullptr) {
    g_autoptr(FlValue) empty = fl_value_new_list();
    tamalock_pigeon_media_import_api_respond_read_clipboard_for_import(
        response_handle, empty);
    return;
  }

  // Async request avoids spinning a nested GMainLoop (no UAF on window close).
  auto* ctx = new ClipboardRequestCtx{
      alive_,
      TAMALOCK_PIGEON_MEDIA_IMPORT_API_RESPONSE_HANDLE(
          g_object_ref(response_handle)),
  };
  gtk_clipboard_request_uris(clip, OnClipboardUrisReceived, ctx);
}

void LinuxPlatformBridge::HandleShareDecryptedFiles(
    FlValue* files,
    TamalockPigeonMediaImportApiResponseHandle* response_handle) {
  std::vector<DecryptedFilePayload> payloads;
  if (files != nullptr && fl_value_get_type(files) == FL_VALUE_TYPE_LIST) {
    const size_t n = fl_value_get_length(files);
    for (size_t i = 0; i < n; ++i) {
      FlValue* entry = fl_value_get_list_value(files, i);
      if (entry == nullptr ||
          fl_value_get_type(entry) != FL_VALUE_TYPE_CUSTOM) {
        continue;
      }
      if (fl_value_get_custom_type(entry) !=
          tamalock_pigeon_host_decrypted_file_type_id) {
        continue;
      }
      auto* dto = TAMALOCK_PIGEON_HOST_DECRYPTED_FILE(
          fl_value_get_custom_value_object(entry));
      if (dto == nullptr) continue;

      const gchar* name = tamalock_pigeon_host_decrypted_file_get_name(dto);
      size_t len = 0;
      const uint8_t* ptr =
          tamalock_pigeon_host_decrypted_file_get_bytes(dto, &len);
      DecryptedFilePayload payload;
      payload.name = name != nullptr ? name : "";
      if (ptr != nullptr && len > 0) {
        payload.bytes.assign(ptr, ptr + len);
        // Zeroize DTO plaintext buffer immediately (Pigeon v32 _dispose
        // omits freeing self->bytes).
        SecureZeroize(const_cast<uint8_t*>(ptr), len);
      }
      payloads.push_back(std::move(payload));
    }
  }
  file_portals_->ShareDecryptedFiles(window_, std::move(payloads),
                                     response_handle);
}

void LinuxPlatformBridge::HandleShareStagedFiles(
    FlValue* paths,
    const gchar* cleanup_dir_path,
    TamalockPigeonMediaImportApiResponseHandle* response_handle) {
  std::vector<std::string> path_list;
  if (paths != nullptr && fl_value_get_type(paths) == FL_VALUE_TYPE_LIST) {
    const size_t n = fl_value_get_length(paths);
    for (size_t i = 0; i < n; ++i) {
      FlValue* p = fl_value_get_list_value(paths, i);
      if (p != nullptr && fl_value_get_type(p) == FL_VALUE_TYPE_STRING) {
        const gchar* s = fl_value_get_string(p);
        if (s != nullptr && s[0] != '\0') {
          path_list.emplace_back(s);
        }
      }
    }
  }
  const std::string cleanup_dir =
      cleanup_dir_path != nullptr ? std::string(cleanup_dir_path) : "";
  file_portals_->ShareStagedFiles(window_, std::move(path_list), cleanup_dir,
                                  response_handle);
}

void LinuxPlatformBridge::HandleSyncSessionLock(
    const std::string& box_id,
    void (*respond)(TamalockPigeonSystemIntegrationApiResponseHandle*),
    TamalockPigeonSystemIntegrationApiResponseHandle* response_handle) {
  if (on_session_lock_) {
    on_session_lock_(box_id);
  }
  if (mpris_bridge_ != nullptr) {
    mpris_bridge_->ClearNowPlaying();
  }

  // Only purge global temp staging dirs on lock-all (empty box_id);
  // single-box lock must not delete active staging dirs for other unlocked
  // boxes (CancelExternalDragsForBox handles this box's drag dirs).
  if (!box_id.empty()) {
    if (respond != nullptr) {
      respond(response_handle);
    }
    return;
  }

  auto* handle_ref = TAMALOCK_PIGEON_SYSTEM_INTEGRATION_API_RESPONSE_HANDLE(
      g_object_ref(response_handle));
  std::shared_ptr<std::atomic<bool>> alive = alive_;

  std::thread([handle_ref, alive = std::move(alive), respond]() {
    LinuxFilePortals::PurgeTempStaging(/*include_drag_dirs=*/true);
    auto* d = new SystemVoidDispatch{handle_ref, alive, respond};
    g_idle_add(DeliverSystemVoidOnMainLoop, d);
  }).detach();
}

void LinuxPlatformBridge::HandleUpdateNowPlaying(
    TamalockPigeonHostNowPlayingMetadata* metadata,
    TamalockPigeonSystemIntegrationApiResponseHandle* response_handle) {
  if (mpris_bridge_ != nullptr && metadata != nullptr) {
    NowPlayingState state;
    const gchar* title =
        tamalock_pigeon_host_now_playing_metadata_get_title(metadata);
    const gchar* artist =
        tamalock_pigeon_host_now_playing_metadata_get_artist(metadata);
    state.title = title != nullptr ? title : "";
    state.artist = artist != nullptr ? artist : "";
    state.duration_seconds =
        tamalock_pigeon_host_now_playing_metadata_get_duration_seconds(
            metadata);
    state.position_seconds =
        tamalock_pigeon_host_now_playing_metadata_get_position_seconds(
            metadata);
    state.is_playing =
        tamalock_pigeon_host_now_playing_metadata_get_is_playing(metadata) !=
        FALSE;
    state.playback_rate =
        tamalock_pigeon_host_now_playing_metadata_get_playback_rate(metadata);
    mpris_bridge_->UpdateNowPlaying(state);
  }
  tamalock_pigeon_system_integration_api_respond_update_now_playing(
      response_handle);
}

}  // namespace tamalock
