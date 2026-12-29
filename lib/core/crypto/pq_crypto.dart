import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:tamalock_native_ffi/tamalock_native_ffi.dart';

import 'ml_kem_1024.dart';
import 'vault_uuid.dart';

/// Exception thrown by Post-Quantum vault cryptography and container validation.
final class VaultCryptoException implements Exception {
  const VaultCryptoException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'VaultCryptoException($code): $message';
}

/// Configurable RFC 9106 Argon2id parameters stored per password slot in
/// `manifest.tml`.
final class Argon2idParams {
  const Argon2idParams({
    this.memoryKiB = defaultMemoryKiB,
    this.iterations = defaultIterations,
    this.parallelism = defaultParallelism,
    this.hashLength = 32,
  });

  /// Launch defaults (`m = 64 MiB`, `t = 3`, `p = 4`).
  static const int defaultMemoryKiB = 65536;
  static const int defaultIterations = 3;
  static const int defaultParallelism = 4;

  /// Fast preset strictly for unit tests (never used for production boxes).
  static const Argon2idParams testing = Argon2idParams(
    memoryKiB: 1024,
    iterations: 1,
    parallelism: 1,
  );

  final int memoryKiB;
  final int iterations;
  final int parallelism;
  final int hashLength;

  Map<String, dynamic> toJson() => {
    'memoryKiB': memoryKiB,
    'iterations': iterations,
    'parallelism': parallelism,
    'hashLength': hashLength,
  };

  /// Validates that Argon2id parameters stay within safe memory/CPU bounds.
  void validate({String errorCode = 'invalid_argument'}) {
    if (memoryKiB < PqCrypto.minArgon2MemoryKiB ||
        memoryKiB > PqCrypto.maxArgon2MemoryKiB ||
        iterations < PqCrypto.minArgon2Iterations ||
        iterations > PqCrypto.maxArgon2Iterations ||
        parallelism < PqCrypto.minArgon2Parallelism ||
        parallelism > PqCrypto.maxArgon2Parallelism ||
        hashLength != PqCrypto.keyLength ||
        memoryKiB < 8 * parallelism) {
      throw VaultCryptoException(
        errorCode,
        'Argon2id parameters out of safe bounds.',
      );
    }
  }

  factory Argon2idParams.fromJson(Map<String, dynamic> json) {
    final params = Argon2idParams(
      memoryKiB: (json['memoryKiB'] as num).toInt(),
      iterations: (json['iterations'] as num).toInt(),
      parallelism: (json['parallelism'] as num).toInt(),
      hashLength: (json['hashLength'] as num? ?? 32).toInt(),
    );
    params.validate(errorCode: 'invalid_argument');
    return params;
  }

  @override
  bool operator ==(Object other) =>
      other is Argon2idParams &&
      other.memoryKiB == memoryKiB &&
      other.iterations == iterations &&
      other.parallelism == parallelism &&
      other.hashLength == hashLength;

  @override
  int get hashCode =>
      Object.hash(memoryKiB, iterations, parallelism, hashLength);
}

/// Hybrid Post-Quantum device keypair combining **ML-KEM-1024** (FIPS 203)
/// and **X25519** (RFC 7748).
///
/// The compact 96-byte [seed96] (`mlkemSeed64 || x25519Seed32`) is what gets
/// stored inside hardware Keychain (`biometryCurrentSet`) and deterministically
/// reconstructs the full keypair in both Dart and Swift (`CryptoKit.MLKEM1024`
/// + `Curve25519.KeyAgreement`).
final class HybridPqKeyPair {
  const HybridPqKeyPair({
    required this.mlKem,
    required this.x25519PublicKey,
    required this.x25519PrivateSeed,
    required this.seed96,
  });

  final MlKem1024KeyPair mlKem;
  final Uint8List x25519PublicKey;
  final Uint8List x25519PrivateSeed;
  final Uint8List seed96;

  void zeroize() {
    mlKem.zeroize();
    PqCrypto.zeroize(x25519PrivateSeed);
    PqCrypto.zeroize(seed96);
  }
}

