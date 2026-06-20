import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

/// "Phantom Protocol" — editorial-meets-terminal.
///
/// Deep ink canvas, single phosphor-electric accent, an editorial serif for
/// display + a tight monospace for credentials and metadata. No purple
/// gradients, no pastel surfaces, no two-tone Material 3 fluff.
class AppPalette {
  const AppPalette._();

  /// Vault canvas — deepest layer.
  static const ink = Color(0xFF0A0B0E);

  /// Slightly elevated surface (cards, sheets).
  static const surface = Color(0xFF14161B);

  /// One step further up (dialogs, overlays).
  static const surfaceHi = Color(0xFF1C1F26);

  /// The single signature accent — used SPARINGLY: primary actions, focus
  /// states, the brand mark, the lockout countdown.
  static const phosphor = Color(0xFF00E5FF); // Electric Cyan

  /// Slightly desaturated phosphor for dimmed accent uses (countdowns, etc).
  static const phosphorDim = Color(0xFF00ACC1); // Deep Cyan

  /// Soft red — warning banners, destructive actions. Not aggressive crimson.
  static const ember = Color(0xFFFF6B6B);

  static const textPrimary = Color(0xFFECECEC);
  static const textSecondary = Color(0xFF8A8E96);
  static const textMuted = Color(0xFF555960);

  static const hairline = Color(0x14FFFFFF); //  8% white — subtle dividers
  static const hairlineStrong = Color(0x1FFFFFFF); // 12% white
}

