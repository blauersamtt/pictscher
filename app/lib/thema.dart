// Farben und Formen aus dem Pictscher-Brandbook (brand/tokens.json).
import 'package:material_ui/material_ui.dart';

class Marke {
  static const night = Color(0xFF0B0D10);
  static const paper = Color(0xFFF2F3EF);
  static const bernstein = Color(0xFFFF8A3D);
  static const tiefbernstein = Color(0xFFB4500F);
  static const gesichertDunkel = Color(0xFF3DDC84);
  static const gesichertHell = Color(0xFF0F8A4F);
  static const fehlerDunkel = Color(0xFFFF6B5E);
  static const fehlerHell = Color(0xFFC0362C);
}

ThemeData thema(Brightness hell) {
  final dunkel = hell == Brightness.dark;
  final bg = dunkel ? Marke.night : Marke.paper;
  final flaeche = dunkel ? const Color(0xFF121519) : Colors.white;
  final flaeche2 = dunkel ? const Color(0xFF1F2329) : const Color(0xFFE9EBE6);
  final linie = dunkel ? const Color(0xFF2A2F36) : const Color(0xFFDCDFD9);
  final text = dunkel ? Marke.paper : Marke.night;
  final leise = dunkel ? const Color(0xFF8E97A3) : const Color(0xFF5B636E);
  final akzent = dunkel ? Marke.bernstein : Marke.tiefbernstein;

  final farben = ColorScheme(
    brightness: hell,
    primary: akzent,
    onPrimary: dunkel ? Marke.night : Colors.white,
    secondary: akzent,
    onSecondary: dunkel ? Marke.night : Colors.white,
    error: dunkel ? Marke.fehlerDunkel : Marke.fehlerHell,
    onError: Colors.white,
    surface: bg,
    onSurface: text,
    onSurfaceVariant: leise,
    surfaceContainerLowest: bg,
    surfaceContainerLow: flaeche,
    surfaceContainer: flaeche,
    surfaceContainerHigh: flaeche2,
    surfaceContainerHighest: flaeche2,
    outline: linie,
    outlineVariant: linie,
  );
  final karte = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: linie));
  return ThemeData(
    colorScheme: farben,
    scaffoldBackgroundColor: bg,
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: text,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(color: text, fontSize: 20, fontWeight: FontWeight.w600, letterSpacing: -0.3),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: flaeche,
      indicatorColor: akzent.withValues(alpha: 0.18),
      surfaceTintColor: Colors.transparent,
    ),
    cardTheme: CardThemeData(color: flaeche, elevation: 0, shape: karte, margin: EdgeInsets.zero),
    dividerTheme: DividerThemeData(color: linie, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: flaeche,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: linie)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: linie)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
