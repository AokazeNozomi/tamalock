#include "platform_bridge/linux_file_portals.h"

#include <sys/stat.h>

#include <atomic>
#include <memory>
#include <mutex>
#include <set>
#include <thread>
#include <utility>

#include "platform_bridge/linux_bundle_transfer.h"
#include "platform_bridge/linux_main_loop_dispatch.h"
#include "platform_bridge/linux_path_guard.h"
#include "platform_bridge/linux_secret_store.h"

namespace tamalock {

struct PortalRuntimeState {
  std::atomic<bool> alive{true};
  std::mutex cleanup_mutex;
  std::set<std::string> pending_cleanup_dirs;

  void TrackCleanupDir(const std::string& dir) {
    if (dir.empty()) return;
    std::lock_guard<std::mutex> lock(cleanup_mutex);
    pending_cleanup_dirs.insert(dir);
  }

  void UntrackCleanupDir(const std::string& dir) {
    if (dir.empty()) return;
    std::lock_guard<std::mutex> lock(cleanup_mutex);
    pending_cleanup_dirs.erase(dir);
  }

  std::vector<std::string> DrainCleanupDirs() {
    std::lock_guard<std::mutex> lock(cleanup_mutex);
    std::vector<std::string> dirs(pending_cleanup_dirs.begin(),
                                  pending_cleanup_dirs.end());
    pending_cleanup_dirs.clear();
    return dirs;
  }
};

namespace {

using MediaResponseHandlePtr =
    UniqueGObject<TamalockPigeonMediaImportApiResponseHandle>;
using BoolRespondFn = void (*)(TamalockPigeonMediaImportApiResponseHandle*,
                               gboolean);
using FolderRespondFn = void (*)(TamalockPigeonMediaImportApiResponseHandle*,
                                 const gchar*);

void PostBoolResult(std::shared_ptr<PortalRuntimeState> state,
                    MediaResponseHandlePtr handle,
                    BoolRespondFn respond,
                    bool value) {
  auto alive = std::shared_ptr<std::atomic<bool>>(state, &state->alive);
  LinuxMainLoopDispatch::PostIfAlive(
      std::move(alive),
      [handle = std::move(handle), respond, value]() mutable {
        if (respond != nullptr) {
          respond(handle.get(), value ? TRUE : FALSE);
        }
      });
}

struct SimpleFolderDialogCtx {
  LinuxFilePortals* portals = nullptr;
  std::shared_ptr<PortalRuntimeState> state;
  GtkFileChooserNative* dialog = nullptr;
  TamalockPigeonMediaImportApiResponseHandle* response_handle = nullptr;
  FolderRespondFn respond = nullptr;
};

void OnSimpleFolderResponse(GtkNativeDialog* native,
                            gint response_id,
                            gpointer user_data) {
  auto* raw_ctx = static_cast<SimpleFolderDialogCtx*>(user_data);
  if (raw_ctx == nullptr || raw_ctx->portals == nullptr ||
      !raw_ctx->portals->UntrackDialog(native)) {
    return;
  }
  std::unique_ptr<SimpleFolderDialogCtx> ctx(raw_ctx);

  if (ctx->state && ctx->state->alive.load() && ctx->respond != nullptr) {
    if (response_id == GTK_RESPONSE_ACCEPT) {
      g_autofree gchar* folder =
          gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(native));
      if (folder != nullptr && folder[0] != '\0') {
        ctx->respond(ctx->response_handle, folder);
      } else {
        ctx->respond(ctx->response_handle, nullptr);
      }
    } else {
      ctx->respond(ctx->response_handle, nullptr);
    }
  }
  g_object_unref(ctx->response_handle);
  g_object_unref(ctx->dialog);
}

struct PickFilesDialogCtx {
  LinuxFilePortals* portals = nullptr;
  std::shared_ptr<PortalRuntimeState> state;
  GtkFileChooserNative* dialog = nullptr;
  TamalockPigeonMediaImportApiResponseHandle* response_handle = nullptr;
};

void OnPickFilesResponse(GtkNativeDialog* native,
                         gint response_id,
                         gpointer user_data) {
  auto* raw_ctx = static_cast<PickFilesDialogCtx*>(user_data);
  if (raw_ctx == nullptr || raw_ctx->portals == nullptr ||
      !raw_ctx->portals->UntrackDialog(native)) {
    return;
  }
  std::unique_ptr<PickFilesDialogCtx> ctx(raw_ctx);

  if (!ctx->state || !ctx->state->alive.load()) {
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    return;
  }

  if (response_id != GTK_RESPONSE_ACCEPT) {
    g_autoptr(FlValue) empty = fl_value_new_list();
    tamalock_pigeon_media_import_api_respond_pick_files(ctx->response_handle,
                                                        empty);
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    return;
  }

  std::vector<std::string> selected_paths;
  GSList* files = gtk_file_chooser_get_filenames(GTK_FILE_CHOOSER(native));
  for (GSList* it = files; it != nullptr; it = it->next) {
    const char* p = static_cast<const char*>(it->data);
    if (p != nullptr && p[0] != '\0') {
      selected_paths.emplace_back(p);
    }
  }
  g_slist_free_full(files, g_free);
  g_object_unref(ctx->dialog);

  MediaResponseHandlePtr handle(ctx->response_handle);
  std::shared_ptr<PortalRuntimeState> state = std::move(ctx->state);
  std::thread([handle = std::move(handle), state = std::move(state),
               paths = std::move(selected_paths)]() mutable {
    std::vector<StagedFileInfo> staged;
    if (state->alive.load()) {
      staged = StagePathsForImport(paths);
    }
    auto alive = std::shared_ptr<std::atomic<bool>>(state, &state->alive);
    LinuxMainLoopDispatch::PostIfAlive(
        std::move(alive),
        [handle = std::move(handle), staged = std::move(staged)]() mutable {
          g_autoptr(FlValue) val = StagedFilesToPigeonFlValue(staged);
          tamalock_pigeon_media_import_api_respond_pick_files(handle.get(),
                                                              val);
        });
  }).detach();
}

struct ExportBundleDialogCtx {
  LinuxFilePortals* portals = nullptr;
  std::shared_ptr<PortalRuntimeState> state;
  GtkFileChooserNative* dialog = nullptr;
  TamalockPigeonMediaImportApiResponseHandle* response_handle = nullptr;
  std::string source_path;
  std::string suggested_name;
  std::vector<std::string> authorized_roots;
};

void OnExportBundleResponse(GtkNativeDialog* native,
                            gint response_id,
                            gpointer user_data) {
  auto* raw_ctx = static_cast<ExportBundleDialogCtx*>(user_data);
  if (raw_ctx == nullptr || raw_ctx->portals == nullptr ||
      !raw_ctx->portals->UntrackDialog(native)) {
    return;
  }
  std::unique_ptr<ExportBundleDialogCtx> ctx(raw_ctx);

  if (!ctx->state || !ctx->state->alive.load()) {
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    return;
  }

  if (response_id != GTK_RESPONSE_ACCEPT) {
    tamalock_pigeon_media_import_api_respond_export_bundle(ctx->response_handle,
                                                           FALSE);
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    return;
  }

  g_autofree gchar* dest_folder_raw =
      gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(native));
  std::string dest_folder = dest_folder_raw != nullptr ? dest_folder_raw : "";
  g_object_unref(ctx->dialog);