/// Output of hybrid PQ encapsulation for a biometric / hardware key slot.
final class HybridPqSlotWrapResult {
  const HybridPqSlotWrapResult({
    required this.pqCiphertext,
    required this.x25519EphemeralPublicKey,
    required this.salt,
    required this.wrappedMasterKey,
  });

  final Uint8List pqCiphertext;
  final Uint8List x25519EphemeralPublicKey;
  final Uint8List salt;
  final Uint8List wrappedMasterKey;
}

/// Core Post-Quantum cryptographic primitives for Tamalock `.tamalock` v2.
///
/// Every domain separator, nonce layout, and AAD is mirrored byte-for-byte in
/// `ios/Packages/TamalockCore` and verified via `test/vectors/pq_vault_vectors.json`.
abstract final class PqCrypto {
  static const int keyLength = 32;
  static const int saltLength = 32;
  static const int gcmNonceLength = 12;
  static const int gcmTagLength = 16;
  static const int hybridSeedLength = 96; // 64 (ML-KEM-1024) + 32 (X25519)

  static const String cipherSuiteId =
      'tamalock-v2-mlkem1024-x25519-argon2id-aes256gcm';

  static final Random _csprng = Random.secure();
  static final AesGcm _aesGcm = AesGcm.with256bits();
  static final X25519 _x25519 = X25519();

  /// Overwrites [bytes] in place with zeros when mutable.
  static void zeroize(Uint8List bytes) {
    if (bytes.isEmpty) return;
    try {
      bytes.fillRange(0, bytes.length, 0);
    } on UnsupportedError {
      // Unmodifiable views (e.g. engine BinaryMessenger buffers) cannot be
      // overwritten in place; callers copy mutable buffers at the boundary.
    }
  }

  /// Generates [count] cryptographically secure random bytes.
  static Uint8List randomBytes(int count) {
    final out = Uint8List(count);
    for (var i = 0; i < count; i++) {
      out[i] = _csprng.nextInt(256);
    }
    return out;
  }

  /// Generates a fresh 256-bit vault Master Key (`MK`).
  static Uint8List generateMasterKey() => randomBytes(keyLength);

  /// Generates a canonical lowercase RFC 4122 UUID v4 string.
  static String generateUuidV4() => VaultUuid.generateV4();

  /// Converts a canonical UUID string into its 16 raw bytes.
  static Uint8List uuidToBytes(String uuid) => VaultUuid.toBytes(uuid);

  /// Formats 16 raw bytes as a canonical lowercase UUID string.
  static String bytesToUuid(Uint8List bytes) => VaultUuid.fromBytes(bytes);

  // -------------------------------------------------------------------------
  // HKDF-SHA-512 Subkey Hierarchy
  // -------------------------------------------------------------------------

  /// Derives a domain-separated subkey via RFC 5869 `HKDF-SHA-512`.
  static Future<Uint8List> hkdfSha512({
    required Uint8List ikm,
    required Uint8List info,
    Uint8List? salt,
    int outputLength = keyLength,
  }) async {
    final hkdf = Hkdf(hmac: Hmac.sha512(), outputLength: outputLength);
    final secret = await hkdf.deriveKey(
      secretKey: SecretKey(ikm),
      nonce: salt ?? Uint8List(0),
      info: info,
    );
    return Uint8List.fromList(await secret.extractBytes());
  }

  static Future<Uint8List> deriveItemKey(
    Uint8List masterKey,
    String itemUuid,
  ) => hkdfSha512(
    ikm: masterKey,
    info: Uint8List.fromList(
      utf8.encode('tamalock.v2.item:${itemUuid.toLowerCase()}'),
    ),
  );

  static Future<Uint8List> deriveItemNoncePrefix(
    Uint8List masterKey,
    String itemUuid,
  ) => hkdfSha512(
    ikm: masterKey,
    info: Uint8List.fromList(
      utf8.encode('tamalock.v2.item-nonce:${itemUuid.toLowerCase()}'),
    ),
    outputLength: 4,
  );

  static Future<Uint8List> deriveThumbKey(
    Uint8List masterKey,
    String itemUuid,
  ) => hkdfSha512(
    ikm: masterKey,
    info: Uint8List.fromList(
      utf8.encode('tamalock.v2.thumb:${itemUuid.toLowerCase()}'),
    ),
  );

