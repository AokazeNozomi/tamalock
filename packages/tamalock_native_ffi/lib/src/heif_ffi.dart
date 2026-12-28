import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart' as pkg_ffi;

final class _HeifError extends ffi.Struct {
  @ffi.Int32()
  external int code;

  @ffi.Int32()
  external int subcode;

  external ffi.Pointer<ffi.Int8> message;
}

typedef _HeifContextAllocNative = ffi.Pointer<ffi.Void> Function();
typedef _HeifContextAlloc = ffi.Pointer<ffi.Void> Function();

typedef _HeifContextFreeNative = ffi.Void Function(ffi.Pointer<ffi.Void>);
typedef _HeifContextFree = void Function(ffi.Pointer<ffi.Void>);

typedef _HeifReadMemNative =
    _HeifError Function(
      ffi.Pointer<ffi.Void>,
      ffi.Pointer<ffi.Void>,
      ffi.Size,
      ffi.Pointer<ffi.Void>,
    );
typedef _HeifReadMem =
    _HeifError Function(
      ffi.Pointer<ffi.Void>,
      ffi.Pointer<ffi.Void>,
      int,
      ffi.Pointer<ffi.Void>,
    );

typedef _HeifPrimaryHandleNative =
    _HeifError Function(
      ffi.Pointer<ffi.Void>,
      ffi.Pointer<ffi.Pointer<ffi.Void>>,
    );
typedef _HeifPrimaryHandle =
    _HeifError Function(
      ffi.Pointer<ffi.Void>,
      ffi.Pointer<ffi.Pointer<ffi.Void>>,
    );

typedef _HeifDecodeImageNative =
    _HeifError Function(
      ffi.Pointer<ffi.Void>,
      ffi.Pointer<ffi.Pointer<ffi.Void>>,
      ffi.Int32,
      ffi.Int32,
      ffi.Pointer<ffi.Void>,
    );
typedef _HeifDecodeImage =
    _HeifError Function(
      ffi.Pointer<ffi.Void>,
      ffi.Pointer<ffi.Pointer<ffi.Void>>,
      int,
      int,
      ffi.Pointer<ffi.Void>,
    );

typedef _HeifHandleDimNative = ffi.Int32 Function(ffi.Pointer<ffi.Void>);
typedef _HeifHandleDim = int Function(ffi.Pointer<ffi.Void>);

typedef _HeifSetMaxSizeNative =
    ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32);
typedef _HeifSetMaxSize = void Function(ffi.Pointer<ffi.Void>, int);

typedef _HeifImageDimNative = ffi.Int32 Function(ffi.Pointer<ffi.Void>, ffi.Int32);
typedef _HeifImageDim = int Function(ffi.Pointer<ffi.Void>, int);

typedef _HeifImagePlaneNative =
    ffi.Pointer<ffi.Uint8> Function(
      ffi.Pointer<ffi.Void>,
      ffi.Int32,
      ffi.Pointer<ffi.Int32>,
    );
typedef _HeifImagePlane =
    ffi.Pointer<ffi.Uint8> Function(
      ffi.Pointer<ffi.Void>,
      int,
      ffi.Pointer<ffi.Int32>,
    );

typedef _HeifReleaseNative = ffi.Void Function(ffi.Pointer<ffi.Void>);
typedef _HeifRelease = void Function(ffi.Pointer<ffi.Void>);

/// Decoded RGBA image frame produced strictly in RAM by [TamalockHeifFfi].
class DecodedRgbaImage {
  const DecodedRgbaImage({
    required this.width,
    required this.height,
    required this.rgbaBytes,
  });

  final int width;
  final int height;
  final Uint8List rgbaBytes;

  /// Encodes this RGBA buffer into a standard PNG image in memory (using
  /// `dart:io` [ZLibEncoder]) so Flutter's `Image.memory` and encrypted `.tmt`
  /// thumbnails work cleanly on Windows & Linux.
  Uint8List encodePng() => encodeRgbaToPng(
    width: width,
    height: height,
    rgba: rgbaBytes,
  );
}

