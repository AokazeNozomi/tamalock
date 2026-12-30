import 'dart:math';
import 'dart:typed_data';

import 'keccak.dart';

/// Result of [MlKem1024.generateKeyPair].
final class MlKem1024KeyPair {
  const MlKem1024KeyPair({
    required this.encapsulationKey,
    required this.decapsulationKey,
    required this.seed64,
  });

  /// Public encapsulation key (`ek`, 1,568 bytes).
  final Uint8List encapsulationKey;

  /// Secret decapsulation key (`dk`, 3,168 bytes).
  final Uint8List decapsulationKey;

  /// 64-byte FIPS 203 seed (`d || z`) that deterministically reproduces this pair.
  final Uint8List seed64;

  void zeroize() {
    decapsulationKey.fillRange(0, decapsulationKey.length, 0);
    seed64.fillRange(0, seed64.length, 0);
  }
}

/// Result of [MlKem1024.encapsulate].
final class MlKem1024Encapsulation {
  const MlKem1024Encapsulation({
    required this.ciphertext,
    required this.sharedSecret,
  });

  /// Ciphertext (`c`, 1,568 bytes).
  final Uint8List ciphertext;

  /// Shared secret (`K`, 32 bytes).
  final Uint8List sharedSecret;

  void zeroizeSecret() {
    sharedSecret.fillRange(0, sharedSecret.length, 0);
  }
}

/// Pure-Dart **NIST FIPS 203 ML-KEM-1024** (Category 5 Post-Quantum KEM)
/// verified byte-for-byte against NIST FIPS 203 KATs and Apple CryptoKit
/// `MLKEM1024`.
///
/// Parameters (`FIPS 203 Table 2 — ML-KEM-1024`):
/// - `n = 256`, `q = 3329`, `k = 4`
/// - `eta1 = 2`, `eta2 = 2`, `du = 11`, `dv = 5`
/// - `|ek| = 1568`, `|dk| = 3168`, `|c| = 1568`, `|K| = 32`
abstract final class MlKem1024 {
  static const int n = 256;
  static const int q = 3329;
  static const int k = 4;
  static const int eta1 = 2;
  static const int eta2 = 2;
  static const int du = 11;
  static const int dv = 5;

  static const int encapsulationKeyLength = 384 * k + 32; // 1568
  static const int decapsulationKeyLength = 768 * k + 96; // 3168
  static const int ciphertextLength = 32 * (du * k + dv); // 1568
  static const int sharedSecretLength = 32;
  static const int seedLength = 64;

  static final Random _csprng = Random.secure();

  // Precomputed zeta^(BitRev7(i)) mod 3329 for i = 0..127 (zeta = 17).
  static final Int32List _zetas = _computeZetas();

  // Precomputed zeta^(2*BitRev7(i)+1) mod 3329 for i = 0..127.
  static final Int32List _baseMulGammas = _computeBaseMulGammas();

  static int _bitRev7(int x) {
    var r = 0;
    for (var i = 0; i < 7; i++) {
      r = (r << 1) | ((x >> i) & 1);
    }
    return r;
  }

  static int _modPow(int base, int exp, int mod) {
    var result = 1;
    var b = base % mod;
    var e = exp;
    while (e > 0) {
      if ((e & 1) == 1) result = (result * b) % mod;
      b = (b * b) % mod;
      e >>= 1;
    }
    return result;
  }

  static Int32List _computeZetas() {
    final out = Int32List(128);
    for (var i = 0; i < 128; i++) {
      out[i] = _modPow(17, _bitRev7(i), q);
    }
    return out;
  }

  static Int32List _computeBaseMulGammas() {
    final out = Int32List(128);
    for (var i = 0; i < 128; i++) {
      out[i] = _modPow(17, 2 * _bitRev7(i) + 1, q);
    }
    return out;
  }

  static Uint8List _randomBytes(int count) {
    final out = Uint8List(count);
    for (var i = 0; i < count; i++) {
      out[i] = _csprng.nextInt(256);
    }
    return out;
  }