  static Future<Uint8List> deriveTrickplayKey(
    Uint8List masterKey,
    String itemUuid,
  ) => hkdfSha512(
    ikm: masterKey,
    info: Uint8List.fromList(
      utf8.encode('tamalock.v2.trickplay:${itemUuid.toLowerCase()}'),
    ),
  );

  static Future<Uint8List> deriveSubtitleKey(
    Uint8List masterKey,
    String subUuid,
  ) => hkdfSha512(
    ikm: masterKey,
    info: Uint8List.fromList(
      utf8.encode('tamalock.v2.sub:${subUuid.toLowerCase()}'),
    ),
  );

  static Future<Uint8List> deriveMetaKey(
    Uint8List masterKey,
    String deviceUuid,
  ) => hkdfSha512(
    ikm: masterKey,
    info: Uint8List.fromList(
      utf8.encode('tamalock.v2.meta:${deviceUuid.toLowerCase()}'),
    ),
  );

  static Future<Uint8List> deriveHeaderKey(Uint8List masterKey) => hkdfSha512(
    ikm: masterKey,
    info: Uint8List.fromList(utf8.encode('tamalock.v2.header')),
  );

  // -------------------------------------------------------------------------
  // Argon2id Password Key Slot (RFC 9106)
  // -------------------------------------------------------------------------

  static const int minArgon2MemoryKiB = 1024;
  static const int maxArgon2MemoryKiB = 262144;
  static const int minArgon2Iterations = 1;
  static const int maxArgon2Iterations = 16;
  static const int minArgon2Parallelism = 1;
  static const int maxArgon2Parallelism = 16;

