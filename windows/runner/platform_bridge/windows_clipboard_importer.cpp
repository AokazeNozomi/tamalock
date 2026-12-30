#include "windows_clipboard_importer.h"

#pragma warning(push)
#pragma warning(disable : 4201)
#include <objbase.h>
#include <objidl.h>
#include <shellapi.h>
#include <wincodec.h>
#pragma warning(pop)

#include <algorithm>
#include <cstring>
#include <cwchar>
#include <limits>
#include <utility>

#include "../utils.h"
#include "windows_com_helpers.h"
#include "windows_path_guard.h"

namespace tamalock {
namespace {

constexpr size_t kMaxClipboardFiles = 512;
constexpr size_t kMaxClipboardImageBytes = 64U * 1024U * 1024U;
constexpr DWORD kBiAlphaBitfields = 6U;
constexpr uint64_t kMaxWicDecodePixels = 40000000ULL;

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
  WindowsPathGuard::ZeroizeBytes(out_bytes);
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
  WindowsPathGuard::ZeroizeBytes(out_bmp);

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

bool HasPngSignature(const std::vector<uint8_t>& bytes) {
  static constexpr uint8_t kPngSig[8] = {0x89, 0x50, 0x4E, 0x47,
                                         0x0D, 0x0A, 0x1A, 0x0A};
  return bytes.size() >= sizeof(kPngSig) &&
         std::memcmp(bytes.data(), kPngSig, sizeof(kPngSig)) == 0;
}

bool EncodeBmpStreamToPng(const std::vector<uint8_t>& bmp_bytes,
                          std::vector<uint8_t>* out_png) {
  if (out_png == nullptr || bmp_bytes.empty() ||
      bmp_bytes.size() >
          static_cast<size_t>(std::numeric_limits<DWORD>::max())) {
    return false;
  }
  WindowsPathGuard::ZeroizeBytes(out_png);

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
      if (stream == nullptr) {
        return;
      }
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
      WindowsPathGuard::ZeroizeBytes(out_png);
      return false;
    }
    total_read += static_cast<size_t>(read_now);
  }
  return true;
}

bool StageAndInspectPngBytes(const std::wstring& dir,
                             const std::wstring& display_name,
                             const std::vector<uint8_t>& png_bytes,
                             const std::atomic<bool>* alive,
                             StagedFileMetadata* out_meta) {
  if (dir.empty() || png_bytes.empty() || out_meta == nullptr) {
    return false;
  }
  // Use an opaque <uuid>.png filename on disk; keep the human-readable name
  // strictly in memory metadata.
  const std::wstring opaque_path =
      WindowsPathGuard::CreateOpaqueStagingFilePath(dir, L"png");
  if (opaque_path.empty() ||
      !WindowsPathGuard::WriteFileStrictNewNoReparse(
          opaque_path, png_bytes.data(), png_bytes.size())) {
    return false;
  }
  if (alive != nullptr && !alive->load(std::memory_order_acquire)) {
    return false;
  }
  StagedFileMetadata meta = WindowsMediaMetadata::InspectFile(opaque_path);
  meta.name = Utf8FromUtf16(display_name.c_str());
  meta.delete_after_import = true;
  *out_meta = std::move(meta);
  return true;
}

}  // namespace

ClipboardPayload::~ClipboardPayload() {
  WindowsPathGuard::ZeroizeBytes(&bytes);
}

ClipboardPayload::ClipboardPayload(ClipboardPayload&& other) noexcept
    : kind(other.kind),
      paths(std::move(other.paths)),
      bytes(std::move(other.bytes)) {
  other.kind = Kind::kNone;
}

ClipboardPayload& ClipboardPayload::operator=(
    ClipboardPayload&& other) noexcept {
  if (this != &other) {
    WindowsPathGuard::ZeroizeBytes(&bytes);
    kind = other.kind;
    paths = std::move(other.paths);
    bytes = std::move(other.bytes);
    other.kind = Kind::kNone;
  }
  return *this;
}

