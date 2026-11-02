import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Field Trust Operational System — mobile tokens.
///
/// Material-3 roles come from the generated palette. Operational colours
/// (emerald recovered cash, amber follow-ups, red delinquency, PTP violet)
/// are extra semantic tokens the generated scheme does not carry.
///
/// Light mode only: field agents work outdoors in direct sunlight.
abstract class AppColors {
  // --- Material roles (Field Trust) ---
  static const surface = Color(0xFFFAF8FF);
  static const surfaceDim = Color(0xFFD2D9F4);
  static const surfaceBright = Color(0xFFFAF8FF);
  static const surfaceContainerLowest = Color(0xFFFFFFFF);
  static const surfaceContainerLow = Color(0xFFF2F3FF);
  static const surfaceContainer = Color(0xFFEAEDFF);
  static const surfaceContainerHigh = Color(0xFFE2E7FF);
  static const surfaceContainerHighest = Color(0xFFDAE2FD);
  static const onSurface = Color(0xFF131B2E);
  static const onSurfaceVariant = Color(0xFF43474E);
  static const inverseSurface = Color(0xFF283044);
  static const inverseOnSurface = Color(0xFFEEF0FF);
  static const outline = Color(0xFF74777F);
  static const outlineVariant = Color(0xFFC4C6CF);
  static const surfaceTint = Color(0xFF455F87);

  /// YAML seed navy — pressed state / deepest fill. `#022448`.
  static const primaryDeep = Color(0xFF022448);
  static const onPrimary = Color(0xFFFFFFFF);
  /// Brand navy — buttons, FABs, active chrome. `#1E3A5F`.
  /// Kept as [primary] so existing screens keep painting the interactive navy.
  static const primary = Color(0xFF1E3A5F);
  static const primaryContainer = Color(0xFF1E3A5F);
  static const onPrimaryContainer = Color(0xFF8AA4CF);
  static const inversePrimary = Color(0xFFADC8F5);

  static const secondary = Color(0xFF006C4A);
  static const onSecondary = Color(0xFFFFFFFF);
  static const secondaryContainer = Color(0xFF82F5C1);
  static const onSecondaryContainer = Color(0xFF00714E);

  static const tertiary = Color(0xFF2F006F);
  static const onTertiary = Color(0xFFFFFFFF);
  static const tertiaryContainer = Color(0xFF4A00A4);
  static const onTertiaryContainer = Color(0xFFB48FFF);

  static const error = Color(0xFFDC2626);
  static const onError = Color(0xFFFFFFFF);
  static const errorContainer = Color(0xFFFFDAD6);
  static const onErrorContainer = Color(0xFF93000A);

  static const background = Color(0xFFFAF8FF);
  static const onBackground = Color(0xFF131B2E);

  // --- Operational semantics (Brand & Style) ---
  /// Alias: brand navy used as the default interactive fill.
  static const brand = primaryContainer;
  /// Duty-bar / high-emphasis text. `#0F172A`.
  static const primaryDark = Color(0xFF0F172A);
  /// Navy wash — chips, secondary buttons, tonal grouping. `#E9EEF5`.
  static const primarySurface = Color(0xFFE9EEF5);
  /// Recovered cash / paid / on-duty. `#059669`.
  static const success = Color(0xFF059669);
  static const successContainer = Color(0xFFE3F5EE);
  static const successStrong = Color(0xFF047857);
  /// Overdue / PTP due / follow-up. `#D97706`.
  static const warning = Color(0xFFD97706);
  static const warningContainer = Color(0xFFFEF3E2);
  static const warningStrong = Color(0xFFB45309);
  static const errorStrong = Color(0xFFB91C1C);
  /// PTP lifecycle only. `#7C3AED`.
  static const accent = Color(0xFF7C3AED);
  static const ptpContainer = Color(0xFFF3E8FF);
  static const info = Color(0xFF2563EB);

  static const textPrimary = primaryDark;
  static const textSecondary = Color(0xFF64748B);
  static const textTertiary = Color(0xFF94A3B8);
  /// Hairline on cards. `#E4E7EB`.
  static const border = Color(0xFFE4E7EB);
  static const neutralContainer = Color(0xFFF1F3F4);

