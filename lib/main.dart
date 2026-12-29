import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'ui/core/app_dependencies.dart';
import 'ui/core/tamalock_shell.dart';
import 'ui/features/workspace/views/workspace_view.dart';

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
  runApp(const TamalockApp());
}

class TamalockApp extends StatefulWidget {
  const TamalockApp({super.key, this.dependencies});

  final AppDependencies? dependencies;

  @override
  State<TamalockApp> createState() => _TamalockAppState();
}

class _TamalockAppState extends State<TamalockApp> {
  late AppDependencies _dependencies;
  late bool _ownsDependencies;

  @override
  void initState() {
    super.initState();
    _ownsDependencies = widget.dependencies == null;
    _dependencies = widget.dependencies ?? AppDependencies.production();
    _initializeSafely(_dependencies);
  }

  void _initializeSafely(AppDependencies deps) {
    unawaited(
      deps.initialize().catchError((Object _) {
        // Errors are surfaced via repository lastError / WorkspaceState.
      }),
    );
  }

  @override
  void didUpdateWidget(covariant TamalockApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dependencies != widget.dependencies) {
      if (_ownsDependencies) {
        _dependencies.dispose();
      }
      _ownsDependencies = widget.dependencies == null;
      _dependencies = widget.dependencies ?? AppDependencies.production();
      _initializeSafely(_dependencies);
    }
  }

  @override
  void dispose() {
    if (_ownsDependencies) {
      _dependencies.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TamalockMaterialShell(
      dependencies: _dependencies,
      home: WorkspaceView(dependencies: _dependencies),
    );
  }
}