  // -------------------------------------------------------------------------
  // Public FIPS 203 ML-KEM-1024 API
  // -------------------------------------------------------------------------

  /// Generates an ML-KEM-1024 keypair (`FIPS 203 Algorithm 19 / 16`).
  ///
  /// When [seed64] (`d || z`, 64 bytes) is supplied, key generation is
  /// deterministic and matches `CryptoKit.MLKEM1024.PrivateKey(seedRepresentation:)`.
  static MlKem1024KeyPair generateKeyPair({Uint8List? seed64}) {
    final seed = seed64 != null
        ? Uint8List.fromList(seed64)
        : _randomBytes(seedLength);
    if (seed.length != seedLength) {
      throw ArgumentError.value(
        seed.length,
        'seed64',
        'ML-KEM-1024 seed must be exactly $seedLength bytes (d || z).',
      );
    }
    final d = Uint8List.sublistView(seed, 0, 32);
    final z = Uint8List.sublistView(seed, 32, 64);

    final (ekPke, dkPke) = _kpkeKeyGen(d);
    final ekHash = Keccak.sha3_256(ekPke);

    final dk = Uint8List(decapsulationKeyLength);
    var pos = 0;
    dk.setRange(pos, pos + dkPke.length, dkPke);
    pos += dkPke.length;
    dk.setRange(pos, pos + ekPke.length, ekPke);
    pos += ekPke.length;
    dk.setRange(pos, pos + 32, ekHash);
    pos += 32;
    dk.setRange(pos, pos + 32, z);

    return MlKem1024KeyPair(
      encapsulationKey: ekPke,
      decapsulationKey: dk,
      seed64: seed,
    );
  }

  /// Encapsulates a fresh 32-byte shared secret under [encapsulationKey]
  /// (`FIPS 203 Algorithm 20 / 17`).
  ///
  /// [randomM32] is strictly for deterministic KAT verification.
  static MlKem1024Encapsulation encapsulate(
    Uint8List encapsulationKey, {
    Uint8List? randomM32,
  }) {
    _validateEncapsulationKey(encapsulationKey);
    final m = randomM32 != null
        ? Uint8List.fromList(randomM32)
        : _randomBytes(32);
    if (m.length != 32) {
      throw ArgumentError.value(
        m.length,
        'randomM32',
        'Encapsulation randomness m must be 32 bytes.',
      );
    }

    final ekHash = Keccak.sha3_256(encapsulationKey);
    final gInput = Uint8List(64);
    gInput.setRange(0, 32, m);
    gInput.setRange(32, 64, ekHash);
    final gOut = Keccak.sha3_512(gInput);

    final sharedSecret = Uint8List.fromList(gOut.sublist(0, 32));
    final r = Uint8List.sublistView(gOut, 32, 64);
    try {
      final ciphertext = _kpkeEncrypt(encapsulationKey, m, r);
      return MlKem1024Encapsulation(
        ciphertext: ciphertext,
        sharedSecret: sharedSecret,
      );
    } finally {
      m.fillRange(0, m.length, 0);
      gInput.fillRange(0, gInput.length, 0);
      gOut.fillRange(0, gOut.length, 0);
    }
  }