/// Zero-temp-file in-memory HEIC / HEIF / AVIF decoder backed dynamically by
/// `libheif` so iPhone `.heic` photos synced to Windows or Linux render cleanly.
final class TamalockHeifFfi {
  TamalockHeifFfi._(this._lib) {
    _ctxAlloc = _lib
        .lookupFunction<_HeifContextAllocNative, _HeifContextAlloc>(
          'heif_context_alloc',
        );
    _ctxFree = _lib.lookupFunction<_HeifContextFreeNative, _HeifContextFree>(
      'heif_context_free',
    );
    _readFromMemory = _lib.lookupFunction<_HeifReadMemNative, _HeifReadMem>(
      'heif_context_read_from_memory_without_copy',
    );
    _getPrimaryHandle = _lib
        .lookupFunction<_HeifPrimaryHandleNative, _HeifPrimaryHandle>(
          'heif_context_get_primary_image_handle',
        );
    _getHandleWidth = _lib
        .lookupFunction<_HeifHandleDimNative, _HeifHandleDim>(
          'heif_image_handle_get_width',
        );
    _getHandleHeight = _lib
        .lookupFunction<_HeifHandleDimNative, _HeifHandleDim>(
          'heif_image_handle_get_height',
        );
    try {
      _setMaxImageSizeLimit = _lib
          .lookupFunction<_HeifSetMaxSizeNative, _HeifSetMaxSize>(
            'heif_context_set_maximum_image_size_limit',
          );
    } catch (_) {
      _setMaxImageSizeLimit = null;
    }
    _decodeImage = _lib
        .lookupFunction<_HeifDecodeImageNative, _HeifDecodeImage>(
          'heif_decode_image',
        );
    _getWidth = _lib.lookupFunction<_HeifImageDimNative, _HeifImageDim>(
      'heif_image_get_width',
    );
    _getHeight = _lib.lookupFunction<_HeifImageDimNative, _HeifImageDim>(
      'heif_image_get_height',
    );
    _getPlane = _lib.lookupFunction<_HeifImagePlaneNative, _HeifImagePlane>(
      'heif_image_get_plane_readonly',
    );
    _releaseHandle = _lib.lookupFunction<_HeifReleaseNative, _HeifRelease>(
      'heif_image_handle_release',
    );
    _releaseImage = _lib.lookupFunction<_HeifReleaseNative, _HeifRelease>(
      'heif_image_release',
    );
  }

  static const int _colorspaceRgb = 1;
  static const int _chromaInterleavedRgba = 11;
  static const int _channelInterleaved = 10;
  static const int _maxDimension = 16384;
  static const int _maxPixels = 40000000; // 40 MP OOM safety guard
  static const int maxInputBytes = 64 * 1024 * 1024; // 64 MiB input cap

  static TamalockHeifFfi? _instance;
  static bool _probed = false;

  final ffi.DynamicLibrary _lib;
  late final _HeifContextAlloc _ctxAlloc;
  late final _HeifContextFree _ctxFree;
  late final _HeifReadMem _readFromMemory;
  late final _HeifPrimaryHandle _getPrimaryHandle;
  late final _HeifHandleDim _getHandleWidth;
  late final _HeifHandleDim _getHandleHeight;
  _HeifSetMaxSize? _setMaxImageSizeLimit;
  late final _HeifDecodeImage _decodeImage;
  late final _HeifImageDim _getWidth;
  late final _HeifImageDim _getHeight;
  late final _HeifImagePlane _getPlane;
  late final _HeifRelease _releaseHandle;
  late final _HeifRelease _releaseImage;

  /// Sniffs ISO BMFF `ftyp` header for HEIC / HEIF / AVIF containers.
  static bool isHeifContainer(Uint8List bytes) {
    if (bytes.length < 12) return false;
    if (bytes[4] != 0x66 ||
        bytes[5] != 0x74 ||
        bytes[6] != 0x79 ||
        bytes[7] != 0x70) {
      return false; // not 'ftyp'
    }
    final brand = String.fromCharCodes(bytes.sublist(8, 12));
    return const {
      'heic',
      'heix',
      'hevc',
      'hevx',
      'mif1',
      'msf1',
      'heim',
      'heis',
      'avif',
      'avis',
    }.contains(brand);
  }

  static TamalockHeifFfi? tryLoad() {
    if (_probed) return _instance;
    _probed = true;
    final candidates = <String>[
      if (Platform.isWindows) ...['heif.dll', 'libheif.dll'],
      if (Platform.isLinux) ...[
        'libheif.so.1',
        'libheif.so',
        '/usr/lib/x86_64-linux-gnu/libheif.so.1',
        '/usr/lib/aarch64-linux-gnu/libheif.so.1',
      ],
      if (Platform.isAndroid) ...['libheif.so'],
      if (Platform.isMacOS) ...[
        'libheif.dylib',
        '/opt/homebrew/opt/libheif/lib/libheif.dylib',
        '/usr/local/opt/libheif/lib/libheif.dylib',
      ],
    ];
    for (final name in candidates) {
      try {
        final lib = ffi.DynamicLibrary.open(name);
        _instance = TamalockHeifFfi._(lib);
        return _instance;
      } catch (_) {}
    }
    return null;
  }

  static bool get isAvailable => tryLoad() != null;

