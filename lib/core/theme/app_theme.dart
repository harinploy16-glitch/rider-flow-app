import 'package:flutter/material.dart';

class AppTheme {
  static const Color brandEmerald = Color(0xFF00B87C);
  static const Color brandBlue = Color(0xFF1A73E8);
  static const Color urgentRed = Color(0xFFE53935);
  static const Color morningOrange = Color(0xFFFB8C00);
  static const Color codAmber = Color(0xFFFFB300);

  static const List<Color> zonePalette = [
    Color(0xFF1A73E8), // Zone A
    Color(0xFF00897B), // Zone B
    Color(0xFF8E24AA), // Zone C
    Color(0xFFD81B60), // Zone D
    Color(0xFFEF6C00), // Zone E
    Color(0xFF3949AB), // Zone F
  ];

  static Color zoneColor(int zoneIndex) =>
      zonePalette[zoneIndex.abs() % zonePalette.length];

  static ThemeData light({bool highContrast = false}) {
    final seed = highContrast ? const Color(0xFF0057D9) : brandBlue;
    final cs = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.light,
      surface: highContrast ? Colors.white : const Color(0xFFF6F8FA),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: cs,
      scaffoldBackgroundColor:
          highContrast ? Colors.white : const Color(0xFFF3F6F9),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 46),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      cardTheme: CardThemeData(
        elevation: highContrast ? 3 : 1,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: highContrast
              ? const BorderSide(color: Colors.black26, width: 1.2)
              : BorderSide.none,
        ),
      ),
    );
  }

  static ThemeData dark({bool oledBlack = true}) {
    final cs = ColorScheme.fromSeed(
      seedColor: brandEmerald,
      brightness: Brightness.dark,
      surface: oledBlack ? const Color(0xFF0C1014) : const Color(0xFF161B22),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: cs,
      scaffoldBackgroundColor: oledBlack ? Colors.black : const Color(0xFF0D1117),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 46),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      cardTheme: CardThemeData(
        color: oledBlack ? const Color(0xFF14191F) : const Color(0xFF1B222C),
        elevation: 1,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Colors.white12, width: 0.8),
        ),
      ),
    );
  }
}
