import 'package:flutter/material.dart';

/// GradPort's color tokens. They read from the active palette, so the same
/// token gives the light or the dark color. Switch palettes only through
/// `AppearanceController` (it also rebuilds the screens).
///
/// Text colors keep at least 4.5:1 contrast on the surface they sit on
/// (WCAG AA) in both palettes. Check contrast before changing any of them.
class AppColors {
  AppColors._();

  static AppPalette _p = AppPalette.light;

  /// The palette in use right now.
  static AppPalette get palette => _p;
  static bool get isDark => _p.brightness == Brightness.dark;

  /// Switches every token to the light or dark palette.
  static void use(Brightness brightness) {
    _p = brightness == Brightness.dark ? AppPalette.dark : AppPalette.light;
  }

  // ─── Brand palette ────────────────────────────────────────────────────────
  /// Brand color for text, icons, borders and indicators. Light: deep NEU
  /// teal-navy. Dark: a light sky tone so it reads on dark surfaces.
  static Color get primary     => _p.primary;
  /// Solid brand fill that white text and icons sit on (buttons, badges).
  static Color get primaryFill => _p.primaryFill;
  static Color get primaryDark => _p.primaryDark; // hero headers
  static Color get primarySoft => _p.primarySoft; // tinted icon wells, chips

  // Gold from the GradPort logo. Decorative on dark surfaces only;
  // use goldText when gold text sits on a light surface.
  static Color get gold       => _p.gold;
  static Color get goldSoft   => _p.goldSoft;
  static Color get goldText   => _p.goldText;
  static Color get secondary  => _p.secondary;
  static Color get neutral    => _p.neutral;
  static Color get surface    => _p.surface;
  static Color get background => _p.background;

  // ─── Text ─────────────────────────────────────────────────────────────────
  static Color get textPrimary   => _p.textPrimary;
  static Color get textSecondary => _p.textSecondary;
  static Color get textMuted     => _p.textMuted;
  static const Color textOnPrimary = Colors.white;

  // ─── Basics ───────────────────────────────────────────────────────────────
  static const Color white = Colors.white;
  static const Color black = Colors.black;

  // ─── UI surfaces ──────────────────────────────────────────────────────────
  static Color get cardBackground   => _p.surface;
  static Color get cardBorder       => _p.cardBorder;
  static Color get divider          => _p.divider;
  static Color get inputFill        => _p.inputFill;
  static Color get inputBorder      => _p.inputBorder;
  static Color get inputBorderFocus => _p.primary;

  /// Dark bar behind toasts; stays dark in both palettes.
  static Color get snackBackground => _p.snackBackground;

  /// Shadow tint for cards and raised controls.
  static Color get shadow => _p.shadow;

  // ─── Status chips ─────────────────────────────────────────────────────────
  static Color get statusNoneBg         => _p.statusNoneBg;
  static Color get statusNoneText       => _p.statusNoneText;
  static Color get statusCompleteBg     => _p.statusCompleteBg;
  static Color get statusCompleteText   => _p.statusCompleteText;
  static Color get statusIncompleteBg   => _p.statusIncompleteBg;
  static Color get statusIncompleteText => _p.statusIncompleteText;

  // ─── Semantic ─────────────────────────────────────────────────────────────
  static Color get success => _p.success;
  /// Solid green that white text and icons sit on.
  static Color get successFill => _p.successFill;
  static Color get warning => _p.warning;
  static Color get danger  => _p.danger;
  /// Solid red that white text sits on (destructive buttons).
  static Color get dangerFill => _p.dangerFill;

  // ─── Loading skeletons ────────────────────────────────────────────────────
  static Color get skeletonBase      => _p.skeletonBase;
  static Color get skeletonHighlight => _p.skeletonHighlight;

  // ─── Camera scanner (drawn over the dark camera preview) ──────────────────
  // Bright on purpose so they read on black; don't use them on white.
  static const Color scanGuideReady = Color(0xFF4ADE80); // page found, steady
  static const Color scanGuideHint  = Color(0xFFFBBF24); // hold steady, too dark, blurry

  // ─── File type ────────────────────────────────────────────────────────────
  static Color get filePdf   => _p.filePdf;
  static Color get fileImage => _p.fileImage;
  static Color get fileDoc   => _p.fileDoc;
  static Color get fileOther => _p.fileOther;

  // ─── Bottom nav ───────────────────────────────────────────────────────────
  static Color get navBackground => _p.headerBackground;
  static const Color navSelected = Colors.white;
  static const Color navUnselected = Color(0xFFC9DCE8); // 6.6:1 on nav

