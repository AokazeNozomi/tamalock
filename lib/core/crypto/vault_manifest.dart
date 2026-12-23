import 'dart:convert';
import 'dart:typed_data';

import 'vault_uuid.dart';
import 'ml_kem_1024.dart';
import 'pq_crypto.dart';

/// Slot types supported in `.tamalock` v2 (`manifest.tml`).
enum VaultKeySlotKind {
  password('password_argon2id'),
  hybridPqBiometric('hybrid_mlkem1024_x25519');

  const VaultKeySlotKind(this.wireValue);
  final String wireValue;

  static VaultKeySlotKind fromWire(String value) => values.firstWhere(
    (k) => k.wireValue == value,
    orElse: () => throw VaultCryptoException(
      'unsupported_slot',
      'Unsupported key slot kind: $value',
    ),
  );
}

/// Public key slot entry inside `manifest.tml` (zero plaintext secrets).
final class VaultKeySlot {
  const VaultKeySlot({
    required this.slotId,
    required this.kind,
    required this.salt,
    required this.wrappedMasterKey,
    this.argon2Params,
    this.biometricAccount,
    this.pqCiphertext,
    this.x25519EphemeralPublicKey,
  });

  final String slotId;
  final VaultKeySlotKind kind;
  final Uint8List salt;
  final Uint8List wrappedMasterKey;
  final Argon2idParams? argon2Params;
  final String? biometricAccount;
  final Uint8List? pqCiphertext;
  final Uint8List? x25519EphemeralPublicKey;

  Map<String, dynamic> toJson() => {
    'slotId': slotId,
    'kind': kind.wireValue,
    'saltB64': base64Encode(salt),
    'wrappedMasterKeyB64': base64Encode(wrappedMasterKey),
    if (argon2Params != null) 'argon2': argon2Params!.toJson(),
    if (biometricAccount != null) 'biometricAccount': biometricAccount,
    if (pqCiphertext != null) 'pqCiphertextB64': base64Encode(pqCiphertext!),
    if (x25519EphemeralPublicKey != null)
      'x25519EphemeralPublicKeyB64': base64Encode(x25519EphemeralPublicKey!),
  };

  factory VaultKeySlot.fromJson(Map<String, dynamic> json) => VaultKeySlot(
    slotId: json['slotId'] as String,
    kind: VaultKeySlotKind.fromWire(json['kind'] as String),
    salt: base64Decode(json['saltB64'] as String),
    wrappedMasterKey: base64Decode(json['wrappedMasterKeyB64'] as String),
    argon2Params: json['argon2'] != null
        ? Argon2idParams.fromJson(
            Map<String, dynamic>.from(json['argon2'] as Map),
          )
        : null,
    biometricAccount: json['biometricAccount'] as String?,
    pqCiphertext: json['pqCiphertextB64'] != null
        ? base64Decode(json['pqCiphertextB64'] as String)
        : null,
    x25519EphemeralPublicKey: json['x25519EphemeralPublicKeyB64'] != null
        ? base64Decode(json['x25519EphemeralPublicKeyB64'] as String)
        : null,
  );
}

/// Encrypted box metadata payload sealed inside `manifest.tml`.
///
/// Never stored in plaintext on disk or in iCloud Drive.
final class DecryptedBoxHeader {
  const DecryptedBoxHeader({
    required this.name,
    required this.storageLocation,
    required this.createdAt,
    required this.updatedAt,
  });

  final String name;
  final String storageLocation; // 'local' | 'icloud'
  final DateTime createdAt;
  final DateTime updatedAt;

  DecryptedBoxHeader copyWith({
    String? name,
    String? storageLocation,
    DateTime? updatedAt,
  }) => DecryptedBoxHeader(
    name: name ?? this.name,
    storageLocation: storageLocation ?? this.storageLocation,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'storageLocation': storageLocation,
    'createdAtMs': createdAt.toUtc().millisecondsSinceEpoch,
    'updatedAtMs': updatedAt.toUtc().millisecondsSinceEpoch,
  };

  factory DecryptedBoxHeader.fromJson(Map<String, dynamic> json) =>
      DecryptedBoxHeader(
        name: json['name'] as String,
        storageLocation: (json['storageLocation'] as String?) ?? 'local',
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (json['createdAtMs'] as num).toInt(),
          isUtc: true,
        ),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          (json['updatedAtMs'] as num).toInt(),
          isUtc: true,
        ),
      );
}

/// Public `.tamalock/manifest.tml` v2 document.
///
/// Contains **zero** plaintext box names, item names, folder names, or media
/// metadata — only the opaque `boxId`, cipher suite identifier, PQ/Argon2id
/// key slots, and the AES-256-GCM encrypted [DecryptedBoxHeader].
final class VaultManifestV2 {
  const VaultManifestV2({
    required this.boxId,
    required this.slots,
    required this.encryptedHeader,
    this.version = currentVersion,
    this.cipherSuite = PqCrypto.cipherSuiteId,
  });

