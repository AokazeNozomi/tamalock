#include "windows_platform_bridge.h"

#include <flutter/standard_method_codec.h>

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
#include <cctype>
#include <charconv>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <limits>
#include <mutex>
#include <optional>
#include <system_error>
#include <thread>
#include <utility>
#include <vector>

#include "../utils.h"
#include "windows_com_helpers.h"
#include "windows_file_dialogs.h"
#include "windows_media_metadata.h"

namespace tamalock {
namespace {

constexpr const char* kLabelsDpapiEntropy = "com.aokazenozomi.tamalock.labels.v1";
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

struct AsyncWorkResult {
  uint64_t request_id = 0;
  flutter::EncodableValue value;
};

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

std::string ToLowerAscii(const std::string& input) {
  std::string out = input;
  for (char& ch : out) {
    ch = static_cast<char>(std::tolower(static_cast<unsigned char>(ch)));
  }
  return out;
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

// ---------------------------------------------------------------------------
// Safe Flutter EncodableMap extraction helpers (exception-free)
// ---------------------------------------------------------------------------

const flutter::EncodableValue* LookupArg(const flutter::EncodableMap* args,
                                         const char* key) {
  if (args == nullptr) {
    return nullptr;
  }
  const auto it = args->find(flutter::EncodableValue(key));
  if (it == args->end()) {
    return nullptr;
  }
  return &it->second;
}

std::optional<std::string> GetStringArg(const flutter::EncodableMap* args,
                                        const char* key) {
  const auto* val = LookupArg(args, key);
  if (val == nullptr) {
    return std::nullopt;
  }
  if (const auto* s = std::get_if<std::string>(val)) {
    return *s;
  }
  return std::nullopt;
}

std::optional<bool> GetBoolArg(const flutter::EncodableMap* args,
                               const char* key) {
  const auto* val = LookupArg(args, key);
  if (val == nullptr) {
    return std::nullopt;
  }
  if (const auto* b = std::get_if<bool>(val)) {
    return *b;
  }
  return std::nullopt;
}

std::optional<double> GetDoubleArg(const flutter::EncodableMap* args,
                                   const char* key) {
  const auto* val = LookupArg(args, key);
  if (val == nullptr) {
    return std::nullopt;
  }
  if (const auto* d = std::get_if<double>(val)) {
    return *d;
  }
  if (const auto* i32 = std::get_if<int32_t>(val)) {
    return static_cast<double>(*i32);
  }
  if (const auto* i64 = std::get_if<int64_t>(val)) {
    return static_cast<double>(*i64);
  }
  return std::nullopt;
}

// ---------------------------------------------------------------------------
// Locale-independent, exception-free RFC 8259 JSON serializer & parser
// ---------------------------------------------------------------------------

void AppendJsonEscapedString(const std::string& input, std::string* out) {
  out->push_back('"');
  for (unsigned char ch : input) {
    switch (ch) {
      case '"':
        out->append("\\\"");
        break;
      case '\\':
        out->append("\\\\");
        break;
      case '\b':
        out->append("\\b");
        break;
      case '\f':
        out->append("\\f");
        break;
      case '\n':
        out->append("\\n");
        break;
      case '\r':
        out->append("\\r");
        break;
      case '\t':
        out->append("\\t");
        break;
      default:
        if (ch < 0x20U) {
          static constexpr char kHex[] = "0123456789abcdef";
          char esc[6] = {'\\', 'u', '0', '0', kHex[(ch >> 4) & 0xFU],
                         kHex[ch & 0xFU]};
          out->append(esc, sizeof(esc));
        } else {
          out->push_back(static_cast<char>(ch));
        }
        break;
    }
  }
  out->push_back('"');
}

void SerializeJsonValue(const flutter::EncodableValue& value,
                        std::string* out,
                        int depth) {
  if (depth > 16 || value.IsNull()) {
    out->append("null");
    return;
  }
  if (const auto* b = std::get_if<bool>(&value)) {
    out->append(*b ? "true" : "false");
    return;
  }
  if (const auto* i32 = std::get_if<int32_t>(&value)) {
    char buf[32] = {};
    const auto res = std::to_chars(buf, buf + sizeof(buf), *i32);
    if (res.ec == std::errc{}) {
      out->append(buf, static_cast<size_t>(res.ptr - buf));
    } else {
      out->append("0");
    }
    return;
  }
  if (const auto* i64 = std::get_if<int64_t>(&value)) {
    char buf[32] = {};
    const auto res = std::to_chars(buf, buf + sizeof(buf), *i64);
    if (res.ec == std::errc{}) {
      out->append(buf, static_cast<size_t>(res.ptr - buf));
    } else {
      out->append("0");
    }
    return;
  }
  if (const auto* d = std::get_if<double>(&value)) {
    if (!std::isfinite(*d)) {
      out->append("null");
      return;
    }
    char buf[64] = {};
    const auto res =
        std::to_chars(buf, buf + sizeof(buf), *d, std::chars_format::general);
    if (res.ec != std::errc{}) {
      out->append("null");
      return;
    }
    const size_t len = static_cast<size_t>(res.ptr - buf);
    out->append(buf, len);
    // Preserve double type across round-trips by emitting ".0" for
    // integer-valued doubles.
    bool has_float_marker = false;
    for (size_t i = 0; i < len; ++i) {
      if (buf[i] == '.' || buf[i] == 'e' || buf[i] == 'E') {
        has_float_marker = true;
        break;
      }
    }
    if (!has_float_marker) {
      out->append(".0");
    }
    return;
  }
  if (const auto* s = std::get_if<std::string>(&value)) {
    AppendJsonEscapedString(*s, out);
    return;
  }
  if (const auto* list = std::get_if<flutter::EncodableList>(&value)) {
    out->push_back('[');
    bool first = true;
    for (const auto& item : *list) {
      if (!first) {
        out->push_back(',');
      }
      first = false;
      SerializeJsonValue(item, out, depth + 1);
    }
    out->push_back(']');
    return;
  }
  if (const auto* map = std::get_if<flutter::EncodableMap>(&value)) {
    out->push_back('{');
    bool first = true;
    for (const auto& entry : *map) {
      const auto* key_str = std::get_if<std::string>(&entry.first);
      if (key_str == nullptr) {
        continue;
      }
      if (!first) {
        out->push_back(',');
      }
      first = false;
      AppendJsonEscapedString(*key_str, out);
      out->push_back(':');
      SerializeJsonValue(entry.second, out, depth + 1);
    }
    out->push_back('}');
    return;
  }
  out->append("null");
}

void AppendUtf8CodePoint(uint32_t cp, std::string* out) {
  if (cp <= 0x7FU) {
    out->push_back(static_cast<char>(cp));
  } else if (cp <= 0x7FFU) {
    out->push_back(static_cast<char>(0xC0U | (cp >> 6)));
    out->push_back(static_cast<char>(0x80U | (cp & 0x3FU)));
  } else if (cp <= 0xFFFFU) {
    out->push_back(static_cast<char>(0xE0U | (cp >> 12)));
    out->push_back(static_cast<char>(0x80U | ((cp >> 6) & 0x3FU)));
    out->push_back(static_cast<char>(0x80U | (cp & 0x3FU)));
  } else if (cp <= 0x10FFFFU) {
    out->push_back(static_cast<char>(0xF0U | (cp >> 18)));
    out->push_back(static_cast<char>(0x80U | ((cp >> 12) & 0x3FU)));
    out->push_back(static_cast<char>(0x80U | ((cp >> 6) & 0x3FU)));
    out->push_back(static_cast<char>(0x80U | (cp & 0x3FU)));
  }
}

class JsonParser {
 public:
  explicit JsonParser(const std::string& text) : text_(text) {}

  bool ParseRootObject(flutter::EncodableMap* out_map) {
    SkipWhitespace();
    if (!ParseObject(out_map, 0)) {
      return false;
    }
    SkipWhitespace();
    return pos_ == text_.size();
  }

 private:
  void SkipWhitespace() {
    while (pos_ < text_.size()) {
      const char ch = text_[pos_];
      if (ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n') {
        ++pos_;
      } else {
        break;
      }
    }
  }

  bool ParseHex4(uint32_t* out_val) {
    if (pos_ + 4 > text_.size()) {
      return false;
    }
    uint32_t value = 0;
    for (int i = 0; i < 4; ++i) {
      const char ch = text_[pos_++];
      value <<= 4;
      if (ch >= '0' && ch <= '9') {
        value |= static_cast<uint32_t>(ch - '0');
      } else if (ch >= 'a' && ch <= 'f') {
        value |= static_cast<uint32_t>(ch - 'a' + 10);
      } else if (ch >= 'A' && ch <= 'F') {
        value |= static_cast<uint32_t>(ch - 'A' + 10);
      } else {
        return false;
      }
    }
    *out_val = value;
    return true;
  }

  bool ParseString(std::string* out_str) {
    if (pos_ >= text_.size() || text_[pos_] != '"') {
      return false;
    }
    ++pos_;
    out_str->clear();
    while (pos_ < text_.size()) {
      const char ch = text_[pos_++];
      if (ch == '"') {
        return true;
      }
      // RFC 8259 forbids unescaped control characters < 0x20 inside strings.
      if (static_cast<unsigned char>(ch) < 0x20U) {
        return false;
      }
      if (ch == '\\') {
        if (pos_ >= text_.size()) {
          return false;
        }
        const char esc = text_[pos_++];
        switch (esc) {
          case '"':
            out_str->push_back('"');
            break;
          case '\\':
            out_str->push_back('\\');
            break;
          case '/':
            out_str->push_back('/');
            break;
          case 'b':
            out_str->push_back('\b');
            break;
          case 'f':
            out_str->push_back('\f');
            break;
          case 'n':
            out_str->push_back('\n');
            break;
          case 'r':
            out_str->push_back('\r');
            break;
          case 't':
            out_str->push_back('\t');
            break;
          case 'u': {
            uint32_t cp = 0;
            if (!ParseHex4(&cp)) {
              return false;
            }
            // Reject lone low surrogates.
            if (cp >= 0xDC00U && cp <= 0xDFFFU) {
              return false;
            }
            // High surrogate MUST be followed by a valid low surrogate pair.
            if (cp >= 0xD800U && cp <= 0xDBFFU) {
              if (pos_ + 6 > text_.size() || text_[pos_] != '\\' ||
                  text_[pos_ + 1] != 'u') {
                return false;
              }
              pos_ += 2;
              uint32_t low = 0;
              if (!ParseHex4(&low) || low < 0xDC00U || low > 0xDFFFU) {
                return false;
              }
              cp = 0x10000U + (((cp - 0xD800U) << 10) | (low - 0xDC00U));
            }
            AppendUtf8CodePoint(cp, out_str);
            break;
          }
          default:
            return false;
        }
      } else {
        out_str->push_back(ch);
      }
    }
    return false;
  }

  bool ParseNumber(flutter::EncodableValue* out_val) {
    const size_t start = pos_;
    if (pos_ < text_.size() && text_[pos_] == '-') {
      ++pos_;
    }
    if (pos_ >= text_.size() ||
        std::isdigit(static_cast<unsigned char>(text_[pos_])) == 0) {
      return false;
    }
    if (text_[pos_] == '0') {
      ++pos_;
      if (pos_ < text_.size() &&
          std::isdigit(static_cast<unsigned char>(text_[pos_])) != 0) {
        return false;
      }
    } else {
      while (pos_ < text_.size() &&
             std::isdigit(static_cast<unsigned char>(text_[pos_])) != 0) {
        ++pos_;
      }
    }

    bool is_float = false;
    if (pos_ < text_.size() && text_[pos_] == '.') {
      is_float = true;
      ++pos_;
      if (pos_ >= text_.size() ||
          std::isdigit(static_cast<unsigned char>(text_[pos_])) == 0) {
        return false;
      }
      while (pos_ < text_.size() &&
             std::isdigit(static_cast<unsigned char>(text_[pos_])) != 0) {
        ++pos_;
      }
    }
    if (pos_ < text_.size() && (text_[pos_] == 'e' || text_[pos_] == 'E')) {
      is_float = true;
      ++pos_;
      if (pos_ < text_.size() && (text_[pos_] == '+' || text_[pos_] == '-')) {
        ++pos_;
      }
      if (pos_ >= text_.size() ||
          std::isdigit(static_cast<unsigned char>(text_[pos_])) == 0) {
        return false;
      }
      while (pos_ < text_.size() &&
             std::isdigit(static_cast<unsigned char>(text_[pos_])) != 0) {
        ++pos_;
      }
    }

    const char* first = text_.data() + start;
    const char* last = text_.data() + pos_;
    if (is_float) {
      double val = 0.0;
      const auto res = std::from_chars(first, last, val);
      if (res.ec != std::errc{} || res.ptr != last || !std::isfinite(val)) {
        return false;
      }
      *out_val = flutter::EncodableValue(val);
    } else {
      int64_t val = 0;
      const auto res = std::from_chars(first, last, val, 10);
      if (res.ec != std::errc{} || res.ptr != last) {
        return false;
      }
      if (val >= INT32_MIN && val <= INT32_MAX) {
        *out_val = flutter::EncodableValue(static_cast<int32_t>(val));
      } else {
        *out_val = flutter::EncodableValue(val);
      }
    }
    return true;
  }

  bool ParseArray(flutter::EncodableList* out_list, int depth) {
    if (depth > 16 || pos_ >= text_.size() || text_[pos_] != '[') {
      return false;
    }
    ++pos_;
    out_list->clear();
    SkipWhitespace();
    if (pos_ < text_.size() && text_[pos_] == ']') {
      ++pos_;
      return true;
    }
    for (;;) {
      SkipWhitespace();
      flutter::EncodableValue item;
      if (!ParseValue(&item, depth + 1)) {
        return false;
      }
      out_list->push_back(std::move(item));
      SkipWhitespace();
      if (pos_ >= text_.size()) {
        return false;
      }
      if (text_[pos_] == ']') {
        ++pos_;
        return true;
      }
      if (text_[pos_] != ',') {
        return false;
      }
      ++pos_;
    }
  }

  bool ParseObject(flutter::EncodableMap* out_map, int depth) {
    if (depth > 16 || pos_ >= text_.size() || text_[pos_] != '{') {
      return false;
    }
    ++pos_;
    out_map->clear();
    SkipWhitespace();
    if (pos_ < text_.size() && text_[pos_] == '}') {
      ++pos_;
      return true;
    }
    for (;;) {
      SkipWhitespace();
      std::string key;
      if (!ParseString(&key)) {
        return false;
      }
      SkipWhitespace();
      if (pos_ >= text_.size() || text_[pos_] != ':') {
        return false;
      }
      ++pos_;
      SkipWhitespace();
      flutter::EncodableValue val;
      if (!ParseValue(&val, depth + 1)) {
        return false;
      }
      (*out_map)[flutter::EncodableValue(std::move(key))] = std::move(val);
      SkipWhitespace();
      if (pos_ >= text_.size()) {
        return false;
      }
      if (text_[pos_] == '}') {
        ++pos_;
        return true;
      }
      if (text_[pos_] != ',') {
        return false;
      }
      ++pos_;
    }
  }

  bool ParseValue(flutter::EncodableValue* out_val, int depth) {
    if (pos_ >= text_.size() || depth > 16) {
      return false;
    }
    const char ch = text_[pos_];
    if (ch == '"') {
      std::string str;
      if (!ParseString(&str)) {
        return false;
      }
      *out_val = flutter::EncodableValue(std::move(str));
      return true;
    }
    if (ch == '{') {
      flutter::EncodableMap obj;
      if (!ParseObject(&obj, depth + 1)) {
        return false;
      }
      *out_val = flutter::EncodableValue(std::move(obj));
      return true;
    }
    if (ch == '[') {
      flutter::EncodableList arr;
      if (!ParseArray(&arr, depth + 1)) {
        return false;
      }
      *out_val = flutter::EncodableValue(std::move(arr));
      return true;
    }
    if (text_.compare(pos_, 4, "true") == 0) {
      pos_ += 4;
      *out_val = flutter::EncodableValue(true);
      return true;
    }
    if (text_.compare(pos_, 5, "false") == 0) {
      pos_ += 5;
      *out_val = flutter::EncodableValue(false);
      return true;
    }
    if (text_.compare(pos_, 4, "null") == 0) {
      pos_ += 4;
      *out_val = flutter::EncodableValue();
      return true;
    }
    if (ch == '-' || std::isdigit(static_cast<unsigned char>(ch)) != 0) {
      return ParseNumber(out_val);
    }
    return false;
  }

  const std::string& text_;
  size_t pos_ = 0;
};

}  // namespace

struct WindowsPlatformBridge::AsyncWorkSharedState {
  std::atomic<bool> alive{true};
  std::mutex mutex;
  HWND hwnd = nullptr;
  std::vector<AsyncWorkResult> completed;