  static const bucketSmaFill = primarySurface;
  static const bucketSmaText = brand;
  static const bucket1Fill = Color(0xFFFEF3C7);
  static const bucket1Text = warning;
  static const bucket2Fill = Color(0xFFFFEDD5);
  static const bucket2Text = Color(0xFFC2410C);
  static const bucket3Fill = Color(0xFFFEE2E2);
  static const bucket3Text = error;
}

abstract class AppSpacing {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const gutter = 16.0;
  static const margin = 16.0;
}

abstract class AppRadius {
  static const sm = 4.0;
  static const md = 8.0;
  static const lg = 10.0;
  static const xl = 16.0;
  static const xxl = 24.0;
  static const full = 999.0;
}

abstract class AppDimens {
  static const tapTarget = 48.0;
  static const listRow = 56.0;
  static const dutyBar = 40.0;
  static const navBar = 64.0;
  static const icon = 20.0;
}

abstract class AppShadows {
  static const card = BoxShadow(
    color: Color(0x0D0F172A),
    blurRadius: 3,
    offset: Offset(0, 1),
  );
  static const sheet = BoxShadow(
    color: Color(0x140F172A),
    blurRadius: 16,
    offset: Offset(0, -4),
  );
}

const _tnum = [FontFeature.tabularFigures()];

/// Inter type scale. Body never below 14px; micro-labels 11–12px only on chips.
abstract class AppType {
  static const headlineLg = TextStyle(
    fontFamily: 'Inter',
    fontSize: 30,
    fontWeight: FontWeight.w700,
    height: 38 / 30,
    color: AppColors.textPrimary,
  );
  static const headlineMd = TextStyle(
    fontFamily: 'Inter',
    fontSize: 22,
    fontWeight: FontWeight.w700,
    height: 28 / 22,
    color: AppColors.textPrimary,
  );
  static const headlineSm = TextStyle(
    fontFamily: 'Inter',
    fontSize: 18,
    fontWeight: FontWeight.w600,
    height: 24 / 18,
    color: AppColors.textPrimary,
  );
  static const titleMd = TextStyle(
    fontFamily: 'Inter',
    fontSize: 16,
    fontWeight: FontWeight.w600,
    height: 22 / 16,
    color: AppColors.textPrimary,
  );
  static const bodyLg = TextStyle(
    fontFamily: 'Inter',
    fontSize: 16,
    fontWeight: FontWeight.w400,
    height: 24 / 16,
    color: AppColors.textPrimary,
  );
  static const bodyMd = TextStyle(
    fontFamily: 'Inter',
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 20 / 14,
    color: AppColors.textPrimary,
  );
  static const labelLg = TextStyle(
    fontFamily: 'Inter',
    fontSize: 14,
    fontWeight: FontWeight.w600,
    height: 20 / 14,
    color: AppColors.textPrimary,
  );
  static const labelMd = TextStyle(
    fontFamily: 'Inter',
    fontSize: 12,
    fontWeight: FontWeight.w600,
    height: 16 / 12,
    letterSpacing: 0.5,
    color: AppColors.textSecondary,
  );
  static const labelSm = TextStyle(
    fontFamily: 'Inter',
    fontSize: 11,
    fontWeight: FontWeight.w500,
    height: 14 / 11,
    letterSpacing: 0.5,
    color: AppColors.textSecondary,
  );
  static const numeralLg = TextStyle(
    fontFamily: 'Inter',
    fontSize: 24,
    fontWeight: FontWeight.w700,
    height: 30 / 24,
    fontFeatures: _tnum,
    color: AppColors.textPrimary,
  );
  static const numeralMd = TextStyle(
    fontFamily: 'Inter',
    fontSize: 16,
    fontWeight: FontWeight.w600,
    height: 22 / 16,
    fontFeatures: _tnum,
    color: AppColors.textPrimary,
  );
}

abstract class AppTextStyles {
  static const tabularNums = TextStyle(fontFeatures: _tnum);
}

extension TabularNumsStyle on TextStyle {
  TextStyle get tabular => merge(const TextStyle(fontFeatures: _tnum));
}