  if (dest_folder.empty()) {
    tamalock_pigeon_media_import_api_respond_export_bundle(ctx->response_handle,
                                                           FALSE);
    g_object_unref(ctx->response_handle);
    return;
  }

  MediaResponseHandlePtr handle(ctx->response_handle);
  std::shared_ptr<PortalRuntimeState> state = std::move(ctx->state);
  std::string src = std::move(ctx->source_path);
  std::string suggested = std::move(ctx->suggested_name);
  std::vector<std::string> authorized_roots = std::move(ctx->authorized_roots);

  std::thread([handle = std::move(handle), state = std::move(state),
               src = std::move(src), suggested = std::move(suggested),
               authorized_roots = std::move(authorized_roots),
               dest_folder = std::move(dest_folder)]() mutable {
    const bool ok = LinuxBundleTransfer::ExportBundleToDestination(
        src, suggested, authorized_roots, dest_folder);
    PostBoolResult(std::move(state), std::move(handle),
                   tamalock_pigeon_media_import_api_respond_export_bundle, ok);
  }).detach();
}

struct ShareDecryptedCtx {
  LinuxFilePortals* portals = nullptr;
  std::shared_ptr<PortalRuntimeState> state;
  GtkFileChooserNative* dialog = nullptr;
  TamalockPigeonMediaImportApiResponseHandle* response_handle = nullptr;
  std::vector<DecryptedFilePayload> files;
  bool single_file_save = false;