  void PostResult(uint64_t request_id, flutter::EncodableValue value) {
    HWND target_hwnd = nullptr;
    {
      std::lock_guard<std::mutex> lock(mutex);
      if (!alive.load(std::memory_order_acquire) || hwnd == nullptr) {
        return;
      }
      AsyncWorkResult item;
      item.request_id = request_id;
      item.value = std::move(value);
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
    labels_dpapi_path_ = JoinPath(app_data_root_, L"labels.dpapi");
    prefs_json_path_ = JoinPath(app_data_root_, L"prefs.json");

    EnsureDirectoryExists(app_data_root_);
    EnsureDirectoryExists(local_boxes_dir_);
    EnsureDirectoryExists(keys_dir_);
  }

  hello_store_ = std::make_shared<WindowsHelloStore>(keys_dir_);
  smtc_bridge_ = std::make_unique<WindowsSmtcBridge>();

  if (messenger != nullptr) {
    channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        messenger, "com.aokazenozomi.tamalock/platform",
        &flutter::StandardMethodCodec::GetInstance());
    channel_->SetMethodCallHandler(
        [this](const flutter::MethodCall<flutter::EncodableValue>& call,
               std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                   result) { HandleMethodCall(call, std::move(result)); });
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
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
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
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const uint64_t request_id = next_request_id_++;
  pending_results_[request_id] = std::move(result);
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
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> pending =
        std::move(it->second);
    pending_results_.erase(it);
    if (pending) {
      pending->Success(item.value);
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

flutter::EncodableMap WindowsPlatformBridge::BuildEnvironment(
    bool hello_available) const {
  if (!local_boxes_dir_.empty()) {
    EnsureDirectoryExists(local_boxes_dir_);
  }

  const std::optional<std::wstring> detected_synced_dir =
      DetectICloudDriveDir();

  flutter::EncodableMap env;
  env[flutter::EncodableValue("biometryKind")] = flutter::EncodableValue(
      std::string(hello_available ? "windows_hello" : "none"));
  env[flutter::EncodableValue("isICloudAvailable")] =
      flutter::EncodableValue(false);
  env[flutter::EncodableValue("cloudSyncKind")] = flutter::EncodableValue(
      std::string(detected_synced_dir.has_value() ? "synced_folder" : "none"));
  env[flutter::EncodableValue("localBoxesPath")] =
      flutter::EncodableValue(Utf8FromUtf16(local_boxes_dir_.c_str()));
  if (detected_synced_dir.has_value()) {
    env[flutter::EncodableValue("syncedBoxesPath")] =
        flutter::EncodableValue(Utf8FromUtf16(detected_synced_dir->c_str()));
  }
  env[flutter::EncodableValue("deviceId")] =
      flutter::EncodableValue(LoadOrCreateDeviceId());
  env[flutter::EncodableValue("supportsSyncedFolderConfig")] =
      flutter::EncodableValue(true);
  env[flutter::EncodableValue("supportsPhotoLibrary")] =
      flutter::EncodableValue(false);
  env[flutter::EncodableValue("supportsDeletePhotoOriginals")] =
      flutter::EncodableValue(false);
  env[flutter::EncodableValue("supportsFoldPostures")] =
      flutter::EncodableValue(false);
  env[flutter::EncodableValue("supportsScreenCaptureBlock")] =
      flutter::EncodableValue(true);
  env[flutter::EncodableValue("supportsVisionOverlay")] =
      flutter::EncodableValue(false);
  env[flutter::EncodableValue("supportsNativePageLift")] =
      flutter::EncodableValue(false);
  return env;
}

WindowsPlatformBridge::LoadStatus WindowsPlatformBridge::LoadBoxLabels(
    std::map<std::string, std::string>* out_labels) const {
  if (out_labels == nullptr || labels_dpapi_path_.empty()) {
    return LoadStatus::kError;
  }
  out_labels->clear();

  std::vector<uint8_t> sealed;
  DWORD read_err = ERROR_SUCCESS;
  if (!WindowsHelloStore::ReadFileBytes(labels_dpapi_path_, &sealed,
                                        &read_err)) {
    if (read_err == ERROR_FILE_NOT_FOUND || read_err == ERROR_PATH_NOT_FOUND) {
      return LoadStatus::kNotFound;
    }
    return LoadStatus::kError;
  }
  if (sealed.empty()) {
    return LoadStatus::kError;
  }

  std::vector<uint8_t> plain;
  if (!WindowsHelloStore::DpapiUnprotect(sealed, kLabelsDpapiEntropy, &plain) ||
      plain.empty()) {
    if (!plain.empty()) {
      ::SecureZeroMemory(plain.data(), plain.size());
    }
    return LoadStatus::kError;
  }

  std::string json_text(reinterpret_cast<const char*>(plain.data()),
                        plain.size());
  ::SecureZeroMemory(plain.data(), plain.size());

  flutter::EncodableMap parsed;
  JsonParser parser(json_text);
  const bool parsed_ok = parser.ParseRootObject(&parsed);
  if (!json_text.empty()) {
    ::SecureZeroMemory(json_text.data(), json_text.size());
  }
  if (!parsed_ok) {
    return LoadStatus::kError;
  }

  for (const auto& entry : parsed) {
    const auto* k = std::get_if<std::string>(&entry.first);
    const auto* v = std::get_if<std::string>(&entry.second);
    if (k != nullptr && v != nullptr && !k->empty() && !v->empty()) {
      (*out_labels)[ToLowerAscii(*k)] = *v;
    }
  }
  return LoadStatus::kOk;
}

bool WindowsPlatformBridge::SaveBoxLabels(
    const std::map<std::string, std::string>& labels) const {
  if (labels_dpapi_path_.empty()) {
    return false;
  }
  flutter::EncodableMap map;
  for (const auto& entry : labels) {
    map[flutter::EncodableValue(entry.first)] =
        flutter::EncodableValue(entry.second);
  }
  std::string json_text;
  SerializeJsonValue(flutter::EncodableValue(map), &json_text, 0);

  std::vector<uint8_t> plain(json_text.begin(), json_text.end());
  if (!json_text.empty()) {
    ::SecureZeroMemory(json_text.data(), json_text.size());
  }
  std::vector<uint8_t> sealed;
  const bool protected_ok =
      WindowsHelloStore::DpapiProtect(plain, kLabelsDpapiEntropy, &sealed);
  if (!plain.empty()) {
    ::SecureZeroMemory(plain.data(), plain.size());
  }
  if (!protected_ok) {
    return false;
  }
  return WindowsHelloStore::WriteFileAtomic(labels_dpapi_path_, sealed);
}

WindowsPlatformBridge::LoadStatus WindowsPlatformBridge::LoadPrefs(
    flutter::EncodableMap* out_prefs) const {
  if (out_prefs == nullptr || prefs_json_path_.empty()) {
    return LoadStatus::kError;
  }
  out_prefs->clear();

  std::vector<uint8_t> bytes;
  DWORD read_err = ERROR_SUCCESS;
  if (!WindowsHelloStore::ReadFileBytes(prefs_json_path_, &bytes, &read_err)) {
    if (read_err == ERROR_FILE_NOT_FOUND || read_err == ERROR_PATH_NOT_FOUND) {
      return LoadStatus::kNotFound;
    }
    return LoadStatus::kError;
  }
  if (bytes.empty()) {
    return LoadStatus::kError;
  }

  const std::string json_text(reinterpret_cast<const char*>(bytes.data()),
                              bytes.size());
  JsonParser parser(json_text);
  if (!parser.ParseRootObject(out_prefs)) {
    out_prefs->clear();
    return LoadStatus::kError;
  }
  return LoadStatus::kOk;
}

bool WindowsPlatformBridge::SavePrefs(
    const flutter::EncodableMap& prefs) const {
  if (prefs_json_path_.empty()) {
    return false;
  }
  std::string json_text;
  SerializeJsonValue(flutter::EncodableValue(prefs), &json_text, 0);
  const std::vector<uint8_t> bytes(json_text.begin(), json_text.end());
  return WindowsHelloStore::WriteFileAtomic(prefs_json_path_, bytes);
}

void WindowsPlatformBridge::EmitOsSessionLocked() {
  WindowsFileDialogs::SweepStaleShareTempDirs();
  if (smtc_bridge_) {
    smtc_bridge_->ClearNowPlaying();
  }
  if (channel_) {
    channel_->InvokeMethod("osSessionLocked",
                           std::make_unique<flutter::EncodableValue>());
  }
}

void WindowsPlatformBridge::EmitRemoteCommand(const SmtcRemoteCommand& cmd) {
  if (!channel_ || cmd.command.empty()) {
    return;
  }
  flutter::EncodableMap args;
  args[flutter::EncodableValue("command")] =
      flutter::EncodableValue(cmd.command);
  if (cmd.position_seconds.has_value()) {
    args[flutter::EncodableValue("positionSeconds")] =
        flutter::EncodableValue(*cmd.position_seconds);
  }
  channel_->InvokeMethod("remoteCommand",
                         std::make_unique<flutter::EncodableValue>(args));
}

void WindowsPlatformBridge::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();
  const auto* args =
      call.arguments() != nullptr
          ? std::get_if<flutter::EncodableMap>(call.arguments())
          : nullptr;

  if (method == "getEnvironment") {
    const auto alive = alive_;
    const auto store = hello_store_;
    const HWND hwnd = owner_hwnd_;
    const bool hello_available =
        store && store->IsWindowsHelloAvailable(hwnd);
    if (!alive || !alive->load(std::memory_order_acquire)) {
      return;
    }
    result->Success(flutter::EncodableValue(BuildEnvironment(hello_available)));
    return;
  }

  if (method == "biometricSeedCreate") {
    const auto account = GetStringArg(args, "account");
    if (!account.has_value() || account->empty() || !hello_store_) {
      result->Error("biometric_key_error", "Missing account identifier.");
      return;
    }
    const auto alive = alive_;
    const auto store = hello_store_;
    const HWND hwnd = owner_hwnd_;
    BiometricSeedResult seed_res = store->CreateBiometricSeed(hwnd, *account);
    if (!alive || !alive->load(std::memory_order_acquire)) {
      if (!seed_res.seed.empty()) {
        ::SecureZeroMemory(seed_res.seed.data(), seed_res.seed.size());
      }
      return;
    }
    if (!seed_res.ok) {
      result->Error(seed_res.error_code, seed_res.error_message);
      return;
    }
    flutter::EncodableValue encoded(seed_res.seed);
    if (!seed_res.seed.empty()) {
      ::SecureZeroMemory(seed_res.seed.data(), seed_res.seed.size());
    }
    result->Success(encoded);
    if (auto* vec = std::get_if<std::vector<uint8_t>>(&encoded);
        vec != nullptr && !vec->empty()) {
      ::SecureZeroMemory(vec->data(), vec->size());
    }
    return;
  }

  if (method == "biometricSeedFetch") {
    const auto account = GetStringArg(args, "account");
    if (!account.has_value() || account->empty() || !hello_store_) {
      result->Error("biometric_key_missing", "Missing account identifier.");
      return;
    }
    const std::string reason =
        GetStringArg(args, "reason").value_or("Unlock Tamalock");
    const auto alive = alive_;
    const auto store = hello_store_;
    const HWND hwnd = owner_hwnd_;
    BiometricSeedResult seed_res =
        store->FetchBiometricSeed(hwnd, *account, reason);
    if (!alive || !alive->load(std::memory_order_acquire)) {
      if (!seed_res.seed.empty()) {
        ::SecureZeroMemory(seed_res.seed.data(), seed_res.seed.size());
      }
      return;
    }
    if (!seed_res.ok) {
      result->Error(seed_res.error_code, seed_res.error_message);
      return;
    }
    flutter::EncodableValue encoded(seed_res.seed);
    if (!seed_res.seed.empty()) {
      ::SecureZeroMemory(seed_res.seed.data(), seed_res.seed.size());
    }
    result->Success(encoded);
    if (auto* vec = std::get_if<std::vector<uint8_t>>(&encoded);
        vec != nullptr && !vec->empty()) {
      ::SecureZeroMemory(vec->data(), vec->size());
    }
    return;
  }

  if (method == "biometricSeedDelete") {
    const auto account = GetStringArg(args, "account");
    if (account.has_value() && !account->empty() && hello_store_) {
      hello_store_->DeleteBiometricSeed(*account);
    }
    result->Success();
    return;
  }

  if (method == "getBoxLabels") {
    std::map<std::string, std::string> labels;
    const LoadStatus status = LoadBoxLabels(&labels);
    if (status == LoadStatus::kError) {
      result->Error("io_error", "Failed to read or unseal box labels.");
      return;
    }
    flutter::EncodableMap map;
    for (const auto& entry : labels) {
      map[flutter::EncodableValue(entry.first)] =
          flutter::EncodableValue(entry.second);
    }
    result->Success(flutter::EncodableValue(std::move(map)));
    return;
  }

  if (method == "setBoxLabel") {
    const auto box_id = GetStringArg(args, "boxId");
    const auto name = GetStringArg(args, "name");
    if (!box_id.has_value() || box_id->empty() || !name.has_value() ||
        name->empty()) {
      result->Error("invalid_argument", "Missing boxId or name.");
      return;
    }
    std::map<std::string, std::string> labels;
    const LoadStatus status = LoadBoxLabels(&labels);
    if (status == LoadStatus::kError) {
      result->Error("io_error",
                    "Failed to load existing box labels; refusing to overwrite.");
      return;
    }
    labels[ToLowerAscii(*box_id)] = *name;
    if (!SaveBoxLabels(labels)) {
      result->Error("io_error", "Failed to persist box labels.");
      return;
    }
    result->Success();
    return;
  }

  if (method == "deleteBoxLabel") {
    const auto box_id = GetStringArg(args, "boxId");
    if (box_id.has_value() && !box_id->empty()) {
      std::map<std::string, std::string> labels;
      const LoadStatus status = LoadBoxLabels(&labels);
      if (status == LoadStatus::kError) {
        result->Error(
            "io_error",
            "Failed to load existing box labels; refusing to overwrite.");
        return;
      }
      if (status == LoadStatus::kOk) {
        labels.erase(ToLowerAscii(*box_id));
        if (!SaveBoxLabels(labels)) {
          result->Error("io_error", "Failed to persist box labels.");
          return;
        }
      }
    }
    result->Success();
    return;
  }

  if (method == "getPrefs") {
    flutter::EncodableMap prefs;
    const LoadStatus status = LoadPrefs(&prefs);
    if (status == LoadStatus::kError) {
      result->Error("io_error", "Failed to read or parse preferences.");
      return;
    }
    result->Success(flutter::EncodableValue(std::move(prefs)));
    return;
  }

  if (method == "setPref") {
    const auto key = GetStringArg(args, "key");
    if (!key.has_value() || key->empty()) {
      result->Error("invalid_argument", "Missing pref key.");
      return;
    }
    flutter::EncodableMap prefs;
    const LoadStatus status = LoadPrefs(&prefs);
    if (status == LoadStatus::kError) {
      result->Error(
          "io_error",
          "Failed to load existing preferences; refusing to overwrite.");
      return;
    }
    const auto* val = LookupArg(args, "value");
    if (val == nullptr || val->IsNull()) {
      prefs.erase(flutter::EncodableValue(*key));
    } else {
      prefs[flutter::EncodableValue(*key)] = *val;
    }
    if (!SavePrefs(prefs)) {
      result->Error("io_error", "Failed to persist preferences.");
      return;
    }
    result->Success();
    return;
  }

  if (method == "setBlockScreenCapture") {
    const bool enabled = GetBoolArg(args, "enabled").value_or(true);
    if (privacy_guard_ != nullptr) {
      privacy_guard_->SetBlockScreenCapture(enabled);
    }
    result->Success();
    return;
  }

  if (method == "pickSyncedFolder") {
    const auto alive = alive_;
    const HWND hwnd = owner_hwnd_;
    const auto picked = WindowsFileDialogs::PickSyncedFolder(hwnd);
    if (!alive || !alive->load(std::memory_order_acquire)) {
      return;
    }
    if (!picked.has_value() || picked->empty()) {
      result->Success();
    } else {
      result->Success(flutter::EncodableValue(Utf8FromUtf16(picked->c_str())));
    }
    return;
  }

  if (method == "pickFiles") {
    const bool allow_multiple = GetBoolArg(args, "allowMultiple").value_or(true);
    const auto alive = alive_;
    const HWND hwnd = owner_hwnd_;
    std::vector<std::wstring> picked =
        WindowsFileDialogs::PickFiles(hwnd, allow_multiple);
    if (!alive || !alive->load(std::memory_order_acquire)) {
      return;
    }
    if (picked.empty() || !async_state_ || owner_hwnd_ == nullptr) {
      result->Success(flutter::EncodableValue(flutter::EncodableList()));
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
        const StagedFileMetadata meta =
            WindowsMediaMetadata::InspectFile(path);
        encoded_files.push_back(flutter::EncodableValue(
            WindowsMediaMetadata::ToEncodableMap(meta)));
      }
      work_state->PostResult(request_id,
                             flutter::EncodableValue(std::move(encoded_files)));
    }).detach();
    return;
  }

