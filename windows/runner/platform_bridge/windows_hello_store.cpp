#include "windows_hello_store.h"

#pragma warning(push)
#pragma warning(disable : 4201 4265 4458 4996)
#include <asyncinfo.h>
#include <bcrypt.h>
#include <wincrypt.h>
#include <dpapi.h>
#include <objbase.h>
#include <objidl.h>
#include <roapi.h>
#include <shlobj.h>
#include <userconsentverifierinterop.h>
#include <windows.foundation.h>
#include <windows.security.credentials.ui.h>
#include <winstring.h>
#pragma warning(pop)

#include <algorithm>
#include <atomic>
#include <cstdio>
#include <cwchar>
#include <cwctype>
#include <memory>
#include <utility>

#include "../utils.h"

namespace tamalock {
namespace {

constexpr size_t kBiometricSeedLength = 96;
constexpr size_t kMaxReadableFileBytes = 32U * 1024U * 1024U;

template <typename T>
class ComPtr {
 public:
  ComPtr() = default;
  ~ComPtr() { Reset(); }

  ComPtr(const ComPtr&) = delete;
  ComPtr& operator=(const ComPtr&) = delete;

  void Reset() {
    if (ptr_ != nullptr) {
      ptr_->Release();
      ptr_ = nullptr;
    }
  }

  T* Get() const { return ptr_; }
  T** Put() {
    Reset();
    return &ptr_;
  }
  T* operator->() const { return ptr_; }
  explicit operator bool() const { return ptr_ != nullptr; }

 private:
  T* ptr_ = nullptr;
};

// Shared RAII owner for a Win32 event HANDLE so late WinRT callbacks never
// signal a closed or recycled handle after timeout or cancellation.
class ScopedEventHandle {
 public:
  explicit ScopedEventHandle(HANDLE handle) : handle_(handle) {}
  ~ScopedEventHandle() {
    if (handle_ != nullptr) {
      ::CloseHandle(handle_);
      handle_ = nullptr;
    }
  }

  ScopedEventHandle(const ScopedEventHandle&) = delete;
  ScopedEventHandle& operator=(const ScopedEventHandle&) = delete;

  HANDLE get() const { return handle_; }

 private:
  HANDLE handle_ = nullptr;
};

// Lightweight RAII guard for Windows Runtime initialization on an STA thread.
class ScopedRoInit {
 public:
  ScopedRoInit() {
    const HRESULT hr = ::RoInitialize(RO_INIT_SINGLETHREADED);
    should_uninit_ = (hr == S_OK || hr == S_FALSE);
    available_ = should_uninit_ || (hr == RPC_E_CHANGED_MODE);
  }
  ~ScopedRoInit() {
    if (should_uninit_) {
      ::RoUninitialize();
    }
  }

  ScopedRoInit(const ScopedRoInit&) = delete;
  ScopedRoInit& operator=(const ScopedRoInit&) = delete;

  bool available() const { return available_; }

 private:
  bool should_uninit_ = false;
  bool available_ = false;
};

// Agile, STA/MTA-safe WinRT IAsyncOperation<T> completion handler.
template <typename TResult>
class AsyncOpCompletedHandler final
    : public ABI::Windows::Foundation::IAsyncOperationCompletedHandler<
          TResult>,
      public IAgileObject {
 public:
  explicit AsyncOpCompletedHandler(std::shared_ptr<ScopedEventHandle> done_event)
      : done_event_(std::move(done_event)) {}

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** ppv_object) override {
    if (ppv_object == nullptr) {
      return E_POINTER;
    }
    if (riid == IID_IUnknown ||
        riid == __uuidof(ABI::Windows::Foundation::
                             IAsyncOperationCompletedHandler<TResult>)) {
      *ppv_object = static_cast<
          ABI::Windows::Foundation::IAsyncOperationCompletedHandler<TResult>*>(
          this);
      AddRef();
      return S_OK;
    }
    if (riid == __uuidof(IAgileObject)) {
      *ppv_object = static_cast<IAgileObject*>(this);
      AddRef();
      return S_OK;
    }
    *ppv_object = nullptr;
    return E_NOINTERFACE;
  }

  ULONG STDMETHODCALLTYPE AddRef() override {
    return static_cast<ULONG>(ref_count_.fetch_add(1) + 1);
  }

