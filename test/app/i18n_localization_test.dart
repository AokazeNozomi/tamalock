import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/app/app_shell.dart';
import 'package:tamalock/shared/error_formatter.dart';
import 'package:tamalock/i18n/strings.g.dart';
import 'package:tamalock/shared/localized_labels.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/models/vault_models.dart';

import '../fakes/test_vault_harness.dart';

void main() {
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  group('slang localization & localized_labels', () {
    testWidgets(
      'TamalockMaterialShell provides TranslationProvider and MaterialLocalizations',
      (tester) async {
        final env = createTestVaultEnv(prefix: 'tamalock_i18n_shell_');
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: TamalockMaterialShell(
              home: Builder(
                builder: (context) => Scaffold(
                  body: Column(
                    children: [
                      Text(context.t.app.appName),
                      Text(MaterialLocalizations.of(context).okButtonLabel),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Tamalock'), findsOneWidget);
        expect(find.text('OK'), findsOneWidget);
      },
    );

    test('VaultErrorFormatter maps known crypto codes verbatim', () {
      expect(
        VaultErrorFormatter.format(
          const VaultCryptoException('invalid_credentials', 'raw'),
        ),
        'Incorrect password.',
      );
      expect(
        VaultErrorFormatter.format(
          const VaultCryptoException('box_locked', 'raw'),
        ),
        'Unlock this box first.',
      );
      expect(
        VaultErrorFormatter.format(
          const VaultCryptoException('box_not_found', 'raw'),
        ),
        'Box could not be found.',
      );
      expect(
        VaultErrorFormatter.format(
          const VaultCryptoException('biometric_auth_failed', 'raw'),
        ),
        'Biometric authentication failed.',
      );
    });

    test('plural rules match approved English copy verbatim', () {
      expect(
        t.shareTarget.itemsReadyToEncrypt(count: 1),
        '1 item ready to encrypt',
      );
      expect(
        t.shareTarget.itemsReadyToEncrypt(count: 3),
        '3 items ready to encrypt',
      );
      expect(t.shareTarget.itemCount(count: 1), '1 item');
      expect(t.shareTarget.itemCount(count: 3), '3 items');
      expect(t.shareTarget.saveItems(count: 1), 'Save 1 Item');
      expect(t.shareTarget.saveItems(count: 3), 'Save 3 Items');

      expect(t.boxBrowser.deleteSelectedTitle(count: 1), 'Delete 1 Item?');
      expect(t.boxBrowser.deleteSelectedTitle(count: 4), 'Delete 4 Items?');
      expect(t.boxBrowser.moveItemsHeader(count: 1), 'Move 1 Item');
      expect(t.boxBrowser.moveItemsHeader(count: 2), 'Move 2 Items');
      expect(t.boxBrowser.duplicatesSkipped(count: 1), 'Already in this box.');
      expect(t.boxBrowser.duplicatesSkipped(count: 3), '3 duplicates skipped.');
      expect(
        t.boxBrowser.importedWithDuplicates(importedCount: 2, count: 1),
        'Imported 2 · 1 duplicate skipped.',
      );
      expect(
        t.boxBrowser.importedWithDuplicates(importedCount: 2, count: 3),
        'Imported 2 · 3 duplicates skipped.',
      );

      expect(
        t.mediaPlayback.audio.summary(duration: '3:45', count: 1),
        '3:45 · 1 Clip',
      );
      expect(
        t.mediaPlayback.audio.summary(duration: '3:45', count: 4),
        '3:45 · 4 Clips',
      );
      expect(t.mediaPlayback.video.clipCount(count: 1), '1 Clip');
      expect(t.mediaPlayback.video.clipCount(count: 2), '2 Clips');
      expect(t.mediaPlayback.video.trackCount(count: 1), '1 Track');
      expect(t.mediaPlayback.video.trackCount(count: 3), '3 Tracks');
    });

    test('localized_labels extensions cover all enum & progress variants', () {
      expect(BiometryKind.faceID.localizedName(t), 'Face ID');
      expect(BiometryKind.touchID.localizedName(t), 'Touch ID');
      expect(BiometryKind.opticID.localizedName(t), 'Optic ID');
      expect(BiometryKind.fingerprint.localizedName(t), 'Fingerprint');
      expect(BiometryKind.faceUnlock.localizedName(t), 'Face Unlock');
      expect(BiometryKind.windowsHello.localizedName(t), 'Windows Hello');
      expect(BiometryKind.biometric.localizedName(t), 'Biometrics');
      expect(BiometryKind.none.localizedName(t), 'Biometrics');

      const iCloudCaps = VaultCapabilities(
        biometryKind: BiometryKind.faceID,
        isICloudAvailable: true,
      );
      const localCaps = VaultCapabilities(
        biometryKind: BiometryKind.none,
        isICloudAvailable: false,
      );
      expect(iCloudCaps.localizedSyncStorageLabel(t), 'iCloud');
      expect(localCaps.localizedSyncStorageLabel(t), 'Synced Folder');

      expect(
        UnlockPolicy.passwordOnly.localizedLabel(t, BiometryKind.faceID),
        'Password',
      );
      expect(
        UnlockPolicy.biometricOnly.localizedLabel(t, BiometryKind.faceID),
        'Face ID',
      );
      expect(
        UnlockPolicy.biometricOrPassword.localizedLabel(t, BiometryKind.faceID),
        'Face ID · Password',
      );

      expect(BrowserSortMode.newest.localizedLabel(t), 'Newest');
      expect(BrowserSortMode.oldest.localizedLabel(t), 'Oldest');
      expect(
        BrowserSortMode.recentlyViewed.localizedLabel(t),
        'Recently Viewed',
      );
      expect(BrowserSortMode.nameAsc.localizedLabel(t), 'Name A–Z');
      expect(BrowserSortMode.nameDesc.localizedLabel(t), 'Name Z–A');
      expect(BrowserSortMode.largest.localizedLabel(t), 'Size');
      expect(BrowserSortMode.manual.localizedLabel(t), 'Manual');

      const running = ImportBatchProgress(boxId: 'b', completed: 1, total: 3);
      const stopping = ImportBatchProgress(
        boxId: 'b',
        completed: 1,
        total: 3,
        isCancelling: true,
      );
      expect(running.localizedLabel(t), 'Encrypting 2 of 3…');
      expect(stopping.localizedLabel(t), 'Stopping (1 of 3 saved)…');
    });
  });
}