  ~ShareDecryptedCtx() {
    for (auto& f : files) {
      if (!f.bytes.empty()) {
        SecureZeroize(f.bytes.data(), f.bytes.size());
      }
    }
  }
};

void OnShareDecryptedResponse(GtkNativeDialog* native,
                              gint response_id,
                              gpointer user_data) {
  auto* raw_ctx = static_cast<ShareDecryptedCtx*>(user_data);
  if (raw_ctx == nullptr || raw_ctx->portals == nullptr ||
      !raw_ctx->portals->UntrackDialog(native)) {
    return;
  }
  std::unique_ptr<ShareDecryptedCtx> ctx(raw_ctx);

  if (!ctx->state || !ctx->state->alive.load()) {
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    return;
  }

  if (response_id != GTK_RESPONSE_ACCEPT) {
    tamalock_pigeon_media_import_api_respond_share_decrypted_files(
        ctx->response_handle, FALSE);
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    return;
  }

  g_autofree gchar* chosen_raw =
      gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(native));
  std::string chosen = chosen_raw != nullptr ? chosen_raw : "";
  g_object_unref(ctx->dialog);

  if (chosen.empty()) {
    tamalock_pigeon_media_import_api_respond_share_decrypted_files(
        ctx->response_handle, FALSE);
    g_object_unref(ctx->response_handle);
    return;
  }

  MediaResponseHandlePtr handle(ctx->response_handle);
  std::shared_ptr<PortalRuntimeState> state = std::move(ctx->state);
  bool single = ctx->single_file_save;
  auto files = std::move(ctx->files);

  std::thread([handle = std::move(handle), state = std::move(state), single,
               chosen = std::move(chosen),
               files = std::move(files)]() mutable {
    bool ok = false;
    if (single && !files.empty()) {
      ok = LinuxPathGuard::WriteAllBytesToPath(chosen, files[0].bytes.data(),
                                               files[0].bytes.size());
    } else if (!files.empty()) {
      ok = true;
      std::set<std::string> used;
      for (size_t i = 0; i < files.size(); ++i) {
        const std::string base = LinuxPathGuard::SanitizeExportName(
            files[i].name, "item_" + std::to_string(i + 1));
        const std::string unique =
            LinuxPathGuard::DeduplicateExportName(base, &used);
        std::string dst = chosen;
        if (!dst.empty() && dst.back() != '/') dst.push_back('/');
        dst += unique;
        if (!LinuxPathGuard::WriteAllBytesToPath(dst, files[i].bytes.data(),
                                                 files[i].bytes.size())) {
          ok = false;
        }
      }
    }

    for (auto& f : files) {
      if (!f.bytes.empty()) {
        SecureZeroize(f.bytes.data(), f.bytes.size());
      }
    }

    PostBoolResult(
        std::move(state), std::move(handle),
        tamalock_pigeon_media_import_api_respond_share_decrypted_files, ok);
  }).detach();
}

struct ShareStagedCtx {
  LinuxFilePortals* portals = nullptr;
  std::shared_ptr<PortalRuntimeState> state;
  GtkFileChooserNative* dialog = nullptr;
  TamalockPigeonMediaImportApiResponseHandle* response_handle = nullptr;
  std::vector<std::string> safe_paths;
  std::string cleanup_dir;
  bool single_file_save = false;
};