  ULONG STDMETHODCALLTYPE Release() override {
    const LONG remaining = ref_count_.fetch_sub(1) - 1;
    if (remaining == 0) {
      delete this;
      return 0;
    }
    return static_cast<ULONG>(remaining);
  }

  HRESULT STDMETHODCALLTYPE Invoke(
      ABI::Windows::Foundation::IAsyncOperation<TResult>* async_info,
      ABI::Windows::Foundation::AsyncStatus async_status) override {
    (void)async_info;
    status_.store(async_status, std::memory_order_release);
    if (done_event_ && done_event_->get() != nullptr) {
      ::SetEvent(done_event_->get());
    }
    return S_OK;
  }

  ABI::Windows::Foundation::AsyncStatus status() const {
    return status_.load(std::memory_order_acquire);
  }

 private:
  std::atomic<LONG> ref_count_{1};
  std::shared_ptr<ScopedEventHandle> done_event_;
  std::atomic<ABI::Windows::Foundation::AsyncStatus> status_{
      ABI::Windows::Foundation::AsyncStatus::Started};
};

void CancelAsyncOperation(IUnknown* async_op) {
  if (async_op == nullptr) {
    return;
  }
  ComPtr<ABI::Windows::Foundation::IAsyncInfo> async_info;
  if (SUCCEEDED(async_op->QueryInterface(IID_PPV_ARGS(async_info.Put()))) &&
      async_info) {
    async_info->Cancel();
  }
}

// Waits for |event_handle| while pumping STA Win32 messages so modal WinRT
// prompts (Windows Hello) never deadlock. Aborts cleanly if |watched_hwnd| is
// destroyed or WM_QUIT arrives, always checking whether the event already
// completed before declaring timeout/abort.
bool WaitWithStaMessagePump(HANDLE event_handle,
                            DWORD timeout_ms,
                            HWND watched_hwnd) {
  const ULONGLONG start_tick = ::GetTickCount64();
  for (;;) {
    if (::WaitForSingleObject(event_handle, 0) == WAIT_OBJECT_0) {
      return true;
    }
    if (watched_hwnd != nullptr && ::IsWindow(watched_hwnd) == FALSE) {
      return ::WaitForSingleObject(event_handle, 0) == WAIT_OBJECT_0;
    }

    DWORD wait_ms = INFINITE;
    if (timeout_ms != INFINITE) {
      const ULONGLONG elapsed = ::GetTickCount64() - start_tick;
      if (elapsed >= static_cast<ULONGLONG>(timeout_ms)) {
        return ::WaitForSingleObject(event_handle, 0) == WAIT_OBJECT_0;
      }
      wait_ms = static_cast<DWORD>(static_cast<ULONGLONG>(timeout_ms) - elapsed);
    }

    const DWORD wait_result = ::MsgWaitForMultipleObjects(
        1, &event_handle, FALSE, wait_ms, QS_ALLINPUT);
    if (wait_result == WAIT_OBJECT_0) {
      return true;
    }
    if (wait_result == WAIT_OBJECT_0 + 1) {
      MSG msg{};
      while (::PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE) != FALSE) {
        if (msg.message == WM_QUIT) {
          ::PostQuitMessage(static_cast<int>(msg.wParam));
          return ::WaitForSingleObject(event_handle, 0) == WAIT_OBJECT_0;
        }
        ::TranslateMessage(&msg);
        ::DispatchMessageW(&msg);
        if (::WaitForSingleObject(event_handle, 0) == WAIT_OBJECT_0) {
          return true;
        }
        if (watched_hwnd != nullptr && ::IsWindow(watched_hwnd) == FALSE) {
          return ::WaitForSingleObject(event_handle, 0) == WAIT_OBJECT_0;
        }
      }
      continue;
    }
    return ::WaitForSingleObject(event_handle, 0) == WAIT_OBJECT_0;
  }
}

uint64_t Fnv1a64(const std::string& input) {
  uint64_t hash = 14695981039346656037ULL;
  for (unsigned char byte : input) {
    hash ^= static_cast<uint64_t>(byte);
    hash *= 1099511628211ULL;
  }
  return hash;
}

