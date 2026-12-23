import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart' as lgr;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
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
  try {
    await LiquidGlassWidgets.initialize(
      warmUpMode: (!kIsWeb && Platform.isWindows)
          ? GlassWarmUpMode.never
          : GlassWarmUpMode.auto,
    );
  } catch (_) {
    // Falls back cleanly when shaders cannot pre-warm in headless tests.
  }
  if (!kIsWeb && (Platform.isIOS || Platform.isMacOS || Platform.isAndroid)) {
    try {
      await lgr.LiquidGlass.precache();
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
    _dependencies.initialize();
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
      _dependencies.initialize();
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