  /// Decapsulates [ciphertext] using [decapsulationKey] (`FIPS 203 Algorithm 21 / 18`)
  /// with constant-time implicit rejection on invalid/tampered ciphertexts.
  static Uint8List decapsulate(
    Uint8List decapsulationKey,
    Uint8List ciphertext,
  ) {
    if (decapsulationKey.length != decapsulationKeyLength) {
      throw ArgumentError.value(
        decapsulationKey.length,
        'decapsulationKey',
        'Expected $decapsulationKeyLength bytes.',
      );
    }
    if (ciphertext.length != ciphertextLength) {
      throw ArgumentError.value(
        ciphertext.length,
        'ciphertext',
        'Expected $ciphertextLength bytes.',
      );
    }

    const dkPkeLen = 384 * k; // 1536
    final dkPke = Uint8List.sublistView(decapsulationKey, 0, dkPkeLen);
    final ekPke = Uint8List.sublistView(
      decapsulationKey,
      dkPkeLen,
      dkPkeLen + encapsulationKeyLength,
    );
    final h = Uint8List.sublistView(
      decapsulationKey,
      dkPkeLen + encapsulationKeyLength,
      dkPkeLen + encapsulationKeyLength + 32,
    );
    final z = Uint8List.sublistView(
      decapsulationKey,
      dkPkeLen + encapsulationKeyLength + 32,
      decapsulationKeyLength,
    );

    final mPrime = _kpkeDecrypt(dkPke, ciphertext);
    final gInput = Uint8List(64);
    final jInput = Uint8List(32 + ciphertext.length);
    Uint8List? gOut;
    Uint8List? kBar;
    try {
      gInput.setRange(0, 32, mPrime);
      gInput.setRange(32, 64, h);
      gOut = Keccak.sha3_512(gInput);
      final kPrime = Uint8List.sublistView(gOut, 0, 32);
      final rPrime = Uint8List.sublistView(gOut, 32, 64);

      jInput.setRange(0, 32, z);
      jInput.setRange(32, jInput.length, ciphertext);
      kBar = Keccak.shake256(jInput, 32);

      final cPrime = _kpkeEncrypt(ekPke, mPrime, rPrime);

      // Constant-time comparison of c and cPrime.
      var diff = 0;
      for (var i = 0; i < ciphertext.length; i++) {
        diff |= ciphertext[i] ^ cPrime[i];
      }
      // mask = 0xFF when diff == 0 (valid), 0x00 when diff != 0 (reject).
      final isZero = ((diff | -diff) >>> 63) ^ 1;
      final mask = -isZero & 0xFF;

      final out = Uint8List(32);
      for (var i = 0; i < 32; i++) {
        out[i] = (kPrime[i] & mask) | (kBar[i] & (~mask & 0xFF));
      }
      return out;
    } finally {
      mPrime.fillRange(0, mPrime.length, 0);
      gInput.fillRange(0, gInput.length, 0);
      jInput.fillRange(0, jInput.length, 0);
      gOut?.fillRange(0, gOut.length, 0);
      kBar?.fillRange(0, kBar.length, 0);
    }
  }

  /// FIPS 203 Section 7.2 encapsulation key modulus check.
  static void _validateEncapsulationKey(Uint8List ek) {
    if (ek.length != encapsulationKeyLength) {
      throw ArgumentError.value(
        ek.length,
        'encapsulationKey',
        'Expected $encapsulationKeyLength bytes.',
      );
    }
    for (var i = 0; i < k; i++) {
      final slice = Uint8List.sublistView(ek, i * 384, (i + 1) * 384);
      final decoded = _byteDecode(slice, 12);
      final reencoded = _byteEncode(decoded, 12);
      for (var j = 0; j < 384; j++) {
        if (slice[j] != reencoded[j]) {
          throw ArgumentError(
            'Invalid ML-KEM-1024 encapsulation key encoding.',
          );
        }
      }
    }
  }

  // -------------------------------------------------------------------------
  // K-PKE (FIPS 203 Algorithms 13, 14, 15)
  // -------------------------------------------------------------------------