uint64_t GenerateRandomNonce64() {
  uint64_t nonce = 0;
  if (::BCryptGenRandom(nullptr, reinterpret_cast<PUCHAR>(&nonce),
                        static_cast<ULONG>(sizeof(nonce)),
                        BCRYPT_USE_SYSTEM_PREFERRED_RNG) == 0 &&
      nonce != 0) {
    return nonce;
  }
  const uint64_t ticks = static_cast<uint64_t>(::GetTickCount64());
  const uint64_t pid = static_cast<uint64_t>(::GetCurrentProcessId());
  const uint64_t tid = static_cast<uint64_t>(::GetCurrentThreadId());
  return (ticks << 16) ^ (pid << 8) ^ tid ^ 0x9E3779B97F4A7C15ULL;
}

std::wstring SanitizeAccountFileName(const std::string& account) {
  std::wstring safe;
  safe.reserve(std::min<size_t>(account.size(), 48) + 24);
  for (unsigned char ch : account) {
    if (safe.size() >= 48) {
      break;
    }
    if ((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') ||
        (ch >= '0' && ch <= '9') || ch == '-' || ch == '_') {
      safe.push_back(static_cast<wchar_t>(ch));
    } else {
      safe.push_back(L'_');
    }
  }
  if (safe.empty()) {
    safe = L"account";
  }
  wchar_t suffix[32] = {};
  ::swprintf_s(suffix, L"_%016llx.dpapi",
               static_cast<unsigned long long>(Fnv1a64(account)));
  safe.append(suffix);
  return safe;
}

std::wstring ParentDirectory(const std::wstring& path) {
  const size_t sep = path.find_last_of(L"\\/");
  if (sep == std::wstring::npos) {
    return std::wstring();
  }
  return path.substr(0, sep);
}

bool EnsureDirectoryExists(const std::wstring& dir_path) {
  if (dir_path.empty()) {
    return false;
  }
  const int res = ::SHCreateDirectoryExW(nullptr, dir_path.c_str(), nullptr);
  return res == ERROR_SUCCESS || res == ERROR_ALREADY_EXISTS ||
         res == ERROR_FILE_EXISTS;
}

}  // namespace

WindowsHelloStore::WindowsHelloStore(std::wstring keys_dir)
    : keys_dir_(std::move(keys_dir)) {}

std::wstring WindowsHelloStore::BuildKeyFilePath(
    const std::string& account) const {
  if (keys_dir_.empty()) {
    return std::wstring();
  }
  std::wstring path = keys_dir_;
  if (path.back() != L'\\' && path.back() != L'/') {
    path.push_back(L'\\');
  }
  path.append(SanitizeAccountFileName(account));
  return path;
}

bool WindowsHelloStore::IsWindowsHelloAvailable(HWND watched_hwnd) const {
  ScopedRoInit ro;
  if (!ro.available()) {
    return false;
  }

  using ABI::Windows::Foundation::AsyncStatus;
  using ABI::Windows::Foundation::IAsyncOperation;
  using ABI::Windows::Security::Credentials::UI::IUserConsentVerifierStatics;
  using ABI::Windows::Security::Credentials::UI::
      UserConsentVerifierAvailability;
  using ABI::Windows::Security::Credentials::UI::
      UserConsentVerifierAvailability_Available;

  HSTRING_HEADER class_header{};
  HSTRING class_name = nullptr;
  constexpr wchar_t kClassName[] =
      L"Windows.Security.Credentials.UI.UserConsentVerifier";
  if (FAILED(::WindowsCreateStringReference(
          kClassName, static_cast<UINT32>(wcslen(kClassName)), &class_header,
          &class_name))) {
    return false;
  }

  ComPtr<IUserConsentVerifierStatics> statics;
  if (FAILED(::RoGetActivationFactory(
          class_name, __uuidof(IUserConsentVerifierStatics),
          reinterpret_cast<void**>(statics.Put())))) {
    return false;
  }

  ComPtr<IAsyncOperation<UserConsentVerifierAvailability>> async_op;
  if (FAILED(statics->CheckAvailabilityAsync(async_op.Put())) || !async_op) {
    return false;
  }

  HANDLE raw_event = ::CreateEventW(nullptr, TRUE, FALSE, nullptr);
  if (raw_event == nullptr) {
    CancelAsyncOperation(async_op.Get());
    return false;
  }
  auto done_event = std::make_shared<ScopedEventHandle>(raw_event);

  auto* handler =
      new AsyncOpCompletedHandler<UserConsentVerifierAvailability>(done_event);
  const HRESULT put_hr = async_op->put_Completed(handler);
  bool available = false;
  if (SUCCEEDED(put_hr) &&
      WaitWithStaMessagePump(done_event->get(), 3000, watched_hwnd)) {
    if (handler->status() == AsyncStatus::Completed) {
      UserConsentVerifierAvailability result =
          ABI::Windows::Security::Credentials::UI::
              UserConsentVerifierAvailability_DeviceNotPresent;
      if (SUCCEEDED(async_op->GetResults(&result)) &&
          result == UserConsentVerifierAvailability_Available) {
        available = true;
      }
    }
  } else {
    CancelAsyncOperation(async_op.Get());
  }

  handler->Release();
  return available;
}

