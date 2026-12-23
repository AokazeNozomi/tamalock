import 'dart:typed_data';

import '../crypto/pq_crypto.dart';

/// Platform-agnostic interface for hardware-backed 96-byte hybrid PQ biometric
/// seeds (`ML-KEM-1024 seed64 || X25519 seed32`).
abstract interface class BiometricPqSeedStore {
  Future<Uint8List> createSeed96(String account);
  Future<Uint8List> fetchSeed96(String account, {required String reason});
  Future<void> deleteSeed96(String account);
}

/// Deterministic in-memory biometric PQ seed store for tests & desktop fallback.
final class InMemoryBiometricPqSeedStore implements BiometricPqSeedStore {
  final Map<String, Uint8List> _seeds = {};
  bool shouldFailAuth = false;

  @override
  Future<Uint8List> createSeed96(String account) async {
    final seed = PqCrypto.randomBytes(PqCrypto.hybridSeedLength);
    _seeds[account] = Uint8List.fromList(seed);
    return seed;
  }

  @override
  Future<Uint8List> fetchSeed96(
    String account, {
    required String reason,
  }) async {
    if (shouldFailAuth) {
      throw const VaultCryptoException(
        'biometric_auth_failed',
        'Biometric authentication failed.',
      );
    }
    final seed = _seeds[account];
    if (seed == null) {
      throw const VaultCryptoException(
        'biometric_key_missing',
        'Biometric PQ key not found on this device.',
      );
    }
    return Uint8List.fromList(seed);
  }

  @override
  Future<void> deleteSeed96(String account) async {
    final existing = _seeds.remove(account);
    if (existing != null) PqCrypto.zeroize(existing);
  }
}