  static (Uint8List ekPke, Uint8List dkPke) _kpkeKeyGen(Uint8List d) {
    // FIPS 203 Algorithm 13 line 1: (rho, sigma) = G(d || k)
    final gIn = Uint8List(33);
    gIn.setRange(0, 32, d);
    gIn[32] = k;
    final gOut = Keccak.sha3_512(gIn);
    final rho = Uint8List.sublistView(gOut, 0, 32);
    final sigma = Uint8List.sublistView(gOut, 32, 64);

    // Matrix A_hat[i][j] = SampleNTT(rho || j || i)
    final aHat = List<List<Int32List>>.generate(
      k,
      (i) => List<Int32List>.generate(k, (j) => _sampleNtt(rho, j, i)),
    );

    var nonce = 0;
    final sHat = List<Int32List>.generate(k, (_) {
      final poly = _samplePolyCbd2(_prf(sigma, nonce++, 128));
      return _ntt(poly);
    });
    final eHat = List<Int32List>.generate(k, (_) {
      final poly = _samplePolyCbd2(_prf(sigma, nonce++, 128));
      return _ntt(poly);
    });

    // t_hat = A_hat * s_hat + e_hat
    final tHat = List<Int32List>.generate(k, (i) {
      var acc = Int32List(n);
      for (var j = 0; j < k; j++) {
        acc = _polyAdd(acc, _multiplyNtts(aHat[i][j], sHat[j]));
      }
      return _polyAdd(acc, eHat[i]);
    });

    final ekPke = Uint8List(encapsulationKeyLength);
    for (var i = 0; i < k; i++) {
      ekPke.setRange(i * 384, (i + 1) * 384, _byteEncode(tHat[i], 12));
    }
    ekPke.setRange(384 * k, 384 * k + 32, rho);

    final dkPke = Uint8List(384 * k);
    for (var i = 0; i < k; i++) {
      dkPke.setRange(i * 384, (i + 1) * 384, _byteEncode(sHat[i], 12));
    }

    gIn.fillRange(0, gIn.length, 0);
    gOut.fillRange(0, gOut.length, 0);
    for (final poly in sHat) {
      poly.fillRange(0, poly.length, 0);
    }
    for (final poly in eHat) {
      poly.fillRange(0, poly.length, 0);
    }

    return (ekPke, dkPke);
  }

  static Uint8List _kpkeEncrypt(Uint8List ekPke, Uint8List m, Uint8List r) {
    final tHat = List<Int32List>.generate(
      k,
      (i) =>
          _byteDecode(Uint8List.sublistView(ekPke, i * 384, (i + 1) * 384), 12),
    );
    final rho = Uint8List.sublistView(ekPke, 384 * k, 384 * k + 32);

    // Transpose A_hat^T[i][j] = A_hat[j][i] = SampleNTT(rho || i || j)
    final aHatT = List<List<Int32List>>.generate(
      k,
      (i) => List<Int32List>.generate(k, (j) => _sampleNtt(rho, i, j)),
    );

    var nonce = 0;
    final yHat = List<Int32List>.generate(k, (_) {
      final poly = _samplePolyCbd2(_prf(r, nonce++, 128));
      return _ntt(poly);
    });
    final e1 = List<Int32List>.generate(k, (_) {
      return _samplePolyCbd2(_prf(r, nonce++, 128));
    });
    final e2 = _samplePolyCbd2(_prf(r, nonce++, 128));

    // u = NTT^-1(A_hat^T * y_hat) + e1
    final u = List<Int32List>.generate(k, (i) {
      var acc = Int32List(n);
      for (var j = 0; j < k; j++) {
        acc = _polyAdd(acc, _multiplyNtts(aHatT[i][j], yHat[j]));
      }
      return _polyAdd(_invNtt(acc), e1[i]);
    });

    // mu = Decompress_1(ByteDecode_1(m))
    final mBits = _byteDecode(m, 1);
    final mu = Int32List(n);
    for (var i = 0; i < n; i++) {
      mu[i] = _decompress(mBits[i], 1);
    }

    // v = NTT^-1(t_hat^T * y_hat) + e2 + mu
    var vHat = Int32List(n);
    for (var i = 0; i < k; i++) {
      vHat = _polyAdd(vHat, _multiplyNtts(tHat[i], yHat[i]));
    }
    final v = _polyAdd(_polyAdd(_invNtt(vHat), e2), mu);

    final c = Uint8List(ciphertextLength);
    var pos = 0;
    const uBytes = 32 * du; // 352
    for (var i = 0; i < k; i++) {
      final compressed = Int32List(n);
      for (var j = 0; j < n; j++) {
        compressed[j] = _compress(u[i][j], du);
      }
      c.setRange(pos, pos + uBytes, _byteEncode(compressed, du));
      pos += uBytes;
    }

    final vComp = Int32List(n);
    for (var j = 0; j < n; j++) {
      vComp[j] = _compress(v[j], dv);
    }
    const vBytes = 32 * dv; // 160
    c.setRange(pos, pos + vBytes, _byteEncode(vComp, dv));
    return c;
  }