WindowsHelloStore::PresenceStatus WindowsHelloStore::VerifyWithWinRtHello(
    HWND owner_hwnd,
    const std::wstring& reason) const {
  if (owner_hwnd != nullptr && ::IsWindow(owner_hwnd) == FALSE) {
    return PresenceStatus::kRejectedOrCanceled;
  }

  ScopedRoInit ro;
  if (!ro.available()) {
    return PresenceStatus::kUnavailable;
  }

  using ABI::Windows::Foundation::AsyncStatus;
  using ABI::Windows::Foundation::IAsyncOperation;
  using ABI::Windows::Security::Credentials::UI::
      UserConsentVerificationResult;
  using ABI::Windows::Security::Credentials::UI::
      UserConsentVerificationResult_Canceled;
  using ABI::Windows::Security::Credentials::UI::
      UserConsentVerificationResult_DeviceBusy;
  using ABI::Windows::Security::Credentials::UI::
      UserConsentVerificationResult_DeviceNotPresent;
  using ABI::Windows::Security::Credentials::UI::
      UserConsentVerificationResult_DisabledByPolicy;
  using ABI::Windows::Security::Credentials::UI::
      UserConsentVerificationResult_NotConfiguredForUser;
  using ABI::Windows::Security::Credentials::UI::
      UserConsentVerificationResult_RetriesExhausted;
  using ABI::Windows::Security::Credentials::UI::
      UserConsentVerificationResult_Verified;

  HSTRING_HEADER class_header{};
  HSTRING class_name = nullptr;
  constexpr wchar_t kClassName[] =
      L"Windows.Security.Credentials.UI.UserConsentVerifier";
  if (FAILED(::WindowsCreateStringReference(
          kClassName, static_cast<UINT32>(wcslen(kClassName)), &class_header,
          &class_name))) {
    return PresenceStatus::kUnavailable;
  }

  ComPtr<IUserConsentVerifierInterop> interop;
  if (FAILED(::RoGetActivationFactory(
          class_name, __uuidof(IUserConsentVerifierInterop),
          reinterpret_cast<void**>(interop.Put())))) {
    return PresenceStatus::kUnavailable;
  }

  const std::wstring prompt =
      reason.empty() ? std::wstring(L"Unlock Tamalock") : reason;
  HSTRING_HEADER msg_header{};
  HSTRING msg_hstr = nullptr;
  if (FAILED(::WindowsCreateStringReference(
          prompt.c_str(), static_cast<UINT32>(prompt.size()), &msg_header,
          &msg_hstr))) {
    return PresenceStatus::kUnavailable;
  }

  ComPtr<IAsyncOperation<UserConsentVerificationResult>> async_op;
  if (FAILED(interop->RequestVerificationForWindowAsync(
          owner_hwnd, msg_hstr,
          __uuidof(IAsyncOperation<UserConsentVerificationResult>),
          reinterpret_cast<void**>(async_op.Put()))) ||
      !async_op) {
    return PresenceStatus::kUnavailable;
  }

  HANDLE raw_event = ::CreateEventW(nullptr, TRUE, FALSE, nullptr);
  if (raw_event == nullptr) {
    CancelAsyncOperation(async_op.Get());
    return PresenceStatus::kUnavailable;
  }
  auto done_event = std::make_shared<ScopedEventHandle>(raw_event);

  auto* handler =
      new AsyncOpCompletedHandler<UserConsentVerificationResult>(done_event);
  const HRESULT put_hr = async_op->put_Completed(handler);
  PresenceStatus outcome = PresenceStatus::kRejectedOrCanceled;
  if (SUCCEEDED(put_hr) &&
      WaitWithStaMessagePump(done_event->get(), INFINITE, owner_hwnd)) {
    if (handler->status() == AsyncStatus::Completed) {
      UserConsentVerificationResult result =
          UserConsentVerificationResult_Canceled;
      if (SUCCEEDED(async_op->GetResults(&result))) {
        switch (result) {
          case UserConsentVerificationResult_Verified:
            outcome = PresenceStatus::kVerified;
            break;
          case UserConsentVerificationResult_DeviceNotPresent:
          case UserConsentVerificationResult_NotConfiguredForUser:
          case UserConsentVerificationResult_DisabledByPolicy:
            outcome = PresenceStatus::kUnavailable;
            break;
          case UserConsentVerificationResult_Canceled:
          case UserConsentVerificationResult_RetriesExhausted:
          case UserConsentVerificationResult_DeviceBusy:
          default:
            outcome = PresenceStatus::kRejectedOrCanceled;
            break;
        }
      }
    }
  } else {
    CancelAsyncOperation(async_op.Get());
  }

  handler->Release();
  return outcome;
}

