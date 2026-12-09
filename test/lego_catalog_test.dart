import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ma_bibliotheque/models/item.dart';
import 'package:ma_bibliotheque/screens/lego_search_screen.dart';
import 'package:ma_bibliotheque/services/lego_catalog.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // Données réelles de Rebrickable, telles qu'embarquées dans l'application.
  final data = parseLegoCatalog(File('assets/lego_sets.tsv').readAsStringSync());

  group('catalogue Lego (données Rebrickable)', () {
    test('le catalogue est complet et daté', () {
      expect(data.sets.length, greaterThan(25000));
      expect(data.date, matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
    });

    test('un set connu est lu avec tous ses champs', () {
      final falcon = data.sets.firstWhere((s) => s.number == '75257-1');
      expect(falcon.name, 'Millennium Falcon');
      expect(falcon.year, 2019);
      expect(falcon.theme, 'Star Wars');
      expect(falcon.parts, 1328);
      expect(falcon.boxNumber, '75257');
      expect(falcon.imageUrl, 'https://cdn.rebrickable.com/media/sets/75257-1.jpg');
    });

    test('recherche par numéro : le set exact arrive en premier', () {
      final r = searchLegoSets(data.sets, '75257');
      expect(r.first.number, '75257-1');
      expect(searchLegoSets(data.sets, '75257-1').first.number, '75257-1');
    });

    test('recherche par nom et thème, sans tenir compte des majuscules', () {
      final r = searchLegoSets(data.sets, 'MILLENNIUM falcon');
      expect(r.map((s) => s.number), containsAll(['75257-1', '75192-1']));
      // Les plus récents d'abord.
      expect(r.first.year! >= r.last.year!, isTrue);
      final themed = searchLegoSets(data.sets, 'star wars falcon');
      expect(themed, isNotEmpty);
      expect(themed.every((s) => s.theme == 'Star Wars' || s.name.toLowerCase().contains('star wars')), isTrue);
    });

    test('requête vide ou sans résultat', () {
      expect(searchLegoSets(data.sets, '   '), isEmpty);
      expect(searchLegoSets(data.sets, 'zzzzqqq'), isEmpty);
    });

    test('un set devient une fiche Lego prête à enregistrer', () {
      final r = data.sets.firstWhere((s) => s.number == '75192-1').toLookup();
      expect(r.type, ItemType.lego);
      expect(r.series, '75192'); // numéro du set
      expect(r.volume, '7541'); // nombre de pièces
      expect(r.genre, 'Star Wars'); // thème
      expect(r.publisher, 'LEGO');
      expect(r.year, 2017);
    });

    test('retrouver un set par son numéro, avec ou sans le suffixe de version', () {
      expect(findLegoSet(data.sets, '75257')!.number, '75257-1');
      expect(findLegoSet(data.sets, '75257-1')!.number, '75257-1');
      expect(findLegoSet(data.sets, ' 75192 ')!.name, 'Millennium Falcon');
      expect(findLegoSet(data.sets, '00000000'), isNull);
      expect(findLegoSet(data.sets, ''), isNull);
    });

    test('un set associé à un code-barres indique sa source', () {
      final r = findLegoSet(data.sets, '75257')!.toLookup(source: 'mémoire des codes-barres Lego');
      expect(r.source, 'mémoire des codes-barres Lego');
      expect(r.series, '75257');
    });

    test('les lignes mal formées sont ignorées', () {
      final d = parseLegoCatalog('#rebrickable\t2026-01-01\nbad line\n1-1\tOk\t2000\tCity\t10\n\t\t\t\t\n');
      expect(d.sets.single.number, '1-1');
      expect(d.date, '2026-01-01');
    });
  });

  testWidgets('l\'écran de recherche trouve un set par son numéro et le renvoie', (tester) async {
    await tester.runAsync(() => LegoCatalog.load());
    LegoSet? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  picked = await Navigator.of(context)
                      .push<LegoSet>(MaterialPageRoute(builder: (_) => const LegoSearchScreen())),
              child: const Text('ouvrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ouvrir'));
    // Pas de pumpAndSettle : le curseur du champ actif clignote sans fin.
    await tester.pump();
    // Le catalogue est déjà en mémoire ; on laisse le vrai temps s'écouler pour que l'écran le reçoive.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(seconds: 1));

    expect(find.textContaining('sets référencés'), findsOneWidget);
    expect(find.textContaining('Rebrickable'), findsWidgets); // la source est citée

    await tester.enterText(find.byType(TextField), '75257');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('75257 · Millennium Falcon'), findsOneWidget);

    await tester.tap(find.text('75257 · Millennium Falcon'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(picked?.number, '75257-1');
  });
}
