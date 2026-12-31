import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:ma_bibliotheque/data/item_repository.dart';
import 'package:ma_bibliotheque/models/item.dart';
import 'package:ma_bibliotheque/app.dart';
import 'package:ma_bibliotheque/screens/home_screen.dart';
import 'package:ma_bibliotheque/screens/item_detail_screen.dart';
import 'package:ma_bibliotheque/screens/item_form_screen.dart';
import 'package:ma_bibliotheque/services/duplicates.dart';
import 'package:ma_bibliotheque/state/library.dart';
import 'package:material_ui/material_ui.dart';

Item _item(
  ItemType type,
  String title, {
  String creator = '',
  String series = '',
  String volume = '',
  String identifier = '',
  bool wishlist = false,
}) => Item(
  type: type,
  title: title,
  creator: creator,
  series: series,
  volume: volume,
  identifier: identifier,
  wishlist: wishlist,
  createdAt: DateTime(2026),
);

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  bool? exact(Item existing, Item draft) => findDuplicate([existing], draft)?.exact;

  group('findDuplicate', () {
    test('même ISBN, écrit autrement', () {
      final a = _item(ItemType.livre, 'L\'Étranger', identifier: '2070360024');
      expect(exact(a, _item(ItemType.livre, 'Autre titre', identifier: '978-2-07-036002-4')), isTrue);
    });

    test('même titre et même artiste, sans tenir compte des accents, de la ponctuation ni de l\'ordre', () {
      final a = _item(ItemType.vinyle, 'Kind of Blue', creator: 'Miles Davis');
      expect(exact(a, _item(ItemType.vinyle, 'kind of  blue !', creator: 'Davis, Miles')), isFalse);
      expect(exact(a, _item(ItemType.vinyle, 'Kind of Blue')), isFalse);
    });

    test('pas de fausse alerte : artiste, type ou titre différent', () {
      final a = _item(ItemType.vinyle, 'Greatest Hits', creator: 'Queen');
      expect(exact(a, _item(ItemType.vinyle, 'Greatest Hits', creator: 'ABBA')), isNull);
      expect(exact(a, _item(ItemType.dvd, 'Greatest Hits', creator: 'Queen')), isNull);
      expect(exact(a, _item(ItemType.vinyle, 'Greatest Hits II', creator: 'Queen')), isNull);
    });

    test('les tomes d\'une série ne sont pas des doublons entre eux', () {
      final a = _item(ItemType.bd, 'One Piece', creator: 'Oda', series: 'One Piece', volume: '1');
      expect(exact(a, _item(ItemType.bd, 'One Piece', creator: 'Oda', series: 'One Piece', volume: '2')), isNull);
      expect(exact(a, _item(ItemType.bd, 'À l\'aube', series: 'one piece', volume: '01')), isFalse);
    });

    test('références de disque : les lettres comptent', () {
      final a = _item(ItemType.vinyle, 'A', identifier: 'CL 12345678');
      expect(exact(a, _item(ItemType.vinyle, 'B', identifier: 'cl-12345678')), isTrue);
      expect(exact(a, _item(ItemType.vinyle, 'B', identifier: 'ST 12345678')), isNull);
      expect(exact(_item(ItemType.vinyle, 'A'), _item(ItemType.vinyle, 'B')), isNull);
    });

    test('Lego : le numéro du set fait foi', () {
      final a = _item(ItemType.lego, 'Faucon Millenium', series: '75257');
      expect(exact(a, _item(ItemType.lego, 'Millennium Falcon', series: '75257-1')), isFalse);
      expect(exact(a, _item(ItemType.lego, 'Faucon Millenium', series: '75192')), isNull);
    });

    test('la collection passe avant les envies', () {
      final wish = _item(ItemType.livre, 'Dune', wishlist: true);
      final owned = _item(ItemType.livre, 'Dune');
      expect(findDuplicate([wish, owned], _item(ItemType.livre, 'Dune'))!.item, same(owned));
    });
  });

  group('duplicateGroups', () {
    test('regroupe par code, titre, tome et set, et ignore les objets uniques', () {
      final groups = duplicateGroups([
        _item(ItemType.livre, 'Zadig', identifier: '2070360024'),
        _item(ItemType.livre, 'Dune', creator: 'Herbert', wishlist: true),
        _item(ItemType.livre, 'Candide'),
        _item(ItemType.livre, 'Zadig, poche', identifier: '978-2070360024'),
        _item(ItemType.livre, 'DUNE', creator: 'Frank Herbert'),
        _item(ItemType.bd, 'Le Gaulois', series: 'Astérix', volume: '1'),
        _item(ItemType.bd, 'Astérix le Gaulois', series: 'asterix', volume: '01'),
        _item(ItemType.lego, 'Faucon', series: '75257-1'),
        _item(ItemType.lego, 'Falcon', series: '75257'),
      ]);
      expect(groups.map((g) => g.map((i) => i.title).toList()), [
        ['DUNE', 'Dune'],
        ['Faucon', 'Falcon'],
        ['Le Gaulois', 'Astérix le Gaulois'],
        ['Zadig', 'Zadig, poche'],
      ]);
    });

    test('une fiche sans tome ne réunit pas toute la série', () {
      final groups = duplicateGroups([
        _item(ItemType.bd, 'One Piece', series: 'One Piece'),
        for (var t = 1; t <= 3; t++) _item(ItemType.bd, 'One Piece', series: 'One Piece', volume: '$t'),
      ]);
      expect(groups.single.length, 2);
    });

    test('reste rapide sur une grande bibliothèque', () {
      final items = [for (var n = 0; n < 5000; n++) _item(ItemType.livre, 'Livre $n', creator: 'Auteur ${n % 50}')];
      final watch = Stopwatch()..start();
      expect(duplicateGroups([...items, items.first]).single.length, 2);
      expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
    });
  });

  testWidgets('écran des doublons : ouvert depuis le menu, se met à jour après une suppression', (tester) async {
    final library = Library(MemoryItemRepository());
    await library.load();
    await library.add(_item(ItemType.vinyle, 'Kind of Blue', creator: 'Miles Davis'));
    await library.add(_item(ItemType.vinyle, 'Kind of blue', creator: 'Miles Davis', wishlist: true));
    await library.add(_item(ItemType.livre, 'Dune'));
    await tester.pumpWidget(
      LibraryScope(
        library: library,
        child: const BibliothequeApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Plus d\'options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Voir les doublons'));
    await tester.pumpAndSettle();

    expect(find.text('Kind of Blue'), findsOneWidget);
    expect(find.text('Kind of blue'), findsOneWidget);
    expect(find.textContaining('Envies'), findsOneWidget);
    expect(find.text('Dune'), findsNothing);

    await tester.tap(find.text('Kind of blue'));
    await tester.pumpAndSettle();
    expect(find.byType(ItemDetailScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Supprimer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supprimer'));
    await tester.pumpAndSettle();
    expect(library.items.length, 2);
    expect(find.text('Aucun doublon'), findsOneWidget);
  });

  group('formulaire d\'ajout', () {
    Future<Library> open(WidgetTester tester, {Item? draft, bool edit = false, bool accepted = false}) async {
      final library = Library(MemoryItemRepository());
      await library.load();
      final saved = await library.add(_item(ItemType.livre, 'Dune', creator: 'Frank Herbert'));
      await tester.pumpWidget(
        LibraryScope(
          library: library,
          child: MaterialApp(
            home: ItemFormScreen(
              item: edit ? saved : null,
              draft: edit ? null : _item(ItemType.livre, 'dune', creator: 'Herbert'),
              acceptedDuplicateId: accepted ? saved.id : null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      return library;
    }

    testWidgets('prévient, puis ajoute si on le demande', (tester) async {
      final library = await open(tester);
      expect(find.text('« Dune » est déjà dans votre collection.'), findsOneWidget);
      expect(library.items.length, 1);
      await tester.tap(find.text('Ajouter un exemplaire'));
      await tester.pumpAndSettle();
      expect(library.items.length, 2);
    });

    testWidgets('voir la fiche, puis revenir à la saisie intacte', (tester) async {
      final library = await open(tester);
      await tester.tap(find.text('Voir la fiche'));
      await tester.pumpAndSettle();
      expect(find.byType(ItemDetailScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, 'dune'), findsOneWidget);
      expect(library.items.length, 1);
    });

    testWidgets('fermer la fenêtre n\'ajoute rien et le bouton reste utilisable', (tester) async {
      final library = await open(tester);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(library.items.length, 1);
      expect(
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Enregistrer')).onPressed,
        isNotNull,
      );
    });

    testWidgets('pas de question en modification, ni si le doublon a été accepté au scan', (tester) async {
      var library = await open(tester, edit: true);
      expect(find.byType(AlertDialog), findsNothing);
      expect(library.items.length, 1);
      await tester.pumpWidget(const SizedBox());
      library = await open(tester, accepted: true);
      expect(find.byType(AlertDialog), findsNothing);
      expect(library.items.length, 2);
    });
  });
}
