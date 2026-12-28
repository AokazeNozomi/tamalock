import 'dart:typed_data';

/// Bounded binary multi-frame pack (`TMTP`) stored encrypted under
/// `thumbs/<itemId>.tpt` for instant O(1) scrubbing preview frames in RAM.
///
/// Layout (big-endian):
/// - `4 bytes`: ASCII magic `"TMTP"`
/// - `1 byte`: format version (`0x01`)
/// - `1 byte`: reserved (`0x00`)
/// - `2 bytes`: `uint16` frameCount (`1..64`)
/// - `frameCount × 8 bytes`: `(uint32 offset, uint32 length)` relative to start
///   of the pack buffer
/// - concatenated encoded image frames (JPEG / PNG)
final class TrickplayPack {
  const TrickplayPack._(
    this._backingBuffer, {
    required this.frames,
  });

  static const int headerSize = 8;
  static const int entrySize = 8;
  static const int version = 1;
  static const int maxFrames = 64;
  static const int maxPackBytes = 8 * 1024 * 1024; // 8 MiB

  final List<Uint8List> frames;
  final Uint8List? _backingBuffer;

  int get frameCount => frames.length;
  bool get isEmpty => frames.isEmpty;

  /// Zeroizes the underlying pack buffer and all frame slices in place.
  void zeroize() {
    final backing = _backingBuffer;
    if (backing != null) {
      backing.fillRange(0, backing.length, 0);
    }
    for (final frame in frames) {
      frame.fillRange(0, frame.length, 0);
    }
  }

  /// Returns the frame bytes corresponding to normalized [progress] (`0.0..1.0`).
  Uint8List? frameBytesAt(double progress) {
    if (frames.isEmpty) return null;
    final clamped = progress.clamp(0.0, 1.0);
    final index = (clamped * (frames.length - 1)).round().clamp(
      0,
      frames.length - 1,
    );
    return frames[index];
  }

  /// Encodes [frames] into a validated `TMTP` binary pack.
  static Uint8List encode(List<Uint8List> frames) {
    if (frames.isEmpty) {
      throw const FormatException('TrickplayPack requires at least one frame.');
    }
    if (frames.length > maxFrames) {
      throw FormatException(
        'TrickplayPack exceeds maximum frame count ($maxFrames).',
      );
    }
    final tableBytes = frames.length * entrySize;
    var total = headerSize + tableBytes;
    for (final frame in frames) {
      if (frame.isEmpty) {
        throw const FormatException('TrickplayPack frames must be non-empty.');
      }
      total += frame.length;
      if (total > maxPackBytes) {
        throw const FormatException(
          'TrickplayPack exceeds maximum size (8 MiB).',
        );
      }
    }

    final output = Uint8List(total);
    // Magic "TMTP"
    output[0] = 0x54;
    output[1] = 0x4D;
    output[2] = 0x54;
    output[3] = 0x50;
    output[4] = version;
    output[5] = 0;

    final data = ByteData.sublistView(output);
    data.setUint16(6, frames.length, Endian.big);

    var cursor = headerSize + tableBytes;
    for (var i = 0; i < frames.length; i++) {
      final frame = frames[i];
      final entryOffset = headerSize + i * entrySize;
      data.setUint32(entryOffset, cursor, Endian.big);
      data.setUint32(entryOffset + 4, frame.length, Endian.big);
      output.setRange(cursor, cursor + frame.length, frame);
      cursor += frame.length;
    }
    return output;
  }

  /// Decodes and validates a `TMTP` binary pack strictly within bounds.
  static TrickplayPack decode(Uint8List bytes) {
    if (bytes.length < headerSize || bytes.length > maxPackBytes) {
      throw const FormatException('Invalid TrickplayPack byte length.');
    }
    if (bytes[0] != 0x54 ||
        bytes[1] != 0x4D ||
        bytes[2] != 0x54 ||
        bytes[3] != 0x50) {
      throw const FormatException('Invalid TrickplayPack magic bytes.');
    }
    if (bytes[4] != version) {
      throw FormatException('Unsupported TrickplayPack version: ${bytes[4]}.');
    }
    if (bytes[5] != 0) {
      throw const FormatException('Non-zero TrickplayPack reserved byte.');
    }

    final data = ByteData.sublistView(bytes);
    final count = data.getUint16(6, Endian.big);
    if (count < 1 || count > maxFrames) {
      throw FormatException('Invalid TrickplayPack frame count: $count.');
    }
    final payloadStart = headerSize + count * entrySize;
    if (payloadStart > bytes.length) {
      throw const FormatException('Truncated TrickplayPack frame table.');
    }

    final decodedFrames = <Uint8List>[];
    for (var i = 0; i < count; i++) {
      final entryOffset = headerSize + i * entrySize;
      final offset = data.getUint32(entryOffset, Endian.big);
      final length = data.getUint32(entryOffset + 4, Endian.big);
      if (offset < payloadStart ||
          length == 0 ||
          offset > bytes.length ||
          length > bytes.length - offset) {
        throw FormatException('Corrupt TrickplayPack entry bounds at $i.');
      }
      decodedFrames.add(Uint8List.sublistView(bytes, offset, offset + length));
    }

    return TrickplayPack._(
      bytes,
      frames: List<Uint8List>.unmodifiable(decodedFrames),
    );
  }
}
