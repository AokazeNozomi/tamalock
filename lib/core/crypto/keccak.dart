import 'dart:math';
import 'dart:typed_data';

/// Self-contained **FIPS 202 Keccak-f[1600]** sponge implementation providing
/// `SHA3-256`, `SHA3-512`, `SHAKE128`, and `SHAKE256` for FIPS 203 ML-KEM-1024.
abstract final class Keccak {
  static const List<int> _rc = [
    0x0000000000000001,
    0x0000000000008082,
    0x800000000000808A,
    0x8000000080008000,
    0x000000000000808B,
    0x0000000080000001,
    0x8000000080008081,
    0x8000000000008009,
    0x000000000000008A,
    0x0000000000000088,
    0x0000000080008009,
    0x000000008000000A,
    0x000000008000808B,
    0x800000000000008B,
    0x8000000000008089,
    0x8000000000008003,
    0x8000000000008002,
    0x8000000000000080,
    0x000000000000800A,
    0x800000008000000A,
    0x8000000080008081,
    0x8000000000008080,
    0x0000000080000001,
    0x8000000080008008,
  ];

  static const List<int> _rot = [
    0,
    1,
    62,
    28,
    27,
    36,
    44,
    6,
    55,
    20,
    3,
    10,
    43,
    25,
    39,
    41,
    45,
    15,
    21,
    8,
    18,
    2,
    61,
    56,
    14,
  ];

  static int _rotl64(int x, int s) =>
      s == 0 ? x : ((x << s) | (x >>> (64 - s)));

  static void permute(Int64List a) {
    final c = Int64List(5);
    final d = Int64List(5);
    final b = Int64List(25);

    for (var round = 0; round < 24; round++) {
      for (var x = 0; x < 5; x++) {
        c[x] = a[x] ^ a[x + 5] ^ a[x + 10] ^ a[x + 15] ^ a[x + 20];
      }
      for (var x = 0; x < 5; x++) {
        d[x] = c[(x + 4) % 5] ^ _rotl64(c[(x + 1) % 5], 1);
      }
      for (var i = 0; i < 25; i++) {
        a[i] ^= d[i % 5];
      }

      for (var x = 0; x < 5; x++) {
        for (var y = 0; y < 5; y++) {
          final idx = x + 5 * y;
          final nx = y;
          final ny = (2 * x + 3 * y) % 5;
          b[nx + 5 * ny] = _rotl64(a[idx], _rot[idx]);
        }
      }

      for (var y = 0; y < 5; y++) {
        final row = 5 * y;
        for (var x = 0; x < 5; x++) {
          a[row + x] =
              b[row + x] ^ ((~b[row + ((x + 1) % 5)]) & b[row + ((x + 2) % 5)]);
        }
      }

      a[0] ^= _rc[round];
    }
  }

  static Uint8List _sponge(
    Uint8List input,
    int rate,
    int domainSep,
    int outLen,
  ) {
    final xof = KeccakXof(input, rate: rate, domainSep: domainSep);
    final out = Uint8List(outLen);
    xof.squeezeInto(out);
    return out;
  }

  static Uint8List sha3_256(Uint8List input) => _sponge(input, 136, 0x06, 32);
  static Uint8List sha3_512(Uint8List input) => _sponge(input, 72, 0x06, 64);
  static Uint8List shake256(Uint8List input, int outLen) =>
      _sponge(input, 136, 0x1F, outLen);
}

/// Incremental Keccak XOF reader (used for `SHAKE128` rejection sampling).
final class KeccakXof {
  KeccakXof(Uint8List input, {required this.rate, required int domainSep})
    : _state = Int64List(25),
      _blockBytes = Uint8List(rate) {
    var pos = 0;
    while (pos + rate <= input.length) {
      _xorBlock(input, pos, rate);
      Keccak.permute(_state);
      pos += rate;
    }
    final rem = input.length - pos;
    final pad = Uint8List(rate);
    if (rem > 0) {
      pad.setRange(0, rem, input, pos);
    }
    pad[rem] ^= domainSep;
    pad[rate - 1] ^= 0x80;
    _xorBlock(pad, 0, rate);
    Keccak.permute(_state);
    _extractBlock();
  }

  factory KeccakXof.shake128(Uint8List input) =>
      KeccakXof(input, rate: 168, domainSep: 0x1F);

  final int rate;
  final Int64List _state;
  final Uint8List _blockBytes;
  int _blockCursor = 0;

  void _xorBlock(Uint8List src, int offset, int length) {
    final words = length >> 3;
    for (var i = 0; i < words; i++) {
      final base = offset + (i << 3);
      var lane = 0;
      for (var b = 0; b < 8; b++) {
        lane |= (src[base + b] & 0xFF) << (b * 8);
      }
      _state[i] ^= lane;
    }
  }

  void _extractBlock() {
    final words = rate >> 3;
    for (var i = 0; i < words; i++) {
      final lane = _state[i];
      final base = i << 3;
      for (var b = 0; b < 8; b++) {
        _blockBytes[base + b] = (lane >>> (b * 8)) & 0xFF;
      }
    }
    _blockCursor = 0;
  }

  void squeezeInto(Uint8List out) {
    var pos = 0;
    while (pos < out.length) {
      if (_blockCursor == rate) {
        Keccak.permute(_state);
        _extractBlock();
      }
      final take = min(rate - _blockCursor, out.length - pos);
      out.setRange(pos, pos + take, _blockBytes, _blockCursor);
      _blockCursor += take;
      pos += take;
    }
  }
}
