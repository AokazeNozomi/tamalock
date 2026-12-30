#include "platform_bridge/linux_platform_bridge.h"

#include <cstring>
#include <iterator>
#include <thread>
#include <utility>

#include "platform_bridge/linux_clipboard_importer.h"
#include "platform_bridge/linux_main_loop_dispatch.h"
#include "platform_bridge/linux_mpris_bridge.h"
#include "platform_bridge/linux_path_guard.h"

namespace tamalock {

namespace {

constexpr const char* kShareTargetChannel =
    "com.aokazenozomi.tamalock/share_target";

using EnvResponseHandlePtr =
    UniqueGObject<TamalockPigeonVaultEnvironmentApiResponseHandle>;
using BiometricResponseHandlePtr =
    UniqueGObject<TamalockPigeonBiometricKeystoreApiResponseHandle>;
using SystemResponseHandlePtr =
    UniqueGObject<TamalockPigeonSystemIntegrationApiResponseHandle>;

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

struct ScopedZeroizeOptionalString {
  std::optional<std::string> value;

  ScopedZeroizeOptionalString() = default;
  ScopedZeroizeOptionalString(const ScopedZeroizeOptionalString&) = delete;
  ScopedZeroizeOptionalString& operator=(const ScopedZeroizeOptionalString&) =
      delete;
  ScopedZeroizeOptionalString(ScopedZeroizeOptionalString&& other) noexcept
      : value(std::move(other.value)) {
    if (other.value.has_value() && !other.value->empty()) {
      SecureZeroize(other.value->data(), other.value->size());
    }
    other.value.reset();
  }
  ScopedZeroizeOptionalString& operator=(
      ScopedZeroizeOptionalString&& other) noexcept {
    if (this != &other) {
      if (value.has_value() && !value->empty()) {
        SecureZeroize(value->data(), value->size());
      }
      value = std::move(other.value);
      if (other.value.has_value() && !other.value->empty()) {
        SecureZeroize(other.value->data(), other.value->size());
      }
      other.value.reset();
    }
    return *this;
  }

  ~ScopedZeroizeOptionalString() {
    if (value.has_value() && !value->empty()) {
      SecureZeroize(value->data(), value->size());
    }
  }
};

using SeedRespondOkFn = void (*)(
    TamalockPigeonBiometricKeystoreApiResponseHandle*, const uint8_t*, size_t);
using SeedRespondErrFn = void (*)(
    TamalockPigeonBiometricKeystoreApiResponseHandle*,
    const gchar*,
    const gchar*,
    FlValue*);

void DispatchBiometricSeedResult(BiometricResponseHandlePtr handle,
                                 std::shared_ptr<std::atomic<bool>> alive,
                                 BiometricSeedResult result,
                                 SeedRespondOkFn respond_ok,
                                 SeedRespondErrFn respond_err) {
  LinuxMainLoopDispatch::PostIfAlive(
      std::move(alive),
      [handle = std::move(handle), result = std::move(result), respond_ok,
       respond_err]() mutable {
        if (result.ok && result.seed.size() == 96) {
          respond_ok(handle.get(), result.seed.data(), result.seed.size());
          SecureZeroize(result.seed.data(), result.seed.size());
        } else {
          const char* code = result.error_code.empty()
                                 ? "biometric_auth_failed"
                                 : result.error_code.c_str();
          const char* msg = result.error_message.empty()
                                ? "Biometric verification failed."
                                : result.error_message.c_str();
          respond_err(handle.get(), code, msg, nullptr);
        }
      });
}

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
    std::vector<StagedFileInfo> files;
    if (alive->load()) {
      files = StagePathsForImport(paths);
    }
    LinuxMainLoopDispatch::PostIfAlive(
        alive, [bridge, files = std::move(files)]() mutable {
          if (bridge != nullptr && !files.empty()) {
            bridge->DeliverStagedSharedFiles(std::move(files));
          }
        });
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
  SystemResponseHandlePtr handle(
      TAMALOCK_PIGEON_SYSTEM_INTEGRATION_API_RESPONSE_HANDLE(
          g_object_ref(response_handle)));
  std::shared_ptr<LinuxSecretStore> store = secret_store_;
  std::shared_ptr<std::atomic<bool>> alive = alive_;

