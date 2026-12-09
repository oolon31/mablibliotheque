import 'package:flutter_test/flutter_test.dart';
import 'package:ma_bibliotheque/cloud/lego_barcodes.dart';
import 'package:ma_bibliotheque/cloud/server_stats.dart';
import 'package:ma_bibliotheque/data/item_repository.dart';
import 'package:ma_bibliotheque/screens/stats_page.dart';
import 'package:ma_bibliotheque/state/library.dart';
import 'package:material_ui/material_ui.dart';

const mo = 1024 * 1024;

Future<ServerStats> Function() stats(int dbBytes, {int users = 3}) =>
    () async => ServerStats(
      users: users,
      dbBytes: dbBytes,
      dbLimitBytes: 500 * mo,
      storageBytes: 40 * mo,
      storageLimitBytes: 1024 * mo,
    );

void main() {
  group('formats', () {
    test('tailles lisibles, à la française', () {
      expect(formatBytes(0), '0 o');
      expect(formatBytes(900), '900 o');
      expect(formatBytes(480 * 1024), '480 Ko');
      expect(formatBytes((12.3 * mo).round()), '12,3 Mo');
      expect(formatBytes(500 * mo), '500 Mo');
      expect(formatBytes(1536 * mo), '1,5 Go');
      expect(formatBytes(1024 * mo), '1 Go'); // pas de « 1,0 »
      expect(formatBytes(25 * mo), '25 Mo');
    });

    test('pourcentages', () {
      expect(formatPercent(0), '0,0 %');
      expect(formatPercent(2.46), '2,5 %');
      expect(formatPercent(0.04), '< 0,1 %'); // petit mais pas nul
      expect(formatPercent(100), '100,0 %');
    });

    test('lecture de la réponse du serveur et pourcentages', () {
      final s = ServerStats.fromJson({
        'users': 4,
        'db_bytes': 25 * mo,
        'db_limit_bytes': 500 * mo,
        'storage_bytes': 256 * mo,
        'storage_limit_bytes': 1024 * mo,
      });
      expect(s.users, 4);
      expect(s.dbPercent, closeTo(5, 0.001));
      expect(s.storagePercent, closeTo(25, 0.001));
      // Champs absents : des zéros, pas de plantage ni de division par zéro.
      final empty = ServerStats.fromJson({});
      expect(empty.users, 0);
      expect(empty.dbPercent, 0);
    });
  });

  group('section « Serveur » des statistiques', () {
    Future<void> show(WidgetTester tester, Future<ServerStats> Function() load) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ServerStatsSection(load: load)),
        ),
      );
      await tester.pump(); // chargement
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('affiche le nombre d\'utilisateurs et l\'occupation de la base', (tester) async {
      await show(tester, stats(25 * mo, users: 3));
      expect(find.text('Utilisateurs inscrits'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('Base de données'), findsOneWidget);
      expect(find.text('25 Mo / 500 Mo · 5,0 %'), findsOneWidget);
      expect(find.text('Couvertures (stockage)'), findsOneWidget);
      expect(find.text('40 Mo / 1 Go · 3,9 %'), findsOneWidget);
    });

    testWidgets('passe en rouge à partir de 80 % d\'occupation', (tester) async {
      await show(tester, stats(450 * mo)); // 90 %
      final bar = tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator).first);
      final scheme = Theme.of(tester.element(find.byType(ServerStatsSection))).colorScheme;
      expect(bar.color, scheme.error);
      expect(find.textContaining('90,0 %'), findsOneWidget);
    });

    testWidgets('si le serveur ne répond pas, un message explique quoi faire', (tester) async {
      await show(tester, () async => throw StateError('fonction absente'));
      expect(find.textContaining('indisponibles'), findsOneWidget);
      expect(find.textContaining('schema.sql'), findsOneWidget);
    });

    testWidgets('la page de statistiques n\'affiche pas le serveur hors compte', (tester) async {
      final library = Library(MemoryItemRepository());
      await library.load();
      await tester.pumpWidget(
        LibraryScope(
          library: library,
          child: const MaterialApp(home: Scaffold(body: StatsPage())),
        ),
      );
      await tester.pump();
      expect(find.text('Serveur'), findsNothing);
      expect(find.text('Par type'), findsOneWidget);
    });
  });

  group('mémoire des codes-barres Lego', () {
    test('la clé ignore les zéros de tête : un UPC lu en EAN-13 est le même code', () {
      expect(LegoBarcodes.key('0673419352055'), '673419352055');
      expect(LegoBarcodes.key('673419352055'), '673419352055');
      expect(LegoBarcodes.key('5702016370799'), '5702016370799');
    });

    test('un code qui n\'est pas une boîte Lego est ignoré, sans erreur ni connexion', () async {
      // Pas de serveur initialisé ici : rien ne doit être tenté.
      await LegoBarcodes.remember('9782070360024', '75257'); // ISBN
      await LegoBarcodes.remember('196587737313', '75257'); // disque
      expect(await LegoBarcodes.resolve('9782070360024'), isNull);
    });

    test('un échec du serveur ne fait jamais planter', () async {
      // Le serveur n'est pas initialisé : find() renvoie null, remember() se tait.
      expect(await LegoBarcodes.find('5702016370799'), isNull);
      await LegoBarcodes.remember('5702016370799', '75257');
      expect(await LegoBarcodes.resolve('5702016370799'), isNull);
    });
  });
}