bool WindowsHelloStore::VerifyUserPresence(HWND owner_hwnd,
                                           const std::wstring& reason) const {
  // Always fail closed whenever WinRT Windows Hello UserConsentVerifier is
  // unavailable, canceled, or rejected.
  return VerifyWithWinRtHello(owner_hwnd, reason) == PresenceStatus::kVerified;
}

BiometricSeedResult WindowsHelloStore::CreateBiometricSeed(
    HWND owner_hwnd,
    const std::string& account) const {
  BiometricSeedResult res;
  if (account.empty() || keys_dir_.empty()) {
    res.error_code = "biometric_key_error";
    res.error_message = "Missing account identifier or key directory.";
    return res;
  }

  if (!VerifyUserPresence(
          owner_hwnd,
          L"Verify with Windows Hello to enable biometric unlock")) {
    res.error_code = "biometric_auth_failed";
    res.error_message =
        "Windows Hello verification was unavailable, canceled, or failed.";
    return res;
  }

  std::vector<uint8_t> seed(kBiometricSeedLength, 0);
  const NTSTATUS rng_status = ::BCryptGenRandom(
      nullptr, seed.data(), static_cast<ULONG>(seed.size()),
      BCRYPT_USE_SYSTEM_PREFERRED_RNG);
  if (rng_status != 0) {
    ::SecureZeroMemory(seed.data(), seed.size());
    res.error_code = "biometric_key_error";
    res.error_message = "BCryptGenRandom failed to generate biometric seed.";
    return res;
  }

  const std::string entropy = "com.aokazenozomi.tamalock.pqseed.v1:" + account;
  std::vector<uint8_t> sealed;
  if (!DpapiProtect(seed, entropy, &sealed)) {
    ::SecureZeroMemory(seed.data(), seed.size());
    res.error_code = "biometric_key_error";
    res.error_message = "DPAPI CryptProtectData failed for biometric seed.";
    return res;
  }

  const std::wstring file_path = BuildKeyFilePath(account);
  if (!WriteFileAtomic(file_path, sealed)) {
    ::SecureZeroMemory(seed.data(), seed.size());
    res.error_code = "biometric_key_error";
    res.error_message = "Failed to persist DPAPI-sealed biometric seed.";
    return res;
  }

  res.ok = true;
  res.seed = std::move(seed);
  return res;
}

