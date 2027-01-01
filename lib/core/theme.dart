import 'package:material_ui/material_ui.dart';

/// 贰月记账的视觉变量：蓝白底色、暖黄/橘色重点、圆润大字。
class AppColors {
  static const ink = Color(0xFF171C2B);
  static const inkSoft = Color(0xFF384158);
  static const muted = Color(0xFF7B8396);
  static const paper = Color(0xFFF3F6FF);
  static const card = Color(0xFFFFFFFF);
  static const blue = Color(0xFF3568FF);
  static const blueDark = Color(0xFF1F3FAF);
  static const blueSoft = Color(0xFFDDE8FF);
  static const sky = Color(0xFFDDE8FF);
  static const lemon = Color(0xFFFFD65C);
  static const lemonSoft = Color(0xFFFFF1BF);
  static const tangerine = Color(0xFFFF8A3D);
  static const orangeSoft = Color(0xFFFFE8D8);
  static const mint = Color(0xFFDDF4E9);
  static const green = Color(0xFF1FA463);
  static const danger = Color(0xFFF15B5B);
  static const line = Color(0xFFE7ECF6);
  static const lavender = Color(0xFFEEF0FF);

  // 兼容旧配色命名，统一映射到新的主视觉。
  static const teal = blue;
  static const tealDark = blueDark;
  static const coral = tangerine;
  static const coralSoft = orangeSoft;
  static const gold = Color(0xFFF0A21C);
  static const success = green;
}

class AppTheme {
  static const displayFont = 'Fredoka';
  static const displayCjkFont = 'FZVariety';

  static TextStyle cjkTitleStyle({
    double fontSize = 22,
    Color? color,
    double height = 1.22,
    double letterSpacing = 0.6,
  }) {
    return TextStyle(
      fontFamily: displayCjkFont,
      fontFamilyFallback: const ['sans-serif'],
      fontSize: fontSize,
      fontWeight: FontWeight.w400,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
    );
  }

  static TextStyle numberStyle({
    double fontSize = 20,
    FontWeight fontWeight = FontWeight.w700,
    Color? color,
    double? height,
    double letterSpacing = 0,
  }) {
    return TextStyle(
      fontFamily: displayFont,
      fontFamilyFallback: const ['sans-serif'],
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  static ThemeData light() {
    const scheme = ColorScheme.light(
      primary: AppColors.blue,
      onPrimary: Colors.white,
      primaryContainer: AppColors.blueSoft,
      onPrimaryContainer: AppColors.blueDark,
      secondary: AppColors.tangerine,
      onSecondary: Colors.white,
      secondaryContainer: AppColors.orangeSoft,
      onSecondaryContainer: Color(0xFF7A3416),
      tertiary: AppColors.gold,
      onTertiary: Colors.white,
      surface: AppColors.card,
      onSurface: AppColors.ink,
      onSurfaceVariant: AppColors.muted,
      surfaceContainerHighest: Color(0xFFF0F4FC),
      error: AppColors.danger,
      onError: Colors.white,
      outline: Color(0xFFBFC8DA),
      outlineVariant: AppColors.line,
    );
    return _base(
      scheme,
      scaffold: AppColors.paper,
      cardColor: AppColors.card,
      textColor: AppColors.ink,
      muted: AppColors.muted,
    );
  }

  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: Color(0xFF7EA0FF),
      onPrimary: Color(0xFF071640),
      primaryContainer: Color(0xFF24366E),
      onPrimaryContainer: Color(0xFFD9E3FF),
      secondary: Color(0xFFFFA36B),
      onSecondary: Color(0xFF4B1F08),
      secondaryContainer: Color(0xFF4A2D1E),
      onSecondaryContainer: Color(0xFFFFDCC8),
      tertiary: Color(0xFFFFD65C),
      onTertiary: Color(0xFF3F3000),
      surface: Color(0xFF1D2230),
      onSurface: Color(0xFFF2F5FF),
      onSurfaceVariant: Color(0xFF9DA6BC),
      surfaceContainerHighest: Color(0xFF262C3D),
      error: Color(0xFFFF8181),
      onError: Color(0xFF3B0707),
      outline: Color(0xFF566078),
      outlineVariant: Color(0xFF30384B),
    );
    return _base(
      scheme,
      scaffold: const Color(0xFF11141E),
      cardColor: const Color(0xFF1D2230),
      textColor: const Color(0xFFF2F5FF),
      muted: const Color(0xFF9DA6BC),
    );
  }