  static Uint8List _kpkeDecrypt(Uint8List dkPke, Uint8List c) {
    const uBytes = 32 * du;
    final u = List<Int32List>.generate(k, (i) {
      final decoded = _byteDecode(
        Uint8List.sublistView(c, i * uBytes, (i + 1) * uBytes),
        du,
      );
      final out = Int32List(n);
      for (var j = 0; j < n; j++) {
        out[j] = _decompress(decoded[j], du);
      }
      return out;
    });

    final vDec = _byteDecode(
      Uint8List.sublistView(c, k * uBytes, ciphertextLength),
      dv,
    );
    final v = Int32List(n);
    for (var j = 0; j < n; j++) {
      v[j] = _decompress(vDec[j], dv);
    }

    final sHat = List<Int32List>.generate(
      k,
      (i) =>
          _byteDecode(Uint8List.sublistView(dkPke, i * 384, (i + 1) * 384), 12),
    );

    var sDotU = Int32List(n);
    for (var i = 0; i < k; i++) {
      sDotU = _polyAdd(sDotU, _multiplyNtts(sHat[i], _ntt(u[i])));
    }
    final w = _polySub(v, _invNtt(sDotU));

    final mBits = Int32List(n);
    for (var j = 0; j < n; j++) {
      mBits[j] = _compress(w[j], 1);
    }
    final out = _byteEncode(mBits, 1);
    for (final poly in sHat) {
      poly.fillRange(0, poly.length, 0);
    }
    for (final poly in u) {
      poly.fillRange(0, poly.length, 0);
    }
    sDotU.fillRange(0, sDotU.length, 0);
    w.fillRange(0, w.length, 0);
    mBits.fillRange(0, mBits.length, 0);
    return out;
  }

  // -------------------------------------------------------------------------
  // Arithmetic, NTT, Sampling & Encoding (FIPS 203 Algorithms 5–12)
  // -------------------------------------------------------------------------

  // Constant-time Barrett reduction modulo q = 3329 (zero division, zero branches).
  static int _modQ(int x) {
    final t = (x * 1290167) >> 32;
    var r = x - t * q;
    r += (r >> 63) & q;
    r -= q;
    r += (r >> 63) & q;
    r -= q;
    r += (r >> 63) & q;
    return r;
  }

  // Constant-time KyberSlash-resistant compression using exact 32-bit Barrett
  // multiplier (bit-exact for all 0 <= x < 3329 and d in {1, 5, 11}).
  static int _compress(int x, int d) {
    final mask = (1 << d) - 1;
    return ((((x << d) + 1664) * 1290168) >> 32) & mask;
  }

  static int _decompress(int y, int d) {
    // round(q * y / 2^d) = ((y * q) + 2^(d-1)) >> d
    return ((y * q) + (1 << (d - 1))) >> d;
  }

  static Int32List _polyAdd(Int32List a, Int32List b) {
    final out = Int32List(n);
    for (var i = 0; i < n; i++) {
      var s = a[i] + b[i] - q;
      s += (s >> 63) & q;
      out[i] = s;
    }
    return out;
  }

  static Int32List _polySub(Int32List a, Int32List b) {
    final out = Int32List(n);
    for (var i = 0; i < n; i++) {
      var s = a[i] - b[i];
      s += (s >> 63) & q;
      out[i] = s;
    }
    return out;
  }

  static Int32List _ntt(Int32List input) {
    final f = Int32List.fromList(input);
    var i = 1;
    for (var len = 128; len >= 2; len >>= 1) {
      for (var start = 0; start < n; start += 2 * len) {
        final zeta = _zetas[i++];
        for (var j = start; j < start + len; j++) {
          final t = _modQ(zeta * f[j + len]);
          f[j + len] = _modQ(f[j] - t);
          f[j] = _modQ(f[j] + t);
        }
      }
    }
    return f;
  }