  DecodedRgbaImage? decodeToRgba(Uint8List heifBytes) {
    if (heifBytes.isEmpty || heifBytes.length > maxInputBytes) return null;
    final memPtr = pkg_ffi.calloc<ffi.Uint8>(heifBytes.length);
    final handleOut = pkg_ffi.calloc<ffi.Pointer<ffi.Void>>();
    final imageOut = pkg_ffi.calloc<ffi.Pointer<ffi.Void>>();
    final strideOut = pkg_ffi.calloc<ffi.Int32>();
    ffi.Pointer<ffi.Void> ctx = ffi.nullptr;
    ffi.Pointer<ffi.Void> handle = ffi.nullptr;
    ffi.Pointer<ffi.Void> image = ffi.nullptr;
    try {
      memPtr.asTypedList(heifBytes.length).setAll(0, heifBytes);
      ctx = _ctxAlloc();
      if (ctx == ffi.nullptr) return null;
      _setMaxImageSizeLimit?.call(ctx, _maxDimension);

      final readErr = _readFromMemory(
        ctx,
        memPtr.cast(),
        heifBytes.length,
        ffi.nullptr,
      );
      if (readErr.code != 0) return null;

      final handleErr = _getPrimaryHandle(ctx, handleOut);
      if (handleErr.code != 0) return null;
      handle = handleOut.value;
      if (handle == ffi.nullptr) return null;

      // Enforce image dimension & pixel budget BEFORE decoding pixel buffers.
      final handleWidth = _getHandleWidth(handle);
      final handleHeight = _getHandleHeight(handle);
      if (handleWidth <= 0 ||
          handleHeight <= 0 ||
          handleWidth > _maxDimension ||
          handleHeight > _maxDimension ||
          handleWidth * handleHeight > _maxPixels) {
        return null;
      }

      final decErr = _decodeImage(
        handle,
        imageOut,
        _colorspaceRgb,
        _chromaInterleavedRgba,
        ffi.nullptr,
      );
      if (decErr.code != 0) return null;
      image = imageOut.value;
      if (image == ffi.nullptr) return null;

      final width = _getWidth(image, _channelInterleaved);
      final height = _getHeight(image, _channelInterleaved);
      if (width <= 0 ||
          height <= 0 ||
          width > _maxDimension ||
          height > _maxDimension ||
          width * height > _maxPixels) {
        return null;
      }

      final plane = _getPlane(image, _channelInterleaved, strideOut);
      final stride = strideOut.value;
      final rowBytes = width * 4;
      if (plane == ffi.nullptr ||
          stride < rowBytes ||
          stride > rowBytes + 4096) {
        return null;
      }

      final tight = Uint8List(rowBytes * height);
      final src = plane.asTypedList(stride * height);
      for (var y = 0; y < height; y++) {
        tight.setRange(
          y * rowBytes,
          (y + 1) * rowBytes,
          src,
          y * stride,
        );
      }
      return DecodedRgbaImage(width: width, height: height, rgbaBytes: tight);
    } finally {
      if (image != ffi.nullptr) _releaseImage(image);
      if (handle != ffi.nullptr) _releaseHandle(handle);
      if (ctx != ffi.nullptr) _ctxFree(ctx);
      memPtr.asTypedList(heifBytes.length).fillRange(0, heifBytes.length, 0);
      pkg_ffi.calloc.free(memPtr);
      pkg_ffi.calloc.free(handleOut);
      pkg_ffi.calloc.free(imageOut);
      pkg_ffi.calloc.free(strideOut);
    }
  }
}

/// Minimal standards-compliant PNG encoder (8-bit RGBA, zlib compressed) with
/// zero external package dependencies.
Uint8List encodeRgbaToPng({
  required int width,
  required int height,
  required Uint8List rgba,
  int compressionLevel = ZLibOption.defaultLevel,
}) {
  final rawScanlines = Uint8List(height * (1 + width * 4));
  final Uint8List idatData;
  try {
    final rowBytes = width * 4;
    for (var y = 0; y < height; y++) {
      final dstOff = y * (1 + rowBytes);
      rawScanlines[dstOff] = 0; // filter type None
      rawScanlines.setRange(
        dstOff + 1,
        dstOff + 1 + rowBytes,
        rgba,
        y * rowBytes,
      );
    }
    idatData = Uint8List.fromList(
      ZLibEncoder(level: compressionLevel).convert(rawScanlines),
    );
  } finally {
    rawScanlines.fillRange(0, rawScanlines.length, 0);
  }

  final ihdr = Uint8List(13);
  final ihdrBd = ByteData.sublistView(ihdr);
  ihdrBd.setUint32(0, width, Endian.big);
  ihdrBd.setUint32(4, height, Endian.big);
  ihdr[8] = 8; // bit depth
  ihdr[9] = 6; // color type RGBA
  ihdr[10] = 0; // compression
  ihdr[11] = 0; // filter
  ihdr[12] = 0; // interlace

  final out = BytesBuilder(copy: false);
  out.add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  _writePngChunk(out, const [0x49, 0x48, 0x44, 0x52], ihdr); // IHDR
  _writePngChunk(out, const [0x49, 0x44, 0x41, 0x54], idatData); // IDAT
  _writePngChunk(out, const [0x49, 0x45, 0x4E, 0x44], Uint8List(0)); // IEND
  return out.takeBytes();
}

void _writePngChunk(BytesBuilder out, List<int> type, Uint8List data) {
  final lenBytes = Uint8List(4);
  ByteData.sublistView(lenBytes).setUint32(0, data.length, Endian.big);
  out.add(lenBytes);
  out.add(type);
  if (data.isNotEmpty) out.add(data);
  final crc = _crc32(type, data);
  final crcBytes = Uint8List(4);
  ByteData.sublistView(crcBytes).setUint32(0, crc, Endian.big);
  out.add(crcBytes);
}

final List<int> _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
  }
  return c;
});

int _crc32(List<int> type, Uint8List data) {
  var c = 0xFFFFFFFF;
  for (final b in type) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >>> 8);
  }
  for (final b in data) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >>> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}