  static ThemeData _base(
    ColorScheme scheme, {
    required Color scaffold,
    required Color cardColor,
    required Color textColor,
    required Color muted,
  }) {
    final base = ThemeData(
      useMaterial3: true,
      brightness: scheme.brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffold,
      splashFactory: InkSparkle.splashFactory,
    );
    final textTheme = base.textTheme
        .copyWith(
          displayLarge: TextStyle(fontSize: 40, fontWeight: FontWeight.w900, color: textColor, letterSpacing: -1, height: 1.05),
          headlineMedium: cjkTitleStyle(fontSize: 32, color: textColor, letterSpacing: 1.2, height: 1.18),
          headlineSmall: cjkTitleStyle(fontSize: 28, color: textColor, letterSpacing: 0.8, height: 1.2),
          titleLarge: cjkTitleStyle(fontSize: 21, color: textColor, letterSpacing: 0.6, height: 1.25),
          titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: textColor, height: 1.3),
          titleSmall: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: textColor),
          bodyLarge: TextStyle(fontSize: 15, color: textColor, height: 1.45, fontWeight: FontWeight.w500),
          bodyMedium: TextStyle(fontSize: 14, color: textColor, height: 1.45, fontWeight: FontWeight.w500),
          bodySmall: TextStyle(fontSize: 12, color: muted, height: 1.35, fontWeight: FontWeight.w500),
          labelLarge: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: textColor),
          labelMedium: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: muted),
        )
        .apply(bodyColor: textColor, displayColor: textColor, fontFamilyFallback: const ['sans-serif']);
    return base.copyWith(
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: scaffold,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        foregroundColor: textColor,
        titleTextStyle: cjkTitleStyle(fontSize: 23, color: textColor, letterSpacing: 0.8),
        leadingWidth: 52,
        iconTheme: IconThemeData(color: textColor, size: 24),
      ),
      cardTheme: CardThemeData(
        color: cardColor,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.brightness == Brightness.light ? Colors.white : const Color(0xFF252B3C),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        hintStyle: TextStyle(color: muted, fontSize: 14, fontWeight: FontWeight.w500),
        labelStyle: TextStyle(color: muted, fontWeight: FontWeight.w600),
        floatingLabelStyle: TextStyle(color: scheme.primary, fontWeight: FontWeight.w700),
        prefixIconColor: muted,
        suffixIconColor: muted,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: scheme.error),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 54),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          backgroundColor: scheme.brightness == Brightness.light ? Colors.white : Colors.transparent,
          side: BorderSide(color: scheme.outlineVariant),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: scheme.primary,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.brightness == Brightness.light ? AppColors.ink : const Color(0xFF2B3245),
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cardColor,
        modalBackgroundColor: cardColor,
        showDragHandle: true,
        dragHandleColor: scheme.outline,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardColor,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        titleTextStyle: cjkTitleStyle(fontSize: 21, color: textColor, letterSpacing: 0.5),
        contentTextStyle: TextStyle(fontSize: 14.5, height: 1.5, color: muted, fontWeight: FontWeight.w500),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.brightness == Brightness.light ? Colors.white : const Color(0xFF252B3C),
        selectedColor: scheme.primary,
        secondarySelectedColor: scheme.primary,
        side: BorderSide(color: scheme.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        labelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: textColor),
        secondaryLabelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: scheme.onPrimary),
        checkmarkColor: scheme.onPrimary,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 4,
        highlightElevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        titleTextStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: textColor),
        subtitleTextStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: muted),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : muted),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? scheme.primary : scheme.outlineVariant),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: cardColor,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: cardColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      ),
    );
  }
}
