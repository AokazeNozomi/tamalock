import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../core/models/app_preferences.dart';
import '../core/models/vault_models.dart';
import '../i18n/strings.g.dart';

/// UI-layer conversions between pure-Dart core preference enums and Flutter /
/// `liquid_glass_suite` runtime types.
extension AppThemeModeX on AppThemeMode {
  ThemeMode toFlutterThemeMode() => switch (this) {
    AppThemeMode.system => ThemeMode.system,
    AppThemeMode.light => ThemeMode.light,
    AppThemeMode.dark => ThemeMode.dark,
  };
}

extension ThemeModeToAppX on ThemeMode {
  AppThemeMode toAppThemeMode() => switch (this) {
    ThemeMode.system => AppThemeMode.system,
    ThemeMode.light => AppThemeMode.light,
    ThemeMode.dark => AppThemeMode.dark,
  };
}

extension AppGlassProfileX on AppGlassProfile {
  GlassOpticalProfile toGlassOpticalProfile() => switch (this) {
    AppGlassProfile.clear => GlassOpticalProfile.clear,
    AppGlassProfile.regular => GlassOpticalProfile.regular,
  };
}

extension GlassOpticalProfileToAppX on GlassOpticalProfile {
  AppGlassProfile toAppGlassProfile() => switch (this) {
    GlassOpticalProfile.clear => AppGlassProfile.clear,
    GlassOpticalProfile.regular => AppGlassProfile.regular,
  };
}

/// Monochrome Liquid Glass — iOS/iPadOS 17–26 HIG theme.
/// Pure black canvas, floating translucent dark glass chrome, zero neon glow,
/// letting comics, photos, and videos be the only color on screen.
class AppTheme {
  // Core monochrome surfaces
  static const Color canvasPure = Color(0xFF000000);
  static const Color canvas = Color(0xFF000000);
  static const Color surface = Color(0xFF1C1C1E);
  static const Color surfaceElevated = Color(0xFF2C2C2E);

  // Liquid Glass chrome tokens (consistent on iOS 17, 18, and 26)
  static const Color hairline = Color(0x22FFFFFF);

  // Typography hierarchy
  static const Color labelPrimary = Color(0xFFF5F5F7);
  static const Color labelSecondary = Color(0xFF8E8E93);
  static const Color labelTertiary = Color(0xFF636366);

  // Functional semantics (restrained)
  static const Color accentBlue = Color(0xFF0A84FF);
  static const Color destructive = Color(0xFFFF453A);

  /// Localized human-readable label for on-device storage (deduplicated across sheets).
  static String localDeviceLabel(BuildContext context) {
    final labels = context.t.app.localDevice;
    if (kIsWeb) return labels.device;
    return switch (defaultTargetPlatform) {
      TargetPlatform.macOS => labels.mac,
      TargetPlatform.iOS =>
        MediaQuery.sizeOf(context).shortestSide >= 600
            ? labels.iPad
            : labels.iPhone,
      TargetPlatform.android =>
        MediaQuery.sizeOf(context).shortestSide >= 600
            ? labels.tablet
            : labels.phone,
      TargetPlatform.windows => labels.pc,
      TargetPlatform.linux => labels.computer,
      TargetPlatform.fuchsia => labels.device,
    };
  }

  /// Resolves the appropriate monochrome biometric glyph for [kind].
  static Widget biometryIcon(
    BiometryKind kind, {
    double size = 19,
    Color? color,
  }) {
    return switch (kind) {
      BiometryKind.faceID ||
      BiometryKind.faceUnlock ||
      BiometryKind.opticID => GlassIcon.faceId(size: size, color: color),
      BiometryKind.windowsHello => GlassIcon.windowsHello(
        size: size,
        color: color,
      ),
      BiometryKind.touchID ||
      BiometryKind.fingerprint ||
      BiometryKind.biometric ||
      BiometryKind.none => GlassIcon.fingerprint(size: size, color: color),
    };
  }

  /// Extra top inset to clear macOS frameless window traffic-light buttons.
  static double topChromeSafeInset(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.macOS) {
      return top < 28.0 ? 28.0 : top;
    }
    return top;
  }

  static ThemeData darkTheme() {
    final base = ThemeData.dark(useMaterial3: true);
    const scheme = ColorScheme.dark(
      primary: labelPrimary,
      onPrimary: canvasPure,
      secondary: labelPrimary,
      surface: surface,
      onSurface: labelPrimary,
      surfaceContainerHighest: surfaceElevated,
      outlineVariant: hairline,
      error: destructive,
    );

    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: canvas,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.white.withValues(alpha: 0.06),
      hoverColor: Colors.white.withValues(alpha: 0.04),
      dividerColor: hairline,
      dividerTheme: const DividerThemeData(
        color: hairline,
        thickness: 0.5,
        space: 0.5,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: canvas,
        foregroundColor: labelPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: labelPrimary,
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: hairline, width: 0.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: labelPrimary,
          foregroundColor: canvasPure,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: labelPrimary,
          side: const BorderSide(color: hairline, width: 0.8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: labelPrimary,
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceElevated,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        hintStyle: const TextStyle(color: labelTertiary, fontSize: 15),
        labelStyle: const TextStyle(color: labelSecondary, fontSize: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: hairline, width: 0.5),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: hairline, width: 0.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: labelPrimary, width: 1.0),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: surface,
        modalBackgroundColor: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: hairline, width: 0.5),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: const Color(0xF5222226),
        elevation: 16,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: hairline, width: 0.6),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surfaceElevated,
        contentTextStyle: const TextStyle(color: labelPrimary, fontSize: 13.5),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: hairline, width: 0.5),
        ),
      ),
      sliderTheme: const SliderThemeData(
        activeTrackColor: labelPrimary,
        inactiveTrackColor: Color(0x33FFFFFF),
        thumbColor: Colors.white,
        trackHeight: 2.5,
        thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6.5),
      ),
    );
  }

  /// Light Liquid Glass theme calibrated for `liquid_glass_suite`.
  static ThemeData lightTheme() {
    final base = ThemeData.light(useMaterial3: true);
    const scheme = ColorScheme.light(
      primary: Color(0xFF1C1C1E),
      onPrimary: Colors.white,
      secondary: accentBlue,
      surface: Color(0xFFFFFFFF),
      onSurface: Color(0xFF1C1C1E),
      surfaceContainerHighest: Color(0xFFEAECEF),
      outlineVariant: Color(0x18000000),
      error: destructive,
    );
    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFFF2F2F7),
      splashFactory: NoSplash.splashFactory,
      dividerColor: const Color(0x18000000),
    );
  }
}