class AppTheme {
  static ThemeData dark() {
    // Pull Google Fonts text themes once and compose.
    final body = GoogleFonts.interTextTheme(
      ThemeData.dark().textTheme,
    );
    final display = GoogleFonts.interTextTheme(
      ThemeData.dark().textTheme,
    );
    final monoBase = GoogleFonts.jetBrainsMono();

    final textTheme = body.copyWith(
      // Display surfaces use the editorial serif for headline impact.
      displayLarge: display.displayLarge?.copyWith(
        color: AppPalette.textPrimary,
        height: 1.0,
        letterSpacing: -1.5,
      ),
      displayMedium: display.displayMedium?.copyWith(
        color: AppPalette.textPrimary,
        height: 1.02,
        letterSpacing: -1.0,
      ),
      displaySmall: display.displaySmall?.copyWith(
        color: AppPalette.textPrimary,
        height: 1.05,
        letterSpacing: -0.5,
      ),
      headlineLarge: display.headlineLarge?.copyWith(
        color: AppPalette.textPrimary,
        fontStyle: FontStyle.italic,
        height: 1.05,
      ),
      headlineMedium: display.headlineMedium?.copyWith(
        color: AppPalette.textPrimary,
        height: 1.05,
      ),
      headlineSmall: display.headlineSmall?.copyWith(
        color: AppPalette.textPrimary,
      ),
      // Body and titles stay in the sans companion.
      titleLarge: body.titleLarge?.copyWith(
        color: AppPalette.textPrimary,
        fontWeight: FontWeight.w500,
      ),
      titleMedium: body.titleMedium?.copyWith(
        color: AppPalette.textPrimary,
        fontWeight: FontWeight.w500,
      ),
      titleSmall: body.titleSmall?.copyWith(
        color: AppPalette.textSecondary,
        letterSpacing: 0.2,
      ),
      bodyLarge: body.bodyLarge?.copyWith(color: AppPalette.textPrimary),
      bodyMedium: body.bodyMedium?.copyWith(color: AppPalette.textSecondary),
      bodySmall: body.bodySmall?.copyWith(color: AppPalette.textMuted),
      labelLarge: body.labelLarge?.copyWith(
        color: AppPalette.textPrimary,
        letterSpacing: 0.4,
      ),
    );

    final scheme = const ColorScheme.dark(
      primary: AppPalette.phosphor,
      onPrimary: AppPalette.ink,
      secondary: AppPalette.phosphorDim,
      onSecondary: AppPalette.ink,
      surface: AppPalette.surface,
      onSurface: AppPalette.textPrimary,
      surfaceContainerHighest: AppPalette.surfaceHi,
      surfaceContainer: AppPalette.surface,
      surfaceContainerHigh: AppPalette.surfaceHi,
      error: AppPalette.ember,
      onError: AppPalette.ink,
      outline: AppPalette.hairlineStrong,
      outlineVariant: AppPalette.hairline,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppPalette.ink,
      canvasColor: AppPalette.ink,
      textTheme: textTheme,
      // Force light status bar icons against our deep ink.
      appBarTheme: AppBarTheme(
        backgroundColor: AppPalette.ink,
        foregroundColor: AppPalette.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w500,
          letterSpacing: 0.2,
        ),
        systemOverlayStyle: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
        ),
      ),
      iconTheme: const IconThemeData(color: AppPalette.textPrimary, size: 22),
      dividerTheme: const DividerThemeData(
        color: AppPalette.hairline,
        thickness: 1,
        space: 1,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppPalette.phosphor,
          foregroundColor: AppPalette.ink,
          disabledBackgroundColor: AppPalette.surfaceHi,
          disabledForegroundColor: AppPalette.textMuted,
          minimumSize: const Size.fromHeight(54),
          elevation: 4,
          shadowColor: AppPalette.phosphor.withValues(alpha: 0.4),
          textStyle: body.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
            letterSpacing: 1.4,
          ),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(4)),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppPalette.textPrimary,
          minimumSize: const Size.fromHeight(54),
          side: const BorderSide(color: AppPalette.hairlineStrong, width: 1),
          textStyle: body.labelLarge?.copyWith(
            fontWeight: FontWeight.w500,
            letterSpacing: 1.2,
          ),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(2)),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppPalette.phosphor,
          textStyle: body.labelLarge?.copyWith(
            fontWeight: FontWeight.w500,
            letterSpacing: 0.6,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppPalette.surface,
        hintStyle: body.bodyMedium?.copyWith(color: AppPalette.textMuted),
        labelStyle: monoBase.copyWith(
          color: AppPalette.textSecondary,
          fontSize: 12,
          letterSpacing: 1.4,
        ),
        floatingLabelStyle: monoBase.copyWith(
          color: AppPalette.phosphor,
          fontSize: 11,
          letterSpacing: 1.6,
        ),
        prefixIconColor: AppPalette.textSecondary,
        suffixIconColor: AppPalette.textSecondary,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 18,
        ),
        border: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(2)),
          borderSide: BorderSide(color: AppPalette.hairline, width: 1),
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(2)),
          borderSide: BorderSide(color: AppPalette.hairline, width: 1),
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(2)),
          borderSide: BorderSide(color: AppPalette.phosphor, width: 1),
        ),
        errorBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(2)),
          borderSide: BorderSide(color: AppPalette.ember, width: 1),
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: AppPalette.surface,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: const BorderSide(color: AppPalette.hairline, width: 1),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppPalette.surface,
        selectedColor: AppPalette.phosphor,
        side: const BorderSide(color: AppPalette.hairline, width: 1),
        labelStyle: monoBase.copyWith(
          color: AppPalette.textSecondary,
          fontSize: 11,
          letterSpacing: 1.2,
        ),
        secondaryLabelStyle: monoBase.copyWith(
          color: AppPalette.ink,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 1.2,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(2)),
        ),
        showCheckmark: false,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? AppPalette.ink
              : AppPalette.textSecondary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? AppPalette.phosphor
              : AppPalette.surfaceHi,
        ),
        trackOutlineColor: WidgetStateProperty.all(AppPalette.hairlineStrong),
      ),
      sliderTheme: const SliderThemeData(
        activeTrackColor: AppPalette.phosphor,
        inactiveTrackColor: AppPalette.surfaceHi,
        thumbColor: AppPalette.phosphor,
        overlayColor: Color(0x33D9FF65),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppPalette.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(2),
          side: const BorderSide(color: AppPalette.hairline, width: 1),
        ),
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppPalette.surfaceHi,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: AppPalette.textPrimary,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(2),
          side: const BorderSide(color: AppPalette.hairline, width: 1),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppPalette.surface,
        surfaceTintColor: Colors.transparent,
        modalBarrierColor: Color(0xCC000000),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(2)),
          side: BorderSide(color: AppPalette.hairline, width: 1),
        ),
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: AppPalette.textSecondary,
        textColor: AppPalette.textPrimary,
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: AppPalette.phosphor,
        foregroundColor: AppPalette.ink,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        extendedTextStyle: TextStyle(
          fontWeight: FontWeight.w600,
          letterSpacing: 1.2,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(2)),
        ),
      ),
    );
  }

  static ThemeData light() {
    final body = GoogleFonts.interTextTheme(
      ThemeData.light().textTheme,
    );
    final display = GoogleFonts.interTextTheme(
      ThemeData.light().textTheme,
    );
    final monoBase = GoogleFonts.jetBrainsMono();

    // Light-mode semantic colours (mirrors dark palette intent).
    const lTextPrimary = Color(0xFF1A1C1E);
    const lTextSecondary = Color(0xFF44474E);
    const lTextMuted = Color(0xFF74777F);

    final textTheme = body.copyWith(
      displayLarge: display.displayLarge?.copyWith(
        color: lTextPrimary,
        height: 1.0,
        letterSpacing: -1.5,
      ),
      displayMedium: display.displayMedium?.copyWith(
        color: lTextPrimary,
        height: 1.02,
        letterSpacing: -1.0,
      ),
      displaySmall: display.displaySmall?.copyWith(
        color: lTextPrimary,
        height: 1.05,
        letterSpacing: -0.5,
      ),
      headlineLarge: display.headlineLarge?.copyWith(
        color: lTextPrimary,
        fontStyle: FontStyle.italic,
        height: 1.05,
      ),
      headlineMedium: display.headlineMedium?.copyWith(
        color: lTextPrimary,
        height: 1.05,
      ),
      headlineSmall: display.headlineSmall?.copyWith(color: lTextPrimary),
      titleLarge: body.titleLarge?.copyWith(
        color: lTextPrimary,
        fontWeight: FontWeight.w500,
      ),
      titleMedium: body.titleMedium?.copyWith(
        color: lTextPrimary,
        fontWeight: FontWeight.w500,
      ),
      titleSmall: body.titleSmall?.copyWith(
        color: lTextSecondary,
        letterSpacing: 0.2,
      ),
      bodyLarge: body.bodyLarge?.copyWith(color: lTextPrimary),
      bodyMedium: body.bodyMedium?.copyWith(color: lTextSecondary),
      bodySmall: body.bodySmall?.copyWith(color: lTextMuted),
      labelLarge: body.labelLarge?.copyWith(
        color: lTextPrimary,
        letterSpacing: 0.4,
      ),
    );

    final scheme = ColorScheme.light(
      primary: AppPalette.phosphorDim, // Deep Cyan for light mode
      onPrimary: Colors.white,
      secondary: AppPalette.phosphor,
      onSecondary: Colors.white,
      surface: Colors.white,
      onSurface: const Color(0xFF1A1C1E),
      error: AppPalette.ember,
      outline: const Color(0xFF74777F),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFFF8F9FF),
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: const Color(0xFFF8F9FF),
        foregroundColor: lTextPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w500,
          letterSpacing: 0.2,
        ),
        systemOverlayStyle: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark, // dark icons on light bg
          statusBarBrightness: Brightness.light,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppPalette.phosphorDim,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(54),
          textStyle: body.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
            letterSpacing: 1.4,
          ),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(4)),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFF1A1C1E),
          minimumSize: const Size.fromHeight(54),
          side: const BorderSide(color: Color(0xFFC4C6D0), width: 1),
          textStyle: body.labelLarge?.copyWith(
            fontWeight: FontWeight.w500,
            letterSpacing: 1.2,
          ),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(4)),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppPalette.phosphorDim,
          textStyle: body.labelLarge?.copyWith(
            fontWeight: FontWeight.w500,
            letterSpacing: 0.6,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: Color(0xFFC4C6D0)),
        ),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: const BorderSide(color: Color(0xFFC4C6D0)),
        ),
      ),
    );
  }

  /// Tight monospace style for serial numbers, timestamps, lockout
  /// countdowns, and password ciphertexts. Pass [color] explicitly from
  /// `Theme.of(context).textTheme` when the widget is theme-aware; the
  /// default falls back to [AppPalette.textSecondary] for dark-only contexts.
  static TextStyle mono({
    double size = 12,
    FontWeight weight = FontWeight.w400,
    Color? color,
    double letterSpacing = 1.0,
  }) => GoogleFonts.jetBrainsMono(
    fontSize: size,
    fontWeight: weight,
    color: color ?? AppPalette.textSecondary,
    letterSpacing: letterSpacing,
  );

  /// Italic editorial serif used for emphasis lines like "the silence
  /// of an empty vault."
  static TextStyle serifItalic({double size = 22, Color? color}) =>
      GoogleFonts.inter(
        fontSize: size,
        color: color,
        fontStyle: FontStyle.italic,
        height: 1.1,
      );
}