  // ─── Header ───────────────────────────────────────────────────────────────
  static Color get headerBackground => _p.headerBackground;
  static const Color headerText = Colors.white;

  // ─── Gradient ─────────────────────────────────────────────────────────────
  // Kept subtle so buttons read as one solid brand color.
  static List<Color> get primaryGradient => _p.primaryGradient;

  /// Dashboard and auth hero header.
  static List<Color> get heroGradient => _p.heroGradient;
  static const Color onHeroMuted = Color(0xFFB9CCDA); // 7.8:1 on primaryDark

  // ─── Auth module ──────────────────────────────────────────────────────────
  static Color get authPrimary            => _p.primary;
  static Color get authSecondary          => _p.secondary;
  static Color get authNeutral            => _p.neutral;
  static Color get authSurface            => _p.primarySoft;
  static Color get authBackground         => _p.background;
  static Color get authFieldFill          => _p.authFieldFill;
  static Color get authFieldBorder        => _p.inputBorder;
  static Color get authFieldBorderFocused => _p.primary;
  static Color get authHint               => _p.textMuted;
  static Color get authDivider            => _p.inputBorder;
  static Color get authTitleText          => _p.primary;
  static Color get authButtonText         => _p.primary;
  static const Color strengthWeak         = Color(0xFFE74C3C);
  static const Color strengthMedium       = Color(0xFFF39C12);
  static const Color strengthStrong       = Color(0xFF27AE60);
  static Color get matchSuccess           => _p.success;
  static Color get matchError             => _p.danger;
  static List<Color> get authButtonGradient => _p.primaryGradient;
}

/// One full set of color values. [light] is the original Academic Navy look;
/// [dark] keeps the navy brand on deep blue-black surfaces.
class AppPalette {
  const AppPalette({
    required this.brightness,
    required this.primary,
    required this.primaryFill,
    required this.primaryDark,
    required this.primarySoft,
    required this.gold,
    required this.goldSoft,
    required this.goldText,
    required this.secondary,
    required this.neutral,
    required this.surface,
    required this.background,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.cardBorder,
    required this.divider,
    required this.inputFill,
    required this.inputBorder,
    required this.authFieldFill,
    required this.snackBackground,
    required this.shadow,
    required this.statusNoneBg,
    required this.statusNoneText,
    required this.statusCompleteBg,
    required this.statusCompleteText,
    required this.statusIncompleteBg,
    required this.statusIncompleteText,
    required this.success,
    required this.successFill,
    required this.warning,
    required this.danger,
    required this.dangerFill,
    required this.skeletonBase,
    required this.skeletonHighlight,
    required this.filePdf,
    required this.fileImage,
    required this.fileDoc,
    required this.fileOther,
    required this.headerBackground,
    required this.primaryGradient,
    required this.heroGradient,
  });

  final Brightness brightness;
  final Color primary;
  final Color primaryFill;
  final Color primaryDark;
  final Color primarySoft;
  final Color gold;
  final Color goldSoft;
  final Color goldText;
  final Color secondary;
  final Color neutral;
  final Color surface;
  final Color background;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color cardBorder;
  final Color divider;
  final Color inputFill;
  final Color inputBorder;
  final Color authFieldFill;
  final Color snackBackground;
  final Color shadow;
  final Color statusNoneBg;
  final Color statusNoneText;
  final Color statusCompleteBg;
  final Color statusCompleteText;
  final Color statusIncompleteBg;
  final Color statusIncompleteText;
  final Color success;
  final Color successFill;
  final Color warning;
  final Color danger;
  final Color dangerFill;
  final Color skeletonBase;
  final Color skeletonHighlight;
  final Color filePdf;
  final Color fileImage;
  final Color fileDoc;
  final Color fileOther;
  final Color headerBackground;
  final List<Color> primaryGradient;
  final List<Color> heroGradient;