  std::thread([handle = std::move(handle), store = std::move(store),
               alive = std::move(alive)]() mutable {
    ScopedZeroizeOptionalString labels;
    if (alive->load()) {
      labels.value = store->ReadLegacyBoxLabelsJson();
    }
    LinuxMainLoopDispatch::PostIfAlive(
        alive,
        [handle = std::move(handle), labels = std::move(labels)]() mutable {
          tamalock_pigeon_system_integration_api_respond_read_legacy_box_labels_json(
              handle.get(),
              labels.value.has_value() ? labels.value->c_str() : nullptr);
        });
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
  EnvResponseHandlePtr handle(
      TAMALOCK_PIGEON_VAULT_ENVIRONMENT_API_RESPONSE_HANDLE(
          g_object_ref(response_handle)));
  std::shared_ptr<LinuxSecretStore> store = secret_store_;
  std::shared_ptr<std::atomic<bool>> alive = alive_;

  std::thread([handle = std::move(handle), store = std::move(store),
               alive = std::move(alive)]() mutable {
    bool has_fingerprint = false;
    std::string local_boxes_path;
    std::string device_id;
    if (alive->load()) {
      local_boxes_path = store->GetLocalBoxesPath();
      device_id = store->GetOrCreateDeviceId();
      has_fingerprint = store->HasEnrolledFingerprint();
    }
    LinuxMainLoopDispatch::PostIfAlive(
        alive, [handle = std::move(handle), has_fingerprint,
                local_boxes_path = std::move(local_boxes_path),
                device_id = std::move(device_id)]() mutable {
          gboolean t = TRUE;
          gboolean f = FALSE;
          g_autoptr(TamalockPigeonHostVaultEnvironment) env =
              tamalock_pigeon_host_vault_environment_new(
                  /*biometry_kind=*/has_fingerprint ? "fingerprint" : "none",
                  /*is_i_cloud_available=*/FALSE,
                  /*local_boxes_path=*/local_boxes_path.c_str(),
                  /*icloud_boxes_path=*/nullptr,
                  /*synced_boxes_path=*/nullptr,
                  /*device_id=*/device_id.c_str(),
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
              handle.get(), env);
        });
  }).detach();
}

void LinuxPlatformBridge::HandleBiometricSeedCreate(
    const std::string& account,
    TamalockPigeonBiometricKeystoreApiResponseHandle* response_handle) {
  BiometricResponseHandlePtr handle(
      TAMALOCK_PIGEON_BIOMETRIC_KEYSTORE_API_RESPONSE_HANDLE(
          g_object_ref(response_handle)));
  std::shared_ptr<LinuxSecretStore> store = secret_store_;
  std::shared_ptr<std::atomic<bool>> alive = alive_;

  std::thread([handle = std::move(handle), store = std::move(store),
               alive = std::move(alive), account]() mutable {
    BiometricSeedResult result;
    if (alive->load()) {
      result = store->CreateBiometricSeed(account);
    }
    DispatchBiometricSeedResult(
        std::move(handle), std::move(alive), std::move(result),
        tamalock_pigeon_biometric_keystore_api_respond_create_seed96,
        tamalock_pigeon_biometric_keystore_api_respond_error_create_seed96);
  }).detach();
}

void LinuxPlatformBridge::HandleBiometricSeedFetch(
    const std::string& account,
    const std::string& reason,
    TamalockPigeonBiometricKeystoreApiResponseHandle* response_handle) {
  BiometricResponseHandlePtr handle(
      TAMALOCK_PIGEON_BIOMETRIC_KEYSTORE_API_RESPONSE_HANDLE(
          g_object_ref(response_handle)));
  std::shared_ptr<LinuxSecretStore> store = secret_store_;
  std::shared_ptr<std::atomic<bool>> alive = alive_;

  std::thread([handle = std::move(handle), store = std::move(store),
               alive = std::move(alive), account, reason]() mutable {
    BiometricSeedResult result;
    if (alive->load()) {
      result = store->FetchBiometricSeed(account, reason);
    }
    DispatchBiometricSeedResult(
        std::move(handle), std::move(alive), std::move(result),
        tamalock_pigeon_biometric_keystore_api_respond_fetch_seed96,
        tamalock_pigeon_biometric_keystore_api_respond_error_fetch_seed96);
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

  BiometricResponseHandlePtr handle(
      TAMALOCK_PIGEON_BIOMETRIC_KEYSTORE_API_RESPONSE_HANDLE(
          g_object_ref(response_handle)));
  std::shared_ptr<LinuxSecretStore> store = secret_store_;
  std::shared_ptr<std::atomic<bool>> alive = alive_;

  std::thread([handle = std::move(handle), store = std::move(store),
               alive = std::move(alive), account]() mutable {
    if (alive->load()) {
      store->DeleteBiometricSeed(account);
    }
    LinuxMainLoopDispatch::PostIfAlive(
        alive, [handle = std::move(handle)]() mutable {
          tamalock_pigeon_biometric_keystore_api_respond_delete_seed96(
              handle.get());
        });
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
  LinuxClipboardImporter::ReadForImport(alive_, response_handle);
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

  SystemResponseHandlePtr handle(
      TAMALOCK_PIGEON_SYSTEM_INTEGRATION_API_RESPONSE_HANDLE(
          g_object_ref(response_handle)));
  std::shared_ptr<std::atomic<bool>> alive = alive_;

  std::thread([handle = std::move(handle), alive = std::move(alive),
               respond]() mutable {
    LinuxPathGuard::PurgeTempStaging(/*include_drag_dirs=*/true);
    LinuxMainLoopDispatch::PostIfAlive(
        alive, [handle = std::move(handle), respond]() mutable {
          if (respond != nullptr) {
            respond(handle.get());
          }
        });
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