ClipboardPayload WindowsClipboardImporter::CaptureFromClipboard(
    HWND owner_hwnd) {
  ClipboardPayload payload;
  if (owner_hwnd == nullptr) {
    return payload;
  }

  ScopedClipboard clipboard(owner_hwnd);
  if (!clipboard.is_open()) {
    return payload;
  }

  if (::IsClipboardFormatAvailable(CF_HDROP) != FALSE) {
    HANDLE raw = ::GetClipboardData(CF_HDROP);
    if (raw != nullptr) {
      HDROP hdrop = reinterpret_cast<HDROP>(raw);
      const UINT count = ::DragQueryFileW(hdrop, 0xFFFFFFFFU, nullptr, 0);
      for (UINT i = 0; i < count && payload.paths.size() < kMaxClipboardFiles;
           ++i) {
        const UINT len = ::DragQueryFileW(hdrop, i, nullptr, 0);
        if (len == 0 || len >= 32768U) {
          continue;
        }
        std::wstring path(static_cast<size_t>(len) + 1U, L'\0');
        const UINT copied = ::DragQueryFileW(hdrop, i, path.data(), len + 1U);
        if (copied > 0) {
          path.resize(static_cast<size_t>(copied));
          payload.paths.push_back(std::move(path));
        }
      }
      if (!payload.paths.empty()) {
        payload.kind = ClipboardPayload::Kind::kFiles;
      }
    }
  }

  if (payload.kind == ClipboardPayload::Kind::kNone) {
    const UINT png_fmt = ::RegisterClipboardFormatW(L"PNG");
    if (png_fmt != 0 && ::IsClipboardFormatAvailable(png_fmt) != FALSE &&
        ReadClipboardHGlobalBytes(png_fmt, 8U, kMaxClipboardImageBytes,
                                  &payload.bytes)) {
      if (HasPngSignature(payload.bytes)) {
        payload.kind = ClipboardPayload::Kind::kPngBytes;
      } else {
        WindowsPathGuard::ZeroizeBytes(&payload.bytes);
      }
    }
  }

  if (payload.kind == ClipboardPayload::Kind::kNone) {
    if (::IsClipboardFormatAvailable(CF_DIBV5) != FALSE &&
        ReadClipboardHGlobalBytes(CF_DIBV5, sizeof(BITMAPINFOHEADER),
                                  kMaxClipboardImageBytes, &payload.bytes)) {
      payload.kind = ClipboardPayload::Kind::kDibBytes;
    } else if (::IsClipboardFormatAvailable(CF_DIB) != FALSE &&
               ReadClipboardHGlobalBytes(CF_DIB, sizeof(BITMAPINFOHEADER),
                                         kMaxClipboardImageBytes,
                                         &payload.bytes)) {
      payload.kind = ClipboardPayload::Kind::kDibBytes;
    }
  }

  if (payload.kind == ClipboardPayload::Kind::kNone) {
    WindowsPathGuard::ZeroizeBytes(&payload.bytes);
  }
  return payload;
}

std::vector<StagedFileMetadata>
WindowsClipboardImporter::MaterializeAndInspect(
    ClipboardPayload payload,
    const std::atomic<bool>* alive) {
  WindowsPathGuard::ScopedZeroizeVector zero_payload_bytes(&payload.bytes);
  std::vector<StagedFileMetadata> results;

  if (alive != nullptr && !alive->load(std::memory_order_acquire)) {
    return results;
  }

  if (payload.kind == ClipboardPayload::Kind::kFiles) {
    results.reserve(payload.paths.size());
    for (const auto& path : payload.paths) {
      if (alive != nullptr && !alive->load(std::memory_order_acquire)) {
        results.clear();
        return results;
      }
      const DWORD attrs = ::GetFileAttributesW(path.c_str());
      if (attrs == INVALID_FILE_ATTRIBUTES ||
          (attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
          (attrs & FILE_ATTRIBUTE_DIRECTORY) != 0) {
        continue;
      }
      StagedFileMetadata meta = WindowsMediaMetadata::InspectFile(path);
      meta.delete_after_import = false;
      results.push_back(std::move(meta));
    }
    return results;
  }

  if (payload.kind == ClipboardPayload::Kind::kPngBytes) {
    const std::wstring dir = WindowsPathGuard::CreatePrivateImportStagingDir();
    if (!dir.empty()) {
      const std::wstring display_name =
          L"Pasted_" + FormatClipboardTimestamp() + L".png";
      StagedFileMetadata meta;
      const bool ok = StageAndInspectPngBytes(dir, display_name, payload.bytes,
                                              alive, &meta);
      WindowsPathGuard::ZeroizeBytes(&payload.bytes);
      if (ok) {
        results.push_back(std::move(meta));
      } else {
        WindowsPathGuard::DeleteDirectoryRecursive(dir);
      }
    }
    return results;
  }

  if (payload.kind == ClipboardPayload::Kind::kDibBytes) {
    std::vector<uint8_t> bmp_bytes;
    WindowsPathGuard::ScopedZeroizeVector zero_bmp(&bmp_bytes);
    const bool built_bmp = BuildBmpFromDib(payload.bytes, &bmp_bytes);
    WindowsPathGuard::ZeroizeBytes(&payload.bytes);
    if (!built_bmp) {
      return results;
    }

    const std::wstring dir = WindowsPathGuard::CreatePrivateImportStagingDir();
    if (dir.empty()) {
      return results;
    }

    std::vector<uint8_t> png_bytes;
    WindowsPathGuard::ScopedZeroizeVector zero_png(&png_bytes);
    const bool encoded = EncodeBmpStreamToPng(bmp_bytes, &png_bytes) &&
                         !png_bytes.empty() &&
                         png_bytes.size() <= kMaxClipboardImageBytes;
    WindowsPathGuard::ZeroizeBytes(&bmp_bytes);

    if (!encoded) {
      WindowsPathGuard::DeleteDirectoryRecursive(dir);
      return results;
    }

    const std::wstring display_name =
        L"Pasted_" + FormatClipboardTimestamp() + L".png";
    StagedFileMetadata meta;
    const bool ok =
        StageAndInspectPngBytes(dir, display_name, png_bytes, alive, &meta);
    WindowsPathGuard::ZeroizeBytes(&png_bytes);
    if (ok) {
      results.push_back(std::move(meta));
    } else {
      WindowsPathGuard::DeleteDirectoryRecursive(dir);
    }
  }

  return results;
}

}  // namespace tamalock
