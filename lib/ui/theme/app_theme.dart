import 'dart:io' show Platform;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Design tokens of the "Savaitės stalas" design system, per theme.
///
/// Read them in widgets with `context.tokens`. Rules (from the design
/// system's README):
/// - `herb` is the only primary-action colour (selected day, "Paruošta").
/// - `saffron` belongs to AI only (AI buttons, "Kuriama", AI panel).
/// - `tomato` is for missing products and removal, always with a word.
@immutable
class StalasTokens extends ThemeExtension<StalasTokens> {
  final Color surface;
  final Color surfaceRaised;
  final Color surfaceSunken;
  final Color line;
  final Color borderControl;
  final Color ink;
  final Color inkMuted;
  final Color herb;
  final Color onHerb;
  final Color herbSoft;
  final Color saffron;
  final Color onSaffron;
  final Color saffronSoft;
  final Color saffronInk;
  final Color tomato;
  final Color onTomato;
  final Color tomatoSoft;
  final Color focus;
  final List<BoxShadow> shadowCard;

  const StalasTokens({
    required this.surface,
    required this.surfaceRaised,
    required this.surfaceSunken,
    required this.line,
    required this.borderControl,
    required this.ink,
    required this.inkMuted,
    required this.herb,
    required this.onHerb,
    required this.herbSoft,
    required this.saffron,
    required this.onSaffron,
    required this.saffronSoft,
    required this.saffronInk,
    required this.tomato,
    required this.onTomato,
    required this.tomatoSoft,
    required this.focus,
    required this.shadowCard,
  });

  static const light = StalasTokens(
    surface: Color(0xFFF6F1E7),
    surfaceRaised: Color(0xFFFFFCF6),
    surfaceSunken: Color(0xFFECE4D4),
    line: Color(0xFFD9CDB8),
    borderControl: Color(0xFF847966),
    ink: Color(0xFF22201B),
    inkMuted: Color(0xFF675E51),
    herb: Color(0xFF2E5B39),
    onHerb: Color(0xFFFFFCF6),
    herbSoft: Color(0xFFDCE8D5),
    saffron: Color(0xFFE0A030),
    onSaffron: Color(0xFF22201B),
    saffronSoft: Color(0xFFF8E7C2),
    saffronInk: Color(0xFF7A5410),
    tomato: Color(0xFFA83A17),
    onTomato: Color(0xFFFFFCF6),
    tomatoSoft: Color(0xFFF6DDD2),
    focus: Color(0xFF1D4E89),
    shadowCard: [
      BoxShadow(color: Color(0x143C2D14), blurRadius: 2, offset: Offset(0, 1)),
      BoxShadow(color: Color(0x0F3C2D14), blurRadius: 16, offset: Offset(0, 4)),
    ],
  );

  static const dark = StalasTokens(
    surface: Color(0xFF1A1915),
    surfaceRaised: Color(0xFF24221D),
    surfaceSunken: Color(0xFF121110),
    line: Color(0xFF3A362E),
    borderControl: Color(0xFF7A7262),
    ink: Color(0xFFF2ECE0),
    inkMuted: Color(0xFFB2A898),
    herb: Color(0xFF8CC29A),
    onHerb: Color(0xFF13241A),
    herbSoft: Color(0xFF24372A),
    saffron: Color(0xFFF0BD5E),
    onSaffron: Color(0xFF22201B),
    saffronSoft: Color(0xFF3B2F17),
    saffronInk: Color(0xFFF0BD5E),
    tomato: Color(0xFFF08A65),
    onTomato: Color(0xFF2A1208),
    tomatoSoft: Color(0xFF3E2419),
    focus: Color(0xFF8AB4F0),
    shadowCard: [
      BoxShadow(color: Color(0x66000000), blurRadius: 2, offset: Offset(0, 1)),
    ],
  );

  @override
  StalasTokens copyWith() => this;

  @override
  StalasTokens lerp(ThemeExtension<StalasTokens>? other, double t) =>
      t < 0.5 ? this : (other as StalasTokens? ?? this);
}

/// Spacing scale (4px grid): space-1 … space-8.
abstract final class Space {
  static const s1 = 4.0;
  static const s2 = 8.0;
  static const s3 = 12.0;
  static const s4 = 16.0;
  static const s6 = 24.0;
  static const s8 = 32.0;
}

/// Corner radii: sm badges, md buttons/fields/day cells, lg cards, pill chips.
abstract final class Radii {
  static const sm = 6.0;
  static const md = 12.0;
  static const lg = 20.0;
  static const pill = 999.0;
}

extension StalasContext on BuildContext {
  StalasTokens get tokens =>
      Theme.of(this).extension<StalasTokens>() ?? StalasTokens.light;
  TextTheme get text => Theme.of(this).textTheme;
}

/// Text styles of the design system. `display`, `title`, `titleSm` use
/// Fraunces; the rest Manrope.
abstract final class StalasText {
  // Widget tests run without network: never fetch fonts there.
  static final bool _fetchFonts =
      !Platform.environment.containsKey('FLUTTER_TEST');

  static TextStyle display(TextStyle s) =>
      _fetchFonts ? GoogleFonts.fraunces(textStyle: s) : s.copyWith(fontFamily: 'serif');
  static TextStyle sans(TextStyle s) =>
      _fetchFonts ? GoogleFonts.manrope(textStyle: s) : s;
}

