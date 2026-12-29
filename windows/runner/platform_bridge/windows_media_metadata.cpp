#include "windows_media_metadata.h"
#include "windows_com_helpers.h"

#pragma warning(push)
#pragma warning(disable : 4201)
#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <objbase.h>
#include <objidl.h>
#include <oleauto.h>
#include <propsys.h>
#include <propvarutil.h>
#include <shlwapi.h>
#include <wincodec.h>
#pragma warning(pop)

#include <algorithm>
#include <cmath>
#include <cwctype>
#include <limits>
#include <utility>

#include "../utils.h"

namespace tamalock {
namespace {

constexpr UINT kMaxThumbnailDim = 512;

class ScopedMfSession {
 public:
  ScopedMfSession() {
    started_ = SUCCEEDED(::MFStartup(MF_VERSION, MFSTARTUP_NOSOCKET));
  }
  ~ScopedMfSession() {
    if (started_) {
      ::MFShutdown();
    }
  }

  ScopedMfSession(const ScopedMfSession&) = delete;
  ScopedMfSession& operator=(const ScopedMfSession&) = delete;

  bool started() const { return started_; }

 private:
  bool started_ = false;
};

std::wstring ToLowerExtension(const std::wstring& file_name) {
  const size_t dot = file_name.find_last_of(L'.');
  if (dot == std::wstring::npos || dot + 1 >= file_name.size()) {
    return std::wstring();
  }
  std::wstring ext = file_name.substr(dot + 1);
  for (wchar_t& ch : ext) {
    ch = static_cast<wchar_t>(std::towlower(ch));
  }
  return ext;
}

std::wstring ExtractFileName(const std::wstring& path) {
  const size_t sep = path.find_last_of(L"\\/");
  if (sep == std::wstring::npos) {
    return path;
  }
  return path.substr(sep + 1);
}

bool EncodeWicSourceToJpeg(IWICImagingFactory* factory,
                           IWICBitmapSource* source,
                           UINT src_width,
                           UINT src_height,
                           std::vector<uint8_t>* out_jpeg) {
  if (factory == nullptr || source == nullptr || src_width == 0 ||
      src_height == 0 || out_jpeg == nullptr) {
    return false;
  }

  UINT dst_width = src_width;
  UINT dst_height = src_height;
  if (src_width > kMaxThumbnailDim || src_height > kMaxThumbnailDim) {
    const double scale =
        static_cast<double>(kMaxThumbnailDim) /
        static_cast<double>(std::max(src_width, src_height));
    dst_width = std::max<UINT>(
        1U, static_cast<UINT>(std::lround(static_cast<double>(src_width) * scale)));
    dst_height = std::max<UINT>(
        1U,
        static_cast<UINT>(std::lround(static_cast<double>(src_height) * scale)));
  }

  ComPtr<IWICBitmapScaler> scaler;
  IWICBitmapSource* encode_input = source;
  if (dst_width != src_width || dst_height != src_height) {
    if (SUCCEEDED(factory->CreateBitmapScaler(scaler.Put())) &&
        SUCCEEDED(scaler->Initialize(source, dst_width, dst_height,
                                     WICBitmapInterpolationModeFant))) {
      encode_input = scaler.Get();
    } else {
      dst_width = src_width;
      dst_height = src_height;
    }
  }

  ComPtr<IWICFormatConverter> converter;
  if (FAILED(factory->CreateFormatConverter(converter.Put()))) {
    return false;
  }
  if (FAILED(converter->Initialize(encode_input, GUID_WICPixelFormat24bppBGR,
                                   WICBitmapDitherTypeNone, nullptr, 0.0,
                                   WICBitmapPaletteTypeCustom))) {
    return false;
  }

  ComPtr<IStream> mem_stream;
  if (FAILED(::CreateStreamOnHGlobal(nullptr, TRUE, mem_stream.Put()))) {
    return false;
  }

  ComPtr<IWICBitmapEncoder> encoder;
  if (FAILED(factory->CreateEncoder(GUID_ContainerFormatJpeg, nullptr,
                                    encoder.Put()))) {
    return false;
  }
  if (FAILED(encoder->Initialize(mem_stream.Get(),
                                 WICBitmapEncoderNoCache))) {
    return false;
  }

  ComPtr<IWICBitmapFrameEncode> frame_encode;
  ComPtr<IPropertyBag2> props;
  if (FAILED(encoder->CreateNewFrame(frame_encode.Put(), props.Put()))) {
    return false;
  }

  if (props) {
    PROPBAG2 option{};
    option.pstrName = const_cast<LPOLESTR>(L"ImageQuality");
    VARIANT quality_var{};
    ::VariantInit(&quality_var);
    quality_var.vt = VT_R4;
    quality_var.fltVal = 0.80f;
    props->Write(1, &option, &quality_var);
    ::VariantClear(&quality_var);
  }

  if (FAILED(frame_encode->Initialize(props.Get()))) {
    return false;
  }
  if (FAILED(frame_encode->SetSize(dst_width, dst_height))) {
    return false;
  }
  WICPixelFormatGUID pixel_format = GUID_WICPixelFormat24bppBGR;
  if (FAILED(frame_encode->SetPixelFormat(&pixel_format))) {
    return false;
  }
  if (FAILED(frame_encode->WriteSource(converter.Get(), nullptr))) {
    return false;
  }
  if (FAILED(frame_encode->Commit())) {
    return false;
  }
  if (FAILED(encoder->Commit())) {
    return false;
  }

  STATSTG stat{};
  if (FAILED(mem_stream->Stat(&stat, STATFLAG_NONAME))) {
    return false;
  }
  const ULONGLONG byte_count = stat.cbSize.QuadPart;
  if (byte_count == 0 || byte_count > (16ULL * 1024ULL * 1024ULL)) {
    return false;
  }

  LARGE_INTEGER zero{};
  if (FAILED(mem_stream->Seek(zero, STREAM_SEEK_SET, nullptr))) {
    return false;
  }

  out_jpeg->resize(static_cast<size_t>(byte_count));
  ULONG bytes_read = 0;
  if (FAILED(mem_stream->Read(out_jpeg->data(),
                              static_cast<ULONG>(byte_count), &bytes_read)) ||
      bytes_read == 0) {
    out_jpeg->clear();
    return false;
  }
  out_jpeg->resize(static_cast<size_t>(bytes_read));
  return true;
}

USHORT ReadWicExifOrientation(IWICBitmapFrameDecode* frame) {
  if (frame == nullptr) {
    return 1;
  }
  ComPtr<IWICMetadataQueryReader> reader;
  if (FAILED(frame->GetMetadataQueryReader(reader.Put())) || !reader) {
    return 1;
  }
  static constexpr const wchar_t* kQueries[] = {
      L"/app1/ifd/{ushort=274}",
      L"/ifd/{ushort=274}",
      L"System.Photo.Orientation",
  };
  for (const wchar_t* query : kQueries) {
    PROPVARIANT value{};
    ::PropVariantInit(&value);
    const HRESULT hr = reader->GetMetadataByName(query, &value);
    USHORT orientation = 1;
    bool found = false;
    if (SUCCEEDED(hr)) {
      switch (value.vt) {
        case VT_UI2:
          orientation = value.uiVal;
          found = true;
          break;
        case VT_UI1:
          orientation = value.bVal;
          found = true;
          break;
        case VT_UI4:
          if (value.ulVal >= 1 && value.ulVal <= 8) {
            orientation = static_cast<USHORT>(value.ulVal);
            found = true;
          }
          break;
        case VT_I2:
          if (value.iVal >= 1 && value.iVal <= 8) {
            orientation = static_cast<USHORT>(value.iVal);
            found = true;
          }
          break;
        case VT_I4:
          if (value.lVal >= 1 && value.lVal <= 8) {
            orientation = static_cast<USHORT>(value.lVal);
            found = true;
          }
          break;
        default:
          break;
      }
    }
    ::PropVariantClear(&value);
    if (found && orientation >= 1 && orientation <= 8) {
      return orientation;
    }
  }
  return 1;
}

WICBitmapTransformOptions ExifOrientationToWicTransform(USHORT orientation) {
  // IWICBitmapFlipRotator applies flips BEFORE rotations, so:
  //   EXIF 5 (transpose):  FlipH then Rotate270 CW
  //   EXIF 7 (transverse): FlipH then Rotate90 CW
  switch (orientation) {
    case 2:
      return WICBitmapTransformFlipHorizontal;
    case 3:
      return WICBitmapTransformRotate180;
    case 4:
      return WICBitmapTransformFlipVertical;
    case 5:
      return static_cast<WICBitmapTransformOptions>(
          WICBitmapTransformRotate270 | WICBitmapTransformFlipHorizontal);
    case 6:
      return WICBitmapTransformRotate90;
    case 7:
      return static_cast<WICBitmapTransformOptions>(
          WICBitmapTransformRotate90 | WICBitmapTransformFlipHorizontal);
    case 8:
      return WICBitmapTransformRotate270;
    default:
      return WICBitmapTransformRotate0;
  }
}

void ExtractPhotoMetadataWic(const std::wstring& file_path,
                             StagedFileMetadata* meta) {
  ComPtr<IWICImagingFactory> factory;
  if (FAILED(::CoCreateInstance(CLSID_WICImagingFactory, nullptr,
                                CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(factory.Put())))) {
    return;
  }

  ComPtr<IWICBitmapDecoder> decoder;
  if (FAILED(factory->CreateDecoderFromFilename(
          file_path.c_str(), nullptr, GENERIC_READ,
          WICDecodeMetadataCacheOnDemand, decoder.Put()))) {
    return;
  }

  ComPtr<IWICBitmapFrameDecode> frame;
  if (FAILED(decoder->GetFrame(0, frame.Put()))) {
    return;
  }

  UINT width = 0;
  UINT height = 0;
  if (SUCCEEDED(frame->GetSize(&width, &height)) && width > 0 && height > 0) {
    const USHORT orientation = ReadWicExifOrientation(frame.Get());
    const WICBitmapTransformOptions transform =
        ExifOrientationToWicTransform(orientation);
    const bool swaps_axes = orientation == 5 || orientation == 6 ||
                            orientation == 7 || orientation == 8;
    const UINT oriented_width = swaps_axes ? height : width;
    const UINT oriented_height = swaps_axes ? width : height;

    constexpr uint64_t kMaxWicDecodePixels = 40000000ULL;
    if (oriented_width <=
            static_cast<UINT>(std::numeric_limits<int32_t>::max()) &&
        oriented_height <=
            static_cast<UINT>(std::numeric_limits<int32_t>::max())) {
      meta->width = static_cast<int32_t>(oriented_width);
      meta->height = static_cast<int32_t>(oriented_height);
    }
    if (static_cast<uint64_t>(width) <=
        kMaxWicDecodePixels / static_cast<uint64_t>(height)) {
      ComPtr<IWICBitmapFlipRotator> rotator;
      IWICBitmapSource* source = frame.Get();
      UINT encode_width = width;
      UINT encode_height = height;
      if (transform != WICBitmapTransformRotate0 &&
          SUCCEEDED(factory->CreateBitmapFlipRotator(rotator.Put())) &&
          SUCCEEDED(rotator->Initialize(frame.Get(), transform))) {
        source = rotator.Get();
        encode_width = oriented_width;
        encode_height = oriented_height;
        UINT rot_w = 0;
        UINT rot_h = 0;
        if (SUCCEEDED(rotator->GetSize(&rot_w, &rot_h)) && rot_w > 0 &&
            rot_h > 0) {
          encode_width = rot_w;
          encode_height = rot_h;
        }
      }
      EncodeWicSourceToJpeg(factory.Get(), source, encode_width, encode_height,
                            &meta->thumbnail_bytes);
    }
  }
}

void ExtractMediaMetadataMf(const std::wstring& file_path,
                            bool extract_video_frame,
                            StagedFileMetadata* meta) {
  ScopedMfSession mf;
  if (!mf.started()) {
    return;
  }

  ComPtr<IMFAttributes> reader_attrs;
  if (extract_video_frame &&
      SUCCEEDED(::MFCreateAttributes(reader_attrs.Put(), 1))) {
    reader_attrs->SetUINT32(MF_SOURCE_READER_ENABLE_VIDEO_PROCESSING, TRUE);
  }

  ComPtr<IMFSourceReader> reader;
  if (FAILED(::MFCreateSourceReaderFromURL(file_path.c_str(),
                                           reader_attrs.Get(),
                                           reader.Put()))) {
    return;
  }

  // Extract duration from presentation descriptor (100-ns ticks).
  PROPVARIANT duration_prop{};
  ::PropVariantInit(&duration_prop);
  LONGLONG duration_hns = 0;
  if (SUCCEEDED(reader->GetPresentationAttribute(
          static_cast<DWORD>(MF_SOURCE_READER_MEDIASOURCE), MF_PD_DURATION,
          &duration_prop))) {
    if (duration_prop.vt == VT_UI8 && duration_prop.uhVal.QuadPart > 0) {
      duration_hns = static_cast<LONGLONG>(duration_prop.uhVal.QuadPart);
    } else if (duration_prop.vt == VT_I8 && duration_prop.hVal.QuadPart > 0) {
      duration_hns = duration_prop.hVal.QuadPart;
    }
    ::PropVariantClear(&duration_prop);
  }
  if (duration_hns > 0) {
    meta->duration_seconds = static_cast<double>(duration_hns) / 10000000.0;
  }

  if (!extract_video_frame) {
    return;
  }

  // Query native video dimensions.
  UINT32 frame_width = 0;
  UINT32 frame_height = 0;
  ComPtr<IMFMediaType> native_type;
  if (SUCCEEDED(reader->GetNativeMediaType(
          static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM), 0,
          native_type.Put()))) {
    if (SUCCEEDED(::MFGetAttributeSize(native_type.Get(), MF_MT_FRAME_SIZE,
                                       &frame_width, &frame_height)) &&
        frame_width > 0 && frame_height > 0) {
      meta->width = static_cast<int32_t>(frame_width);
      meta->height = static_cast<int32_t>(frame_height);
    }
  }

