import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'app/app_shell.dart';
import 'app/i18n/strings.g.dart';

export 'app/app_shell.dart' show TamalockApp;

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
  runApp(ProviderScope(child: TranslationProvider(child: const TamalockApp())));
}