void OnShareStagedResponse(GtkNativeDialog* native,
                           gint response_id,
                           gpointer user_data) {
  auto* raw_ctx = static_cast<ShareStagedCtx*>(user_data);
  if (raw_ctx == nullptr || raw_ctx->portals == nullptr ||
      !raw_ctx->portals->UntrackDialog(native)) {
    return;
  }
  std::unique_ptr<ShareStagedCtx> ctx(raw_ctx);

  g_autofree gchar* chosen_raw =
      (response_id == GTK_RESPONSE_ACCEPT)
          ? gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(native))
          : nullptr;
  std::string chosen = chosen_raw != nullptr ? chosen_raw : "";
  g_object_unref(ctx->dialog);

  MediaResponseHandlePtr handle(ctx->response_handle);
  std::shared_ptr<PortalRuntimeState> state = std::move(ctx->state);
  std::string cleanup_dir = std::move(ctx->cleanup_dir);
  auto safe_paths = std::move(ctx->safe_paths);
  bool single = ctx->single_file_save;

  if (!state || !state->alive.load()) {
    LinuxPathGuard::RecursiveDeleteNoFollow(cleanup_dir);
    if (state) state->UntrackCleanupDir(cleanup_dir);
    return;
  }

  if (response_id != GTK_RESPONSE_ACCEPT || chosen.empty()) {
    // Always delete cleanup_dir_path even when canceled.
    std::thread([handle = std::move(handle), state = std::move(state),
                 cleanup_dir = std::move(cleanup_dir)]() mutable {
      LinuxPathGuard::RecursiveDeleteNoFollow(cleanup_dir);
      state->UntrackCleanupDir(cleanup_dir);
      PostBoolResult(
          std::move(state), std::move(handle),
          tamalock_pigeon_media_import_api_respond_share_staged_files, false);
    }).detach();
    return;
  }

  std::thread([handle = std::move(handle), state = std::move(state), single,
               chosen = std::move(chosen), safe_paths = std::move(safe_paths),
               cleanup_dir = std::move(cleanup_dir)]() mutable {
    bool ok = false;
    if (single && !safe_paths.empty()) {
      ok = LinuxPathGuard::CopyRegularFileNoFollow(safe_paths[0], chosen);
    } else if (!safe_paths.empty()) {
      ok = true;
      std::set<std::string> used;
      for (size_t i = 0; i < safe_paths.size(); ++i) {
        const std::string base = LinuxPathGuard::SanitizeExportName(
            LinuxPathGuard::BasenameOf(safe_paths[i]),
            "item_" + std::to_string(i + 1));
        const std::string unique =
            LinuxPathGuard::DeduplicateExportName(base, &used);
        std::string dst = chosen;
        if (!dst.empty() && dst.back() != '/') dst.push_back('/');
        dst += unique;
        if (!LinuxPathGuard::CopyRegularFileNoFollow(safe_paths[i], dst)) {
          ok = false;
        }
      }
    }

    // Mandatory cleanup in ALL outcomes.
    LinuxPathGuard::RecursiveDeleteNoFollow(cleanup_dir);
    state->UntrackCleanupDir(cleanup_dir);

    PostBoolResult(
        std::move(state), std::move(handle),
        tamalock_pigeon_media_import_api_respond_share_staged_files, ok);
  }).detach();
}

}  // namespace

FlValue* StagedFilesToPigeonFlValue(const std::vector<StagedFileInfo>& files) {
  FlValue* list = fl_value_new_list();
  for (const auto& info : files) {
    int64_t width_val = 0;
    int64_t* width_ptr = nullptr;
    if (info.width.has_value()) {
      width_val = static_cast<int64_t>(*info.width);
      width_ptr = &width_val;
    }
    int64_t height_val = 0;
    int64_t* height_ptr = nullptr;
    if (info.height.has_value()) {
      height_val = static_cast<int64_t>(*info.height);
      height_ptr = &height_val;
    }
    double duration_val = 0.0;
    double* duration_ptr = nullptr;
    if (info.duration_seconds.has_value()) {
      duration_val = *info.duration_seconds;
      duration_ptr = &duration_val;
    }
    const uint8_t* thumb_ptr =
        info.thumbnail_bytes.empty() ? nullptr : info.thumbnail_bytes.data();
    const size_t thumb_len =
        info.thumbnail_bytes.empty() ? 0 : info.thumbnail_bytes.size();

    g_autoptr(TamalockPigeonHostStagedImportFile) dto =
        tamalock_pigeon_host_staged_import_file_new(
            info.path.c_str(), info.name.c_str(), info.kind.c_str(),
            info.mime_type.c_str(), /*asset_id=*/nullptr, width_ptr, height_ptr,
            duration_ptr, thumb_ptr, thumb_len,
            info.delete_after_import ? TRUE : FALSE);
    fl_value_append_take(
        list,
        fl_value_new_custom_object(tamalock_pigeon_host_staged_import_file_type_id,
                                   G_OBJECT(dto)));
  }
  return list;
}