  // Configure RGB32 output for thumbnail capture.
  ComPtr<IMFMediaType> rgb_type;
  if (FAILED(::MFCreateMediaType(rgb_type.Put())) ||
      FAILED(rgb_type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video)) ||
      FAILED(rgb_type->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_RGB32)) ||
      FAILED(reader->SetCurrentMediaType(
          static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM), nullptr,
          rgb_type.Get()))) {
    return;
  }

  ComPtr<IMFMediaType> current_type;
  if (SUCCEEDED(reader->GetCurrentMediaType(
          static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM),
          current_type.Put()))) {
    UINT32 cw = 0;
    UINT32 ch = 0;
    if (SUCCEEDED(::MFGetAttributeSize(current_type.Get(), MF_MT_FRAME_SIZE,
                                       &cw, &ch)) &&
        cw > 0 && ch > 0) {
      frame_width = cw;
      frame_height = ch;
      if (!meta->width.has_value()) {
        meta->width = static_cast<int32_t>(cw);
        meta->height = static_cast<int32_t>(ch);
      }
    }
  }

  if (frame_width == 0 || frame_height == 0) {
    return;
  }

  auto seek_to = [&reader](LONGLONG pos_hns) {
    PROPVARIANT seek_prop{};
    ::PropVariantInit(&seek_prop);
    seek_prop.vt = VT_I8;
    seek_prop.hVal.QuadPart = pos_hns;
    reader->SetCurrentPosition(GUID_NULL, seek_prop);
    ::PropVariantClear(&seek_prop);
  };

  auto read_first_sample = [&reader](ComPtr<IMFSample>* out_sample) {
    for (int attempt = 0; attempt < 8; ++attempt) {
      DWORD stream_flags = 0;
      ComPtr<IMFSample> candidate;
      const HRESULT hr = reader->ReadSample(
          static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM), 0, nullptr,
          &stream_flags, nullptr, candidate.Put());
      if (FAILED(hr) || (stream_flags & MF_SOURCE_READERF_ENDOFSTREAM) != 0) {
        break;
      }
      if (candidate) {
        *out_sample = std::move(candidate);
        return;
      }
    }
  };

  // Seek to ~10% into the clip (capped at 1 second) for a representative frame;
  // fall back to position 0 if seeking hits ENDOFSTREAM or yields no sample.
  ComPtr<IMFSample> sample;
  if (duration_hns > 0) {
    const LONGLONG seek_hns = std::min<LONGLONG>(10000000LL, duration_hns / 10);
    seek_to(seek_hns);
    read_first_sample(&sample);
    if (!sample && seek_hns > 0) {
      seek_to(0LL);
      read_first_sample(&sample);
    }
  } else {
    read_first_sample(&sample);
  }

  if (!sample) {
    return;
  }

  ComPtr<IMFMediaBuffer> buffer;
  if (FAILED(sample->ConvertToContiguousBuffer(buffer.Put()))) {
    return;
  }

  BYTE* raw_data = nullptr;
  DWORD max_len = 0;
  DWORD cur_len = 0;
  if (FAILED(buffer->Lock(&raw_data, &max_len, &cur_len)) ||
      raw_data == nullptr) {
    return;
  }

  // Determine row stride (may be negative for bottom-up RGB32 frames).
  // Widen arithmetic to int64_t / size_t and cap frame allocation at 64 MiB.
  constexpr size_t kMaxVideoFrameBytes = 64U * 1024U * 1024U;
  int64_t stride = static_cast<int64_t>(frame_width) * 4LL;
  if (current_type) {
    UINT32 raw_stride = 0;
    if (SUCCEEDED(current_type->GetUINT32(MF_MT_DEFAULT_STRIDE, &raw_stride))) {
      stride = static_cast<int64_t>(static_cast<int32_t>(raw_stride));
    }
  }
  const int64_t abs_stride_i64 = stride < 0 ? -stride : stride;
  const int64_t min_stride_i64 = static_cast<int64_t>(frame_width) * 4LL;

  size_t abs_stride = 0;
  size_t required_bytes = 0;
  bool valid_frame = false;
  if (abs_stride_i64 >= min_stride_i64 &&
      abs_stride_i64 <= static_cast<int64_t>(kMaxVideoFrameBytes) &&
      static_cast<size_t>(abs_stride_i64) <=
          kMaxVideoFrameBytes / static_cast<size_t>(frame_height)) {
    abs_stride = static_cast<size_t>(abs_stride_i64);
    required_bytes = abs_stride * static_cast<size_t>(frame_height);
    valid_frame = required_bytes > 0 && required_bytes <= kMaxVideoFrameBytes &&
                  required_bytes <= static_cast<size_t>(cur_len);
  }

  std::vector<BYTE> top_down_pixels;
  const BYTE* pixel_ptr = raw_data;
  if (valid_frame && stride < 0) {
    top_down_pixels.resize(required_bytes);
    for (UINT y = 0; y < frame_height; ++y) {
      const BYTE* src_row =
          raw_data + static_cast<size_t>(frame_height - 1U - y) * abs_stride;
      BYTE* dst_row = top_down_pixels.data() + static_cast<size_t>(y) * abs_stride;
      std::copy(src_row, src_row + abs_stride, dst_row);
    }
    pixel_ptr = top_down_pixels.data();
  }

  if (valid_frame) {
    ComPtr<IWICImagingFactory> factory;
    if (SUCCEEDED(::CoCreateInstance(CLSID_WICImagingFactory, nullptr,
                                     CLSCTX_INPROC_SERVER,
                                     IID_PPV_ARGS(factory.Put())))) {
      ComPtr<IWICBitmap> wic_bitmap;
      if (SUCCEEDED(factory->CreateBitmapFromMemory(
              frame_width, frame_height, GUID_WICPixelFormat32bppBGR,
              static_cast<UINT>(abs_stride), static_cast<UINT>(required_bytes),
              const_cast<BYTE*>(pixel_ptr), wic_bitmap.Put()))) {
        EncodeWicSourceToJpeg(factory.Get(), wic_bitmap.Get(), frame_width,
                              frame_height, &meta->thumbnail_bytes);
      }
    }
  }

  buffer->Unlock();
}

}  // namespace

