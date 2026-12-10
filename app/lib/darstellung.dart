// Darstellung: Hell, Dunkel oder wie das Handy, und wie gross die Bilder im Raster sind.
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final themaModus = ValueNotifier<ThemeMode>(ThemeMode.system);

/// Spalten im Foto-Raster (2 = gross, 7 = klein). Gilt für Ordner und Handy-Alben.
final rasterSpalten = ValueNotifier<int>(4);

Future<void> darstellungLaden() async {
  final p = await SharedPreferences.getInstance();
  themaModus.value = ThemeMode.values.firstWhere((m) => m.name == p.getString('thema'), orElse: () => ThemeMode.system);
  rasterSpalten.value = (p.getInt('spalten') ?? 4).clamp(2, 7);
}

Future<void> themaSetzen(ThemeMode m) async {
  themaModus.value = m;
  await (await SharedPreferences.getInstance()).setString('thema', m.name);
}

Future<void> spaltenSetzen(int n) async {
  rasterSpalten.value = n.clamp(2, 7);
  await (await SharedPreferences.getInstance()).setInt('spalten', rasterSpalten.value);
}
