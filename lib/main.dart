import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'features/settings/preferences_controller.dart';
import 'features/vault/box_catalog_controller.dart';
import 'features/vault/vault_providers.dart';
import 'features/workspace/workspace_view.dart';
import 'ui/core/tamalock_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    MediaKit.ensureInitialized();
  } catch (_) {
    // Allows headless test environments without native libmpv binaries.
  }
  if (!kIsWeb && (Platform.isIOS || Platform.isMacOS || Platform.isAndroid)) {
    try {
      await LiquidGlass.precache();
    } catch (_) {
      // Falls back cleanly to FakeGlass when Flutter GPU is unavailable.
    }
  }
  runApp(const ProviderScope(child: TamalockApp()));
}

class TamalockApp extends ConsumerStatefulWidget {
  const TamalockApp({
    super.key,
    this.autoInitialize = true,
    this.themeModeOverride,
    this.glassOpticalProfileOverride,
  });

  final bool autoInitialize;
  final ThemeMode? themeModeOverride;
  final GlassOpticalProfile? glassOpticalProfileOverride;

  @override
  ConsumerState<TamalockApp> createState() => _TamalockAppState();
}

class _TamalockAppState extends ConsumerState<TamalockApp> {
  @override
  void initState() {
    super.initState();
    if (widget.autoInitialize) {
      unawaited(_initializeSafely());
    }
  }

  Future<void> _initializeSafely() async {
    try {
      await ref.read(preferencesControllerProvider.notifier).load();
      if (!mounted) return;
      final syncedPath = ref
          .read(preferencesControllerProvider)
          .syncedFolderPath;
      await ref
          .read(boxCatalogControllerProvider.notifier)
          .initialize(initialSyncedFolderPath: syncedPath);
      if (!mounted) return;
      await ref.read(shareTargetServiceProvider).drainPendingOnStartup();
    } catch (_) {
      // Errors are surfaced via BoxCatalogState.errorMessage / WorkspaceView.
    }
  }

  @override
  Widget build(BuildContext context) {
    return TamalockMaterialShell(
      themeModeOverride: widget.themeModeOverride,
      glassOpticalProfileOverride: widget.glassOpticalProfileOverride,
      home: const WorkspaceView(),
    );
  }
}