  if (method == "readClipboardForImport") {
    if (!async_state_ || owner_hwnd_ == nullptr) {
      result->Success(flutter::EncodableValue(flutter::EncodableList()));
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
            const UINT count =
                ::DragQueryFileW(hdrop, 0xFFFFFFFFU, nullptr, 0);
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
      result->Success(flutter::EncodableValue(flutter::EncodableList()));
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
          encoded_files.push_back(flutter::EncodableValue(
              WindowsMediaMetadata::ToEncodableMap(meta)));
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
            encoded_files.push_back(flutter::EncodableValue(
                WindowsMediaMetadata::ToEncodableMap(meta)));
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
              encoded_files.push_back(flutter::EncodableValue(
                  WindowsMediaMetadata::ToEncodableMap(meta)));
            } else {
              WindowsFileDialogs::DeleteDirectoryRecursive(dir);
            }
          }
        }
      }

      work_state->PostResult(request_id,
                             flutter::EncodableValue(std::move(encoded_files)));
    }).detach();
    return;
  }

  if (method == "pickBundle") {
    const auto alive = alive_;
    const HWND hwnd = owner_hwnd_;
    const auto picked = WindowsFileDialogs::PickBundle(hwnd);
    if (!alive || !alive->load(std::memory_order_acquire)) {
      return;
    }
    if (!picked.has_value() || picked->empty()) {
      result->Success();
    } else {
      result->Success(flutter::EncodableValue(Utf8FromUtf16(picked->c_str())));
    }
    return;
  }

  if (method == "exportBundle") {
    const auto source_path = GetStringArg(args, "sourcePath");
    const auto suggested_name = GetStringArg(args, "suggestedName");
    if (!source_path.has_value() || source_path->empty()) {
      result->Success(flutter::EncodableValue(false));
      return;
    }
    std::wstring wsource = Utf16FromUtf8(*source_path);
    std::wstring wsuggested = Utf16FromUtf8(suggested_name.value_or("Tamalock"));
    std::vector<std::wstring> authorized_roots;
    if (!local_boxes_dir_.empty()) {
      authorized_roots.push_back(local_boxes_dir_);
    }
    if (const auto icloud_dir = DetectICloudDriveDir();
        icloud_dir.has_value()) {
      authorized_roots.push_back(*icloud_dir);
    }
    flutter::EncodableMap prefs;
    if (LoadPrefs(&prefs) == LoadStatus::kOk) {
      if (const auto synced = GetStringArg(&prefs, "pref.syncedFolderPath");
          synced.has_value() && !synced->empty()) {
        authorized_roots.push_back(Utf16FromUtf8(*synced));
      }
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
      result->Success(flutter::EncodableValue(false));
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
          work_source, work_dest, work_suggested, work_roots,
          &work_state->alive);
      work_state->PostResult(request_id, flutter::EncodableValue(ok));
    }).detach();
    return;
  }

  if (method == "shareDecryptedFiles") {
    std::vector<MemoryFileToSave> files;
    const auto* raw_files_val = LookupArg(args, "files");
    if (raw_files_val != nullptr) {
      if (const auto* raw_list =
              std::get_if<flutter::EncodableList>(raw_files_val)) {
        files.reserve(raw_list->size());
        for (const auto& item : *raw_list) {
          const auto* item_map = std::get_if<flutter::EncodableMap>(&item);
          if (item_map == nullptr) {
            continue;
          }
          const auto name = GetStringArg(item_map, "name");
          const auto* bytes_val = LookupArg(item_map, "bytes");
          const auto* bytes_vec =
              bytes_val != nullptr
                  ? std::get_if<std::vector<uint8_t>>(bytes_val)
                  : nullptr;
          if (name.has_value() && bytes_vec != nullptr) {
            MemoryFileToSave entry;
            entry.name = Utf16FromUtf8(*name);
            entry.bytes = *bytes_vec;
            files.push_back(std::move(entry));
          }
        }
      }
    }

    if (files.empty()) {
      result->Success(flutter::EncodableValue(false));
      return;
    }

    const auto alive = alive_;
    const HWND hwnd = owner_hwnd_;
    const std::optional<ShareDestination> destination =
        WindowsFileDialogs::PickShareDestinationForMemoryFiles(hwnd, files);
    if (!alive || !alive->load(std::memory_order_acquire)) {
      ZeroMemoryFiles(&files);
      return;
    }
    if (!destination.has_value() || destination->path.empty() ||
        !async_state_ || owner_hwnd_ == nullptr) {
      ZeroMemoryFiles(&files);
      result->Success(flutter::EncodableValue(false));
      return;
    }

    const uint64_t request_id = RegisterPendingResult(std::move(result));
    std::shared_ptr<AsyncWorkSharedState> state = async_state_;
    ShareDestination dest = *destination;
    std::thread([work_state = std::move(state), request_id,
                 work_dest = std::move(dest),
                 work_files = std::move(files)]() mutable {
      ScopedComMtaInit com;
      const bool ok = WindowsFileDialogs::WriteDecryptedFilesToDestination(
          work_dest, work_files, &work_state->alive);
      ZeroMemoryFiles(&work_files);
      work_state->PostResult(request_id, flutter::EncodableValue(ok));
    }).detach();
    return;
  }

  if (method == "shareStagedFiles") {
    std::vector<std::wstring> paths;
    const auto* raw_paths_val = LookupArg(args, "paths");
    if (raw_paths_val != nullptr) {
      if (const auto* raw_list =
              std::get_if<flutter::EncodableList>(raw_paths_val)) {
        paths.reserve(raw_list->size());
        for (const auto& item : *raw_list) {
          if (const auto* s = std::get_if<std::string>(&item)) {
            if (!s->empty()) {
              paths.push_back(Utf16FromUtf8(*s));
            }
          }
        }
      }
    }
    std::wstring cleanup_dir =
        Utf16FromUtf8(GetStringArg(args, "cleanupDirPath").value_or(""));

    if (paths.empty()) {
      if (cleanup_dir.empty() || !async_state_ || owner_hwnd_ == nullptr) {
        if (!cleanup_dir.empty()) {
          WindowsFileDialogs::CleanupShareTempDir(cleanup_dir);
        }
        result->Success(flutter::EncodableValue(false));
        return;
      }
      const uint64_t request_id = RegisterPendingResult(std::move(result));
      std::shared_ptr<AsyncWorkSharedState> state = async_state_;
      std::thread([work_state = std::move(state), request_id,
                   work_cleanup_dir = std::move(cleanup_dir)]() mutable {
        WindowsFileDialogs::CleanupShareTempDir(work_cleanup_dir);
        work_state->PostResult(request_id, flutter::EncodableValue(false));
      }).detach();
      return;
    }

    const auto alive = alive_;
    const HWND hwnd = owner_hwnd_;
    const std::optional<ShareDestination> destination =
        WindowsFileDialogs::PickShareDestinationForPaths(hwnd, paths,
                                                         cleanup_dir);
    if (!alive || !alive->load(std::memory_order_acquire)) {
      WindowsFileDialogs::CleanupShareTempDir(cleanup_dir);
      return;
    }
    if (!destination.has_value() || destination->path.empty() ||
        !async_state_ || owner_hwnd_ == nullptr) {
      if (cleanup_dir.empty() || !async_state_ || owner_hwnd_ == nullptr) {
        if (!cleanup_dir.empty()) {
          WindowsFileDialogs::CleanupShareTempDir(cleanup_dir);
        }
        result->Success(flutter::EncodableValue(false));
        return;
      }
      const uint64_t request_id = RegisterPendingResult(std::move(result));
      std::shared_ptr<AsyncWorkSharedState> state = async_state_;
      std::thread([work_state = std::move(state), request_id,
                   work_cleanup_dir = std::move(cleanup_dir)]() mutable {
        WindowsFileDialogs::CleanupShareTempDir(work_cleanup_dir);
        work_state->PostResult(request_id, flutter::EncodableValue(false));
      }).detach();
      return;
    }

    const uint64_t request_id = RegisterPendingResult(std::move(result));
    std::shared_ptr<AsyncWorkSharedState> state = async_state_;
    ShareDestination dest = *destination;
    std::thread([work_state = std::move(state), request_id,
                 work_dest = std::move(dest), work_paths = std::move(paths),
                 work_cleanup_dir = std::move(cleanup_dir)]() mutable {
      ScopedComMtaInit com;
      const bool ok = WindowsFileDialogs::CopyStagedFilesToDestination(
          work_dest, work_paths, work_cleanup_dir, &work_state->alive);
      work_state->PostResult(request_id, flutter::EncodableValue(ok));
    }).detach();
    return;
  }

  if (method == "updateNowPlaying") {
    NowPlayingInfo info;
    info.title = GetStringArg(args, "title").value_or("Tamalock");
    info.artist = GetStringArg(args, "artist").value_or("");
    info.duration_seconds = GetDoubleArg(args, "durationSeconds").value_or(0.0);
    info.position_seconds = GetDoubleArg(args, "positionSeconds").value_or(0.0);
    info.is_playing = GetBoolArg(args, "isPlaying").value_or(false);
    info.playback_rate = GetDoubleArg(args, "playbackRate").value_or(1.0);
    const auto* artwork_val = LookupArg(args, "artworkBytes");
    if (artwork_val != nullptr) {
      if (const auto* artwork_vec =
              std::get_if<std::vector<uint8_t>>(artwork_val)) {
        info.artwork_bytes = *artwork_vec;
      }
    }
    if (smtc_bridge_) {
      smtc_bridge_->UpdateNowPlaying(info);
    }
    result->Success();
    return;
  }

  if (method == "clearNowPlaying") {
    if (smtc_bridge_) {
      smtc_bridge_->ClearNowPlaying();
    }
    result->Success();
    return;
  }

  // Clean no-op / unsupported methods matching TamalockPlatformBridge contract:
  if (method == "syncDomains" || method == "syncSessionUnlock" ||
      method == "setPageContextMenus" || method == "visionDismissOverlay" ||
      method == "pdfClose" || method == "closeComicSession") {
    result->Success();
    return;
  }

  if (method == "syncSessionLock" || method == "syncSessionLockAll") {
    const std::string lock_box_id =
        (method == "syncSessionLock") ? GetStringArg(args, "boxId").value_or("")
                                      : "";
    if (on_session_lock_) {
      on_session_lock_(lock_box_id);
    }
    WindowsFileDialogs::SweepStaleShareTempDirs(
        /*include_drag_dirs=*/lock_box_id.empty());
    if (smtc_bridge_) {
      smtc_bridge_->ClearNowPlaying();
    }
    result->Success();
    return;
  }

  if (method == "listUnlockedSessionBoxIds" || method == "pdfOpenFromBytes" ||
      method == "pdfRenderPage") {
    result->Success();
    return;
  }

  if (method == "openComicSession" || method == "readComicPage") {
    result->NotImplemented();
    return;
  }

  if (method == "pickPhotos") {
    result->Success(flutter::EncodableValue(flutter::EncodableList()));
    return;
  }

  if (method == "deletePhotoAssets" || method == "visionIsSupported" ||
      method == "showDictionaryLookup") {
    result->Success(flutter::EncodableValue(false));
    return;
  }

  if (method == "visionPresentOverlay") {
    result->Success(flutter::EncodableValue(std::string("unsupported")));
    return;
  }

  if (method == "visionDetectCapabilities") {
    flutter::EncodableMap caps;
    caps[flutter::EncodableValue("hasSubject")] =
        flutter::EncodableValue(false);
    caps[flutter::EncodableValue("hasText")] = flutter::EncodableValue(false);
    result->Success(flutter::EncodableValue(std::move(caps)));
    return;
  }

  result->NotImplemented();
}

}  // namespace tamalock