  static const int currentVersion = 2;

  final int version;
  final String boxId;
  final String cipherSuite;
  final List<VaultKeySlot> slots;
  final Uint8List encryptedHeader;

  bool get hasPasswordSlot =>
      slots.any((s) => s.kind == VaultKeySlotKind.password);

  bool get hasBiometricPqSlot =>
      slots.any((s) => s.kind == VaultKeySlotKind.hybridPqBiometric);

  static Uint8List headerAad(String boxId) =>
      Uint8List.fromList(utf8.encode('tamalock.v2.header:${boxId.toLowerCase()}'));

  /// Encrypts [header] with `HKDF-SHA-512(MK, "tamalock.v2.header")`.
  static Future<Uint8List> sealHeader({
    required DecryptedBoxHeader header,
    required Uint8List masterKey,
    required String boxId,
    Uint8List? nonceOverride,
  }) async {
    final key = await PqCrypto.deriveHeaderKey(masterKey);
    final plain = Uint8List.fromList(utf8.encode(jsonEncode(header.toJson())));
    try {
      return await PqCrypto.sealBlob(
        plaintext: plain,
        key: key,
        aad: headerAad(boxId),
        nonceOverride: nonceOverride,
      );
    } finally {
      PqCrypto.zeroize(plain);
      PqCrypto.zeroize(key);
    }
  }

  /// Decrypts [encryptedHeader] using [masterKey].
  Future<DecryptedBoxHeader> decryptHeader(Uint8List masterKey) async {
    final key = await PqCrypto.deriveHeaderKey(masterKey);
    Uint8List? plain;
    try {
      plain = await PqCrypto.openBlob(
        sealedBlob: encryptedHeader,
        key: key,
        aad: headerAad(boxId),
      );
      final map = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
      return DecryptedBoxHeader.fromJson(map);
    } finally {
      if (plain != null) PqCrypto.zeroize(plain);
      PqCrypto.zeroize(key);
    }
  }

  static const int maxSlotCount = 16;

  /// Attempts to unwrap the Master Key via any Argon2id password slot.
  Future<Uint8List> unlockWithPassword(String password) async {
    final pwSlots = slots
        .where((s) => s.kind == VaultKeySlotKind.password)
        .toList();
    if (pwSlots.isEmpty) {
      throw const VaultCryptoException(
        'missing_slot',
        'Box has no password slot.',
      );
    }
    for (final slot in pwSlots) {
      if (slot.wrappedMasterKey.length != 60) continue;
      final kek = await PqCrypto.derivePasswordKey(
        password: password,
        salt: slot.salt,
        params: slot.argon2Params ?? const Argon2idParams(),
      );
      try {
        return await PqCrypto.unwrapMasterKey(
          wrappedMasterKey: slot.wrappedMasterKey,
          kek: kek,
          boxId: boxId,
          slotId: slot.slotId,
        );
      } on VaultCryptoException catch (e) {
        if (e.code != 'invalid_credentials' &&
            e.code != 'authentication_failed') {
          rethrow;
        }
        // Try next slot if multiple exist.
      } finally {
        PqCrypto.zeroize(kek);
      }
    }
    throw const VaultCryptoException(
      'invalid_credentials',
      'Invalid password.',
    );
  }

  /// Attempts to unwrap the Master Key via a hybrid PQ biometric slot.
  Future<Uint8List> unlockWithHybridPqSeed({
    required Uint8List recipientSeed96,
    String? biometricAccount,
  }) async {
    final pqSlots = slots.where((s) {
      if (s.kind != VaultKeySlotKind.hybridPqBiometric) return false;
      if (biometricAccount != null && s.biometricAccount != biometricAccount) {
        return false;
      }
      return true;
    }).toList();

    if (pqSlots.isEmpty) {
      throw const VaultCryptoException(
        'missing_slot',
        'No matching hybrid PQ biometric slot found.',
      );
    }
    for (final slot in pqSlots) {
      final ct = slot.pqCiphertext;
      final epk = slot.x25519EphemeralPublicKey;
      if (ct == null ||
          ct.length != MlKem1024.ciphertextLength ||
          epk == null ||
          epk.length != 32 ||
          slot.wrappedMasterKey.length != 60 ||
          slot.salt.length < 16 ||
          slot.salt.length > 64) {
        continue;
      }
      try {
        return await PqCrypto.unwrapMasterKeyHybridPq(
          recipientSeed96: recipientSeed96,
          pqCiphertext: ct,
          x25519EphemeralPublicKey: epk,
          salt: slot.salt,
          wrappedMasterKey: slot.wrappedMasterKey,
          boxId: boxId,
          slotId: slot.slotId,
        );
      } on VaultCryptoException catch (e) {
        if (e.code != 'invalid_credentials' &&
            e.code != 'authentication_failed') {
          rethrow;
        }
        // Try next matching slot.
      } on ArgumentError {
        continue;
      }
    }
    throw const VaultCryptoException(
      'invalid_credentials',
      'Hybrid PQ biometric unwrap failed.',
    );
  }

