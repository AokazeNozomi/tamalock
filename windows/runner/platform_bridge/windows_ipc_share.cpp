#include "windows_ipc_share.h"

#include <flutter/standard_method_codec.h>

#pragma warning(push)
#pragma warning(disable : 4201)
#include <aclapi.h>
#include <objbase.h>
#include <sddl.h>
#include <shellapi.h>
#pragma warning(pop)

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <cwctype>
#include <utility>

#include "../utils.h"
#include "windows_media_metadata.h"

namespace tamalock {
namespace {

constexpr uint32_t kMaxPendingPaths = 1024;
constexpr uint32_t kMaxPipePathBytes = 32768;
constexpr size_t kMaxTotalMessageBytes = 512U * 1024U;
constexpr ULONGLONG kConnectionDeadlineMs = 2000ULL;

class ScopedComMtaInit {
 public:
  ScopedComMtaInit() {
    const HRESULT hr = ::CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    initialized_ = SUCCEEDED(hr);
  }
  ~ScopedComMtaInit() {
    if (initialized_) {
      ::CoUninitialize();
    }
  }

  ScopedComMtaInit(const ScopedComMtaInit&) = delete;
  ScopedComMtaInit& operator=(const ScopedComMtaInit&) = delete;

 private:
  bool initialized_ = false;
};

struct CompletedInspection {
  // 0 indicates a warm-launch push over channel_->InvokeMethod("sharedFiles");
  // non-zero responds to pending_results_[request_id].
  uint64_t request_id = 0;
  flutter::EncodableList files;
};

bool GetCurrentUserSid(std::vector<uint8_t>* out_sid_bytes,
                       std::wstring* out_sid_string) {
  HANDLE token = nullptr;
  if (::OpenProcessToken(::GetCurrentProcess(), TOKEN_QUERY, &token) == FALSE) {
    return false;
  }

  DWORD needed = 0;
  ::GetTokenInformation(token, TokenUser, nullptr, 0, &needed);
  if (needed == 0 || ::GetLastError() != ERROR_INSUFFICIENT_BUFFER) {
    ::CloseHandle(token);
    return false;
  }

  std::vector<uint8_t> token_buf(static_cast<size_t>(needed));
  const BOOL ok = ::GetTokenInformation(token, TokenUser, token_buf.data(),
                                        needed, &needed);
  ::CloseHandle(token);
  if (ok == FALSE) {
    return false;
  }

  const auto* token_user =
      reinterpret_cast<const TOKEN_USER*>(token_buf.data());
  if (token_user == nullptr || token_user->User.Sid == nullptr ||
      ::IsValidSid(token_user->User.Sid) == FALSE) {
    return false;
  }

  if (out_sid_bytes != nullptr) {
    const DWORD sid_len = ::GetLengthSid(token_user->User.Sid);
    if (sid_len == 0) {
      return false;
    }
    out_sid_bytes->resize(static_cast<size_t>(sid_len));
    if (::CopySid(sid_len, out_sid_bytes->data(), token_user->User.Sid) ==
        FALSE) {
      out_sid_bytes->clear();
      return false;
    }
  }

  if (out_sid_string != nullptr) {
    LPWSTR sid_str = nullptr;
    if (::ConvertSidToStringSidW(token_user->User.Sid, &sid_str) == FALSE ||
        sid_str == nullptr) {
      return false;
    }
    *out_sid_string = sid_str;
    ::LocalFree(sid_str);
  }

  return true;
}

// Rejects UNC paths (\\server\share), device paths (\\?\, \\.\, \??\),
// embedded NULs, and relative paths to prevent outbound SMB NTLMv2 leaks.
bool IsSafeLocalFilePath(const std::wstring& path) {
  if (path.size() < 3) {
    return false;
  }
  if (path.find(L'\0') != std::wstring::npos) {
    return false;
  }
  // Reject any leading slash/backslash (UNC, device namespace, root-relative).
  if (path[0] == L'\\' || path[0] == L'/') {
    return false;
  }
  // Require an explicit local drive letter prefix (e.g. C:\...).
  if (std::iswalpha(path[0]) == 0 || path[1] != L':' ||
      (path[2] != L'\\' && path[2] != L'/')) {
    return false;
  }
  return true;
}

std::wstring NormalizeFullPath(const std::wstring& raw) {
  if (raw.empty() || raw.find(L'\0') != std::wstring::npos) {
    return std::wstring();
  }
  // Never pass UNC or device paths to GetFullPathNameW.
  if (raw.size() >= 2 && (raw[0] == L'\\' || raw[0] == L'/') &&
      (raw[1] == L'\\' || raw[1] == L'/')) {
    return std::wstring();
  }
  const DWORD needed = ::GetFullPathNameW(raw.c_str(), 0, nullptr, nullptr);
  if (needed == 0) {
    return std::wstring();
  }
  std::wstring buffer(static_cast<size_t>(needed), L'\0');
  const DWORD written =
      ::GetFullPathNameW(raw.c_str(), needed, buffer.data(), nullptr);
  if (written == 0 || written >= needed) {
    return std::wstring();
  }
  buffer.resize(static_cast<size_t>(written));
  return buffer;
}

bool WriteAllSync(HANDLE pipe, const void* data, DWORD size) {
  const uint8_t* ptr = static_cast<const uint8_t*>(data);
  DWORD offset = 0;
  while (offset < size) {
    DWORD written = 0;
    if (::WriteFile(pipe, ptr + offset, size - offset, &written, nullptr) ==
            FALSE ||
        written == 0) {
      return false;
    }
    offset += written;
  }
  return true;
}

bool ReadExactOverlapped(HANDLE pipe,
                         HANDLE stop_event,
                         HANDLE io_event,
                         void* dst,
                         DWORD size,
                         ULONGLONG deadline_tick,
                         size_t* total_bytes_read) {
  if (total_bytes_read == nullptr ||
      static_cast<size_t>(size) > kMaxTotalMessageBytes - *total_bytes_read) {
    return false;
  }

  uint8_t* ptr = static_cast<uint8_t*>(dst);
  DWORD offset = 0;
  while (offset < size) {
    const ULONGLONG now = ::GetTickCount64();
    if (now >= deadline_tick) {
      return false;
    }
    const DWORD wait_ms = static_cast<DWORD>(deadline_tick - now);

    ::ResetEvent(io_event);
    OVERLAPPED ov{};
    ov.hEvent = io_event;

    DWORD bytes_read = 0;
    const BOOL immediate =
        ::ReadFile(pipe, ptr + offset, size - offset, &bytes_read, &ov);
    if (immediate == FALSE) {
      const DWORD err = ::GetLastError();
      if (err != ERROR_IO_PENDING) {
        return false;
      }
      HANDLE handles[2] = {stop_event, io_event};
      const DWORD wait = ::WaitForMultipleObjects(2, handles, FALSE, wait_ms);
      if (wait != WAIT_OBJECT_0 + 1) {
        ::CancelIoEx(pipe, &ov);
        DWORD ignored = 0;
        ::GetOverlappedResult(pipe, &ov, &ignored, TRUE);
        return false;
      }
      if (::GetOverlappedResult(pipe, &ov, &bytes_read, FALSE) == FALSE) {
        return false;
      }
    }
    if (bytes_read == 0) {
      return false;
    }
    offset += bytes_read;
    *total_bytes_read += static_cast<size_t>(bytes_read);
  }
  return true;
}

HANDLE CreateOwnerOnlyPipe(const std::wstring& pipe_name,
                           const std::wstring& sid_string) {
  const std::wstring sddl = L"D:(A;;GA;;;" + sid_string + L")";
  PSECURITY_DESCRIPTOR sd = nullptr;
  if (::ConvertStringSecurityDescriptorToSecurityDescriptorW(
          sddl.c_str(), SDDL_REVISION_1, &sd, nullptr) == FALSE ||
      sd == nullptr) {
    return INVALID_HANDLE_VALUE;
  }

  SECURITY_ATTRIBUTES sa{};
  sa.nLength = sizeof(sa);
  sa.lpSecurityDescriptor = sd;
  sa.bInheritHandle = FALSE;

  HANDLE pipe = ::CreateNamedPipeW(
      pipe_name.c_str(),
      PIPE_ACCESS_INBOUND | FILE_FLAG_FIRST_PIPE_INSTANCE |
          FILE_FLAG_OVERLAPPED,
      PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT |
          PIPE_REJECT_REMOTE_CLIENTS,
      1, 0, 65536, 0, &sa);

  ::LocalFree(sd);
  return pipe;
}

}  // namespace

struct WindowsIpcShare::InspectSharedState {
  std::atomic<bool> alive{true};
  std::mutex mutex;
  HWND hwnd = nullptr;
  std::vector<CompletedInspection> completed;