BiometricSeedResult WindowsHelloStore::FetchBiometricSeed(
    HWND owner_hwnd,
    const std::string& account,
    const std::string& reason) const {
  BiometricSeedResult res;
  if (account.empty() || keys_dir_.empty()) {
    res.error_code = "biometric_key_missing";
    res.error_message = "Missing account identifier or key directory.";
    return res;
  }

  const std::wstring file_path = BuildKeyFilePath(account);
  std::vector<uint8_t> sealed;
  if (!ReadFileBytes(file_path, &sealed) || sealed.empty()) {
    res.error_code = "biometric_key_missing";
    res.error_message = "Biometric PQ seed not found on this device.";
    return res;
  }

  const std::wstring wreason =
      reason.empty() ? std::wstring(L"Unlock Tamalock") : Utf16FromUtf8(reason);
  if (!VerifyUserPresence(owner_hwnd, wreason)) {
    res.error_code = "biometric_auth_failed";
    res.error_message =
        "Windows Hello verification was unavailable, canceled, or failed.";
    return res;
  }

  const std::string entropy = "com.aokazenozomi.tamalock.pqseed.v1:" + account;
  std::vector<uint8_t> unsealed;
  if (!DpapiUnprotect(sealed, entropy, &unsealed) ||
      unsealed.size() != kBiometricSeedLength) {
    if (!unsealed.empty()) {
      ::SecureZeroMemory(unsealed.data(), unsealed.size());
    }
    res.error_code = "biometric_key_missing";
    res.error_message = "Failed to unseal DPAPI biometric seed.";
    return res;
  }

  res.ok = true;
  res.seed = std::move(unsealed);
  return res;
}

bool WindowsHelloStore::DeleteBiometricSeed(const std::string& account) const {
  if (account.empty() || keys_dir_.empty()) {
    return false;
  }
  return SecureDeleteFile(BuildKeyFilePath(account));
}

bool WindowsHelloStore::DpapiProtect(const std::vector<uint8_t>& plaintext,
                                     const std::string& entropy_tag,
                                     std::vector<uint8_t>* out_ciphertext) {
  if (out_ciphertext == nullptr) {
    return false;
  }
  out_ciphertext->clear();

  DATA_BLOB input_blob{};
  input_blob.cbData = static_cast<DWORD>(plaintext.size());
  input_blob.pbData =
      plaintext.empty() ? nullptr : const_cast<BYTE*>(plaintext.data());

  DATA_BLOB entropy_blob{};
  DATA_BLOB* entropy_ptr = nullptr;
  if (!entropy_tag.empty()) {
    entropy_blob.cbData = static_cast<DWORD>(entropy_tag.size());
    entropy_blob.pbData = reinterpret_cast<BYTE*>(
        const_cast<char*>(entropy_tag.data()));
    entropy_ptr = &entropy_blob;
  }

  DATA_BLOB output_blob{};
  const BOOL ok = ::CryptProtectData(&input_blob, L"Tamalock", entropy_ptr,
                                     nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN,
                                     &output_blob);
  if (ok == FALSE || output_blob.pbData == nullptr) {
    return false;
  }

  out_ciphertext->assign(output_blob.pbData,
                         output_blob.pbData + output_blob.cbData);
  ::SecureZeroMemory(output_blob.pbData, output_blob.cbData);
  ::LocalFree(output_blob.pbData);
  return true;
}

bool WindowsHelloStore::DpapiUnprotect(const std::vector<uint8_t>& ciphertext,
                                       const std::string& entropy_tag,
                                       std::vector<uint8_t>* out_plaintext) {
  if (out_plaintext == nullptr || ciphertext.empty()) {
    return false;
  }
  out_plaintext->clear();

  DATA_BLOB input_blob{};
  input_blob.cbData = static_cast<DWORD>(ciphertext.size());
  input_blob.pbData = const_cast<BYTE*>(ciphertext.data());

  DATA_BLOB entropy_blob{};
  DATA_BLOB* entropy_ptr = nullptr;
  if (!entropy_tag.empty()) {
    entropy_blob.cbData = static_cast<DWORD>(entropy_tag.size());
    entropy_blob.pbData = reinterpret_cast<BYTE*>(
        const_cast<char*>(entropy_tag.data()));
    entropy_ptr = &entropy_blob;
  }

  DATA_BLOB output_blob{};
  const BOOL ok = ::CryptUnprotectData(&input_blob, nullptr, entropy_ptr,
                                       nullptr, nullptr,
                                       CRYPTPROTECT_UI_FORBIDDEN, &output_blob);
  if (ok == FALSE || output_blob.pbData == nullptr) {
    return false;
  }

  out_plaintext->assign(output_blob.pbData,
                        output_blob.pbData + output_blob.cbData);
  ::SecureZeroMemory(output_blob.pbData, output_blob.cbData);
  ::LocalFree(output_blob.pbData);
  return true;
}

