import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pictscher/galerie/eintrag.dart';
import 'package:pictscher/seiten/betrachter.dart';

Future<double> massstab(WidgetTester tester) async =>
    tester.widget<InteractiveViewer>(find.byType(InteractiveViewer).first).transformationController!.value.getMaxScaleOnAxis();

Future<void> oeffnen(WidgetTester tester) async {
  final eintraege = [Eintrag(datei: File('a.jpg')), Eintrag(datei: File('b.jpg'))];
  await tester.pumpWidget(MaterialApp(home: Betrachter(eintraege: eintraege, start: 0)));
  await tester.pump();
}

void main() {
  testWidgets('Zwei Finger symmetrisch', (tester) async {
    await oeffnen(tester);
    final mitte = tester.getCenter(find.byType(PageView));
    final a = await tester.startGesture(mitte - const Offset(30, 0), pointer: 1);
    final b = await tester.startGesture(mitte + const Offset(30, 0), pointer: 2);
    for (var i = 0; i < 12; i++) {
      await a.moveBy(const Offset(-12, 0));
      await b.moveBy(const Offset(12, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(await massstab(tester), greaterThan(1.5));
  });

  testWidgets('Erster Finger rutscht etwas, zweiter kommt später und bewegt sich allein', (tester) async {
    await oeffnen(tester);
    final mitte = tester.getCenter(find.byType(PageView));
    final a = await tester.startGesture(mitte - const Offset(40, 0), pointer: 1);
    await a.moveBy(const Offset(6, 0));
    await tester.pump(const Duration(milliseconds: 40));
    await a.moveBy(const Offset(6, 0));
    await tester.pump(const Duration(milliseconds: 40));
    final b = await tester.startGesture(mitte + const Offset(40, 0), pointer: 2);
    await tester.pump(const Duration(milliseconds: 16));
    for (var i = 0; i < 15; i++) {
      await b.moveBy(const Offset(14, 2));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(await massstab(tester), greaterThan(1.5));
    expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, 0);
  });

  testWidgets('Doppeltippen zoomt hinein', (tester) async {
    await oeffnen(tester);
    final mitte = tester.getCenter(find.byType(PageView));
    await tester.tapAt(mitte);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(mitte);
    await tester.pumpAndSettle();
    expect(await massstab(tester), greaterThan(2));
  });
}