ThemeData buildTheme(Brightness brightness) {
  final t = brightness == Brightness.dark ? StalasTokens.dark : StalasTokens.light;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: t.herb,
    onPrimary: t.onHerb,
    primaryContainer: t.herbSoft,
    onPrimaryContainer: t.ink,
    secondary: t.saffron,
    onSecondary: t.onSaffron,
    secondaryContainer: t.saffronSoft,
    onSecondaryContainer: t.ink,
    tertiary: t.saffronInk,
    onTertiary: t.surfaceRaised,
    error: t.tomato,
    onError: t.onTomato,
    errorContainer: t.tomatoSoft,
    onErrorContainer: t.tomato,
    surface: t.surface,
    onSurface: t.ink,
    onSurfaceVariant: t.inkMuted,
    surfaceContainerLowest: t.surfaceRaised,
    surfaceContainerLow: t.surfaceRaised,
    surfaceContainer: t.surfaceRaised,
    surfaceContainerHigh: t.surfaceRaised,
    surfaceContainerHighest: t.surfaceSunken,
    outline: t.borderControl,
    outlineVariant: t.line,
    shadow: Colors.black,
    surfaceTint: Colors.transparent,
  );

  TextStyle ts(double size, double height, FontWeight w, {double? ls}) =>
      TextStyle(
        fontSize: size,
        height: height / size,
        fontWeight: w,
        letterSpacing: ls,
        color: t.ink,
      );

  final textTheme = TextTheme(
    displaySmall: StalasText.display(ts(40, 44, FontWeight.w600, ls: -0.4)),
    headlineSmall: StalasText.display(ts(26, 32, FontWeight.w600)),
    titleLarge: StalasText.display(ts(19, 24, FontWeight.w600)),
    titleMedium: StalasText.sans(ts(15, 23, FontWeight.w700)),
    titleSmall: StalasText.sans(ts(15, 23, FontWeight.w600)),
    bodyLarge: StalasText.sans(ts(15, 23, FontWeight.w400)),
    bodyMedium: StalasText.sans(ts(15, 23, FontWeight.w400)),
    bodySmall: StalasText.sans(ts(13, 18, FontWeight.w500).copyWith(color: t.inkMuted)),
    labelLarge: StalasText.sans(ts(15, 23, FontWeight.w600)),
    labelMedium: StalasText.sans(ts(13, 18, FontWeight.w600)),
    labelSmall: StalasText.sans(ts(12, 16, FontWeight.w700, ls: 0.72)),
  );

  final mdShape =
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md));
  const minSize = Size(48, 48);

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: t.surface,
    textTheme: textTheme,
    extensions: [t],
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: t.surface,
      foregroundColor: t.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: textTheme.titleLarge,
    ),
    cardTheme: CardThemeData(
      color: t.surfaceRaised,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: t.herb,
        foregroundColor: t.onHerb,
        minimumSize: minSize,
        padding: const EdgeInsets.symmetric(horizontal: Space.s4),
        shape: mdShape,
        textStyle: textTheme.labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: t.ink,
        backgroundColor: t.surfaceRaised,
        minimumSize: minSize,
        side: BorderSide(color: t.borderControl),
        padding: const EdgeInsets.symmetric(horizontal: Space.s4),
        shape: mdShape,
        textStyle: textTheme.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: t.ink,
        minimumSize: const Size(44, 44),
        shape: mdShape,
        textStyle: textTheme.labelLarge,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: t.ink),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: t.surfaceSunken,
      isDense: true,
      contentPadding:
          const EdgeInsets.symmetric(horizontal: Space.s3, vertical: Space.s3),
      hintStyle: textTheme.bodyMedium?.copyWith(color: t.inkMuted),
      labelStyle: textTheme.bodyMedium?.copyWith(color: t.inkMuted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.md),
        borderSide: BorderSide(color: t.borderControl),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.md),
        borderSide: BorderSide(color: t.borderControl),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.md),
        borderSide: BorderSide(color: t.focus, width: 2),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: t.surfaceRaised,
      selectedColor: t.herbSoft,
      side: BorderSide(color: t.borderControl),
      shape: const StadiumBorder(),
      labelStyle: textTheme.labelMedium,
      checkmarkColor: t.herb,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: t.surfaceRaised,
      indicatorColor: t.herbSoft,
      elevation: 0,
      labelTextStyle: WidgetStatePropertyAll(textTheme.labelMedium),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? t.herb : t.inkMuted)),
    ),
    dividerTheme: DividerThemeData(color: t.line, space: 1, thickness: 1),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? t.onHerb : t.borderControl),
      trackColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? t.herb : t.surfaceSunken),
      trackOutlineColor: WidgetStatePropertyAll(t.borderControl),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? t.herb : Colors.transparent),
      checkColor: WidgetStatePropertyAll(t.onHerb),
      side: BorderSide(color: t.borderControl, width: 1.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: t.surfaceRaised,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      titleTextStyle: textTheme.titleLarge,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: t.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.lg))),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: t.ink,
      contentTextStyle: textTheme.bodyMedium?.copyWith(color: t.surface),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: t.surfaceRaised,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: t.saffronInk),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: t.herb,
      foregroundColor: t.onHerb,
      elevation: 1,
      extendedTextStyle: textTheme.labelLarge,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
    ),
  );
}