LinuxFilePortals::LinuxFilePortals()
    : state_(std::make_shared<PortalRuntimeState>()) {}

LinuxFilePortals::~LinuxFilePortals() {
  Shutdown();
}

void LinuxFilePortals::Shutdown() {
  if (state_) {
    state_->alive.store(false);
  }

  auto dialogs = std::move(active_dialogs_);
  active_dialogs_.clear();
  for (auto& [native, entry] : dialogs) {
    (void)native;
    if (entry.dialog != nullptr) {
      if (entry.response_handler_id != 0 &&
          g_signal_handler_is_connected(entry.dialog,
                                        entry.response_handler_id)) {
        g_signal_handler_disconnect(entry.dialog, entry.response_handler_id);
      }
      gtk_native_dialog_hide(GTK_NATIVE_DIALOG(entry.dialog));
      gtk_native_dialog_destroy(GTK_NATIVE_DIALOG(entry.dialog));
    }
    if (entry.abort_and_destroy) {
      entry.abort_and_destroy();
    }
  }

  if (state_) {
    const auto dirs = state_->DrainCleanupDirs();
    for (const std::string& dir : dirs) {
      LinuxPathGuard::RecursiveDeleteNoFollow(dir);
    }
  }
}

void LinuxFilePortals::TrackDialog(GtkFileChooserNative* dialog,
                                   gulong response_handler_id,
                                   std::function<void()> abort_and_destroy) {
  ActiveDialog entry;
  entry.dialog = dialog;
  entry.response_handler_id = response_handler_id;
  entry.abort_and_destroy = std::move(abort_and_destroy);
  active_dialogs_[GTK_NATIVE_DIALOG(dialog)] = std::move(entry);
}

bool LinuxFilePortals::UntrackDialog(GtkNativeDialog* native) {
  auto it = active_dialogs_.find(native);
  if (it == active_dialogs_.end()) {
    return false;
  }
  active_dialogs_.erase(it);
  return true;
}

void LinuxFilePortals::PickSyncedFolder(
    GtkWindow* parent,
    TamalockPigeonMediaImportApiResponseHandle* response_handle) {
  GtkFileChooserNative* dialog = gtk_file_chooser_native_new(
      "Select Synced Folder", parent, GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER,
      "Select", "Cancel");

  auto* ctx = new SimpleFolderDialogCtx{
      this,
      state_,
      dialog,
      TAMALOCK_PIGEON_MEDIA_IMPORT_API_RESPONSE_HANDLE(
          g_object_ref(response_handle)),
      tamalock_pigeon_media_import_api_respond_pick_synced_folder};
  const gulong handler_id = g_signal_connect(
      dialog, "response", G_CALLBACK(OnSimpleFolderResponse), ctx);
  TrackDialog(dialog, handler_id, [ctx]() {
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    delete ctx;
  });
  gtk_native_dialog_show(GTK_NATIVE_DIALOG(dialog));
}

void LinuxFilePortals::PickFiles(
    GtkWindow* parent,
    bool allow_multiple,
    TamalockPigeonMediaImportApiResponseHandle* response_handle) {
  GtkFileChooserNative* dialog = gtk_file_chooser_native_new(
      allow_multiple ? "Import Files" : "Import File", parent,
      GTK_FILE_CHOOSER_ACTION_OPEN, "Import", "Cancel");
  gtk_file_chooser_set_select_multiple(GTK_FILE_CHOOSER(dialog),
                                       allow_multiple ? TRUE : FALSE);

  auto* ctx = new PickFilesDialogCtx{
      this, state_, dialog,
      TAMALOCK_PIGEON_MEDIA_IMPORT_API_RESPONSE_HANDLE(
          g_object_ref(response_handle))};
  const gulong handler_id = g_signal_connect(
      dialog, "response", G_CALLBACK(OnPickFilesResponse), ctx);
  TrackDialog(dialog, handler_id, [ctx]() {
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    delete ctx;
  });
  gtk_native_dialog_show(GTK_NATIVE_DIALOG(dialog));
}