void WindowsMediaMetadata::ClassifyFileName(const std::wstring& file_name,
                                            std::string* out_kind,
                                            std::string* out_mime_type) {
  const std::wstring ext = ToLowerExtension(file_name);

  // Photos
  if (ext == L"jpg" || ext == L"jpeg") {
    *out_kind = "photo";
    *out_mime_type = "image/jpeg";
    return;
  }
  if (ext == L"png") {
    *out_kind = "photo";
    *out_mime_type = "image/png";
    return;
  }
  if (ext == L"webp") {
    *out_kind = "photo";
    *out_mime_type = "image/webp";
    return;
  }
  if (ext == L"gif") {
    *out_kind = "photo";
    *out_mime_type = "image/gif";
    return;
  }
  if (ext == L"heic" || ext == L"heif") {
    *out_kind = "photo";
    *out_mime_type = "image/heic";
    return;
  }
  if (ext == L"bmp") {
    *out_kind = "photo";
    *out_mime_type = "image/bmp";
    return;
  }
  if (ext == L"tif" || ext == L"tiff") {
    *out_kind = "photo";
    *out_mime_type = "image/tiff";
    return;
  }
  if (ext == L"avif") {
    *out_kind = "photo";
    *out_mime_type = "image/avif";
    return;
  }

  // Videos
  if (ext == L"mp4" || ext == L"m4v") {
    *out_kind = "video";
    *out_mime_type = "video/mp4";
    return;
  }
  if (ext == L"mov") {
    *out_kind = "video";
    *out_mime_type = "video/quicktime";
    return;
  }
  if (ext == L"mkv") {
    *out_kind = "video";
    *out_mime_type = "video/x-matroska";
    return;
  }
  if (ext == L"webm") {
    *out_kind = "video";
    *out_mime_type = "video/webm";
    return;
  }
  if (ext == L"avi") {
    *out_kind = "video";
    *out_mime_type = "video/x-msvideo";
    return;
  }
  if (ext == L"wmv") {
    *out_kind = "video";
    *out_mime_type = "video/x-ms-wmv";
    return;
  }
  if (ext == L"ts" || ext == L"m2ts") {
    *out_kind = "video";
    *out_mime_type = "video/mp2t";
    return;
  }
  if (ext == L"flv") {
    *out_kind = "video";
    *out_mime_type = "video/x-flv";
    return;
  }

  // Audio
  if (ext == L"mp3") {
    *out_kind = "audio";
    *out_mime_type = "audio/mpeg";
    return;
  }
  if (ext == L"m4a" || ext == L"aac") {
    *out_kind = "audio";
    *out_mime_type = "audio/mp4";
    return;
  }
  if (ext == L"flac") {
    *out_kind = "audio";
    *out_mime_type = "audio/flac";
    return;
  }
  if (ext == L"wav") {
    *out_kind = "audio";
    *out_mime_type = "audio/wav";
    return;
  }
  if (ext == L"ogg" || ext == L"opus") {
    *out_kind = "audio";
    *out_mime_type = "audio/ogg";
    return;
  }
  if (ext == L"wma") {
    *out_kind = "audio";
    *out_mime_type = "audio/x-ms-wma";
    return;
  }
  if (ext == L"aif" || ext == L"aiff") {
    *out_kind = "audio";
    *out_mime_type = "audio/aiff";
    return;
  }

  // Comics & PDFs
  if (ext == L"cbz") {
    *out_kind = "comic";
    *out_mime_type = "application/vnd.comicbook+zip";
    return;
  }
  if (ext == L"cbr") {
    *out_kind = "comic";
    *out_mime_type = "application/vnd.comicbook-rar";
    return;
  }
  if (ext == L"cb7") {
    *out_kind = "comic";
    *out_mime_type = "application/x-cb7";
    return;
  }
  if (ext == L"pdf") {
    *out_kind = "comic";
    *out_mime_type = "application/pdf";
    return;
  }

  // Generic files
  *out_kind = "file";
  if (ext == L"cbt") {
    *out_mime_type = "application/x-cbt";
  } else if (ext == L"epub") {
    *out_mime_type = "application/epub+zip";
  } else if (ext == L"txt") {
    *out_mime_type = "text/plain";
  } else if (ext == L"json") {
    *out_mime_type = "application/json";
  } else if (ext == L"zip") {
    *out_mime_type = "application/zip";
  } else if (ext == L"srt") {
    *out_mime_type = "application/x-subrip";
  } else if (ext == L"vtt") {
    *out_mime_type = "text/vtt";
  } else if (ext == L"ass" || ext == L"ssa") {
    *out_mime_type = "text/x-ssa";
  } else {
    *out_mime_type = "application/octet-stream";
  }
}