  void PostCompleted(uint64_t request_id, flutter::EncodableList files) {
    HWND target_hwnd = nullptr;
    {
      std::lock_guard<std::mutex> lock(mutex);
      if (!alive.load(std::memory_order_acquire) || hwnd == nullptr) {
        return;
      }
      CompletedInspection item;
      item.request_id = request_id;
      item.files = std::move(files);
      completed.push_back(std::move(item));
      target_hwnd = hwnd;
    }
    ::PostMessageW(target_hwnd, WindowsIpcShare::kMsgInspectResultReady, 0, 0);
  }
};

std::wstring WindowsIpcShare::GetPipeName() {
  std::wstring sid_str;
  if (!GetCurrentUserSid(nullptr, &sid_str) || sid_str.empty()) {
    return std::wstring();
  }
  return std::wstring(kPipeNamePrefix) + sid_str;
}

std::vector<std::wstring> WindowsIpcShare::ExtractSaveFilesFromCommandLine() {
  std::vector<std::wstring> result;
  int argc = 0;
  wchar_t** argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  if (argv == nullptr) {
    return result;
  }

  bool collecting = false;
  bool end_of_options = false;
  for (int i = 1; i < argc && result.size() < kMaxPendingPaths; ++i) {
    const std::wstring arg(argv[i]);
    if (!collecting) {
      if (arg == L"--save-files") {
        collecting = true;
      }
      continue;
    }
    if (!end_of_options && arg == L"--") {
      end_of_options = true;
      continue;
    }
    if (!end_of_options && arg.size() >= 2 && arg[0] == L'-' &&
        arg[1] == L'-') {
      break;
    }
    const std::wstring normalized = NormalizeFullPath(arg);
    if (IsSafeLocalFilePath(normalized)) {
      result.push_back(normalized);
    }
  }

  ::LocalFree(argv);
  return result;
}

bool WindowsIpcShare::TryForwardSaveFilesToExistingInstance(
    const std::vector<std::wstring>& file_paths) {
  if (file_paths.empty()) {
    return false;
  }

  std::vector<uint8_t> current_sid;
  std::wstring sid_str;
  if (!GetCurrentUserSid(&current_sid, &sid_str) || current_sid.empty() ||
      sid_str.empty()) {
    return false;
  }

  const std::wstring pipe_name = std::wstring(kPipeNamePrefix) + sid_str;
  const DWORD flags = SECURITY_SQOS_PRESENT | SECURITY_IDENTIFICATION;

  HANDLE pipe = ::CreateFileW(pipe_name.c_str(), GENERIC_WRITE | READ_CONTROL,
                              0, nullptr, OPEN_EXISTING, flags, nullptr);
  if (pipe == INVALID_HANDLE_VALUE && ::GetLastError() == ERROR_PIPE_BUSY) {
    if (::WaitNamedPipeW(pipe_name.c_str(), 1500) != FALSE) {
      pipe = ::CreateFileW(pipe_name.c_str(), GENERIC_WRITE | READ_CONTROL, 0,
                           nullptr, OPEN_EXISTING, flags, nullptr);
    }
  }
  if (pipe == INVALID_HANDLE_VALUE) {
    return false;
  }

  // Verify the listening pipe server is owned by the current user SID before
  // transmitting any file paths.
  PSID owner_sid = nullptr;
  PSECURITY_DESCRIPTOR sec_desc = nullptr;
  const DWORD sec_err = ::GetSecurityInfo(
      pipe, SE_KERNEL_OBJECT, OWNER_SECURITY_INFORMATION, &owner_sid, nullptr,
      nullptr, nullptr, &sec_desc);
  const bool owner_ok =
      (sec_err == ERROR_SUCCESS && owner_sid != nullptr &&
       ::EqualSid(owner_sid, reinterpret_cast<PSID>(current_sid.data())) !=
           FALSE);
  if (sec_desc != nullptr) {
    ::LocalFree(sec_desc);
  }
  if (!owner_ok) {
    ::CloseHandle(pipe);
    return false;
  }

  // Filter and bound total serialized message size before writing.
  std::vector<std::string> encoded_paths;
  encoded_paths.reserve(
      std::min<size_t>(file_paths.size(), static_cast<size_t>(kMaxPendingPaths)));
  size_t serialized_bytes = sizeof(uint32_t);
  for (const auto& wpath : file_paths) {
    if (encoded_paths.size() >= kMaxPendingPaths) {
      break;
    }
    if (!IsSafeLocalFilePath(wpath)) {
      continue;
    }
    std::string utf8 = Utf8FromUtf16(wpath.c_str());
    if (utf8.empty() || utf8.size() > kMaxPipePathBytes ||
        utf8.find('\0') != std::string::npos) {
      continue;
    }
    const size_t entry_bytes = sizeof(uint32_t) + utf8.size();
    if (serialized_bytes + entry_bytes > kMaxTotalMessageBytes) {
      break;
    }
    serialized_bytes += entry_bytes;
    encoded_paths.push_back(std::move(utf8));
  }

  if (encoded_paths.empty()) {
    ::CloseHandle(pipe);
    return false;
  }

  const uint32_t count = static_cast<uint32_t>(encoded_paths.size());
  bool ok = WriteAllSync(pipe, &count, sizeof(count));
  for (uint32_t i = 0; ok && i < count; ++i) {
    const uint32_t len = static_cast<uint32_t>(encoded_paths[i].size());
    ok = WriteAllSync(pipe, &len, sizeof(len)) &&
         WriteAllSync(pipe, encoded_paths[i].data(), len);
  }

  if (ok) {
    ::FlushFileBuffers(pipe);
  }
  ::CloseHandle(pipe);
  return ok;
}

WindowsIpcShare::WindowsIpcShare(flutter::BinaryMessenger* messenger,
                                 HWND owner_hwnd,
                                 std::vector<std::wstring> initial_files)
    : owner_hwnd_(owner_hwnd),
      inspect_state_(std::make_shared<InspectSharedState>()) {
  inspect_state_->hwnd = owner_hwnd_;
  pending_startup_paths_.reserve(
      std::min<size_t>(initial_files.size(), static_cast<size_t>(kMaxPendingPaths)));
  for (auto& path : initial_files) {
    if (pending_startup_paths_.size() >= kMaxPendingPaths) {
      break;
    }
    if (IsSafeLocalFilePath(path)) {
      pending_startup_paths_.push_back(std::move(path));
    }
  }

  if (messenger != nullptr) {
    channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        messenger, "com.aokazenozomi.tamalock/share_target",
        &flutter::StandardMethodCodec::GetInstance());
    channel_->SetMethodCallHandler(
        [this](const flutter::MethodCall<flutter::EncodableValue>& call,
               std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                   result) { HandleMethodCall(call, std::move(result)); });
  }
}

