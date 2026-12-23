import 'package:material_ui/material_ui.dart';

/// Seamless Apple dark obsidian backdrop with subtle vertical depth and zero seams.
class StudioGraphiteBackdrop extends StatelessWidget {
  const StudioGraphiteBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    return const IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF0E1015),
              Color(0xFF07080B),
              Color(0xFF030305),
            ],
            stops: [0.0, 0.55, 1.0],
          ),
        ),
        child: SizedBox.expand(),
      ),
    );
  }
}

/// Seamless Apple light alabaster backdrop tuned for bright clear Liquid Glass.
class StudioAlabasterBackdrop extends StatelessWidget {
  const StudioAlabasterBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    return const IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFFF8F9FC),
              Color(0xFFF0F2F7),
              Color(0xFFE8ECF4),
            ],
            stops: [0.0, 0.55, 1.0],
          ),
        ),
        child: SizedBox.expand(),
      ),
    );
  }
}

/// Brightness-adaptive backdrop matching [Theme.of(context).brightness].
class StudioAdaptiveBackdrop extends StatelessWidget {
  const StudioAdaptiveBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark
        ? const StudioGraphiteBackdrop()
        : const StudioAlabasterBackdrop();
  }
}