  VaultManifestV2 copyWith({
    List<VaultKeySlot>? slots,
    Uint8List? encryptedHeader,
  }) => VaultManifestV2(
    version: version,
    boxId: boxId,
    cipherSuite: cipherSuite,
    slots: slots ?? this.slots,
    encryptedHeader: encryptedHeader ?? this.encryptedHeader,
  );

  Map<String, dynamic> toJson() => {
    'version': version,
    'boxId': boxId,
    'cipherSuite': cipherSuite,
    'slots': slots.map((s) => s.toJson()).toList(),
    'encryptedHeaderB64': base64Encode(encryptedHeader),
  };

  Uint8List encodeBytes() =>
      Uint8List.fromList(utf8.encode(jsonEncode(toJson())));

  static const int maxPasswordSlotCount = 4;
  static const int maxManifestBytes = 256 * 1024;

  factory VaultManifestV2.fromJson(Map<String, dynamic> json) {
    try {
      final version = (json['version'] as num).toInt();
      if (version != currentVersion) {
        throw VaultCryptoException(
          'unsupported_version',
          'Unsupported manifest version: $version (expected $currentVersion).',
        );
      }
      final cipherSuite = json['cipherSuite'] as String;
      if (cipherSuite != PqCrypto.cipherSuiteId) {
        throw VaultCryptoException(
          'corrupted_container',
          'Unsupported cipherSuite: $cipherSuite.',
        );
      }
      final rawSlots = (json['slots'] as List).cast<Map<dynamic, dynamic>>();
      if (rawSlots.isEmpty || rawSlots.length > maxSlotCount) {
        throw const VaultCryptoException(
          'corrupted_container',
          'Manifest slot count out of bounds.',
        );
      }
      final safeBoxId = VaultUuid.requireSafeId(
        json['boxId'] as String,
        fieldName: 'boxId',
      );
      final seenSlotIds = <String>{};
      var passwordSlotCount = 0;
      final parsedSlots = <VaultKeySlot>[];
      for (final raw in rawSlots) {
        final s = VaultKeySlot.fromJson(Map<String, dynamic>.from(raw));
        final safeSlotId = VaultUuid.requireSafeId(
          s.slotId,
          fieldName: 'slotId',
        );
        if (!seenSlotIds.add(safeSlotId)) {
          throw VaultCryptoException(
            'corrupted_container',
            'Duplicate slotId $safeSlotId in manifest.',
          );
        }
        if (s.kind == VaultKeySlotKind.password) {
          passwordSlotCount++;
          if (passwordSlotCount > maxPasswordSlotCount) {
            throw const VaultCryptoException(
              'corrupted_container',
              'Manifest exceeds maximum password slot count.',
            );
          }
        }
        parsedSlots.add(
          VaultKeySlot(
            slotId: safeSlotId,
            kind: s.kind,
            salt: s.salt,
            wrappedMasterKey: s.wrappedMasterKey,
            argon2Params: s.argon2Params,
            biometricAccount: s.biometricAccount,
            pqCiphertext: s.pqCiphertext,
            x25519EphemeralPublicKey: s.x25519EphemeralPublicKey,
          ),
        );
      }
      return VaultManifestV2(
        version: version,
        boxId: safeBoxId,
        cipherSuite: cipherSuite,
        slots: parsedSlots,
        encryptedHeader: base64Decode(json['encryptedHeaderB64'] as String),
      );
    } on VaultCryptoException {
      rethrow;
    } on TypeError catch (e) {
      throw VaultCryptoException(
        'corrupted_container',
        'Malformed manifest JSON field: $e',
      );
    } on FormatException catch (e) {
      throw VaultCryptoException(
        'corrupted_container',
        'Malformed manifest encoding: $e',
      );
    }
  }

  factory VaultManifestV2.decodeBytes(Uint8List bytes) {
    if (bytes.length > maxManifestBytes) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Manifest exceeds maximum safe size.',
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } on FormatException catch (e) {
      throw VaultCryptoException(
        'corrupted_container',
        'Malformed manifest UTF-8 or JSON: $e',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Manifest JSON root is not an object.',
      );
    }
    return VaultManifestV2.fromJson(decoded);
  }
}
