import 'dart:convert';
import 'dart:typed_data';

import 'package:dart_mappable/dart_mappable.dart';

import '../models/json_mappers.dart';
import 'ml_kem_1024.dart';
import 'pq_crypto.dart';
import 'vault_uuid.dart';

part 'vault_manifest.mapper.dart';

/// Bridges immutable [Argon2idParams] (kept untouched inside `pq_crypto.dart`)
/// into `dart_mappable` serialization with its existing bounds checks intact.
final class Argon2idParamsMapper extends SimpleMapper<Argon2idParams> {
  const Argon2idParamsMapper();

  @override
  Argon2idParams decode(dynamic value) {
    if (value is Argon2idParams) return value;
    if (value is Map) {
      return Argon2idParams.fromJson(Map<String, dynamic>.from(value));
    }
    throw FormatException('Expected map for Argon2idParams, got $value');
  }

  @override
  dynamic encode(Argon2idParams self) => self.toJson();
}

/// Slot types supported in `.tamalock` v2 (`manifest.tml`).
@MappableEnum()
enum VaultKeySlotKind {
  @MappableValue('password_argon2id')
  password('password_argon2id'),
  @MappableValue('hybrid_mlkem1024_x25519')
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
@MappableClass(
  ignoreNull: true,
  includeCustomMappers: [Base64Uint8ListMapper(), Argon2idParamsMapper()],
)
final class VaultKeySlot with VaultKeySlotMappable {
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

  @MappableField(key: 'saltB64')
  final Uint8List salt;

  @MappableField(key: 'wrappedMasterKeyB64')
  final Uint8List wrappedMasterKey;

  @MappableField(key: 'argon2')
  final Argon2idParams? argon2Params;

  final String? biometricAccount;

  @MappableField(key: 'pqCiphertextB64')
  final Uint8List? pqCiphertext;

  @MappableField(key: 'x25519EphemeralPublicKeyB64')
  final Uint8List? x25519EphemeralPublicKey;

  factory VaultKeySlot.fromJson(Map<String, dynamic> json) {
    final kindRaw = json['kind'];
    if (kindRaw is String) {
      VaultKeySlotKind.fromWire(kindRaw);
    }
    return VaultKeySlotMapper.fromMap(json);
  }
}

/// Encrypted box metadata payload sealed inside `manifest.tml`.
///
/// Never stored in plaintext on disk or in iCloud Drive.
@MappableClass(includeCustomMappers: [EpochMillisDateTimeMapper()])
final class DecryptedBoxHeader with DecryptedBoxHeaderMappable {
  const DecryptedBoxHeader({
    required this.name,
    this.storageLocation = 'local',
    required this.createdAt,
    required this.updatedAt,
  });

  final String name;
  final String storageLocation; // 'local' | 'icloud' | 'synced_folder'

  @MappableField(key: 'createdAtMs')
  final DateTime createdAt;

  @MappableField(key: 'updatedAtMs')
  final DateTime updatedAt;

  factory DecryptedBoxHeader.fromJson(Map<String, dynamic> json) =>
      DecryptedBoxHeaderMapper.fromMap(json);
}

/// Public `.tamalock/manifest.tml` v2 document.
///
/// Contains **zero** plaintext box names, item names, folder names, or media
/// metadata — only the opaque `boxId`, cipher suite identifier, PQ/Argon2id
/// key slots, and the AES-256-GCM encrypted [DecryptedBoxHeader].
@MappableClass(
  ignoreNull: true,
  includeCustomMappers: [Base64Uint8ListMapper(), Argon2idParamsMapper()],
)
final class VaultManifestV2 with VaultManifestV2Mappable {
  const VaultManifestV2({
    required this.boxId,
    required this.slots,
    required this.encryptedHeader,
    this.version = currentVersion,
    this.cipherSuite = PqCrypto.cipherSuiteId,
  });

  static const int currentVersion = 2;
  static const int maxSlotCount = 16;
  static const int maxPasswordSlotCount = 4;
  static const int maxManifestBytes = 256 * 1024;

  final int version;
  final String boxId;
  final String cipherSuite;
  final List<VaultKeySlot> slots;

  @MappableField(key: 'encryptedHeaderB64')
  final Uint8List encryptedHeader;

  bool get hasPasswordSlot =>
      slots.any((s) => s.kind == VaultKeySlotKind.password);

  bool get hasBiometricPqSlot =>
      slots.any((s) => s.kind == VaultKeySlotKind.hybridPqBiometric);

  static Uint8List headerAad(String boxId) => Uint8List.fromList(
    utf8.encode('tamalock.v2.header:${boxId.toLowerCase()}'),
  );

  /// Encrypts [header] with `HKDF-SHA-512(MK, "tamalock.v2.header")`.
  static Future<Uint8List> sealHeader({
    required DecryptedBoxHeader header,
    required Uint8List masterKey,
    required String boxId,
    Uint8List? nonceOverride,
  }) async {
    final key = await PqCrypto.deriveHeaderKey(masterKey);
    final plain = Uint8List.fromList(utf8.encode(jsonEncode(header.toMap())));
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
      } on ArgumentError {
        continue;
      }
    }
    throw const VaultCryptoException(
      'invalid_credentials',
      'Hybrid PQ biometric unwrap failed.',
    );
  }

  Uint8List encodeBytes() =>
      Uint8List.fromList(utf8.encode(jsonEncode(toMap())));

  factory VaultManifestV2.fromJson(Map<String, dynamic> json) {
    try {
      final rawVersion = json['version'];
      if (rawVersion is! num) {
        throw const VaultCryptoException(
          'corrupted_container',
          'Malformed manifest version field.',
        );
      }
      final version = rawVersion.toInt();
      if (version != currentVersion) {
        throw VaultCryptoException(
          'unsupported_version',
          'Unsupported manifest version: $version (expected $currentVersion).',
        );
      }
      final cipherSuite = json['cipherSuite'];
      if (cipherSuite != PqCrypto.cipherSuiteId) {
        throw VaultCryptoException(
          'corrupted_container',
          'Unsupported cipherSuite: $cipherSuite.',
        );
      }
      final rawSlots = json['slots'];
      if (rawSlots is! List ||
          rawSlots.isEmpty ||
          rawSlots.length > maxSlotCount) {
        throw const VaultCryptoException(
          'corrupted_container',
          'Manifest slot count out of bounds.',
        );
      }
      for (final rawSlot in rawSlots) {
        if (rawSlot is Map && rawSlot['kind'] is String) {
          VaultKeySlotKind.fromWire(rawSlot['kind'] as String);
        }
      }
      final decoded = VaultManifestV2Mapper.fromMap(json);
      return _validateBounds(decoded);
    } on VaultCryptoException {
      rethrow;
    } on MapperException catch (e) {
      throw VaultCryptoException(
        'corrupted_container',
        'Malformed manifest JSON field: $e',
      );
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

  static VaultManifestV2 _validateBounds(VaultManifestV2 manifest) {
    final safeBoxId = VaultUuid.requireSafeId(
      manifest.boxId,
      fieldName: 'boxId',
    );
    final seenSlotIds = <String>{};
    var passwordSlotCount = 0;
    final sanitizedSlots = <VaultKeySlot>[];
    for (final s in manifest.slots) {
      final safeSlotId = VaultUuid.requireSafeId(s.slotId, fieldName: 'slotId');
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
      sanitizedSlots.add(s.copyWith(slotId: safeSlotId));
    }
    return manifest.copyWith(boxId: safeBoxId, slots: sanitizedSlots);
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
