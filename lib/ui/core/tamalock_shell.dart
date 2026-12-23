import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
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
    this.title = 'Tamalock',
  });

  final AppDependencies dependencies;
  final Widget home;
  final ThemeMode? themeModeOverride;
  final String title;

  @override
  Widget build(BuildContext context) {
    return LiquidGlassWidgets.wrap(
      adaptiveQuality: true,
      respectSystemAccessibility: true,
      brightnessResolver: Theme.maybeBrightnessOf,
      theme: const GlassThemeData.ios27(),
      child: FoldContinuityObserver(
        vaultRepository: dependencies.vaultRepository,
        preferencesRepository: dependencies.preferencesRepository,
        lockVaultUseCase: dependencies.lockVaultUseCase,
        platformBridge: dependencies.platformBridge,
        child: ListenableBuilder(
          listenable: dependencies.preferencesRepository,
          builder: (context, _) => MaterialApp(
            title: title,
            debugShowCheckedModeBanner: false,
            themeMode:
                themeModeOverride ??
                dependencies.preferencesRepository.preferences.themeMode,
            theme: AppTheme.lightTheme(),
            darkTheme: AppTheme.darkTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(platformBrightness: Theme.of(context).brightness),
              child: child!,
            ),
            home: home,
          ),
        ),
      ),
    );
  }
}
