import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  // ─── Brand palette ────────────────────────────────────────────────────────
  static const Color primary    = Color(0xFF0F4C6B); // deep NEU teal-navy, 9.3:1 with white
  static const Color primaryDark = Color(0xFF0A3550); // hero headers
  static const Color primarySoft = Color(0xFFE7F0F6); // tinted icon wells, chips

  // Gold from the GradPort logo. Decorative on dark surfaces only;
  // use goldText when gold text sits on a light surface.
  static const Color gold     = Color(0xFFD4A24C);
  static const Color goldSoft = Color(0xFFFDF3E1);
  static const Color goldText = Color(0xFF8A5A00); // 5.4:1 on goldSoft
  static const Color secondary  = Color(0xFF2F5D8A);
  static const Color neutral    = Color(0xFF4A5568);
  static const Color surface    = Colors.white;
  static const Color background = Color(0xFFF4F6F9);

  // ─── Text ─────────────────────────────────────────────────────────────────
  static const Color textPrimary   = Color(0xFF16233A);
  static const Color textSecondary = Color(0xFF4A5568); // 6.9:1 on background
  static const Color textMuted     = Color(0xFF5F6B7A); // 5.0:1 on background
  static const Color textOnPrimary = Colors.white;

  // ─── Basics (kept for backward compat with any remaining references) ──────
  static const Color white = Colors.white;
  static const Color black = Colors.black;

  // ─── UI surfaces ──────────────────────────────────────────────────────────
  static const Color cardBackground   = Colors.white;
  static const Color cardBorder       = Color(0xFFE3E8EF);
  static const Color divider          = Color(0xFFEDF1F5);
  static const Color inputFill        = Colors.white;
  static const Color inputBorder      = Color(0xFFD5DDE6);
  static const Color inputBorderFocus = Color(0xFF0F4C6B);

  // Text colors keep at least 4.5:1 contrast on the surface they sit on
  // (WCAG AA). Check contrast before lightening any of them.

  // ─── Status chips ─────────────────────────────────────────────────────────
  static const Color statusNoneBg        = Color(0xFFEEF2F6);
  static const Color statusNoneText      = Color(0xFF4A5568);
  static const Color statusCompleteBg    = Color(0xFFE6F4EC);
  static const Color statusCompleteText  = Color(0xFF1E7A45);
  static const Color statusIncompleteBg  = Color(0xFFFFF3DC);
  static const Color statusIncompleteText = Color(0xFF8A5200);

  // ─── Semantic ─────────────────────────────────────────────────────────────
  static const Color success = Color(0xFF27AE60);
  static const Color warning = Color(0xFFF39C12);
  static const Color danger  = Color(0xFFB42318); // 6.6:1 on white

  // ─── Loading skeletons ────────────────────────────────────────────────────
  static const Color skeletonBase      = Color(0xFFE5EEF3);
  static const Color skeletonHighlight = Color(0xFFF7FAFC);

  // ─── Camera scanner (drawn over the dark camera preview) ──────────────────
  // Bright on purpose so they read on black; don't use them on white.
  static const Color scanGuideReady = Color(0xFF4ADE80); // page found, steady
  static const Color scanGuideHint  = Color(0xFFFBBF24); // hold steady, too dark, blurry

  // ─── File type ────────────────────────────────────────────────────────────
  static const Color filePdf   = Color(0xFFE74C3C);
  static const Color fileImage = Color(0xFF3498DB);
  static const Color fileDoc   = Color(0xFF2980B9);
  static const Color fileOther = Color(0xFF8E44AD);

  // ─── Bottom nav ───────────────────────────────────────────────────────────
  static const Color navBackground = Color(0xFF0F4C6B);
  static const Color navSelected   = Colors.white;
  static const Color navUnselected = Color(0xFFC9DCE8); // 6.6:1 on nav

  // ─── Header ───────────────────────────────────────────────────────────────
  static const Color headerBackground = Color(0xFF0F4C6B);
  static const Color headerText       = Colors.white;

  // ─── Gradient ─────────────────────────────────────────────────────────────
  // Kept subtle so buttons read as one solid brand color.
  static const List<Color> primaryGradient = [
    Color(0xFF0F4C6B),
    Color(0xFF175B7E),
  ];

  /// Dashboard and auth hero header.
  static const List<Color> heroGradient = [
    Color(0xFF0A3550),
    Color(0xFF0F4C6B),
    Color(0xFF1A6385),
  ];
  static const Color onHeroMuted = Color(0xFFB9CCDA); // 7.8:1 on primaryDark

  // ─── Auth module ──────────────────────────────────────────────────────────
  static const Color authPrimary            = Color(0xFF0F4C6B);
  static const Color authSecondary          = Color(0xFF2F5D8A);
  static const Color authNeutral            = Color(0xFF4A5568);
  static const Color authSurface            = Color(0xFFE7F0F6);
  static const Color authBackground         = Color(0xFFF4F6F9);
  static const Color authFieldFill          = Color(0xFFF7F9FB);
  static const Color authFieldBorder        = Color(0xFFD5DDE6);
  static const Color authFieldBorderFocused = Color(0xFF0F4C6B);
  static const Color authHint               = Color(0xFF5F6B7A);
  static const Color authDivider            = Color(0xFFD5DDE6);
  static const Color authTitleText          = Color(0xFF0F4C6B);
  static const Color authButtonText         = Color(0xFF0F4C6B);
  static const Color strengthWeak           = Color(0xFFE74C3C);
  static const Color strengthMedium         = Color(0xFFF39C12);
  static const Color strengthStrong         = Color(0xFF27AE60);
  static const Color matchSuccess           = Color(0xFF27AE60);
  static const Color matchError             = Color(0xFFE74C3C);
  static const List<Color> authButtonGradient = primaryGradient;
}