WindowsIpcShare::~WindowsIpcShare() {
  Stop();
}

void WindowsIpcShare::Start() {
  if (listener_thread_.joinable()) {
    return;
  }
  stop_event_ = ::CreateEventW(nullptr, TRUE, FALSE, nullptr);
  if (stop_event_ == nullptr) {
    return;
  }
  listener_thread_ = std::thread(&WindowsIpcShare::PipeServerLoop, this);
}

void WindowsIpcShare::Stop() {
  if (inspect_state_) {
    std::lock_guard<std::mutex> lock(inspect_state_->mutex);
    inspect_state_->alive.store(false, std::memory_order_release);
    inspect_state_->hwnd = nullptr;
    inspect_state_->completed.clear();
  }
  pending_results_.clear();
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
  }
  if (stop_event_ != nullptr) {
    ::SetEvent(stop_event_);
  }
  if (listener_thread_.joinable()) {
    listener_thread_.join();
  }
  if (stop_event_ != nullptr) {
    ::CloseHandle(stop_event_);
    stop_event_ = nullptr;
  }
  owner_hwnd_ = nullptr;
}

void WindowsIpcShare::PipeServerLoop() {
  std::wstring sid_str;
  if (!GetCurrentUserSid(nullptr, &sid_str) || sid_str.empty()) {
    return;
  }
  const std::wstring pipe_name = std::wstring(kPipeNamePrefix) + sid_str;

  HANDLE io_event = ::CreateEventW(nullptr, TRUE, FALSE, nullptr);
  if (io_event == nullptr) {
    return;
  }

  // Acquire one persistent owner-only single-instance pipe handle and reuse it
  // across connections via ConnectNamedPipe -> DisconnectNamedPipe.
  HANDLE pipe = INVALID_HANDLE_VALUE;
  while (::WaitForSingleObject(stop_event_, 0) != WAIT_OBJECT_0) {
    pipe = CreateOwnerOnlyPipe(pipe_name, sid_str);
    if (pipe != INVALID_HANDLE_VALUE) {
      break;
    }
    if (::WaitForSingleObject(stop_event_, 1000) == WAIT_OBJECT_0) {
      break;
    }
  }

  if (pipe == INVALID_HANDLE_VALUE) {
    ::CloseHandle(io_event);
    return;
  }

  for (;;) {
    if (::WaitForSingleObject(stop_event_, 0) == WAIT_OBJECT_0) {
      break;
    }

    ::ResetEvent(io_event);
    OVERLAPPED ov{};
    ov.hEvent = io_event;

    bool connected = false;
    bool fatal_error = false;
    if (::ConnectNamedPipe(pipe, &ov) != FALSE) {
      connected = true;
    } else {
      const DWORD err = ::GetLastError();
      if (err == ERROR_PIPE_CONNECTED) {
        connected = true;
      } else if (err == ERROR_IO_PENDING) {
        HANDLE handles[2] = {stop_event_, io_event};
        const DWORD wait = ::WaitForMultipleObjects(2, handles, FALSE, INFINITE);
        if (wait == WAIT_OBJECT_0 + 1) {
          DWORD ignored = 0;
          connected =
              (::GetOverlappedResult(pipe, &ov, &ignored, FALSE) != FALSE);
        } else {
          ::CancelIoEx(pipe, &ov);
          DWORD ignored = 0;
          ::GetOverlappedResult(pipe, &ov, &ignored, TRUE);
          break;
        }
      } else {
        fatal_error = true;
      }
    }

    if (fatal_error) {
      break;
    }

    if (connected) {
      const ULONGLONG deadline_tick =
          ::GetTickCount64() + kConnectionDeadlineMs;
      size_t total_bytes_read = 0;

      uint32_t count = 0;
      if (ReadExactOverlapped(pipe, stop_event_, io_event, &count,
                              sizeof(count), deadline_tick,
                              &total_bytes_read) &&
          count > 0 && count <= kMaxPendingPaths) {
        std::vector<std::wstring> received;
        received.reserve(static_cast<size_t>(count));
        for (uint32_t i = 0; i < count; ++i) {
          uint32_t len = 0;
          if (!ReadExactOverlapped(pipe, stop_event_, io_event, &len,
                                   sizeof(len), deadline_tick,
                                   &total_bytes_read) ||
              len > kMaxPipePathBytes) {
            break;
          }
          if (len == 0) {
            continue;
          }
          std::string utf8(static_cast<size_t>(len), '\0');
          if (!ReadExactOverlapped(pipe, stop_event_, io_event, utf8.data(),
                                   len, deadline_tick, &total_bytes_read)) {
            break;
          }
          if (utf8.find('\0') != std::string::npos) {
            continue;
          }
          const std::wstring wpath = Utf16FromUtf8(utf8);
          if (IsSafeLocalFilePath(wpath)) {
            received.push_back(wpath);
          }
        }

        if (!received.empty()) {
          bool added_any = false;
          {
            std::lock_guard<std::mutex> lock(queue_mutex_);
            if (incoming_pipe_paths_.size() < kMaxPendingPaths) {
              const size_t capacity_left =
                  kMaxPendingPaths - incoming_pipe_paths_.size();
              const size_t to_copy =
                  std::min<size_t>(received.size(), capacity_left);
              incoming_pipe_paths_.insert(
                  incoming_pipe_paths_.end(), received.begin(),
                  received.begin() + static_cast<std::ptrdiff_t>(to_copy));
              added_any = (to_copy > 0);
            }
          }
          if (added_any && owner_hwnd_ != nullptr) {
            ::PostMessageW(owner_hwnd_, kMsgSharedFilesReady, 0, 0);
          }
        }
      }
      ::DisconnectNamedPipe(pipe);
    }
  }

  ::CloseHandle(pipe);
  ::CloseHandle(io_event);
}