  static Int32List _invNtt(Int32List input) {
    final f = Int32List.fromList(input);
    var i = 127;
    for (var len = 2; len <= 128; len <<= 1) {
      for (var start = 0; start < n; start += 2 * len) {
        final zeta = _zetas[i--];
        for (var j = start; j < start + len; j++) {
          final t = f[j];
          f[j] = _modQ(t + f[j + len]);
          f[j + len] = _modQ(_modQ(f[j + len] - t) * zeta);
        }
      }
    }
    // Multiply by 128^-1 mod 3329 = 3303
    for (var j = 0; j < n; j++) {
      f[j] = _modQ(f[j] * 3303);
    }
    return f;
  }

  static Int32List _multiplyNtts(Int32List f, Int32List g) {
    final h = Int32List(n);
    for (var i = 0; i < 128; i++) {
      final a0 = f[2 * i];
      final a1 = f[2 * i + 1];
      final b0 = g[2 * i];
      final b1 = g[2 * i + 1];
      final gamma = _baseMulGammas[i];
      h[2 * i] = _modQ(a0 * b0 + _modQ(a1 * b1) * gamma);
      h[2 * i + 1] = _modQ(a0 * b1 + a1 * b0);
    }
    return h;
  }

  static Uint8List _prf(Uint8List seed, int nonce, int outLen) {
    final input = Uint8List(seed.length + 1);
    input.setRange(0, seed.length, seed);
    input[seed.length] = nonce & 0xFF;
    return Keccak.shake256(input, outLen);
  }

  static Int32List _sampleNtt(Uint8List rho, int byte1, int byte2) {
    final seed = Uint8List(34);
    seed.setRange(0, 32, rho);
    seed[32] = byte1 & 0xFF;
    seed[33] = byte2 & 0xFF;

    final xof = KeccakXof.shake128(seed);
    final aHat = Int32List(n);
    var j = 0;
    final block = Uint8List(3);
    while (j < n) {
      xof.squeezeInto(block);
      final d1 = block[0] | ((block[1] & 0x0F) << 8);
      final d2 = (block[1] >> 4) | (block[2] << 4);
      if (d1 < q) {
        aHat[j++] = d1;
      }
      if (d2 < q && j < n) {
        aHat[j++] = d2;
      }
    }
    return aHat;
  }

  static Int32List _samplePolyCbd2(Uint8List bytes) {
    final f = Int32List(n);
    for (var i = 0; i < n; i++) {
      final bitOffset = 4 * i;
      final byteIdx = bitOffset >> 3;
      final shift = bitOffset & 7;
      final nibble = (bytes[byteIdx] >> shift) & 0x0F;
      final x = (nibble & 1) + ((nibble >> 1) & 1);
      final y = ((nibble >> 2) & 1) + ((nibble >> 3) & 1);
      f[i] = _modQ(x - y);
    }
    return f;
  }

  static Uint8List _byteEncode(Int32List coeffs, int d) {
    final out = Uint8List(32 * d);
    var bitPos = 0;
    for (var i = 0; i < n; i++) {
      var a = coeffs[i];
      for (var j = 0; j < d; j++) {
        out[bitPos >> 3] |= (a & 1) << (bitPos & 7);
        a >>= 1;
        bitPos++;
      }
    }
    return out;
  }

  static Int32List _byteDecode(Uint8List bytes, int d) {
    final out = Int32List(n);
    final mask = (1 << d) - 1;
    var bitPos = 0;
    for (var i = 0; i < n; i++) {
      var v = 0;
      for (var j = 0; j < d; j++) {
        final bit = (bytes[bitPos >> 3] >> (bitPos & 7)) & 1;
        v |= bit << j;
        bitPos++;
      }
      out[i] = d == 12 ? _modQ(v) : (v & mask);
    }
    return out;
  }
}