ColorScheme get _scheme => const ColorScheme.light(
      primary: AppColors.brand,
      onPrimary: AppColors.onPrimary,
      primaryContainer: AppColors.primaryContainer,
      onPrimaryContainer: AppColors.onPrimaryContainer,
      secondary: AppColors.success,
      onSecondary: AppColors.onSecondary,
      secondaryContainer: AppColors.successContainer,
      onSecondaryContainer: AppColors.successStrong,
      tertiary: AppColors.accent,
      onTertiary: AppColors.onTertiary,
      tertiaryContainer: AppColors.ptpContainer,
      onTertiaryContainer: AppColors.accent,
      error: AppColors.error,
      onError: AppColors.onError,
      errorContainer: AppColors.errorContainer,
      onErrorContainer: AppColors.onErrorContainer,
      surface: AppColors.surface,
      onSurface: AppColors.onSurface,
      onSurfaceVariant: AppColors.onSurfaceVariant,
      outline: AppColors.outline,
      outlineVariant: AppColors.outlineVariant,
      inverseSurface: AppColors.inverseSurface,
      onInverseSurface: AppColors.inverseOnSurface,
      inversePrimary: AppColors.inversePrimary,
      surfaceTint: AppColors.surfaceTint,
    );

ThemeData buildAppTheme() {
  const radiusButton = BorderRadius.all(Radius.circular(AppRadius.lg));
  return ThemeData(
    useMaterial3: true,
    colorScheme: _scheme,
    fontFamily: 'Inter',
    scaffoldBackgroundColor: AppColors.surface,
    canvasColor: AppColors.surface,
    dividerColor: AppColors.border,
    textTheme: const TextTheme(
      headlineLarge: AppType.headlineLg,
      headlineMedium: AppType.headlineMd,
      headlineSmall: AppType.headlineSm,
      titleMedium: AppType.titleMd,
      titleSmall: AppType.labelLg,
      bodyLarge: AppType.bodyLg,
      bodyMedium: AppType.bodyMd,
      bodySmall: AppType.bodyMd,
      labelLarge: AppType.labelLg,
      labelMedium: AppType.labelMd,
      labelSmall: AppType.labelSm,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.surface,
      foregroundColor: AppColors.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: AppType.headlineSm,
      systemOverlayStyle: SystemUiOverlayStyle.dark,
    ),
    cardTheme: CardThemeData(
      color: AppColors.surfaceContainerLowest,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        side: const BorderSide(color: AppColors.border),
      ),
      shadowColor: const Color(0x0D0F172A),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: AppDimens.navBar,
      backgroundColor: AppColors.surfaceContainerLowest,
      elevation: 0,
      indicatorColor: AppColors.primarySurface,
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return IconThemeData(
          size: AppDimens.icon,
          color: selected ? AppColors.brand : AppColors.textSecondary,
        );
      }),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return AppType.labelSm.copyWith(
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          color: selected ? AppColors.brand : AppColors.textSecondary,
        );
      }),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        minimumSize: const Size(0, AppDimens.tapTarget),
        backgroundColor: AppColors.brand,
        foregroundColor: AppColors.onPrimary,
        disabledBackgroundColor: AppColors.outlineVariant,
        disabledForegroundColor: AppColors.textTertiary,
        elevation: 0,
        textStyle: AppType.labelLg.copyWith(color: AppColors.onPrimary),
        shape: const RoundedRectangleBorder(borderRadius: radiusButton),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, AppDimens.tapTarget),
        backgroundColor: AppColors.primarySurface,
        foregroundColor: AppColors.brand,
        elevation: 0,
        textStyle: AppType.labelLg,
        shape: const RoundedRectangleBorder(borderRadius: radiusButton),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, AppDimens.tapTarget),
        foregroundColor: AppColors.brand,
        side: const BorderSide(color: AppColors.border),
        textStyle: AppType.labelLg,
        shape: const RoundedRectangleBorder(borderRadius: radiusButton),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.brand,
        minimumSize: const Size(0, AppDimens.tapTarget),
        textStyle: AppType.labelLg,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surfaceContainerLowest,
      hintStyle: AppType.bodyMd.copyWith(color: AppColors.textSecondary),
      labelStyle: AppType.labelLg.copyWith(color: AppColors.textSecondary),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        borderSide: const BorderSide(color: AppColors.brand, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        borderSide: const BorderSide(color: AppColors.error),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: AppColors.primarySurface,
      selectedColor: AppColors.primarySurface,
      labelStyle: AppType.labelMd.copyWith(color: AppColors.brand),
      side: BorderSide.none,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.full),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.border, space: 1, thickness: 1),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.primaryDark,
      contentTextStyle: AppType.bodyMd.copyWith(color: AppColors.onPrimary),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
    ),
  );
}
