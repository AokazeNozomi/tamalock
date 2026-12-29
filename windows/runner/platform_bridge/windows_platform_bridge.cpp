#include "windows_platform_bridge.h"

#pragma warning(push)
#pragma warning(disable : 4201)
#include <bcrypt.h>
#include <knownfolders.h>
#include <objbase.h>
#include <objidl.h>
#include <shellapi.h>
#include <shlobj.h>
#include <wincodec.h>
#pragma warning(pop)

#include <algorithm>
#include <any>
#include <cctype>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <limits>
#include <mutex>
#include <optional>
#include <thread>
#include <utility>
#include <variant>
#include <vector>

#include "../utils.h"
#include "windows_com_helpers.h"
#include "windows_file_dialogs.h"
#include "windows_media_metadata.h"

namespace tamalock {
namespace {

constexpr const char* kLabelsDpapiEntropy =
    "com.aokazenozomi.tamalock.labels.v1";
constexpr size_t kMaxClipboardFiles = 512;
constexpr size_t kMaxClipboardImageBytes = 64U * 1024U * 1024U;
constexpr DWORD kBiAlphaBitfields = 6U;

class ScopedClipboard {
 public:
  explicit ScopedClipboard(HWND owner)
      : open_(::OpenClipboard(owner) != FALSE) {}
  ~ScopedClipboard() {
    if (open_) {
      ::CloseClipboard();
    }
  }

  ScopedClipboard(const ScopedClipboard&) = delete;
  ScopedClipboard& operator=(const ScopedClipboard&) = delete;

  bool is_open() const { return open_; }

 private:
  bool open_ = false;
};

class ScopedGlobalLock {
 public:
  explicit ScopedGlobalLock(HGLOBAL handle)
      : handle_(handle),
        data_(handle != nullptr ? ::GlobalLock(handle) : nullptr) {}
  ~ScopedGlobalLock() {
    if (data_ != nullptr) {
      ::GlobalUnlock(handle_);
    }
  }

  ScopedGlobalLock(const ScopedGlobalLock&) = delete;
  ScopedGlobalLock& operator=(const ScopedGlobalLock&) = delete;

  const void* data() const { return data_; }

 private:
  HGLOBAL handle_ = nullptr;
  void* data_ = nullptr;
};

void ZeroizeBytes(std::vector<uint8_t>* buf) {
  if (buf != nullptr && !buf->empty()) {
    ::SecureZeroMemory(buf->data(), buf->size());
    buf->clear();
  }
}

class ScopedZeroizeVector {
 public:
  explicit ScopedZeroizeVector(std::vector<uint8_t>* vec) : vec_(vec) {}
  ~ScopedZeroizeVector() { ZeroizeBytes(vec_); }

  ScopedZeroizeVector(const ScopedZeroizeVector&) = delete;
  ScopedZeroizeVector& operator=(const ScopedZeroizeVector&) = delete;

