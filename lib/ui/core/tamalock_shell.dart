import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/settings/preferences_controller.dart';
import '../../theme/app_theme.dart';
import 'fold_continuity_observer.dart';

/// Root Liquid Glass + Fold Continuity + `MaterialApp` shell for [TamalockApp].
class TamalockMaterialShell extends ConsumerWidget {
  const TamalockMaterialShell({
    super.key,
    required this.home,
    this.themeModeOverride,
    this.glassOpticalProfileOverride,
    this.title = 'Tamalock',
  });

  final Widget home;
  final ThemeMode? themeModeOverride;
  final GlassOpticalProfile? glassOpticalProfileOverride;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(
      preferencesControllerProvider.select(
        (p) => (
          themeMode: p.themeMode,
          glassOpticalProfile: p.glassOpticalProfile,
        ),
      ),
    );
    final glassProfile =
        glassOpticalProfileOverride ??
        appearance.glassOpticalProfile.toGlassOpticalProfile();
    return GlassTheme(
      data: GlassThemeData(
        profile: glassProfile,
        respectSystemAccessibility: true,
        accentColor: AppTheme.accentBlue,
      ),
      child: FoldContinuityObserver(
        child: MaterialApp(
          title: title,
          debugShowCheckedModeBanner: false,
          themeMode:
              themeModeOverride ?? appearance.themeMode.toFlutterThemeMode(),
          theme: AppTheme.lightTheme(),
          darkTheme: AppTheme.darkTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(platformBrightness: Theme.of(context).brightness),
            child: child!,
          ),
          home: home,
        ),
      ),
    );
  }
}