void LinuxFilePortals::PickBundle(
    GtkWindow* parent,
    TamalockPigeonMediaImportApiResponseHandle* response_handle) {
  GtkFileChooserNative* dialog = gtk_file_chooser_native_new(
      "Select Tamalock Bundle", parent, GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER,
      "Open", "Cancel");

  auto* ctx = new SimpleFolderDialogCtx{
      this,
      state_,
      dialog,
      TAMALOCK_PIGEON_MEDIA_IMPORT_API_RESPONSE_HANDLE(
          g_object_ref(response_handle)),
      tamalock_pigeon_media_import_api_respond_pick_bundle};
  const gulong handler_id = g_signal_connect(
      dialog, "response", G_CALLBACK(OnSimpleFolderResponse), ctx);
  TrackDialog(dialog, handler_id, [ctx]() {
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    delete ctx;
  });
  gtk_native_dialog_show(GTK_NATIVE_DIALOG(dialog));
}

void LinuxFilePortals::ExportBundle(
    GtkWindow* parent,
    std::string source_path,
    std::string suggested_name,
    std::vector<std::string> authorized_roots,
    TamalockPigeonMediaImportApiResponseHandle* response_handle) {
  if (LinuxBundleTransfer::ValidateAuthorizedBundleSource(
          source_path, authorized_roots)
          .empty()) {
    tamalock_pigeon_media_import_api_respond_export_bundle(response_handle,
                                                           FALSE);
    return;
  }

  GtkFileChooserNative* dialog = gtk_file_chooser_native_new(
      "Export Tamalock Bundle", parent, GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER,
      "Export", "Cancel");

  auto* ctx = new ExportBundleDialogCtx{
      this,
      state_,
      dialog,
      TAMALOCK_PIGEON_MEDIA_IMPORT_API_RESPONSE_HANDLE(
          g_object_ref(response_handle)),
      std::move(source_path),
      std::move(suggested_name),
      std::move(authorized_roots)};
  const gulong handler_id = g_signal_connect(
      dialog, "response", G_CALLBACK(OnExportBundleResponse), ctx);
  TrackDialog(dialog, handler_id, [ctx]() {
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    delete ctx;
  });
  gtk_native_dialog_show(GTK_NATIVE_DIALOG(dialog));
}

void LinuxFilePortals::ShareDecryptedFiles(
    GtkWindow* parent,
    std::vector<DecryptedFilePayload> files,
    TamalockPigeonMediaImportApiResponseHandle* response_handle) {
  if (files.empty()) {
    tamalock_pigeon_media_import_api_respond_share_decrypted_files(
        response_handle, FALSE);
    return;
  }

  const bool single = (files.size() == 1);
  GtkFileChooserNative* dialog = nullptr;
  if (single) {
    dialog = gtk_file_chooser_native_new(
        "Save Decrypted Copy", parent, GTK_FILE_CHOOSER_ACTION_SAVE, "Save",
        "Cancel");
    gtk_file_chooser_set_do_overwrite_confirmation(GTK_FILE_CHOOSER(dialog),
                                                   TRUE);
    const std::string safe_name =
        LinuxPathGuard::SanitizeExportName(files[0].name, "item");
    gtk_file_chooser_set_current_name(GTK_FILE_CHOOSER(dialog),
                                      safe_name.c_str());
  } else {
    dialog = gtk_file_chooser_native_new(
        "Choose Export Folder", parent, GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER,
        "Export Here", "Cancel");
  }

  auto* ctx = new ShareDecryptedCtx();
  ctx->portals = this;
  ctx->state = state_;
  ctx->dialog = dialog;
  ctx->response_handle = TAMALOCK_PIGEON_MEDIA_IMPORT_API_RESPONSE_HANDLE(
      g_object_ref(response_handle));
  ctx->files = std::move(files);
  ctx->single_file_save = single;

  const gulong handler_id = g_signal_connect(
      dialog, "response", G_CALLBACK(OnShareDecryptedResponse), ctx);
  TrackDialog(dialog, handler_id, [ctx]() {
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    delete ctx;  // ~ShareDecryptedCtx() zeroizes every decrypted byte buffer.
  });
  gtk_native_dialog_show(GTK_NATIVE_DIALOG(dialog));
}

