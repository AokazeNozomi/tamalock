import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';
import 'app_dependencies.dart';
import 'fold_continuity_observer.dart';

/// Root Liquid Glass + Fold Continuity + `MaterialApp` shell for [TamalockApp].
class TamalockMaterialShell extends StatelessWidget {
  const TamalockMaterialShell({
    super.key,
    required this.dependencies,
    required this.home,
    this.themeModeOverride,
    this.glassOpticalProfileOverride,
    this.title = 'Tamalock',
  });

  final AppDependencies dependencies;
  final Widget home;
  final ThemeMode? themeModeOverride;
  final GlassOpticalProfile? glassOpticalProfileOverride;
  final String title;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: dependencies.preferencesRepository,
      builder: (context, _) {
        final prefs = dependencies.preferencesRepository.preferences;
        final glassProfile =
            glassOpticalProfileOverride ??
            prefs.glassOpticalProfile.toGlassOpticalProfile();
        return GlassTheme(
          data: GlassThemeData(
            profile: glassProfile,
            respectSystemAccessibility: true,
            accentColor: AppTheme.accentBlue,
          ),
          child: FoldContinuityObserver(
            vaultRepository: dependencies.vaultRepository,
            preferencesRepository: dependencies.preferencesRepository,
            lockVaultUseCase: dependencies.lockVaultUseCase,
            platformBridge: dependencies.platformBridge,
            child: MaterialApp(
              title: title,
              debugShowCheckedModeBanner: false,
              themeMode:
                  themeModeOverride ?? prefs.themeMode.toFlutterThemeMode(),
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
      },
    );
  }
}
