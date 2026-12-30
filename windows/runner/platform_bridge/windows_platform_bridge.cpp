#include "windows_platform_bridge.h"

#pragma warning(push)
#pragma warning(disable : 4201)
#include <knownfolders.h>
#include <objbase.h>
#include <shlobj.h>
#pragma warning(pop)

#include <any>
#include <cctype>
#include <cstdint>
#include <optional>
#include <thread>
#include <utility>
#include <variant>
#include <vector>

#include "../utils.h"
#include "windows_bundle_transfer.h"
#include "windows_clipboard_importer.h"
#include "windows_com_helpers.h"
#include "windows_file_dialogs.h"
#include "windows_media_metadata.h"
#include "windows_path_guard.h"

namespace tamalock {
namespace {

constexpr const char* kLabelsDpapiEntropy =
    "com.aokazenozomi.tamalock.labels.v1";

tamalock_pigeon::HostStagedImportFile ToHostStagedImportFile(
    const StagedFileMetadata& meta) {
  const std::optional<int64_t> width =
      meta.width.has_value()
          ? std::optional<int64_t>(static_cast<int64_t>(*meta.width))
          : std::nullopt;
  const std::optional<int64_t> height =
      meta.height.has_value()
          ? std::optional<int64_t>(static_cast<int64_t>(*meta.height))
          : std::nullopt;
  return tamalock_pigeon::HostStagedImportFile(
      meta.path, meta.name, meta.kind, meta.mime_type,
      /*asset_id=*/nullptr, width.has_value() ? &(*width) : nullptr,
      height.has_value() ? &(*height) : nullptr,
      meta.duration_seconds.has_value() ? &(*meta.duration_seconds) : nullptr,
      meta.thumbnail_bytes.empty() ? nullptr : &meta.thumbnail_bytes,
      meta.delete_after_import);
}

std::wstring GetKnownFolderOrEnv(REFKNOWNFOLDERID folder_id,
                                 const wchar_t* env_var) {
  PWSTR raw = nullptr;
  if (SUCCEEDED(::SHGetKnownFolderPath(folder_id, 0, nullptr, &raw)) &&
      raw != nullptr) {
    std::wstring path(raw);
    ::CoTaskMemFree(raw);
    if (!path.empty()) {
      return path;
    }
  }

  const DWORD needed = ::GetEnvironmentVariableW(env_var, nullptr, 0);
  if (needed > 1) {
    std::wstring buf(static_cast<size_t>(needed), L'\0');
    const DWORD written =
        ::GetEnvironmentVariableW(env_var, buf.data(), needed);
    if (written > 0 && written < needed) {
      buf.resize(static_cast<size_t>(written));
      return buf;
    }
  }
  return std::wstring();
}

std::wstring ResolveAppDataRoot() {
  const std::wstring local_app_data =
      GetKnownFolderOrEnv(FOLDERID_LocalAppData, L"LOCALAPPDATA");
  if (!local_app_data.empty()) {
    return WindowsPathGuard::JoinPath(local_app_data, L"Tamalock");
  }
  const std::wstring user_profile =
      GetKnownFolderOrEnv(FOLDERID_Profile, L"USERPROFILE");
  if (!user_profile.empty()) {
    return WindowsPathGuard::JoinPath(
        WindowsPathGuard::JoinPath(
            WindowsPathGuard::JoinPath(user_profile, L"AppData"), L"Local"),
        L"Tamalock");
  }
  // Never fall back to a relative "Tamalock" path in the current working dir.
  return std::wstring();
}

std::optional<std::wstring> DetectICloudDriveDir() {
  const std::wstring user_profile =
      GetKnownFolderOrEnv(FOLDERID_Profile, L"USERPROFILE");
  if (user_profile.empty()) {
    return std::nullopt;
  }
  const std::wstring icloud_candidate = WindowsPathGuard::JoinPath(
      WindowsPathGuard::JoinPath(user_profile, L"iCloudDrive"),
      L"iCloud~com~aokazenozomi~tamalock");
  if (WindowsPathGuard::DirectoryExists(icloud_candidate)) {
    return icloud_candidate;
  }
  return std::nullopt;
}

std::string TrimAscii(const std::string& input) {
  size_t start = 0;
  while (start < input.size() &&
         std::isspace(static_cast<unsigned char>(input[start])) != 0) {
    ++start;
  }
  size_t end = input.size();
  while (end > start &&
         std::isspace(static_cast<unsigned char>(input[end - 1])) != 0) {
    --end;
  }
  return input.substr(start, end - start);
}

}  // namespace

WindowsPlatformBridge::WindowsPlatformBridge(
    flutter::BinaryMessenger* messenger,
    HWND owner_hwnd,
    WindowsPrivacyGuard* privacy_guard)
    : owner_hwnd_(owner_hwnd),
      privacy_guard_(privacy_guard),
      dispatcher_(std::make_shared<WindowsUiThreadDispatcher>(
          owner_hwnd,
          kMsgAsyncResultReady)) {
  // Sweep any stale decrypted share staging directories left behind in %TEMP%.
  WindowsPathGuard::SweepStaleShareTempDirs();

  app_data_root_ = ResolveAppDataRoot();
  if (!app_data_root_.empty()) {
    local_boxes_dir_ = WindowsPathGuard::JoinPath(app_data_root_, L"boxes");
    keys_dir_ = WindowsPathGuard::JoinPath(app_data_root_, L"keys");
    device_id_path_ =
        WindowsPathGuard::JoinPath(app_data_root_, L"device_id.txt");

    WindowsPathGuard::EnsureDirectoryExists(app_data_root_);
    WindowsPathGuard::EnsureDirectoryExists(local_boxes_dir_);
    WindowsPathGuard::EnsureDirectoryExists(keys_dir_);
  }

  hello_store_ = std::make_shared<WindowsHelloStore>(keys_dir_);
  smtc_bridge_ = std::make_unique<WindowsSmtcBridge>();

  if (messenger != nullptr) {
    messenger_ = messenger;
    events_api_ =
        std::make_unique<tamalock_pigeon::NativeHostEventsApi>(messenger_);
    tamalock_pigeon::VaultEnvironmentApi::SetUp(messenger_, this);
    tamalock_pigeon::BiometricKeystoreApi::SetUp(messenger_, this);
    tamalock_pigeon::MediaImportApi::SetUp(messenger_, this);
    tamalock_pigeon::SystemIntegrationApi::SetUp(messenger_, this);
  }

  if (privacy_guard_ != nullptr) {
    privacy_guard_->SetOnSessionLocked([this]() {
      if (on_session_lock_) {
        on_session_lock_("");
      }
      WindowsPathGuard::SweepStaleShareTempDirs();
      EmitOsSessionLocked();
    });
  }

  if (owner_hwnd_ != nullptr) {
    smtc_bridge_->Attach(
        owner_hwnd_,
        [this](const SmtcRemoteCommand& cmd) { EmitRemoteCommand(cmd); });
  }
}

WindowsPlatformBridge::~WindowsPlatformBridge() {
  Detach();
}

void WindowsPlatformBridge::Detach() {
  if (alive_) {
    alive_->store(false, std::memory_order_release);
  }
  if (dispatcher_) {
    dispatcher_->Detach();
  }
  {
    std::lock_guard<std::mutex> lock(pending_results_->mutex);
    pending_results_->map.clear();
  }
  if (messenger_ != nullptr) {
    tamalock_pigeon::VaultEnvironmentApi::SetUp(messenger_, nullptr);
    tamalock_pigeon::BiometricKeystoreApi::SetUp(messenger_, nullptr);
    tamalock_pigeon::MediaImportApi::SetUp(messenger_, nullptr);
    tamalock_pigeon::SystemIntegrationApi::SetUp(messenger_, nullptr);
    events_api_.reset();
    messenger_ = nullptr;
  }
  if (privacy_guard_ != nullptr) {
    privacy_guard_->SetOnSessionLocked(nullptr);
    privacy_guard_ = nullptr;
  }
  on_session_lock_ = nullptr;
  if (smtc_bridge_) {
    smtc_bridge_->Detach();
  }
  owner_hwnd_ = nullptr;
}

void WindowsPlatformBridge::SetOnSessionLock(
    std::function<void(const std::string& box_id)> cb) {
  on_session_lock_ = std::move(cb);
}

uint64_t WindowsPlatformBridge::RegisterPendingResult(
    PendingAsyncCallback callback) {
  std::lock_guard<std::mutex> lock(pending_results_->mutex);
  const uint64_t request_id = pending_results_->next_request_id++;
  pending_results_->map[request_id] = std::move(callback);
  return request_id;
}

void WindowsPlatformBridge::ErasePendingResult(
    const std::shared_ptr<PendingResultsState>& state,
    uint64_t request_id) {
  if (!state) {
    return;
  }
  std::lock_guard<std::mutex> lock(state->mutex);
  state->map.erase(request_id);
}

void WindowsPlatformBridge::CompletePendingResult(uint64_t request_id,
                                                  AsyncWorkPayload payload) {
  PendingAsyncCallback callback;
  {
    std::lock_guard<std::mutex> lock(pending_results_->mutex);
    const auto it = pending_results_->map.find(request_id);
    if (it == pending_results_->map.end()) {
      return;
    }
    callback = std::move(it->second);
    pending_results_->map.erase(it);
  }
  if (auto* bool_cb =
          std::get_if<std::function<void(tamalock_pigeon::ErrorOr<bool>)>>(
              &callback)) {
    if (const auto* bool_val = std::get_if<bool>(&payload)) {
      if (*bool_cb) {
        (*bool_cb)(*bool_val);
      }
    } else if (*bool_cb) {
      (*bool_cb)(tamalock_pigeon::FlutterError(
          "internal_error", "Unexpected async result type."));
    }
  } else if (auto* list_cb = std::get_if<std::function<void(
                 tamalock_pigeon::ErrorOr<flutter::EncodableList>)>>(
                 &callback)) {
    if (auto* list_val = std::get_if<flutter::EncodableList>(&payload)) {
      if (*list_cb) {
        (*list_cb)(*list_val);
      }
    } else if (*list_cb) {
      (*list_cb)(tamalock_pigeon::FlutterError(
          "internal_error", "Unexpected async result type."));
    }
  }
}

bool WindowsPlatformBridge::HandleWindowMessage(UINT message,
                                                WPARAM wparam,
                                                LPARAM lparam) {
  if (message == kMsgAsyncResultReady) {
    if (dispatcher_) {
      dispatcher_->Drain();
    }
    return true;
  }
  if (smtc_bridge_ &&
      smtc_bridge_->HandleWindowMessage(message, wparam, lparam)) {
    return true;
  }
  return false;
}

std::string WindowsPlatformBridge::LoadOrCreateDeviceId() const {
  if (!device_id_path_.empty()) {
    std::vector<uint8_t> existing;
    if (WindowsHelloStore::ReadFileBytes(device_id_path_, &existing) &&
        !existing.empty()) {
      const std::string raw(reinterpret_cast<const char*>(existing.data()),
                            existing.size());
      const std::string trimmed = TrimAscii(raw);
      if (!trimmed.empty()) {
        return trimmed;
      }
    }
  }

  const std::string created = WindowsPathGuard::GenerateUuidV4();
  if (!device_id_path_.empty()) {
    const std::vector<uint8_t> bytes(created.begin(), created.end());
    WindowsHelloStore::WriteFileAtomic(device_id_path_, bytes);
  }
  return created;
}

tamalock_pigeon::HostVaultEnvironment WindowsPlatformBridge::BuildEnvironment(
    bool hello_available) const {
  if (!local_boxes_dir_.empty()) {
    WindowsPathGuard::EnsureDirectoryExists(local_boxes_dir_);
  }

  const std::optional<std::wstring> detected_synced_dir =
      DetectICloudDriveDir();
  const std::string synced_boxes_utf8 =
      detected_synced_dir.has_value()
          ? Utf8FromUtf16(detected_synced_dir->c_str())
          : std::string();
  const std::string cloud_sync_kind =
      detected_synced_dir.has_value() ? "synced_folder" : "none";
  const bool kTrue = true;
  const bool kFalse = false;

  return tamalock_pigeon::HostVaultEnvironment(
      hello_available ? "windows_hello" : "none",
      /*is_i_cloud_available=*/false, Utf8FromUtf16(local_boxes_dir_.c_str()),
      /*icloud_boxes_path=*/nullptr,
      detected_synced_dir.has_value() ? &synced_boxes_utf8 : nullptr,
      LoadOrCreateDeviceId(), &cloud_sync_kind,
      /*supports_synced_folder_config=*/&kTrue,
      /*supports_photo_library=*/&kFalse,
      /*supports_camera=*/&kFalse,
      /*supports_delete_photo_originals=*/&kFalse,
      /*supports_fold_postures=*/&kFalse,
      /*supports_screen_capture_block=*/&kTrue,
      /*supports_vision_overlay=*/&kFalse,
      /*supports_native_page_lift=*/&kFalse);
}

void WindowsPlatformBridge::EmitOsSessionLocked() {
  WindowsPathGuard::SweepStaleShareTempDirs();
  if (smtc_bridge_) {
    smtc_bridge_->ClearNowPlaying();
  }
  if (events_api_) {
    events_api_->OnOsSessionLocked(
        []() {}, [](const tamalock_pigeon::FlutterError&) {});
  }
}

void WindowsPlatformBridge::EmitRemoteCommand(const SmtcRemoteCommand& cmd) {
  if (!events_api_ || cmd.command.empty()) {
    return;
  }
  const double* pos_ptr =
      cmd.position_seconds.has_value() ? &(*cmd.position_seconds) : nullptr;
  events_api_->OnRemoteCommand(cmd.command, pos_ptr, []() {},
                               [](const tamalock_pigeon::FlutterError&) {});
}

// ---------------------------------------------------------------------------
// VaultEnvironmentApi
// ---------------------------------------------------------------------------

void WindowsPlatformBridge::GetEnvironment(
    std::function<
        void(tamalock_pigeon::ErrorOr<tamalock_pigeon::HostVaultEnvironment>
                 reply)> result) {
  const auto alive = alive_;
  const auto store = hello_store_;
  const HWND hwnd = owner_hwnd_;
  const bool hello_available = store && store->IsWindowsHelloAvailable(hwnd);
  if (!alive || !alive->load(std::memory_order_acquire)) {
    return;
  }
  result(BuildEnvironment(hello_available));
}

// ---------------------------------------------------------------------------
// BiometricKeystoreApi
// ---------------------------------------------------------------------------

void WindowsPlatformBridge::CreateSeed96(
    const std::string& account,
    std::function<void(tamalock_pigeon::ErrorOr<std::vector<uint8_t>> reply)>
        result) {
  if (account.empty() || !hello_store_) {
    result(tamalock_pigeon::FlutterError("biometric_key_error",
                                         "Missing account identifier."));
    return;
  }
  const auto alive = alive_;
  const auto store = hello_store_;
  const HWND hwnd = owner_hwnd_;
  BiometricSeedResult seed_res = store->CreateBiometricSeed(hwnd, account);
  if (!alive || !alive->load(std::memory_order_acquire)) {
    WindowsPathGuard::ZeroizeBytes(&seed_res.seed);
    return;
  }
  if (!seed_res.ok) {
    WindowsPathGuard::ZeroizeBytes(&seed_res.seed);
    result(tamalock_pigeon::FlutterError(seed_res.error_code,
                                         seed_res.error_message));
    return;
  }
  std::vector<uint8_t> seed_out(seed_res.seed);
  WindowsPathGuard::ZeroizeBytes(&seed_res.seed);
  result(seed_out);
  WindowsPathGuard::ZeroizeBytes(&seed_out);
}

void WindowsPlatformBridge::FetchSeed96(
    const std::string& account,
    const std::string& reason,
    std::function<void(tamalock_pigeon::ErrorOr<std::vector<uint8_t>> reply)>
        result) {
  if (account.empty() || !hello_store_) {
    result(tamalock_pigeon::FlutterError("biometric_key_missing",
                                         "Missing account identifier."));
    return;
  }
  const std::string effective_reason =
      reason.empty() ? std::string("Unlock Tamalock") : reason;
  const auto alive = alive_;
  const auto store = hello_store_;
  const HWND hwnd = owner_hwnd_;
  BiometricSeedResult seed_res =
      store->FetchBiometricSeed(hwnd, account, effective_reason);
  if (!alive || !alive->load(std::memory_order_acquire)) {
    WindowsPathGuard::ZeroizeBytes(&seed_res.seed);
    return;
  }
  if (!seed_res.ok) {
    WindowsPathGuard::ZeroizeBytes(&seed_res.seed);
    result(tamalock_pigeon::FlutterError(seed_res.error_code,
                                         seed_res.error_message));
    return;
  }
  std::vector<uint8_t> seed_out(seed_res.seed);
  WindowsPathGuard::ZeroizeBytes(&seed_res.seed);
  result(seed_out);
  WindowsPathGuard::ZeroizeBytes(&seed_out);
}

void WindowsPlatformBridge::DeleteSeed96(
    const std::string& account,
    std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
        result) {
  if (!account.empty() && hello_store_) {
    hello_store_->DeleteBiometricSeed(account);
  }
  result(std::nullopt);
}

// ---------------------------------------------------------------------------
// MediaImportApi
// ---------------------------------------------------------------------------

void WindowsPlatformBridge::PickPhotos(
    bool /*delete_originals*/,
    std::function<void(tamalock_pigeon::ErrorOr<flutter::EncodableList> reply)>
        result) {
  result(flutter::EncodableList{});
}

void WindowsPlatformBridge::CaptureFromCamera(
    std::function<void(tamalock_pigeon::ErrorOr<flutter::EncodableList> reply)>
        result) {
  result(flutter::EncodableList{});
}

void WindowsPlatformBridge::DeletePhotoAssets(
    const flutter::EncodableList& /*asset_ids*/,
    std::function<void(tamalock_pigeon::ErrorOr<bool> reply)> result) {
  result(false);
}

void WindowsPlatformBridge::PickFiles(
    bool allow_multiple,
    std::function<void(tamalock_pigeon::ErrorOr<flutter::EncodableList> reply)>
        result) {
  const auto alive = alive_;
  const HWND hwnd = owner_hwnd_;
  std::vector<std::wstring> picked =
      WindowsFileDialogs::PickFiles(hwnd, allow_multiple);
  if (!alive || !alive->load(std::memory_order_acquire)) {
    return;
  }
  if (picked.empty() || !dispatcher_ || owner_hwnd_ == nullptr) {
    result(flutter::EncodableList{});
    return;
  }
  const uint64_t request_id = RegisterPendingResult(std::move(result));
  std::shared_ptr<WindowsUiThreadDispatcher> dispatcher = dispatcher_;
  std::shared_ptr<PendingResultsState> pending = pending_results_;
  std::thread([this, work_dispatcher = std::move(dispatcher),
               work_pending = std::move(pending), request_id,
               work_picked = std::move(picked)]() mutable {
    ScopedComMtaInit com;
    flutter::EncodableList encoded_files;
    encoded_files.reserve(work_picked.size());
    for (const auto& path : work_picked) {
      if (!work_dispatcher->IsAlive()) {
        return;
      }
      const StagedFileMetadata meta = WindowsMediaMetadata::InspectFile(path);
      encoded_files.push_back(
          flutter::CustomEncodableValue(ToHostStagedImportFile(meta)));
    }
    if (!work_dispatcher->Post(
            [this, request_id, payload = std::move(encoded_files)]() mutable {
              CompletePendingResult(request_id, std::move(payload));
            })) {
      ErasePendingResult(work_pending, request_id);
    }
  }).detach();
}

void WindowsPlatformBridge::ReadClipboardForImport(
    std::function<void(tamalock_pigeon::ErrorOr<flutter::EncodableList> reply)>
        result) {
  if (!dispatcher_ || owner_hwnd_ == nullptr) {
    result(flutter::EncodableList{});
    return;
  }

  ClipboardPayload payload =
      WindowsClipboardImporter::CaptureFromClipboard(owner_hwnd_);
  if (payload.kind == ClipboardPayload::Kind::kNone) {
    result(flutter::EncodableList{});
    return;
  }

  const uint64_t request_id = RegisterPendingResult(std::move(result));
  std::shared_ptr<WindowsUiThreadDispatcher> dispatcher = dispatcher_;
  std::shared_ptr<PendingResultsState> pending = pending_results_;
  std::thread([this, work_dispatcher = std::move(dispatcher),
               work_pending = std::move(pending), request_id,
               work_payload = std::move(payload)]() mutable {
    ScopedComMtaInit com;
    const std::vector<StagedFileMetadata> items =
        WindowsClipboardImporter::MaterializeAndInspect(
            std::move(work_payload), work_dispatcher->alive_ptr());
    auto cleanup_ephemeral_items = [&items]() {
      for (const auto& meta : items) {
        if (!meta.delete_after_import || meta.path.empty()) {
          continue;
        }
        const std::wstring dir =
            WindowsPathGuard::ParentDirPath(Utf16FromUtf8(meta.path));
        std::wstring validated;
        if (WindowsPathGuard::IsValidTempCleanupDir(dir, L"tamalock_stage_",
                                                    &validated)) {
          WindowsPathGuard::DeleteDirectoryRecursive(validated);
        }
      }
    };
    if (!work_dispatcher->IsAlive()) {
      cleanup_ephemeral_items();
      return;
    }
    flutter::EncodableList encoded_files;
    encoded_files.reserve(items.size());
    for (const auto& meta : items) {
      encoded_files.push_back(
          flutter::CustomEncodableValue(ToHostStagedImportFile(meta)));
    }
    if (!work_dispatcher->Post(
            [this, request_id, encoded = std::move(encoded_files)]() mutable {
              CompletePendingResult(request_id, std::move(encoded));
            })) {
      ErasePendingResult(work_pending, request_id);
      cleanup_ephemeral_items();
    }
  }).detach();
}

void WindowsPlatformBridge::PickBundle(
    std::function<
        void(tamalock_pigeon::ErrorOr<std::optional<std::string>> reply)>
        result) {
  const auto alive = alive_;
  const HWND hwnd = owner_hwnd_;
  const auto picked = WindowsFileDialogs::PickBundle(hwnd);
  if (!alive || !alive->load(std::memory_order_acquire)) {
    return;
  }
  if (!picked.has_value() || picked->empty()) {
    result(std::optional<std::string>{std::nullopt});
  } else {
    result(std::optional<std::string>{Utf8FromUtf16(picked->c_str())});
  }
}

void WindowsPlatformBridge::PickSyncedFolder(
    std::function<
        void(tamalock_pigeon::ErrorOr<std::optional<std::string>> reply)>
        result) {
  const auto alive = alive_;
  const HWND hwnd = owner_hwnd_;
  const auto picked = WindowsFileDialogs::PickSyncedFolder(hwnd);
  if (!alive || !alive->load(std::memory_order_acquire)) {
    return;
  }
  if (!picked.has_value() || picked->empty()) {
    result(std::optional<std::string>{std::nullopt});
  } else {
    result(std::optional<std::string>{Utf8FromUtf16(picked->c_str())});
  }
}

void WindowsPlatformBridge::ExportBundle(
    const std::string& source_path,
    const std::string& suggested_name,
    const std::string* authorized_synced_root,
    std::function<void(tamalock_pigeon::ErrorOr<bool> reply)> result) {
  if (source_path.empty()) {
    result(false);
    return;
  }
  std::wstring wsource = Utf16FromUtf8(source_path);
  std::wstring wsuggested =
      Utf16FromUtf8(suggested_name.empty() ? std::string("Tamalock")
                                           : suggested_name);
  std::vector<std::wstring> authorized_roots;
  if (!local_boxes_dir_.empty()) {
    authorized_roots.push_back(local_boxes_dir_);
  }
  if (const auto icloud_dir = DetectICloudDriveDir(); icloud_dir.has_value()) {
    authorized_roots.push_back(*icloud_dir);
  }
  if (authorized_synced_root != nullptr && !authorized_synced_root->empty()) {
    authorized_roots.push_back(Utf16FromUtf8(*authorized_synced_root));
  }
  const auto alive = alive_;
  const HWND hwnd = owner_hwnd_;
  const std::optional<std::wstring> dest_root =
      WindowsFileDialogs::PickExportBundleDestination(hwnd, wsource,
                                                      authorized_roots);
  if (!alive || !alive->load(std::memory_order_acquire)) {
    return;
  }
  if (!dest_root.has_value() || dest_root->empty() || !dispatcher_ ||
      owner_hwnd_ == nullptr) {
    result(false);
    return;
  }
  const uint64_t request_id = RegisterPendingResult(std::move(result));
  std::shared_ptr<WindowsUiThreadDispatcher> dispatcher = dispatcher_;
  std::shared_ptr<PendingResultsState> pending = pending_results_;
  std::wstring wdest = *dest_root;
  std::thread([this, work_dispatcher = std::move(dispatcher),
               work_pending = std::move(pending), request_id,
               work_source = std::move(wsource), work_dest = std::move(wdest),
               work_suggested = std::move(wsuggested),
               work_roots = std::move(authorized_roots)]() mutable {
    ScopedComMtaInit com;
    const bool ok = WindowsBundleTransfer::ExportBundleToDestination(
        work_source, work_dest, work_suggested, work_roots,
        work_dispatcher->alive_ptr());
    if (!work_dispatcher->Post([this, request_id, ok]() {
          CompletePendingResult(request_id, ok);
        })) {
      ErasePendingResult(work_pending, request_id);
    }
  }).detach();
}

void WindowsPlatformBridge::ShareDecryptedFiles(
    const flutter::EncodableList& files,
    std::function<void(tamalock_pigeon::ErrorOr<bool> reply)> result) {
  std::vector<MemoryFileToSave> memory_files;
  memory_files.reserve(files.size());
  for (const auto& item : files) {
    const auto* custom = std::get_if<flutter::CustomEncodableValue>(&item);
    if (custom == nullptr) {
      continue;
    }
    const std::any& custom_any = *custom;
    const auto* decoded =
        std::any_cast<tamalock_pigeon::HostDecryptedFile>(&custom_any);
    if (decoded == nullptr) {
      continue;
    }
    MemoryFileToSave entry;
    entry.name = Utf16FromUtf8(decoded->name());
    const auto& src_bytes = decoded->bytes();
    entry.bytes = src_bytes;
    if (!src_bytes.empty()) {
      ::SecureZeroMemory(const_cast<uint8_t*>(src_bytes.data()),
                         src_bytes.size());
    }
    memory_files.push_back(std::move(entry));
  }

  if (memory_files.empty()) {
    result(false);
    return;
  }

  const auto alive = alive_;
  const HWND hwnd = owner_hwnd_;
  const std::optional<ShareDestination> destination =
      WindowsFileDialogs::PickShareDestinationForMemoryFiles(hwnd,
                                                             memory_files);
  if (!alive || !alive->load(std::memory_order_acquire)) {
    WindowsBundleTransfer::ZeroMemoryFiles(&memory_files);
    return;
  }
  if (!destination.has_value() || destination->path.empty() || !dispatcher_ ||
      owner_hwnd_ == nullptr) {
    WindowsBundleTransfer::ZeroMemoryFiles(&memory_files);
    result(false);
    return;
  }

  const uint64_t request_id = RegisterPendingResult(std::move(result));
  std::shared_ptr<WindowsUiThreadDispatcher> dispatcher = dispatcher_;
  std::shared_ptr<PendingResultsState> pending = pending_results_;
  ShareDestination dest = *destination;
  std::thread([this, work_dispatcher = std::move(dispatcher),
               work_pending = std::move(pending), request_id,
               work_dest = std::move(dest),
               work_files = std::move(memory_files)]() mutable {
    ScopedComMtaInit com;
    const bool ok = WindowsBundleTransfer::WriteDecryptedFilesToDestination(
        work_dest, work_files, work_dispatcher->alive_ptr());
    WindowsBundleTransfer::ZeroMemoryFiles(&work_files);
    if (!work_dispatcher->Post([this, request_id, ok]() {
          CompletePendingResult(request_id, ok);
        })) {
      ErasePendingResult(work_pending, request_id);
    }
  }).detach();
}

void WindowsPlatformBridge::ShareStagedFiles(
    const flutter::EncodableList& paths,
    const std::string& cleanup_dir_path,
    std::function<void(tamalock_pigeon::ErrorOr<bool> reply)> result) {
  std::vector<std::wstring> staged_paths;
  staged_paths.reserve(paths.size());
  for (const auto& item : paths) {
    if (const auto* s = std::get_if<std::string>(&item)) {
      if (!s->empty()) {
        staged_paths.push_back(Utf16FromUtf8(*s));
      }
    }
  }
  std::wstring cleanup_dir = Utf16FromUtf8(cleanup_dir_path);

  if (staged_paths.empty()) {
    if (cleanup_dir.empty() || !dispatcher_ || owner_hwnd_ == nullptr) {
      if (!cleanup_dir.empty()) {
        WindowsPathGuard::CleanupShareTempDir(cleanup_dir);
      }
      result(false);
      return;
    }
    const uint64_t request_id = RegisterPendingResult(std::move(result));
    std::shared_ptr<WindowsUiThreadDispatcher> dispatcher = dispatcher_;
    std::shared_ptr<PendingResultsState> pending = pending_results_;
    std::thread([this, work_dispatcher = std::move(dispatcher),
                 work_pending = std::move(pending), request_id,
                 work_cleanup_dir = std::move(cleanup_dir)]() mutable {
      WindowsPathGuard::CleanupShareTempDir(work_cleanup_dir);
      if (!work_dispatcher->Post([this, request_id]() {
            CompletePendingResult(request_id, false);
          })) {
        ErasePendingResult(work_pending, request_id);
      }
    }).detach();
    return;
  }

  const auto alive = alive_;
  const HWND hwnd = owner_hwnd_;
  const std::optional<ShareDestination> destination =
      WindowsFileDialogs::PickShareDestinationForPaths(hwnd, staged_paths,
                                                       cleanup_dir);
  if (!alive || !alive->load(std::memory_order_acquire)) {
    WindowsPathGuard::CleanupShareTempDir(cleanup_dir);
    return;
  }
  if (!destination.has_value() || destination->path.empty() || !dispatcher_ ||
      owner_hwnd_ == nullptr) {
    if (cleanup_dir.empty() || !dispatcher_ || owner_hwnd_ == nullptr) {
      if (!cleanup_dir.empty()) {
        WindowsPathGuard::CleanupShareTempDir(cleanup_dir);
      }
      result(false);
      return;
    }
    const uint64_t request_id = RegisterPendingResult(std::move(result));
    std::shared_ptr<WindowsUiThreadDispatcher> dispatcher = dispatcher_;
    std::shared_ptr<PendingResultsState> pending = pending_results_;
    std::thread([this, work_dispatcher = std::move(dispatcher),
                 work_pending = std::move(pending), request_id,
                 work_cleanup_dir = std::move(cleanup_dir)]() mutable {
      WindowsPathGuard::CleanupShareTempDir(work_cleanup_dir);
      if (!work_dispatcher->Post([this, request_id]() {
            CompletePendingResult(request_id, false);
          })) {
        ErasePendingResult(work_pending, request_id);
      }
    }).detach();
    return;
  }

  const uint64_t request_id = RegisterPendingResult(std::move(result));
  std::shared_ptr<WindowsUiThreadDispatcher> dispatcher = dispatcher_;
  std::shared_ptr<PendingResultsState> pending = pending_results_;
  ShareDestination dest = *destination;
  std::thread([this, work_dispatcher = std::move(dispatcher),
               work_pending = std::move(pending), request_id,
               work_dest = std::move(dest),
               work_paths = std::move(staged_paths),
               work_cleanup_dir = std::move(cleanup_dir)]() mutable {
    ScopedComMtaInit com;
    const bool ok = WindowsBundleTransfer::CopyStagedFilesToDestination(
        work_dest, work_paths, work_cleanup_dir, work_dispatcher->alive_ptr());
    if (!work_dispatcher->Post([this, request_id, ok]() {
          CompletePendingResult(request_id, ok);
        })) {
      ErasePendingResult(work_pending, request_id);
    }
  }).detach();
}

// ---------------------------------------------------------------------------
// SystemIntegrationApi
// ---------------------------------------------------------------------------

void WindowsPlatformBridge::SyncDomains(
    const flutter::EncodableList& /*boxes*/,
    std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
        result) {
  result(std::nullopt);
}

void WindowsPlatformBridge::ListUnlockedSessionBoxIds(
    std::function<void(
        tamalock_pigeon::ErrorOr<std::optional<flutter::EncodableList>> reply)>
        result) {
  result(std::optional<flutter::EncodableList>{std::nullopt});
}

void WindowsPlatformBridge::SyncSessionUnlock(
    const std::string& /*box_id*/,
    const std::string& /*box_name*/,
    const std::vector<uint8_t>& master_key_bytes,
    std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
        result) {
  // Defense-in-depth: wipe the decoded master-key buffer even though Windows
  // does not retain session keys in native code.
  if (!master_key_bytes.empty()) {
    ::SecureZeroMemory(const_cast<uint8_t*>(master_key_bytes.data()),
                       master_key_bytes.size());
  }
  result(std::nullopt);
}

void WindowsPlatformBridge::SyncSessionLock(
    const std::string& box_id,
    const std::string& /*box_name*/,
    std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
        result) {
  if (on_session_lock_) {
    on_session_lock_(box_id);
  }
  // Only sweep global %TEMP% staging dirs on lock-all (empty box_id);
  // single-box lock must not delete active staging dirs for other unlocked
  // boxes (CancelExternalDragsForBox handles this box's drag dirs).
  if (box_id.empty()) {
    WindowsPathGuard::SweepStaleShareTempDirs(/*include_drag_dirs=*/true);
  }
  if (smtc_bridge_) {
    smtc_bridge_->ClearNowPlaying();
  }
  result(std::nullopt);
}

void WindowsPlatformBridge::SyncSessionLockAll(
    const flutter::EncodableList& /*boxes*/,
    std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
        result) {
  if (on_session_lock_) {
    on_session_lock_("");
  }
  WindowsPathGuard::SweepStaleShareTempDirs(/*include_drag_dirs=*/true);
  if (smtc_bridge_) {
    smtc_bridge_->ClearNowPlaying();
  }
  result(std::nullopt);
}

void WindowsPlatformBridge::GetBoxLabels(
    std::function<void(tamalock_pigeon::ErrorOr<flutter::EncodableMap> reply)>
        result) {
  result(flutter::EncodableMap{});
}

void WindowsPlatformBridge::ReadLegacyBoxLabelsJson(
    std::function<
        void(tamalock_pigeon::ErrorOr<std::optional<std::string>> reply)>
        result) {
  if (app_data_root_.empty()) {
    result(std::optional<std::string>(std::nullopt));
    return;
  }
  const std::wstring labels_path =
      WindowsPathGuard::JoinPath(app_data_root_, L"labels.dpapi");
  std::vector<uint8_t> sealed;
  if (!WindowsHelloStore::ReadFileBytes(labels_path, &sealed) ||
      sealed.empty()) {
    result(std::optional<std::string>(std::nullopt));
    return;
  }
  std::vector<uint8_t> plain;
  if (!WindowsHelloStore::DpapiUnprotect(sealed, kLabelsDpapiEntropy, &plain) ||
      plain.empty()) {
    WindowsPathGuard::ZeroizeBytes(&plain);
    result(std::optional<std::string>(std::nullopt));
    return;
  }
  std::string json(reinterpret_cast<const char*>(plain.data()), plain.size());
  WindowsPathGuard::ZeroizeBytes(&plain);
  result(std::optional<std::string>(json));
  if (!json.empty()) {
    ::SecureZeroMemory(json.data(), json.size());
  }
}

void WindowsPlatformBridge::SetBoxLabel(
    const std::string& /*box_id*/,
    const std::string& /*name*/,
    std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
        result) {
  result(std::nullopt);
}

void WindowsPlatformBridge::DeleteBoxLabel(
    const std::string& /*box_id*/,
    std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
        result) {
  result(std::nullopt);
}

void WindowsPlatformBridge::SyncHostPreferences(
    const tamalock_pigeon::HostSyncedPreferences& prefs,
    std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
        result) {
  if (prefs.block_screen_capture() != nullptr && privacy_guard_ != nullptr) {
    privacy_guard_->SetBlockScreenCapture(*prefs.block_screen_capture());
  }
  result(std::nullopt);
}

void WindowsPlatformBridge::UpdateNowPlaying(
    const tamalock_pigeon::HostNowPlayingMetadata& metadata,
    std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
        result) {
  NowPlayingInfo info;
  info.title =
      metadata.title().empty() ? std::string("Tamalock") : metadata.title();
  if (metadata.artist() != nullptr) {
    info.artist = *metadata.artist();
  }
  info.duration_seconds = metadata.duration_seconds();
  info.position_seconds = metadata.position_seconds();
  info.is_playing = metadata.is_playing();
  info.playback_rate = metadata.playback_rate();
  if (metadata.artwork_bytes() != nullptr) {
    info.artwork_bytes = *metadata.artwork_bytes();
  }
  if (smtc_bridge_) {
    smtc_bridge_->UpdateNowPlaying(info);
  }
  result(std::nullopt);
}

void WindowsPlatformBridge::ClearNowPlaying(
    std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
        result) {
  if (smtc_bridge_) {
    smtc_bridge_->ClearNowPlaying();
  }
  result(std::nullopt);
}

}  // namespace tamalock
