import 'package:flutter/services.dart';

import '../core/crypto/pq_crypto.dart';
import '../i18n/strings.g.dart';

/// Maps cryptographic, platform, and generic exceptions into concise user copy.
abstract final class VaultErrorFormatter {
  static String format(Object error) {
    if (error is VaultCryptoException) {
      return switch (error.code) {
        'invalid_credentials' => t.app.errors.incorrectPassword,
        'box_locked' => t.app.errors.boxLocked,
        'box_not_found' => t.app.errors.boxNotFound,
        'biometric_auth_failed' => t.app.errors.biometricAuthFailed,
        _ => error.message,
      };
    }
    if (error is PlatformException) {
      return error.message ?? error.code;
    }
    if (error is StateError) {
      return error.message;
    }
    return error.toString().replaceFirst('Exception: ', '');
  }
}
