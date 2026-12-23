import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const ClampingScrollPhysics(
      parent: AlwaysScrollableScrollPhysics(),
    );
  }

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }
}

Route<T> buildSmoothRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    pageBuilder: (_, _, _) => page,
    transitionDuration: const Duration(milliseconds: 240),
    reverseTransitionDuration: const Duration(milliseconds: 200),
    transitionsBuilder: (_, animation, _, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.032),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class AppTheme {
  static const Color bgBlack = Color(0xFF000000);
  static const Color bgObsidian = Color(0xFF09090D);
  static const Color surfaceCard = Color(0xFF14141B);
  static const Color surfaceElevated = Color(0xFF1D1D27);
  static const Color borderHairline = Color(0x1AFFFFFF);
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFFA4A4B2);
  static const Color textMuted = Color(0xFF6E6E7E);
  static const Color accentAmber = Color(0xFFFBBF24);
  static const Color accentEmerald = Color(0xFF10B981);
  static const Color accentRed = Color(0xFFEF4444);
  static const Color accentNetflix = Color(0xFFE50914);
  static const Color accentNetflixBright = Color(0xFFFF2632);

  static ThemeData? _cachedDarkTheme;

  static ThemeData get darkTheme => _cachedDarkTheme ??= _buildDarkTheme();

  static ThemeData _buildDarkTheme() {
    final base = ThemeData.dark(useMaterial3: true);
    final jakartaText = GoogleFonts.plusJakartaSansTextTheme(base.textTheme).apply(
      bodyColor: textPrimary,
      displayColor: textPrimary,
    );

    return base.copyWith(
      scaffoldBackgroundColor: bgObsidian,
      canvasColor: bgObsidian,
      colorScheme: const ColorScheme.dark(
        primary: accentNetflix,
        onPrimary: Colors.white,
        secondary: accentEmerald,
        surface: surfaceCard,
        onSurface: textPrimary,
      ),
      textTheme: jakartaText,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: GoogleFonts.plusJakartaSans(
          color: textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
        iconTheme: const IconThemeData(color: textPrimary),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surfaceElevated,
        contentTextStyle: GoogleFonts.plusJakartaSans(
          color: textPrimary,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: borderHairline),
        ),
      ),
    );
  }
}