 private:
  std::vector<uint8_t>* vec_ = nullptr;
};

std::wstring FormatClipboardTimestamp() {
  SYSTEMTIME st{};
  ::GetLocalTime(&st);
  wchar_t buf[32] = {};
  ::swprintf_s(buf, sizeof(buf) / sizeof(buf[0]),
               L"%04u%02u%02u_%02u%02u%02u_%03u", st.wYear, st.wMonth, st.wDay,
               st.wHour, st.wMinute, st.wSecond, st.wMilliseconds);
  return std::wstring(buf);
}

bool ReadClipboardHGlobalBytes(UINT format,
                               size_t min_bytes,
                               size_t max_bytes,
                               std::vector<uint8_t>* out_bytes) {
  if (out_bytes == nullptr) {
    return false;
  }
  out_bytes->clear();
  HANDLE raw = ::GetClipboardData(format);
  if (raw == nullptr) {
    return false;
  }
  HGLOBAL hglobal = static_cast<HGLOBAL>(raw);
  const SIZE_T raw_size = ::GlobalSize(hglobal);
  if (raw_size == 0 || raw_size < min_bytes || raw_size > max_bytes) {
    return false;
  }
  ScopedGlobalLock lock(hglobal);
  if (lock.data() == nullptr) {
    return false;
  }
  const size_t byte_count = static_cast<size_t>(raw_size);
  out_bytes->resize(byte_count);
  std::memcpy(out_bytes->data(), lock.data(), byte_count);
  return true;
}

bool BuildBmpFromDib(const std::vector<uint8_t>& dib,
                     std::vector<uint8_t>* out_bmp) {
  if (out_bmp == nullptr || dib.size() < sizeof(BITMAPINFOHEADER) ||
      dib.size() > kMaxClipboardImageBytes) {
    return false;
  }
  ZeroizeBytes(out_bmp);

  BITMAPINFOHEADER bih{};
  std::memcpy(&bih, dib.data(), sizeof(bih));
  if (bih.biSize < sizeof(BITMAPINFOHEADER) || bih.biSize > dib.size()) {
    return false;
  }

  size_t extra_masks_bytes = 0;
  // BITMAPV4HEADER (108) and BITMAPV5HEADER (124) already include bitfield
  // masks inside biSize; only plain BITMAPINFOHEADER (40) appends them.
  if (bih.biSize == sizeof(BITMAPINFOHEADER)) {
    if (bih.biCompression == BI_BITFIELDS) {
      extra_masks_bytes = 3U * sizeof(DWORD);
    } else if (bih.biCompression == kBiAlphaBitfields) {
      extra_masks_bytes = 4U * sizeof(DWORD);
    }
  }
  if (extra_masks_bytes > dib.size() - bih.biSize) {
    return false;
  }

  const size_t remaining_after_header =
      dib.size() - bih.biSize - extra_masks_bytes;
  size_t color_table_bytes = 0;
  if (bih.biClrUsed > 0) {
    if (static_cast<size_t>(bih.biClrUsed) >
        remaining_after_header / sizeof(RGBQUAD)) {
      return false;
    }
    color_table_bytes = static_cast<size_t>(bih.biClrUsed) * sizeof(RGBQUAD);
  } else if (bih.biBitCount > 0 && bih.biBitCount <= 8) {
    const size_t entries = static_cast<size_t>(1U) << bih.biBitCount;
    if (entries > remaining_after_header / sizeof(RGBQUAD)) {
      return false;
    }
    color_table_bytes = entries * sizeof(RGBQUAD);
  }

  const size_t header_and_table =
      bih.biSize + extra_masks_bytes + color_table_bytes;
  constexpr size_t kFileHeaderSize = sizeof(BITMAPFILEHEADER);
  if (dib.size() > static_cast<size_t>(std::numeric_limits<DWORD>::max()) -
                       kFileHeaderSize) {
    return false;
  }

  BITMAPFILEHEADER bfh{};
  bfh.bfType = 0x4D42;  // 'BM'
  bfh.bfSize = static_cast<DWORD>(kFileHeaderSize + dib.size());
  bfh.bfReserved1 = 0;
  bfh.bfReserved2 = 0;
  bfh.bfOffBits = static_cast<DWORD>(kFileHeaderSize + header_and_table);

  out_bmp->resize(kFileHeaderSize + dib.size());
  std::memcpy(out_bmp->data(), &bfh, kFileHeaderSize);
  std::memcpy(out_bmp->data() + kFileHeaderSize, dib.data(), dib.size());
  return true;
}

constexpr uint64_t kMaxWicDecodePixels = 40000000ULL;

bool HasPngSignature(const std::vector<uint8_t>& bytes) {
  static constexpr uint8_t kPngSig[8] = {0x89, 0x50, 0x4E, 0x47,
                                         0x0D, 0x0A, 0x1A, 0x0A};
  return bytes.size() >= sizeof(kPngSig) &&
         std::memcmp(bytes.data(), kPngSig, sizeof(kPngSig)) == 0;
}

bool EncodeBmpStreamToPng(const std::vector<uint8_t>& bmp_bytes,
                          std::vector<uint8_t>* out_png) {
  if (out_png == nullptr || bmp_bytes.empty() ||
      bmp_bytes.size() > static_cast<size_t>(std::numeric_limits<DWORD>::max())) {
    return false;
  }
  ZeroizeBytes(out_png);

  ComPtr<IWICImagingFactory> factory;
  if (FAILED(::CoCreateInstance(CLSID_WICImagingFactory, nullptr,
                                CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(factory.Put())))) {
    return false;
  }

  ComPtr<IWICStream> in_stream;
  if (FAILED(factory->CreateStream(in_stream.Put())) ||
      FAILED(in_stream->InitializeFromMemory(
          const_cast<WICInProcPointer>(bmp_bytes.data()),
          static_cast<DWORD>(bmp_bytes.size())))) {
    return false;
  }

  ComPtr<IWICBitmapDecoder> decoder;
  if (FAILED(factory->CreateDecoderFromStream(
          in_stream.Get(), nullptr, WICDecodeMetadataCacheOnDemand,
          decoder.Put()))) {
    return false;
  }

  ComPtr<IWICBitmapFrameDecode> frame;
  if (FAILED(decoder->GetFrame(0, frame.Put()))) {
    return false;
  }

  UINT width = 0;
  UINT height = 0;
  if (FAILED(frame->GetSize(&width, &height)) || width == 0 || height == 0 ||
      static_cast<uint64_t>(width) >
          kMaxWicDecodePixels / static_cast<uint64_t>(height)) {
    return false;
  }

  ComPtr<IWICFormatConverter> converter;
  if (FAILED(factory->CreateFormatConverter(converter.Put())) ||
      FAILED(converter->Initialize(frame.Get(), GUID_WICPixelFormat32bppBGRA,
                                   WICBitmapDitherTypeNone, nullptr, 0.0,
                                   WICBitmapPaletteTypeCustom))) {
    return false;
  }

  ComPtr<IStream> out_stream;
  if (FAILED(::CreateStreamOnHGlobal(nullptr, TRUE, out_stream.Put()))) {
    return false;
  }

  struct ScopedZeroHGlobal {
    IStream* stream = nullptr;
    ~ScopedZeroHGlobal() {
      if (stream == nullptr) return;
      HGLOBAL hg = nullptr;
      if (SUCCEEDED(::GetHGlobalFromStream(stream, &hg)) && hg != nullptr) {
        const SIZE_T sz = ::GlobalSize(hg);
        if (sz > 0) {
          if (void* ptr = ::GlobalLock(hg)) {
            ::SecureZeroMemory(ptr, sz);
            ::GlobalUnlock(hg);
          }
        }
      }
    }
  } zero_out_stream{out_stream.Get()};

  ComPtr<IWICBitmapEncoder> encoder;
  if (FAILED(::CoCreateInstance(CLSID_WICPngEncoder, nullptr,
                                CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(encoder.Put()))) ||
      FAILED(encoder->Initialize(out_stream.Get(), WICBitmapEncoderNoCache))) {
    return false;
  }

  ComPtr<IWICBitmapFrameEncode> frame_encode;
  if (FAILED(encoder->CreateNewFrame(frame_encode.Put(), nullptr)) ||
      FAILED(frame_encode->Initialize(nullptr)) ||
      FAILED(frame_encode->SetSize(width, height))) {
    return false;
  }

  WICPixelFormatGUID pixel_format = GUID_WICPixelFormat32bppBGRA;
  if (FAILED(frame_encode->SetPixelFormat(&pixel_format)) ||
      FAILED(frame_encode->WriteSource(converter.Get(), nullptr)) ||
      FAILED(frame_encode->Commit()) || FAILED(encoder->Commit())) {
    return false;
  }

  STATSTG stat{};
  if (FAILED(out_stream->Stat(&stat, STATFLAG_NONAME))) {
    return false;
  }
  const ULONGLONG byte_count = stat.cbSize.QuadPart;
  if (byte_count == 0 || byte_count > kMaxClipboardImageBytes) {
    return false;
  }

  LARGE_INTEGER zero{};
  if (FAILED(out_stream->Seek(zero, STREAM_SEEK_SET, nullptr))) {
    return false;
  }

  out_png->resize(static_cast<size_t>(byte_count));
  size_t total_read = 0;
  while (total_read < out_png->size()) {
    const ULONG chunk = static_cast<ULONG>(
        std::min<size_t>(out_png->size() - total_read, 1U << 24));
    ULONG read_now = 0;
    if (FAILED(out_stream->Read(out_png->data() + total_read, chunk,
                                &read_now)) ||
        read_now == 0) {
      ZeroizeBytes(out_png);
      return false;
    }
    total_read += static_cast<size_t>(read_now);
  }
  return true;
}

bool WriteFileStrictNewNoReparse(const std::wstring& path,
                                 const uint8_t* data,
                                 size_t size) {
  if (path.empty() || data == nullptr || size == 0) {
    return false;
  }
  HANDLE handle = ::CreateFileW(
      path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW,
      FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (handle == INVALID_HANDLE_VALUE) {
    return false;
  }
  size_t written_total = 0;
  bool ok = true;
  while (written_total < size) {
    const DWORD chunk =
        static_cast<DWORD>(std::min<size_t>(size - written_total, 1U << 24));
    DWORD written_now = 0;
    if (::WriteFile(handle, data + written_total, chunk, &written_now,
                    nullptr) == FALSE ||
        written_now == 0) {
      ok = false;
      break;
    }
    written_total += static_cast<size_t>(written_now);
  }
  ::CloseHandle(handle);
  if (!ok) {
    ::DeleteFileW(path.c_str());
  }
  return ok;
}

// RAII guard for COM multi-threaded apartment initialization on worker threads
// that invoke WIC or Media Foundation APIs.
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

void ZeroMemoryFiles(std::vector<MemoryFileToSave>* files) {
  if (files == nullptr) {
    return;
  }
  for (auto& entry : *files) {
    if (!entry.bytes.empty()) {
      ::SecureZeroMemory(entry.bytes.data(), entry.bytes.size());
    }
  }
}

using AsyncWorkPayload = std::variant<bool, flutter::EncodableList>;

struct AsyncWorkResult {
  uint64_t request_id = 0;
  AsyncWorkPayload payload;
};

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

std::wstring JoinPath(const std::wstring& base, const std::wstring& child) {
  if (base.empty()) {
    return child;
  }
  std::wstring out = base;
  if (out.back() != L'\\' && out.back() != L'/') {
    out.push_back(L'\\');
  }
  out.append(child);
  return out;
}

bool EnsureDirectoryExists(const std::wstring& path) {
  if (path.empty()) {
    return false;
  }
  const int res = ::SHCreateDirectoryExW(nullptr, path.c_str(), nullptr);
  return res == ERROR_SUCCESS || res == ERROR_ALREADY_EXISTS ||
         res == ERROR_FILE_EXISTS;
}

bool DirectoryExists(const std::wstring& path) {
  if (path.empty()) {
    return false;
  }
  const DWORD attrs = ::GetFileAttributesW(path.c_str());
  return attrs != INVALID_FILE_ATTRIBUTES &&
         (attrs & FILE_ATTRIBUTE_DIRECTORY) != 0;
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
    return JoinPath(local_app_data, L"Tamalock");
  }
  const std::wstring user_profile =
      GetKnownFolderOrEnv(FOLDERID_Profile, L"USERPROFILE");
  if (!user_profile.empty()) {
    return JoinPath(JoinPath(JoinPath(user_profile, L"AppData"), L"Local"),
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
  const std::wstring icloud_candidate =
      JoinPath(JoinPath(user_profile, L"iCloudDrive"),
               L"iCloud~com~aokazenozomi~tamalock");
  if (DirectoryExists(icloud_candidate)) {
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

std::string GenerateUuidV4() {
  uint8_t bytes[16] = {};
  if (::BCryptGenRandom(nullptr, bytes, static_cast<ULONG>(sizeof(bytes)),
                        BCRYPT_USE_SYSTEM_PREFERRED_RNG) != 0) {
    const ULONGLONG ticks = ::GetTickCount64();
    const DWORD pid = ::GetCurrentProcessId();
    for (size_t i = 0; i < 8; ++i) {
      bytes[i] = static_cast<uint8_t>((ticks >> (i * 8)) & 0xFFU);
    }
    for (size_t i = 0; i < 4; ++i) {
      bytes[8 + i] = static_cast<uint8_t>((pid >> (i * 8)) & 0xFFU);
    }
  }
  bytes[6] = static_cast<uint8_t>((bytes[6] & 0x0FU) | 0x40U);
  bytes[8] = static_cast<uint8_t>((bytes[8] & 0x3FU) | 0x80U);

  char buf[40] = {};
  ::sprintf_s(
      buf,
      "%02x%02x%02x%02x-%02x%02x-%02x%02x-%02x%02x-%02x%02x%02x%02x%02x%02x",
      bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6],
      bytes[7], bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13],
      bytes[14], bytes[15]);
  return std::string(buf);
}

}  // namespace

struct WindowsPlatformBridge::AsyncWorkSharedState {
  std::atomic<bool> alive{true};
  std::mutex mutex;
  HWND hwnd = nullptr;
  std::vector<AsyncWorkResult> completed;

  void PostResult(uint64_t request_id, AsyncWorkPayload payload) {
    HWND target_hwnd = nullptr;
    {
      std::lock_guard<std::mutex> lock(mutex);
      if (!alive.load(std::memory_order_acquire) || hwnd == nullptr) {
        return;
      }
      AsyncWorkResult item;
      item.request_id = request_id;
      item.payload = std::move(payload);
      completed.push_back(std::move(item));
      target_hwnd = hwnd;
    }
    ::PostMessageW(target_hwnd, WindowsPlatformBridge::kMsgAsyncResultReady, 0,
                   0);
  }
};

WindowsPlatformBridge::WindowsPlatformBridge(
    flutter::BinaryMessenger* messenger,
    HWND owner_hwnd,
    WindowsPrivacyGuard* privacy_guard)
    : owner_hwnd_(owner_hwnd),
      privacy_guard_(privacy_guard),
      async_state_(std::make_shared<AsyncWorkSharedState>()) {
  async_state_->hwnd = owner_hwnd_;
  // Sweep any stale decrypted share staging directories left behind in %TEMP%.
  WindowsFileDialogs::SweepStaleShareTempDirs();

  app_data_root_ = ResolveAppDataRoot();
  if (!app_data_root_.empty()) {
    local_boxes_dir_ = JoinPath(app_data_root_, L"boxes");
    keys_dir_ = JoinPath(app_data_root_, L"keys");
    device_id_path_ = JoinPath(app_data_root_, L"device_id.txt");

    EnsureDirectoryExists(app_data_root_);
    EnsureDirectoryExists(local_boxes_dir_);
    EnsureDirectoryExists(keys_dir_);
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
      WindowsFileDialogs::SweepStaleShareTempDirs();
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
  if (async_state_) {
    std::lock_guard<std::mutex> lock(async_state_->mutex);
    async_state_->alive.store(false, std::memory_order_release);
    async_state_->hwnd = nullptr;
    async_state_->completed.clear();
  }
  pending_results_.clear();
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
  const uint64_t request_id = next_request_id_++;
  pending_results_[request_id] = std::move(callback);
  return request_id;
}

void WindowsPlatformBridge::CompletePendingAsyncResults() {
  if (!async_state_) {
    return;
  }
  std::vector<AsyncWorkResult> batch;
  {
    std::lock_guard<std::mutex> lock(async_state_->mutex);
    if (!async_state_->alive.load(std::memory_order_acquire)) {
      return;
    }
    batch.swap(async_state_->completed);
  }
  for (auto& item : batch) {
    const auto it = pending_results_.find(item.request_id);
    if (it == pending_results_.end()) {
      continue;
    }
    PendingAsyncCallback callback = std::move(it->second);
    pending_results_.erase(it);
    if (auto* bool_cb =
            std::get_if<std::function<void(tamalock_pigeon::ErrorOr<bool>)>>(
                &callback)) {
      if (const auto* bool_val = std::get_if<bool>(&item.payload)) {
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
      if (auto* list_val =
              std::get_if<flutter::EncodableList>(&item.payload)) {
        if (*list_cb) {
          (*list_cb)(*list_val);
        }
      } else if (*list_cb) {
        (*list_cb)(tamalock_pigeon::FlutterError(
            "internal_error", "Unexpected async result type."));
      }
    }
  }
}

bool WindowsPlatformBridge::HandleWindowMessage(UINT message,
                                                WPARAM wparam,
                                                LPARAM lparam) {
  if (message == kMsgAsyncResultReady) {
    CompletePendingAsyncResults();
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

  const std::string created = GenerateUuidV4();
  if (!device_id_path_.empty()) {
    const std::vector<uint8_t> bytes(created.begin(), created.end());
    WindowsHelloStore::WriteFileAtomic(device_id_path_, bytes);
  }
  return created;
}

tamalock_pigeon::HostVaultEnvironment WindowsPlatformBridge::BuildEnvironment(
    bool hello_available) const {
  if (!local_boxes_dir_.empty()) {
    EnsureDirectoryExists(local_boxes_dir_);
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
  WindowsFileDialogs::SweepStaleShareTempDirs();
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
    ZeroizeBytes(&seed_res.seed);
    return;
  }
  if (!seed_res.ok) {
    ZeroizeBytes(&seed_res.seed);
    result(tamalock_pigeon::FlutterError(seed_res.error_code,
                                         seed_res.error_message));
    return;
  }
  std::vector<uint8_t> seed_out(seed_res.seed);
  ZeroizeBytes(&seed_res.seed);
  result(seed_out);
  ZeroizeBytes(&seed_out);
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
    ZeroizeBytes(&seed_res.seed);
    return;
  }
  if (!seed_res.ok) {
    ZeroizeBytes(&seed_res.seed);
    result(tamalock_pigeon::FlutterError(seed_res.error_code,
                                         seed_res.error_message));
    return;
  }
  std::vector<uint8_t> seed_out(seed_res.seed);
  ZeroizeBytes(&seed_res.seed);
  result(seed_out);
  ZeroizeBytes(&seed_out);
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
  if (picked.empty() || !async_state_ || owner_hwnd_ == nullptr) {
    result(flutter::EncodableList{});
    return;
  }
  const uint64_t request_id = RegisterPendingResult(std::move(result));
  std::shared_ptr<AsyncWorkSharedState> state = async_state_;
  std::thread([work_state = std::move(state), request_id,
               work_picked = std::move(picked)]() mutable {
    ScopedComMtaInit com;
    flutter::EncodableList encoded_files;
    encoded_files.reserve(work_picked.size());
    for (const auto& path : work_picked) {
      if (!work_state->alive.load(std::memory_order_acquire)) {
        return;
      }
      const StagedFileMetadata meta = WindowsMediaMetadata::InspectFile(path);
      encoded_files.push_back(
          flutter::CustomEncodableValue(ToHostStagedImportFile(meta)));
    }
    work_state->PostResult(request_id, std::move(encoded_files));
  }).detach();
}

void WindowsPlatformBridge::ReadClipboardForImport(
    std::function<void(tamalock_pigeon::ErrorOr<flutter::EncodableList> reply)>
        result) {
  if (!async_state_ || owner_hwnd_ == nullptr) {
    result(flutter::EncodableList{});
    return;
  }

  enum class ClipboardPayloadKind {
    kNone,
    kFiles,
    kPngBytes,
    kDibBytes,
  };

  ClipboardPayloadKind kind = ClipboardPayloadKind::kNone;
  std::vector<std::wstring> clip_paths;
  std::vector<uint8_t> clip_bytes;

  {
    ScopedClipboard clipboard(owner_hwnd_);
    if (clipboard.is_open()) {
      if (::IsClipboardFormatAvailable(CF_HDROP) != FALSE) {
        HANDLE raw = ::GetClipboardData(CF_HDROP);
        if (raw != nullptr) {
          HDROP hdrop = reinterpret_cast<HDROP>(raw);
          const UINT count = ::DragQueryFileW(hdrop, 0xFFFFFFFFU, nullptr, 0);
          for (UINT i = 0; i < count && clip_paths.size() < kMaxClipboardFiles;
               ++i) {
            const UINT len = ::DragQueryFileW(hdrop, i, nullptr, 0);
            if (len == 0 || len >= 32768U) {
              continue;
            }
            std::wstring path(static_cast<size_t>(len) + 1U, L'\0');
            const UINT copied =
                ::DragQueryFileW(hdrop, i, path.data(), len + 1U);
            if (copied > 0) {
              path.resize(static_cast<size_t>(copied));
              clip_paths.push_back(std::move(path));
            }
          }
          if (!clip_paths.empty()) {
            kind = ClipboardPayloadKind::kFiles;
          }
        }
      }

      if (kind == ClipboardPayloadKind::kNone) {
        const UINT png_fmt = ::RegisterClipboardFormatW(L"PNG");
        if (png_fmt != 0 && ::IsClipboardFormatAvailable(png_fmt) != FALSE &&
            ReadClipboardHGlobalBytes(png_fmt, 8U, kMaxClipboardImageBytes,
                                      &clip_bytes)) {
          if (HasPngSignature(clip_bytes)) {
            kind = ClipboardPayloadKind::kPngBytes;
          } else {
            ZeroizeBytes(&clip_bytes);
          }
        }
      }

      if (kind == ClipboardPayloadKind::kNone) {
        if (::IsClipboardFormatAvailable(CF_DIBV5) != FALSE &&
            ReadClipboardHGlobalBytes(CF_DIBV5, sizeof(BITMAPINFOHEADER),
                                      kMaxClipboardImageBytes, &clip_bytes)) {
          kind = ClipboardPayloadKind::kDibBytes;
        } else if (::IsClipboardFormatAvailable(CF_DIB) != FALSE &&
                   ReadClipboardHGlobalBytes(CF_DIB, sizeof(BITMAPINFOHEADER),
                                             kMaxClipboardImageBytes,
                                             &clip_bytes)) {
          kind = ClipboardPayloadKind::kDibBytes;
        }
      }
    }
  }

  if (kind == ClipboardPayloadKind::kNone) {
    ZeroizeBytes(&clip_bytes);
    result(flutter::EncodableList{});
    return;
  }

  const uint64_t request_id = RegisterPendingResult(std::move(result));
  std::shared_ptr<AsyncWorkSharedState> state = async_state_;
  std::thread([work_state = std::move(state), request_id, kind,
               work_paths = std::move(clip_paths),
               work_bytes = std::move(clip_bytes)]() mutable {
    ScopedZeroizeVector zero_work_bytes(&work_bytes);
    ScopedComMtaInit com;
    flutter::EncodableList encoded_files;

    if (!work_state->alive.load(std::memory_order_acquire)) {
      return;
    }

    if (kind == ClipboardPayloadKind::kFiles) {
      encoded_files.reserve(work_paths.size());
      for (const auto& path : work_paths) {
        if (!work_state->alive.load(std::memory_order_acquire)) {
          return;
        }
        const DWORD attrs = ::GetFileAttributesW(path.c_str());
        if (attrs == INVALID_FILE_ATTRIBUTES ||
            (attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
            (attrs & FILE_ATTRIBUTE_DIRECTORY) != 0) {
          continue;
        }
        StagedFileMetadata meta = WindowsMediaMetadata::InspectFile(path);
        meta.delete_after_import = false;
        encoded_files.push_back(
            flutter::CustomEncodableValue(ToHostStagedImportFile(meta)));
      }
    } else if (kind == ClipboardPayloadKind::kPngBytes) {
      const std::wstring dir =
          WindowsFileDialogs::CreatePrivateImportStagingDir();
      if (!dir.empty()) {
        const std::wstring path =
            JoinPath(dir, L"Pasted_" + FormatClipboardTimestamp() + L".png");
        const bool wrote = WriteFileStrictNewNoReparse(
            path, work_bytes.data(), work_bytes.size());
        ZeroizeBytes(&work_bytes);
        if (wrote) {
          if (!work_state->alive.load(std::memory_order_acquire)) {
            WindowsFileDialogs::DeleteDirectoryRecursive(dir);
            return;
          }
          StagedFileMetadata meta = WindowsMediaMetadata::InspectFile(path);
          meta.delete_after_import = true;
          encoded_files.push_back(
              flutter::CustomEncodableValue(ToHostStagedImportFile(meta)));
        } else {
          WindowsFileDialogs::DeleteDirectoryRecursive(dir);
        }
      }
    } else if (kind == ClipboardPayloadKind::kDibBytes) {
      std::vector<uint8_t> bmp_bytes;
      ScopedZeroizeVector zero_bmp(&bmp_bytes);
      const bool built_bmp = BuildBmpFromDib(work_bytes, &bmp_bytes);
      ZeroizeBytes(&work_bytes);
      if (built_bmp) {
        const std::wstring dir =
            WindowsFileDialogs::CreatePrivateImportStagingDir();
        if (!dir.empty()) {
          const std::wstring stamp = FormatClipboardTimestamp();
          std::vector<uint8_t> png_bytes;
          ScopedZeroizeVector zero_png(&png_bytes);
          std::wstring out_path;
          bool wrote = false;
          if (EncodeBmpStreamToPng(bmp_bytes, &png_bytes) &&
              !png_bytes.empty() &&
              png_bytes.size() <= kMaxClipboardImageBytes) {
            out_path = JoinPath(dir, L"Pasted_" + stamp + L".png");
            wrote = WriteFileStrictNewNoReparse(out_path, png_bytes.data(),
                                                png_bytes.size());
          }
          ZeroizeBytes(&png_bytes);
          ZeroizeBytes(&bmp_bytes);
          if (wrote) {
            if (!work_state->alive.load(std::memory_order_acquire)) {
              WindowsFileDialogs::DeleteDirectoryRecursive(dir);
              return;
            }
            StagedFileMetadata meta =
                WindowsMediaMetadata::InspectFile(out_path);
            meta.delete_after_import = true;
            encoded_files.push_back(
                flutter::CustomEncodableValue(ToHostStagedImportFile(meta)));
          } else {
            WindowsFileDialogs::DeleteDirectoryRecursive(dir);
          }
        }
      }
    }

    work_state->PostResult(request_id, std::move(encoded_files));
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
  if (!dest_root.has_value() || dest_root->empty() || !async_state_ ||
      owner_hwnd_ == nullptr) {
    result(false);
    return;
  }
  const uint64_t request_id = RegisterPendingResult(std::move(result));
  std::shared_ptr<AsyncWorkSharedState> state = async_state_;
  std::wstring wdest = *dest_root;
  std::thread([work_state = std::move(state), request_id,
               work_source = std::move(wsource), work_dest = std::move(wdest),
               work_suggested = std::move(wsuggested),
               work_roots = std::move(authorized_roots)]() mutable {
    ScopedComMtaInit com;
    const bool ok = WindowsFileDialogs::ExportBundleToDestination(
        work_source, work_dest, work_suggested, work_roots, &work_state->alive);
    work_state->PostResult(request_id, ok);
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
    entry.bytes = decoded->bytes();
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
    ZeroMemoryFiles(&memory_files);
    return;
  }
  if (!destination.has_value() || destination->path.empty() || !async_state_ ||
      owner_hwnd_ == nullptr) {
    ZeroMemoryFiles(&memory_files);
    result(false);
    return;
  }

  const uint64_t request_id = RegisterPendingResult(std::move(result));
  std::shared_ptr<AsyncWorkSharedState> state = async_state_;
  ShareDestination dest = *destination;
  std::thread([work_state = std::move(state), request_id,
               work_dest = std::move(dest),
               work_files = std::move(memory_files)]() mutable {
    ScopedComMtaInit com;
    const bool ok = WindowsFileDialogs::WriteDecryptedFilesToDestination(
        work_dest, work_files, &work_state->alive);
    ZeroMemoryFiles(&work_files);
    work_state->PostResult(request_id, ok);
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
    if (cleanup_dir.empty() || !async_state_ || owner_hwnd_ == nullptr) {
      if (!cleanup_dir.empty()) {
        WindowsFileDialogs::CleanupShareTempDir(cleanup_dir);
      }
      result(false);
      return;
    }
    const uint64_t request_id = RegisterPendingResult(std::move(result));
    std::shared_ptr<AsyncWorkSharedState> state = async_state_;
    std::thread([work_state = std::move(state), request_id,
                 work_cleanup_dir = std::move(cleanup_dir)]() mutable {
      WindowsFileDialogs::CleanupShareTempDir(work_cleanup_dir);
      work_state->PostResult(request_id, false);
    }).detach();
    return;
  }

  const auto alive = alive_;
  const HWND hwnd = owner_hwnd_;
  const std::optional<ShareDestination> destination =
      WindowsFileDialogs::PickShareDestinationForPaths(hwnd, staged_paths,
                                                       cleanup_dir);
  if (!alive || !alive->load(std::memory_order_acquire)) {
    WindowsFileDialogs::CleanupShareTempDir(cleanup_dir);
    return;
  }
  if (!destination.has_value() || destination->path.empty() || !async_state_ ||
      owner_hwnd_ == nullptr) {
    if (cleanup_dir.empty() || !async_state_ || owner_hwnd_ == nullptr) {
      if (!cleanup_dir.empty()) {
        WindowsFileDialogs::CleanupShareTempDir(cleanup_dir);
      }
      result(false);
      return;
    }
    const uint64_t request_id = RegisterPendingResult(std::move(result));
    std::shared_ptr<AsyncWorkSharedState> state = async_state_;
    std::thread([work_state = std::move(state), request_id,
                 work_cleanup_dir = std::move(cleanup_dir)]() mutable {
      WindowsFileDialogs::CleanupShareTempDir(work_cleanup_dir);
      work_state->PostResult(request_id, false);
    }).detach();
    return;
  }

  const uint64_t request_id = RegisterPendingResult(std::move(result));
  std::shared_ptr<AsyncWorkSharedState> state = async_state_;
  ShareDestination dest = *destination;
  std::thread([work_state = std::move(state), request_id,
               work_dest = std::move(dest),
               work_paths = std::move(staged_paths),
               work_cleanup_dir = std::move(cleanup_dir)]() mutable {
    ScopedComMtaInit com;
    const bool ok = WindowsFileDialogs::CopyStagedFilesToDestination(
        work_dest, work_paths, work_cleanup_dir, &work_state->alive);
    work_state->PostResult(request_id, ok);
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
    WindowsFileDialogs::SweepStaleShareTempDirs(/*include_drag_dirs=*/true);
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
  WindowsFileDialogs::SweepStaleShareTempDirs(/*include_drag_dirs=*/true);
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
  const std::wstring labels_path = JoinPath(app_data_root_, L"labels.dpapi");
  std::vector<uint8_t> sealed;
  if (!WindowsHelloStore::ReadFileBytes(labels_path, &sealed) ||
      sealed.empty()) {
    result(std::optional<std::string>(std::nullopt));
    return;
  }
  std::vector<uint8_t> plain;
  if (!WindowsHelloStore::DpapiUnprotect(sealed, kLabelsDpapiEntropy, &plain) ||
      plain.empty()) {
    if (!plain.empty()) {
      ::SecureZeroMemory(plain.data(), plain.size());
    }
    result(std::optional<std::string>(std::nullopt));
    return;
  }
  std::string json(reinterpret_cast<const char*>(plain.data()), plain.size());
  ::SecureZeroMemory(plain.data(), plain.size());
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

void WindowsPlatformBridge::SetBlockScreenCapture(
    bool enabled,
    std::function<void(std::optional<tamalock_pigeon::FlutterError> reply)>
        result) {
  if (privacy_guard_ != nullptr) {
    privacy_guard_->SetBlockScreenCapture(enabled);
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