void WindowsIpcShare::DispatchInspectAsync(std::vector<std::wstring> paths,
                                           uint64_t request_id) {
  if (!inspect_state_ || owner_hwnd_ == nullptr) {
    if (request_id != 0) {
      const auto it = pending_results_.find(request_id);
      if (it != pending_results_.end()) {
        auto pending = std::move(it->second);
        pending_results_.erase(it);
        if (pending) {
          pending->Success(flutter::EncodableValue(flutter::EncodableList()));
        }
      }
    }
    return;
  }

  std::shared_ptr<InspectSharedState> state = inspect_state_;
  std::thread([work_state = std::move(state), request_id,
               work_paths = std::move(paths)]() mutable {
    ScopedComMtaInit com;
    flutter::EncodableList list =
        WindowsIpcShare::InspectPathsToEncodableList(work_paths,
                                                     &work_state->alive);
    if (!work_state->alive.load(std::memory_order_acquire)) {
      return;
    }
    work_state->PostCompleted(request_id, std::move(list));
  }).detach();
}

void WindowsIpcShare::CompletePendingInspections() {
  if (!inspect_state_) {
    return;
  }
  std::vector<CompletedInspection> batch;
  {
    std::lock_guard<std::mutex> lock(inspect_state_->mutex);
    if (!inspect_state_->alive.load(std::memory_order_acquire)) {
      return;
    }
    batch.swap(inspect_state_->completed);
  }

  for (auto& item : batch) {
    if (item.request_id != 0) {
      const auto it = pending_results_.find(item.request_id);
      if (it == pending_results_.end()) {
        continue;
      }
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> pending =
          std::move(it->second);
      pending_results_.erase(it);
      if (pending) {
        pending->Success(flutter::EncodableValue(std::move(item.files)));
      }
    } else if (!item.files.empty() && channel_) {
      flutter::EncodableMap args;
      args[flutter::EncodableValue("files")] =
          flutter::EncodableValue(std::move(item.files));
      channel_->InvokeMethod("sharedFiles",
                             std::make_unique<flutter::EncodableValue>(args));
    }
  }
}