void LinuxFilePortals::ShareStagedFiles(
    GtkWindow* parent,
    std::vector<std::string> paths,
    std::string cleanup_dir_path,
    TamalockPigeonMediaImportApiResponseHandle* response_handle) {
  const std::string validated_cleanup =
      LinuxPathGuard::ValidateShareCleanupDir(cleanup_dir_path);
  if (validated_cleanup.empty()) {
    tamalock_pigeon_media_import_api_respond_share_staged_files(response_handle,
                                                                FALSE);
    return;
  }

  std::vector<std::string> safe_paths;
  bool all_valid = true;
  for (const std::string& raw : paths) {
    if (raw.empty()) continue;
    struct stat st {};
    if (lstat(raw.c_str(), &st) != 0 || S_ISLNK(st.st_mode) ||
        !S_ISREG(st.st_mode)) {
      all_valid = false;
      break;
    }
    const std::string canon = LinuxPathGuard::CanonicalPath(raw);
    if (canon.empty() ||
        LinuxPathGuard::ParentDirOf(canon) != validated_cleanup) {
      all_valid = false;
      break;
    }
    safe_paths.push_back(canon);
  }

  if (!all_valid || safe_paths.empty()) {
    LinuxPathGuard::RecursiveDeleteNoFollow(validated_cleanup);
    tamalock_pigeon_media_import_api_respond_share_staged_files(response_handle,
                                                                FALSE);
    return;
  }

  state_->TrackCleanupDir(validated_cleanup);

  const bool single = (safe_paths.size() == 1);
  GtkFileChooserNative* dialog = nullptr;
  if (single) {
    dialog = gtk_file_chooser_native_new(
        "Save Decrypted Copy", parent, GTK_FILE_CHOOSER_ACTION_SAVE, "Save",
        "Cancel");
    gtk_file_chooser_set_do_overwrite_confirmation(GTK_FILE_CHOOSER(dialog),
                                                   TRUE);
    const std::string safe_name = LinuxPathGuard::SanitizeExportName(
        LinuxPathGuard::BasenameOf(safe_paths[0]), "item");
    gtk_file_chooser_set_current_name(GTK_FILE_CHOOSER(dialog),
                                      safe_name.c_str());
  } else {
    dialog = gtk_file_chooser_native_new(
        "Choose Export Folder", parent, GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER,
        "Export Here", "Cancel");
  }

  auto* ctx = new ShareStagedCtx{
      this,
      state_,
      dialog,
      TAMALOCK_PIGEON_MEDIA_IMPORT_API_RESPONSE_HANDLE(
          g_object_ref(response_handle)),
      std::move(safe_paths),
      validated_cleanup,
      single};
  const gulong handler_id = g_signal_connect(
      dialog, "response", G_CALLBACK(OnShareStagedResponse), ctx);
  TrackDialog(dialog, handler_id, [ctx]() {
    LinuxPathGuard::RecursiveDeleteNoFollow(ctx->cleanup_dir);
    if (ctx->state) {
      ctx->state->UntrackCleanupDir(ctx->cleanup_dir);
    }
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    delete ctx;
  });
  gtk_native_dialog_show(GTK_NATIVE_DIALOG(dialog));
}

void LinuxFilePortals::PurgeTempStaging(bool include_drag_dirs) {
  LinuxPathGuard::PurgeTempStaging(include_drag_dirs);
}

std::string LinuxFilePortals::CreatePrivateDragStagingDir() {
  return LinuxPathGuard::CreatePrivateDragStagingDir();
}

std::string LinuxFilePortals::CreatePrivateImportStagingDir() {
  return LinuxPathGuard::CreatePrivateImportStagingDir();
}

void LinuxFilePortals::CleanupDragTempDir(const std::string& dir_path) {
  LinuxPathGuard::CleanupDragTempDir(dir_path);
}

std::string LinuxFilePortals::SanitizeExportName(const std::string& raw,
                                                 const std::string& fallback) {
  return LinuxPathGuard::SanitizeExportName(raw, fallback);
}

std::string LinuxFilePortals::DeduplicateExportName(
    const std::string& base,
    std::set<std::string>* used_lower) {
  return LinuxPathGuard::DeduplicateExportName(base, used_lower);
}

}  // namespace tamalock