bool WindowsHelloStore::WriteFileAtomic(const std::wstring& target_path,
                                        const std::vector<uint8_t>& bytes) {
  if (target_path.empty()) {
    return false;
  }
  const DWORD target_attrs = ::GetFileAttributesW(target_path.c_str());
  if (target_attrs != INVALID_FILE_ATTRIBUTES &&
      (target_attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
    return false;
  }

  const std::wstring parent = ParentDirectory(target_path);
  if (!parent.empty() && !EnsureDirectoryExists(parent)) {
    return false;
  }

  std::wstring tmp_path;
  HANDLE file = INVALID_HANDLE_VALUE;
  for (int attempt = 0; attempt < 4; ++attempt) {
    wchar_t nonce_buf[32] = {};
    ::swprintf_s(nonce_buf, L".%016llx.tmp",
                 static_cast<unsigned long long>(GenerateRandomNonce64()));
    tmp_path = target_path + nonce_buf;
    file = ::CreateFileW(tmp_path.c_str(), GENERIC_WRITE, 0, nullptr,
                         CREATE_NEW,
                         FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OPEN_REPARSE_POINT,
                         nullptr);
    if (file != INVALID_HANDLE_VALUE) {
      break;
    }
    if (::GetLastError() != ERROR_FILE_EXISTS) {
      return false;
    }
  }
  if (file == INVALID_HANDLE_VALUE) {
    return false;
  }

  bool write_ok = true;
  size_t total_written = 0;
  while (total_written < bytes.size()) {
    const size_t remaining = bytes.size() - total_written;
    const DWORD chunk = static_cast<DWORD>(
        remaining > (1024U * 1024U) ? (1024U * 1024U) : remaining);
    DWORD written = 0;
    if (::WriteFile(file, bytes.data() + total_written, chunk, &written,
                    nullptr) == FALSE ||
        written == 0) {
      write_ok = false;
      break;
    }
    total_written += static_cast<size_t>(written);
  }

  if (write_ok) {
    ::FlushFileBuffers(file);
  }
  ::CloseHandle(file);

  if (!write_ok) {
    ::DeleteFileW(tmp_path.c_str());
    return false;
  }

  // Re-check target is not a reparse point before replacing it.
  const DWORD post_attrs = ::GetFileAttributesW(target_path.c_str());
  if (post_attrs != INVALID_FILE_ATTRIBUTES &&
      (post_attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
    ::DeleteFileW(tmp_path.c_str());
    return false;
  }

  if (::MoveFileExW(tmp_path.c_str(), target_path.c_str(),
                    MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH) ==
      FALSE) {
    ::DeleteFileW(tmp_path.c_str());
    return false;
  }
  return true;
}

bool WindowsHelloStore::ReadFileBytes(const std::wstring& source_path,
                                      std::vector<uint8_t>* out_bytes,
                                      DWORD* out_error) {
  if (out_error != nullptr) {
    *out_error = ERROR_SUCCESS;
  }
  if (out_bytes == nullptr || source_path.empty()) {
    if (out_error != nullptr) {
      *out_error = ERROR_INVALID_PARAMETER;
    }
    return false;
  }
  out_bytes->clear();

  HANDLE file = ::CreateFileW(
      source_path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr,
      OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OPEN_REPARSE_POINT,
      nullptr);
  if (file == INVALID_HANDLE_VALUE) {
    if (out_error != nullptr) {
      *out_error = ::GetLastError();
    }
    return false;
  }

  BY_HANDLE_FILE_INFORMATION file_info{};
  if (::GetFileInformationByHandle(file, &file_info) == FALSE ||
      (file_info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
      (file_info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0) {
    if (out_error != nullptr) {
      *out_error = ERROR_ACCESS_DENIED;
    }
    ::CloseHandle(file);
    return false;
  }

  LARGE_INTEGER file_size{};
  if (::GetFileSizeEx(file, &file_size) == FALSE || file_size.QuadPart < 0 ||
      static_cast<uint64_t>(file_size.QuadPart) > kMaxReadableFileBytes) {
    if (out_error != nullptr) {
      *out_error = ERROR_INVALID_DATA;
    }
    ::CloseHandle(file);
    return false;
  }

  const size_t total = static_cast<size_t>(file_size.QuadPart);
  out_bytes->resize(total);

  size_t offset = 0;
  bool read_ok = true;
  DWORD read_err = ERROR_SUCCESS;
  while (offset < total) {
    const size_t remaining = total - offset;
    const DWORD chunk = static_cast<DWORD>(
        remaining > (1024U * 1024U) ? (1024U * 1024U) : remaining);
    DWORD bytes_read = 0;
    if (::ReadFile(file, out_bytes->data() + offset, chunk, &bytes_read,
                   nullptr) == FALSE ||
        bytes_read == 0) {
      read_err = ::GetLastError();
      if (read_err == ERROR_SUCCESS) {
        read_err = ERROR_HANDLE_EOF;
      }
      read_ok = false;
      break;
    }
    offset += static_cast<size_t>(bytes_read);
  }
  ::CloseHandle(file);

  if (!read_ok) {
    if (!out_bytes->empty()) {
      ::SecureZeroMemory(out_bytes->data(), out_bytes->size());
    }
    out_bytes->clear();
    if (out_error != nullptr) {
      *out_error = read_err;
    }
    return false;
  }
  return true;
}

bool WindowsHelloStore::SecureDeleteFile(const std::wstring& file_path) {
  if (file_path.empty()) {
    return false;
  }

  const DWORD attrs = ::GetFileAttributesW(file_path.c_str());
  if (attrs == INVALID_FILE_ATTRIBUTES) {
    return false;
  }

  // Never follow a reparse point when overwriting; unlink only.
  if ((attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
    if ((attrs & FILE_ATTRIBUTE_DIRECTORY) != 0) {
      return ::RemoveDirectoryW(file_path.c_str()) != FALSE;
    }
    return ::DeleteFileW(file_path.c_str()) != FALSE;
  }

  // Clear FILE_ATTRIBUTE_READONLY so overwrite and DeleteFileW succeed.
  if ((attrs & FILE_ATTRIBUTE_READONLY) != 0) {
    const DWORD writable_attrs = attrs & ~static_cast<DWORD>(FILE_ATTRIBUTE_READONLY);
    ::SetFileAttributesW(file_path.c_str(),
                         writable_attrs != 0 ? writable_attrs
                                             : FILE_ATTRIBUTE_NORMAL);
  }

  HANDLE file = ::CreateFileW(
      file_path.c_str(), GENERIC_WRITE, 0, nullptr, OPEN_EXISTING,
      FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (file != INVALID_HANDLE_VALUE) {
    BY_HANDLE_FILE_INFORMATION info{};
    const bool is_regular =
        ::GetFileInformationByHandle(file, &info) != FALSE &&
        (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) == 0 &&
        (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) == 0;
    LARGE_INTEGER size{};
    if (is_regular && ::GetFileSizeEx(file, &size) != FALSE &&
        size.QuadPart > 0 &&
        size.QuadPart <= static_cast<LONGLONG>(kMaxReadableFileBytes)) {
      std::vector<uint8_t> zeros(
          static_cast<size_t>(
              size.QuadPart > 65536LL ? 65536LL : size.QuadPart),
          0);
      LONGLONG remaining = size.QuadPart;
      while (remaining > 0) {
        const DWORD chunk = static_cast<DWORD>(
            remaining > static_cast<LONGLONG>(zeros.size())
                ? static_cast<LONGLONG>(zeros.size())
                : remaining);
        DWORD written = 0;
        if (::WriteFile(file, zeros.data(), chunk, &written, nullptr) == FALSE ||
            written == 0) {
          break;
        }
        remaining -= static_cast<LONGLONG>(written);
      }
      ::FlushFileBuffers(file);
    }
    ::CloseHandle(file);
  }

  ::SetFileAttributesW(file_path.c_str(), FILE_ATTRIBUTE_NORMAL);
  return ::DeleteFileW(file_path.c_str()) != FALSE;
}

}  // namespace tamalock
