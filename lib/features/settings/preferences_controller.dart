import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/models/app_preferences.dart';
import '../../shared/theme.dart';
import '../vault/vault_providers.dart';

part 'preferences_controller.g.dart';

/// App-scoped Riverpod controller for non-sensitive [AppPreferences], keeping
/// OS screen-capture protection in sync without duplicate native calls.
@Riverpod(keepAlive: true)
class PreferencesController extends _$PreferencesController {
  bool? _lastBlockScreenCapture;

  @override
  AppPreferences build() => const AppPreferences();

  Future<void> load() async {
    final loaded = await ref.read(preferencesStoreProvider).load();
    if (!ref.mounted) return;
    state = loaded;
    await _syncBlockScreenCaptureIfChanged(loaded.blockScreenCapture);
  }

  Future<void> _syncBlockScreenCaptureIfChanged(bool enabled) async {
    if (_lastBlockScreenCapture == enabled) return;
    _lastBlockScreenCapture = enabled;
    await ref.read(platformBridgeProvider).setBlockScreenCapture(enabled);
  }

  Future<void> _update(AppPreferences next) async {
    if (state == next) return;
    state = next;
    if (_lastBlockScreenCapture != next.blockScreenCapture) {
      await _syncBlockScreenCaptureIfChanged(next.blockScreenCapture);
    }
    await ref.read(preferencesStoreProvider).save(next);
  }

  Future<void> setThemeMode(ThemeMode mode) =>
      _update(state.copyWith(themeMode: mode.toAppThemeMode()));

  Future<void> setGlassOpticalProfile(GlassOpticalProfile profile) =>
      _update(state.copyWith(glassOpticalProfile: profile.toAppGlassProfile()));

  Future<void> setAutoLockOnBackground(bool enabled) =>
      _update(state.copyWith(autoLockOnBackground: enabled));

  Future<void> setLockOnFold(bool enabled) =>
      _update(state.copyWith(lockOnFold: enabled));

  Future<void> setBlockScreenCapture(bool enabled) =>
      _update(state.copyWith(blockScreenCapture: enabled));

  Future<void> setSyncedFolderPath(String? path) {
    final normalized = (path != null && path.trim().isNotEmpty)
        ? path.trim()
        : null;
    return _update(
      state.copyWith(
        syncedFolderPath: normalized,
        syncedFolderDisabled: normalized == null,
      ),
    );
  }

  Future<void> setDeleteOriginalsByDefault(bool enabled) =>
      _update(state.copyWith(deleteOriginalsByDefault: enabled));

  Future<void> setMangaPagesGridColumns(int columns) =>
      _update(state.copyWith(mangaPagesGridColumns: columns.clamp(4, 8)));

  Future<void> setShowMediaInfoOnLockScreen(bool enabled) =>
      _update(state.copyWith(showMediaInfoOnLockScreen: enabled));

  Future<void> setReaderDefaultsJson(String? json) =>
      _update(state.copyWith(readerDefaultsJson: json));
}