StagedFileMetadata WindowsMediaMetadata::InspectFile(
    const std::wstring& file_path) {
  StagedFileMetadata meta;
  const std::wstring file_name = ExtractFileName(file_path);
  meta.path = Utf8FromUtf16(file_path.c_str());
  meta.name = Utf8FromUtf16(file_name.c_str());
  meta.delete_after_import = false;
  ClassifyFileName(file_name, &meta.kind, &meta.mime_type);

  if (meta.kind == "photo") {
    ExtractPhotoMetadataWic(file_path, &meta);
  } else if (meta.kind == "video") {
    ExtractMediaMetadataMf(file_path, /*extract_video_frame=*/true, &meta);
  } else if (meta.kind == "audio") {
    ExtractMediaMetadataMf(file_path, /*extract_video_frame=*/false, &meta);
  }
  return meta;
}

flutter::EncodableMap WindowsMediaMetadata::ToEncodableMap(
    const StagedFileMetadata& meta) {
  flutter::EncodableMap map;
  map[flutter::EncodableValue("path")] = flutter::EncodableValue(meta.path);
  map[flutter::EncodableValue("name")] = flutter::EncodableValue(meta.name);
  map[flutter::EncodableValue("kind")] = flutter::EncodableValue(meta.kind);
  map[flutter::EncodableValue("mimeType")] =
      flutter::EncodableValue(meta.mime_type);
  if (meta.width.has_value()) {
    map[flutter::EncodableValue("width")] =
        flutter::EncodableValue(*meta.width);
  }
  if (meta.height.has_value()) {
    map[flutter::EncodableValue("height")] =
        flutter::EncodableValue(*meta.height);
  }
  if (meta.duration_seconds.has_value()) {
    map[flutter::EncodableValue("durationSeconds")] =
        flutter::EncodableValue(*meta.duration_seconds);
  }
  if (!meta.thumbnail_bytes.empty()) {
    map[flutter::EncodableValue("thumbnailBytes")] =
        flutter::EncodableValue(meta.thumbnail_bytes);
  }
  map[flutter::EncodableValue("deleteAfterImport")] =
      flutter::EncodableValue(meta.delete_after_import);
  return map;
}

}  // namespace tamalock