void WindowsIpcShare::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (call.method_name() == "takePendingSharedFiles") {
    std::vector<std::wstring> pending;
    {
      std::lock_guard<std::mutex> lock(queue_mutex_);
      dart_ready_ = true;
      pending.swap(pending_startup_paths_);
      if (!incoming_pipe_paths_.empty()) {
        const size_t remaining_cap =
            pending.size() < kMaxPendingPaths
                ? (kMaxPendingPaths - pending.size())
                : 0U;
        const size_t to_take =
            std::min<size_t>(incoming_pipe_paths_.size(), remaining_cap);
        pending.insert(
            pending.end(), incoming_pipe_paths_.begin(),
            incoming_pipe_paths_.begin() + static_cast<std::ptrdiff_t>(to_take));
        incoming_pipe_paths_.clear();
      }
    }
    if (pending.empty()) {
      result->Success(flutter::EncodableValue(flutter::EncodableList()));
      return;
    }
    const uint64_t request_id = next_request_id_++;
    pending_results_[request_id] = std::move(result);
    DispatchInspectAsync(std::move(pending), request_id);
    return;
  }
  result->NotImplemented();
}

bool WindowsIpcShare::HandleWindowMessage(UINT message,
                                          WPARAM wparam,
                                          LPARAM lparam) {
  (void)wparam;
  (void)lparam;
  if (message == kMsgInspectResultReady) {
    CompletePendingInspections();
    return true;
  }
  if (message != kMsgSharedFilesReady) {
    return false;
  }

  // Restore and focus the existing Tamalock window when invoked from Explorer.
  if (owner_hwnd_ != nullptr) {
    if (::IsIconic(owner_hwnd_) != FALSE) {
      ::ShowWindow(owner_hwnd_, SW_RESTORE);
    }
    ::SetForegroundWindow(owner_hwnd_);
  }

  std::vector<std::wstring> batch;
  bool should_emit = false;
  {
    std::lock_guard<std::mutex> lock(queue_mutex_);
    if (dart_ready_) {
      batch.swap(incoming_pipe_paths_);
      should_emit = !batch.empty();
    } else {
      const size_t remaining_cap =
          pending_startup_paths_.size() < kMaxPendingPaths
              ? (kMaxPendingPaths - pending_startup_paths_.size())
              : 0U;
      const size_t to_take =
          std::min<size_t>(incoming_pipe_paths_.size(), remaining_cap);
      pending_startup_paths_.insert(
          pending_startup_paths_.end(), incoming_pipe_paths_.begin(),
          incoming_pipe_paths_.begin() + static_cast<std::ptrdiff_t>(to_take));
      incoming_pipe_paths_.clear();
    }
  }

  if (should_emit && channel_) {
    DispatchInspectAsync(std::move(batch), /*request_id=*/0);
  }
  return true;
}

flutter::EncodableList WindowsIpcShare::InspectPathsToEncodableList(
    const std::vector<std::wstring>& paths,
    const std::atomic<bool>* alive) {
  flutter::EncodableList list;
  list.reserve(paths.size());
  for (const auto& path : paths) {
    if (alive != nullptr && !alive->load(std::memory_order_acquire)) {
      break;
    }
    if (!IsSafeLocalFilePath(path)) {
      continue;
    }
    const DWORD attrs = ::GetFileAttributesW(path.c_str());
    if (attrs == INVALID_FILE_ATTRIBUTES ||
        (attrs & FILE_ATTRIBUTE_DIRECTORY) != 0 ||
        (attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
      continue;
    }
    const StagedFileMetadata meta = WindowsMediaMetadata::InspectFile(path);
    list.push_back(
        flutter::EncodableValue(WindowsMediaMetadata::ToEncodableMap(meta)));
  }
  return list;
}

}  // namespace tamalock