  static const light = AppPalette(
    brightness:           Brightness.light,
    primary:              Color(0xFF0F4C6B), // 9.3:1 with white
    primaryFill:          Color(0xFF0F4C6B),
    primaryDark:          Color(0xFF0A3550),
    primarySoft:          Color(0xFFE7F0F6),
    gold:                 Color(0xFFD4A24C),
    goldSoft:             Color(0xFFFDF3E1),
    goldText:             Color(0xFF8A5A00), // 5.4:1 on goldSoft
    secondary:            Color(0xFF2F5D8A),
    neutral:              Color(0xFF4A5568),
    surface:              Colors.white,
    background:           Color(0xFFF4F6F9),
    textPrimary:          Color(0xFF16233A),
    textSecondary:        Color(0xFF4A5568), // 6.9:1 on background
    textMuted:            Color(0xFF5F6B7A), // 5.0:1 on background
    cardBorder:           Color(0xFFE3E8EF),
    divider:              Color(0xFFEDF1F5),
    inputFill:            Colors.white,
    inputBorder:          Color(0xFFD5DDE6),
    authFieldFill:        Color(0xFFF7F9FB),
    snackBackground:      Color(0xFF16233A),
    shadow:               Color(0xFF0A3550),
    statusNoneBg:         Color(0xFFEEF2F6),
    statusNoneText:       Color(0xFF4A5568),
    statusCompleteBg:     Color(0xFFE6F4EC),
    statusCompleteText:   Color(0xFF1E7A45),
    statusIncompleteBg:   Color(0xFFFFF3DC),
    statusIncompleteText: Color(0xFF8A5200),
    success:              Color(0xFF27AE60),
    successFill:          Color(0xFF1E7A45), // 5.3:1 with white
    warning:              Color(0xFFF39C12),
    danger:               Color(0xFFB42318), // 6.6:1 on white
    dangerFill:           Color(0xFFB42318),
    skeletonBase:         Color(0xFFE5EEF3),
    skeletonHighlight:    Color(0xFFF7FAFC),
    filePdf:              Color(0xFFE74C3C),
    fileImage:            Color(0xFF3498DB),
    fileDoc:              Color(0xFF2980B9),
    fileOther:            Color(0xFF8E44AD),
    headerBackground:     Color(0xFF0F4C6B),
    primaryGradient:      [Color(0xFF0F4C6B), Color(0xFF175B7E)],
    heroGradient:         [Color(0xFF0A3550), Color(0xFF0F4C6B), Color(0xFF1A6385)],
  );

  static const dark = AppPalette(
    brightness:           Brightness.dark,
    primary:              Color(0xFF8CC8EA), // 8.9:1 on surface
    primaryFill:          Color(0xFF2B6F96), // 5.5:1 with white
    primaryDark:          Color(0xFF081A27),
    primarySoft:          Color(0xFF173349), // primary on it: 7.2:1
    gold:                 Color(0xFFD4A24C),
    goldSoft:             Color(0xFF2E2614),
    goldText:             Color(0xFFE8BC6A), // 8.4:1 on goldSoft
    secondary:            Color(0xFF9DBEE0),
    neutral:              Color(0xFFB4C0CC),
    surface:              Color(0xFF142231),
    background:           Color(0xFF0B1622),
    textPrimary:          Color(0xFFE6EDF3), // 13.6:1 on surface
    textSecondary:        Color(0xFFB4C0CC), // 8.7:1 on surface
    textMuted:            Color(0xFF8F9DAC), // 5.8:1 on surface
    cardBorder:           Color(0xFF243546),
    divider:              Color(0xFF1E2D3C),
    inputFill:            Color(0xFF101C28),
    inputBorder:          Color(0xFF2F4255),
    authFieldFill:        Color(0xFF101C28),
    snackBackground:      Color(0xFF22344A),
    shadow:               Colors.black,
    statusNoneBg:         Color(0xFF1F2C3A),
    statusNoneText:       Color(0xFFB4C0CC),
    statusCompleteBg:     Color(0xFF12301F),
    statusCompleteText:   Color(0xFF6FD39A),
    statusIncompleteBg:   Color(0xFF33270F),
    statusIncompleteText: Color(0xFFF2C46D),
    success:              Color(0xFF4CC27E),
    successFill:          Color(0xFF1E7A45), // 5.3:1 with white
    warning:              Color(0xFFF5B041),
    danger:               Color(0xFFF28B82), // 6.8:1 on surface
    dangerFill:           Color(0xFFB42318),
    skeletonBase:         Color(0xFF1C2B39),
    skeletonHighlight:    Color(0xFF263849),
    filePdf:              Color(0xFFF1786B),
    fileImage:            Color(0xFF5DADE2),
    fileDoc:              Color(0xFF5499D6),
    fileOther:            Color(0xFFB07CC6),
    headerBackground:     Color(0xFF0E2A3D),
    primaryGradient:      [Color(0xFF236991), Color(0xFF2B6F96)],
    heroGradient:         [Color(0xFF081A27), Color(0xFF0C2638), Color(0xFF113349)],
  );
}