  /// Validates untrusted Argon2id parameters from a manifest to prevent OOM/CPU DoS.
  static void validateArgon2Params(Argon2idParams params, int saltLength) {
    params.validate(errorCode: 'corrupted_container');
    if (saltLength < 16 || saltLength > 64) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Untrusted or out-of-bounds Argon2id parameters.',
      );
    }
  }

  /// Derives a 256-bit KEK from [password] and [salt] using RFC 9106 Argon2id.
  ///
  /// Uses the native C11 Argon2id FFI implementation (`tamalock_native_ffi`)
  /// inside a background [Isolate] for ~150 ms unlocks across all platforms,
  /// falling back automatically to pure-Dart `cryptography` in a background
  /// [Isolate] if the native library is unavailable.
  static Future<Uint8List> derivePasswordKey({
    required String password,
    required Uint8List salt,
    Argon2idParams params = const Argon2idParams(),
  }) async {
    if (password.isEmpty) {
      throw const VaultCryptoException(
        'invalid_argument',
        'Password cannot be empty.',
      );
    }
    validateArgon2Params(params, salt.length);
    final pwBytes = Uint8List.fromList(utf8.encode(password));
    final saltCopy = Uint8List.fromList(salt);
    try {
      final nativeOut = await TamalockNativeArgon2id.deriveKey(
        password: pwBytes,
        salt: saltCopy,
        memoryKiB: params.memoryKiB,
        iterations: params.iterations,
        parallelism: params.parallelism,
        hashLength: params.hashLength,
      );
      if (nativeOut != null) {
        return nativeOut;
      }
      final memoryKiB = params.memoryKiB;
      final iterations = params.iterations;
      final parallelism = params.parallelism;
      final hashLength = params.hashLength;
      return await Isolate.run(() async {
        final kdf = Argon2id(
          memory: memoryKiB,
          iterations: iterations,
          parallelism: parallelism,
          hashLength: hashLength,
        );
        SecretKey? derived;
        try {
          derived = await kdf.deriveKey(
            secretKey: SecretKey(pwBytes),
            nonce: saltCopy,
          );
          return Uint8List.fromList(await derived.extractBytes());
        } finally {
          zeroize(pwBytes);
          derived?.destroy();
        }
      });
    } finally {
      zeroize(pwBytes);
    }
  }

  /// Canonical AAD for slot key wrapping: `tamalock.v2.slot:<boxId>:<slotId>`.
  static Uint8List slotWrapAad(String boxId, String slotId) =>
      Uint8List.fromList(
        utf8.encode('tamalock.v2.slot:${boxId.toLowerCase()}:$slotId'),
      );

  /// Wraps [masterKey] with [kek] using AES-256-GCM.
  /// Output format: `nonce(12) || ciphertext(32) || tag(16)` (60 bytes).
  static Future<Uint8List> wrapMasterKey({
    required Uint8List masterKey,
    required Uint8List kek,
    required String boxId,
    required String slotId,
    Uint8List? nonceOverride,
  }) async {
    if (masterKey.length != keyLength) {
      throw const VaultCryptoException(
        'invalid_key',
        'Master key must be 32 bytes.',
      );
    }
    return sealBlob(
      plaintext: masterKey,
      key: kek,
      aad: slotWrapAad(boxId, slotId),
      nonceOverride: nonceOverride,
    );
  }

  /// Unwraps a 32-byte Master Key from `nonce(12) || ciphertext(32) || tag(16)`.
  static Future<Uint8List> unwrapMasterKey({
    required Uint8List wrappedMasterKey,
    required Uint8List kek,
    required String boxId,
    required String slotId,
  }) async {
    try {
      final mk = await openBlob(
        sealedBlob: wrappedMasterKey,
        key: kek,
        aad: slotWrapAad(boxId, slotId),
      );
      if (mk.length != keyLength) {
        zeroize(mk);
        throw const VaultCryptoException(
          'invalid_credentials',
          'Unwrapped master key length mismatch.',
        );
      }
      return mk;
    } on VaultCryptoException {
      throw const VaultCryptoException(
        'invalid_credentials',
        'Invalid password or key slot credential.',
      );
    }
  }

  // -------------------------------------------------------------------------
  // Hybrid Post-Quantum Key Slot (ML-KEM-1024 + X25519)
  // -------------------------------------------------------------------------

  /// Generates a hybrid ML-KEM-1024 + X25519 keypair from optional 96-byte
  /// [seed96] (`mlkemSeed64 || x25519Seed32`).
  static Future<HybridPqKeyPair> generateHybridPqKeyPair({
    Uint8List? seed96,
  }) async {
    final seed = seed96 != null
        ? Uint8List.fromList(seed96)
        : randomBytes(hybridSeedLength);
    if (seed.length != hybridSeedLength) {
      zeroize(seed);
      throw VaultCryptoException(
        'invalid_seed',
        'Hybrid PQ seed must be $hybridSeedLength bytes.',
      );
    }
    final mlkemSeed = Uint8List.fromList(seed.sublist(0, 64));
    final xSeed = Uint8List.fromList(seed.sublist(64, 96));

    try {
      final mlKem = await Isolate.run(() {
        try {
          return MlKem1024.generateKeyPair(seed64: mlkemSeed);
        } finally {
          zeroize(mlkemSeed);
        }
      });
      final xPair = await _x25519.newKeyPairFromSeed(xSeed);
      final xPub = await xPair.extractPublicKey();
      xPair.destroy();

      return HybridPqKeyPair(
        mlKem: mlKem,
        x25519PublicKey: Uint8List.fromList(xPub.bytes),
        x25519PrivateSeed: xSeed,
        seed96: seed,
      );
    } catch (_) {
      zeroize(seed);
      zeroize(xSeed);
      rethrow;
    } finally {
      zeroize(mlkemSeed);
    }
  }

  /// Derives the hybrid KEK:
  /// `HKDF-SHA-512(ikm: ss_pq || ss_x, salt: slotSalt, info: "tamalock.v2.hybrid.mlkem1024+x25519" || ct_pq || epk_x)`
  static Future<Uint8List> deriveHybridKek({
    required Uint8List pqSharedSecret,
    required Uint8List x25519SharedSecret,
    required Uint8List salt,
    required Uint8List pqCiphertext,
    required Uint8List x25519EphemeralPublicKey,
  }) async {
    final ikm = Uint8List(pqSharedSecret.length + x25519SharedSecret.length)
      ..setRange(0, pqSharedSecret.length, pqSharedSecret)
      ..setRange(
        pqSharedSecret.length,
        pqSharedSecret.length + x25519SharedSecret.length,
        x25519SharedSecret,
      );
    final prefix = utf8.encode('tamalock.v2.hybrid.mlkem1024+x25519');
    final info = Uint8List(
      prefix.length + pqCiphertext.length + x25519EphemeralPublicKey.length,
    );
    var pos = 0;
    info.setRange(pos, pos + prefix.length, prefix);
    pos += prefix.length;
    info.setRange(pos, pos + pqCiphertext.length, pqCiphertext);
    pos += pqCiphertext.length;
    info.setRange(
      pos,
      pos + x25519EphemeralPublicKey.length,
      x25519EphemeralPublicKey,
    );

    try {
      return await hkdfSha512(ikm: ikm, salt: salt, info: info);
    } finally {
      zeroize(ikm);
    }
  }

  /// Wraps [masterKey] to a recipient's hybrid public key `(recipientPqEk, recipientX25519Pub)`.
  static Future<HybridPqSlotWrapResult> wrapMasterKeyHybridPq({
    required Uint8List masterKey,
    required Uint8List recipientPqEk,
    required Uint8List recipientX25519Pub,
    required String boxId,
    required String slotId,
    Uint8List? saltOverride,
    Uint8List? pqRandomM32Override,
    Uint8List? x25519EphemeralSeed32Override,
    Uint8List? wrapNonceOverride,
  }) async {
    final salt = saltOverride ?? randomBytes(saltLength);
    final pqEkCopy = Uint8List.fromList(recipientPqEk);
    final pqRandomCopy = pqRandomM32Override != null
        ? Uint8List.fromList(pqRandomM32Override)
        : null;
    final MlKem1024Encapsulation pqEnc;
    try {
      pqEnc = await Isolate.run(() {
        try {
          return MlKem1024.encapsulate(pqEkCopy, randomM32: pqRandomCopy);
        } finally {
          if (pqRandomCopy != null) zeroize(pqRandomCopy);
        }
      });
    } finally {
      if (pqRandomCopy != null) zeroize(pqRandomCopy);
    }
    SimpleKeyPair? ephemPair;
    SecretKey? xSecret;
    Uint8List? xSs;
    Uint8List? kek;
    try {
      ephemPair = x25519EphemeralSeed32Override != null
          ? await _x25519.newKeyPairFromSeed(x25519EphemeralSeed32Override)
          : await _x25519.newKeyPair();
      final ephemPub = Uint8List.fromList(
        (await ephemPair.extractPublicKey()).bytes,
      );
      xSecret = await _x25519.sharedSecretKey(
        keyPair: ephemPair,
        remotePublicKey: SimplePublicKey(
          recipientX25519Pub,
          type: KeyPairType.x25519,
        ),
      );
      xSs = Uint8List.fromList(await xSecret.extractBytes());
      kek = await deriveHybridKek(
        pqSharedSecret: pqEnc.sharedSecret,
        x25519SharedSecret: xSs,
        salt: salt,
        pqCiphertext: pqEnc.ciphertext,
        x25519EphemeralPublicKey: ephemPub,
      );
      final wrapped = await wrapMasterKey(
        masterKey: masterKey,
        kek: kek,
        boxId: boxId,
        slotId: slotId,
        nonceOverride: wrapNonceOverride,
      );
      return HybridPqSlotWrapResult(
        pqCiphertext: pqEnc.ciphertext,
        x25519EphemeralPublicKey: ephemPub,
        salt: salt,
        wrappedMasterKey: wrapped,
      );
    } finally {
      pqEnc.zeroizeSecret();
      xSecret?.destroy();
      ephemPair?.destroy();
      if (xSs != null) zeroize(xSs);
      if (kek != null) zeroize(kek);
    }
  }

  /// Unwraps a Master Key from a hybrid PQ slot using the device's 96-byte
  /// hardware-backed [recipientSeed96].
  static Future<Uint8List> unwrapMasterKeyHybridPq({
    required Uint8List recipientSeed96,
    required Uint8List pqCiphertext,
    required Uint8List x25519EphemeralPublicKey,
    required Uint8List salt,
    required Uint8List wrappedMasterKey,
    required String boxId,
    required String slotId,
  }) async {
    final kp = await generateHybridPqKeyPair(seed96: recipientSeed96);
    Uint8List? pqSs;
    Uint8List? xSs;
    Uint8List? kek;
    try {
      final dkCopy = Uint8List.fromList(kp.mlKem.decapsulationKey);
      final ctCopy = Uint8List.fromList(pqCiphertext);
      final Uint8List pqSecret;
      try {
        pqSecret = await Isolate.run(() {
          try {
            return MlKem1024.decapsulate(dkCopy, ctCopy);
          } finally {
            zeroize(dkCopy);
          }
        });
      } finally {
        zeroize(dkCopy);
      }
      pqSs = pqSecret;
      final xPair = await _x25519.newKeyPairFromSeed(kp.x25519PrivateSeed);
      final xSecret = await _x25519.sharedSecretKey(
        keyPair: xPair,
        remotePublicKey: SimplePublicKey(
          x25519EphemeralPublicKey,
          type: KeyPairType.x25519,
        ),
      );
      xSs = Uint8List.fromList(await xSecret.extractBytes());
      xSecret.destroy();
      xPair.destroy();
      kek = await deriveHybridKek(
        pqSharedSecret: pqSecret,
        x25519SharedSecret: xSs,
        salt: salt,
        pqCiphertext: pqCiphertext,
        x25519EphemeralPublicKey: x25519EphemeralPublicKey,
      );
      return await unwrapMasterKey(
        wrappedMasterKey: wrappedMasterKey,
        kek: kek,
        boxId: boxId,
        slotId: slotId,
      );
    } finally {
      kp.zeroize();
      if (pqSs != null) zeroize(pqSs);
      if (xSs != null) zeroize(xSs);
      if (kek != null) zeroize(kek);
    }
  }

  // -------------------------------------------------------------------------
  // Authenticated Sealed Blobs (`nonce(12) || ciphertext || tag(16)`)
  // -------------------------------------------------------------------------

  static Future<Uint8List> sealBlob({
    required Uint8List plaintext,
    required Uint8List key,
    required Uint8List aad,
    Uint8List? nonceOverride,
  }) async {
    final nonce = nonceOverride ?? randomBytes(gcmNonceLength);
    if (nonce.length != gcmNonceLength) {
      throw const VaultCryptoException(
        'invalid_nonce',
        'AES-GCM nonce must be 12 bytes.',
      );
    }
    final box = await _aesGcm.encrypt(
      plaintext,
      secretKey: SecretKey(key),
      nonce: nonce,
      aad: aad,
    );
    final out = Uint8List(
      gcmNonceLength + box.cipherText.length + gcmTagLength,
    );
    out.setRange(0, gcmNonceLength, nonce);
    out.setRange(
      gcmNonceLength,
      gcmNonceLength + box.cipherText.length,
      box.cipherText,
    );
    out.setRange(
      gcmNonceLength + box.cipherText.length,
      out.length,
      box.mac.bytes,
    );
    return out;
  }

  static Future<Uint8List> openBlob({
    required Uint8List sealedBlob,
    required Uint8List key,
    required Uint8List aad,
  }) async {
    if (sealedBlob.length < gcmNonceLength + gcmTagLength) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Sealed blob shorter than nonce + GCM tag.',
      );
    }
    final nonce = Uint8List.sublistView(sealedBlob, 0, gcmNonceLength);
    final ctEnd = sealedBlob.length - gcmTagLength;
    final cipherText = Uint8List.sublistView(sealedBlob, gcmNonceLength, ctEnd);
    final mac = Mac(Uint8List.sublistView(sealedBlob, ctEnd));
    try {
      final plain = await _aesGcm.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: mac),
        secretKey: SecretKey(key),
        aad: aad,
      );
      return Uint8List.fromList(plain);
    } on SecretBoxAuthenticationError {
      throw const VaultCryptoException(
        'authentication_failed',
        'AES-256-GCM authentication tag verification failed.',
      );
    }
  }
}
