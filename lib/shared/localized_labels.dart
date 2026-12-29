import '../core/models/vault_models.dart';
import '../i18n/strings.g.dart';

/// Localized display labels for pure-Dart [BiometryKind] enum values.
extension LocalizedBiometryKind on BiometryKind {
  String localizedName(Translations t) => switch (this) {
    BiometryKind.faceID => t.app.biometry.faceId,
    BiometryKind.touchID => t.app.biometry.touchId,
    BiometryKind.opticID => t.app.biometry.opticId,
    BiometryKind.fingerprint => t.app.biometry.fingerprint,
    BiometryKind.faceUnlock => t.app.biometry.faceUnlock,
    BiometryKind.windowsHello => t.app.biometry.windowsHello,
    BiometryKind.biometric || BiometryKind.none => t.app.biometry.generic,
  };
}

/// Localized display labels for pure-Dart [VaultCapabilities] storage copy.
extension LocalizedVaultCapabilities on VaultCapabilities {
  String localizedSyncStorageLabel(Translations t) =>
      cloudSyncKind == CloudSyncKind.icloud
      ? t.app.storage.iCloud
      : t.app.storage.syncedFolder;
}

/// Localized display labels for pure-Dart [UnlockPolicy] enum values.
extension LocalizedUnlockPolicy on UnlockPolicy {
  String localizedLabel(Translations t, BiometryKind biometry) {
    final bio = biometry.localizedName(t);
    return switch (this) {
      UnlockPolicy.passwordOnly => t.app.unlockPolicy.password,
      UnlockPolicy.biometricOnly => bio,
      UnlockPolicy.biometricOrPassword =>
        t.app.unlockPolicy.biometricOrPassword(biometry: bio),
    };
  }
}

/// Localized display labels for pure-Dart [BrowserSortMode] enum values.
extension LocalizedBrowserSortMode on BrowserSortMode {
  String localizedLabel(Translations t) => switch (this) {
    BrowserSortMode.newest => t.app.sort.newest,
    BrowserSortMode.oldest => t.app.sort.oldest,
    BrowserSortMode.recentlyViewed => t.app.sort.recentlyViewed,
    BrowserSortMode.nameAsc => t.app.sort.nameAsc,
    BrowserSortMode.nameDesc => t.app.sort.nameDesc,
    BrowserSortMode.largest => t.app.sort.largest,
    BrowserSortMode.manual => t.app.sort.manual,
  };
}

/// Localized progress copy for pure-Dart [ImportBatchProgress] snapshots.
extension LocalizedImportBatchProgress on ImportBatchProgress {
  String localizedLabel(Translations t) => isCancelling
      ? t.app.progress.stopping(completed: completed, total: total)
      : t.app.progress.encrypting(
          current: completed < total ? completed + 1 : total,
          total: total,
        );
}
