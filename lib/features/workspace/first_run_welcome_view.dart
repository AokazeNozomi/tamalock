import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/i18n/strings.g.dart';
import '../../app/theme.dart';

/// First-Run Welcome screen when zero `.tamalock` vaults exist:
/// `88pt` smoked-crystal circular padlock, `Tamalock`, concise subtitle,
/// translucent sapphire `Create Box` CTA, and borderless `Open Existing…` link.
class FirstRunWelcomeView extends StatelessWidget {
  const FirstRunWelcomeView({
    super.key,
    required this.onCreateBox,
    required this.onOpenExisting,
    required this.onOpenSettings,
    this.postureOverride,
  });

  final VoidCallback onCreateBox;
  final VoidCallback onOpenExisting;
  final VoidCallback onOpenSettings;
  final FoldPostureGeometry? postureOverride;

  @override
  Widget build(BuildContext context) {
    final tr = context.t;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = GlassTheme.colorsOf(context).labelPrimary;
    final linkColor = isDark
        ? const Color(0xFF409CFF)
        : const Color(0xFF007AFF);
    final pad = MediaQuery.paddingOf(context);
    final topSafe = AppTheme.topChromeSafeInset(context);
    final fold = postureOverride ?? FoldPostureGeometry.of(context);

    final emblemBlock = GlassEmptyState(
      emblem: GlassIcon.solidLock(size: 36, color: labelPrimary),
      emblemSize: 88,
      title: tr.app.appName,
      subtitle: tr.workspace.welcome.subtitle,
    );
    final actionsBlock = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 340),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GlassButton.custom(
            height: 50,
            width: double.infinity,
            shape: const LiquidRoundedSuperellipse(borderRadius: 25),
            style: GlassButtonStyle.prominent,
            tintColor: AppTheme.accentBlue,
            useOwnLayer: true,
            onTap: onCreateBox,
            child: Text(
              tr.boxAuth.createBox,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Semantics(
            button: true,
            label: tr.workspace.openExistingBox,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onOpenExisting,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: Text(
                  tr.workspace.openExistingEllipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.15,
                    color: linkColor,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        if (fold.isTabletop)
          HingeSplitDeckLayout(
            postureOverride: fold,
            primaryPane: Padding(
              padding: EdgeInsets.fromLTRB(28, topSafe + 16, 28, 8),
              child: Center(
                child: SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: emblemBlock,
                  ),
                ),
              ),
            ),
            secondaryDeck: Padding(
              padding: EdgeInsets.fromLTRB(28, 12, 28, pad.bottom + 16),
              child: Center(
                child: SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: actionsBlock,
                ),
              ),
            ),
          )
        else
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 340),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    emblemBlock,
                    const SizedBox(height: 24),
                    actionsBlock,
                  ],
                ),
              ),
            ),
          ),
        Positioned(
          top: topSafe + 12,
          right: 16,
          child: GlassIconButton(
            semanticLabel: tr.app.common.settings,
            useOwnLayer: true,
            icon: GlassIcon.gear(size: 18, color: labelPrimary),
            onPressed: onOpenSettings,
          ),
        ),
      ],
    );
  }
}
