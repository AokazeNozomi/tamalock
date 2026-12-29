import 'package:flutter/services.dart';

import '../core/crypto/pq_crypto.dart';

/// Maps cryptographic, platform, and generic exceptions into concise user copy.
abstract final class VaultErrorFormatter {
  static String format(Object error) {
    if (error is VaultCryptoException) {
      return switch (error.code) {
        'invalid_credentials' => 'Incorrect password.',
        'box_locked' => 'Unlock this box first.',
        'box_not_found' => 'Box could not be found.',
        'biometric_auth_failed' => 'Biometric authentication failed.',
        _ => error.message,
      };
    }
    if (error is PlatformException) {
      return error.message ?? error.code;
    }
    return error.toString().replaceFirst('Exception: ', '');
  }
}
