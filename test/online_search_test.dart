import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ma_bibliotheque/data/item_repository.dart';
import 'package:ma_bibliotheque/models/item.dart';
import 'package:ma_bibliotheque/screens/item_form_screen.dart';
import 'package:ma_bibliotheque/screens/online_search_screen.dart';
import 'package:ma_bibliotheque/services/catalog_lookup.dart';
import 'package:ma_bibliotheque/services/online_search.dart';
import 'package:ma_bibliotheque/state/library.dart';
import 'package:material_ui/material_ui.dart';

http.Response json(Object body) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json'});

OnlineSearch searchWith(
  FutureOr<http.Response> Function(Uri) handler, {
  Future<Map<String, dynamic>?> Function(String, String)? discogs,
}) => OnlineSearch(
  lookup: CatalogLookup(client: MockClient((r) async => handler(r.url)))..retryDelay = Duration.zero,
  discogs: discogs,
);

/// Répond comme Wikidata et Wikipédia pour « Dune » (2021) et « Dune » (1984).
http.Response wikidata(Uri u) {
  final q = u.queryParameters;
  Map<String, Object> label(String s) => {
    'labels': {
      'fr': {'value': s},
    },
  };
  Object claim(Object value) => {
    'mainsnak': {
      'datavalue': {'value': value},
    },
  };
  Map<String, Object> film(String title, String year, String director, String article) => {
    ...label(title),
    'claims': {
      'P57': [
        claim({'id': director}),
      ],
      'P136': [
        claim({'id': 'Q9'}),
      ],
      'P577': [
        claim({'time': '+2099-01-01T00:00:00Z'}),
        claim({'time': '+$year-09-03T00:00:00Z'}),
      ],
    },
    'sitelinks': {
      'enwiki': {'title': article},
    },
  };
  if (u.host == 'en.wikipedia.org') {
    return json({
      'query': {
        'pages': {
          '1': {
            'title': 'Dune (2021 film)',
            'thumbnail': {'source': 'https://upload.wikimedia.org/dune.jpg'},
          },
          '2': {'title': 'Dune (1984 film)'},
        },
      },
    });
  }
  if (q['action'] == 'wbsearchentities') {
    return json({
      'search': [
        {'id': 'Q2'},
      ],
    });
  }
  if (q['action'] == 'query') {
    return json({
      'query': {
        'search': [
          {'title': 'Q10'},
          {'title': 'Q11'},
        ],
      },
    });
  }
  if (q['props'] == 'labels') {
    return json({
      'entities': {'Q1': label('David Lynch'), 'Q2': label('Denis Villeneuve'), 'Q9': label('film de science-fiction')},
    });
  }
  return json({
    'entities': {
      'Q10': film('Dune', '2021', 'Q2', 'Dune (2021 film)'),
      'Q11': film('Dune', '1984', 'Q1', 'Dune (1984 film)'),
    },
  });
}

void main() {
  group('livres et BD', () {
    test('réponse réelle d\'Open Library', () {
      final body = jsonDecode(File('test/fixtures/openlibrary_search_lune.json').readAsStringSync());
      final hits = parseOpenLibrarySearch(body as Map<String, dynamic>);
      expect(hits, isNotEmpty);
      expect(hits.first.result.creator, contains('Hergé'));
      // Les ISBN de l'œuvre mélangent toutes les langues : on n'en retient aucun sans édition précise.
      expect(hits.first.code, isEmpty);
    });

    test('l\'édition trouvée l\'emporte sur l\'œuvre, et la catégorie demandée est gardée', () async {
      late Uri asked, bnf;
      final s = searchWith((u) {
        if (u.host == 'catalogue.bnf.fr') {
          bnf = u;
          return http.Response('<r/>', 200);
        }
        asked = u;
        return json({
          'docs': [
            {
              'title': 'Explorers on the Moon',
              'author_name': ['Hergé'],
              'first_publish_year': 1954,
              'editions': {
                'docs': [
                  {
                    'title': 'Tintin - Tome 17 - On a marché sur la lune',
                    'isbn': ['220300116X', '9782203001169'],
                    'publisher': ['Casterman'],
                    'publish_date': ['March 1993'],
                    'cover_i': 42,
                  },
                ],
              },
            },
          ],
        });
      });
      final hit = (await s.search(ItemType.bd, title: 'marché lune', creator: 'Hergé')).single;
      expect(asked.queryParameters, containsPair('author', 'Hergé'));
      expect(
        bnf.queryParameters['query'],
        '(bib.title all "marché lune") and (bib.author all "Hergé") and (bib.doctype any "a")',
      );
      expect(hit.result.type, ItemType.bd);
      expect((hit.result.series, hit.result.volume, hit.result.title), ('Tintin', '17', 'On a marché sur la lune'));
      expect((hit.result.year, hit.result.publisher), (1993, 'Casterman'));
      expect(hit.code, '9782203001169');
      expect(hit.result.coverUrl, contains('/b/id/42-L'));
    });
  });

  group('BnF', () {
    final fixture = File('test/fixtures/bnf_9782017005346.xml');

    test('notice réelle, trouvée même si Open Library est en panne', () async {
      final s = searchWith(
        (u) =>
            u.host == 'catalogue.bnf.fr' ? http.Response.bytes(fixture.readAsBytesSync(), 200) : http.Response('', 503),
      );
      final hits = await s.search(ItemType.livre, title: 'patrouille');
      expect(hits, isNotEmpty);
      expect(hits.first.result.source, 'BnF');
      expect(hits.first.code, '9782017005346');
    });
  });

  group('vinyles', () {
    final musicbrainz = {
      'releases': [
        {
          'id': 'cd',
          'title': 'Discovery',
          'media': [
            {'format': 'CD'},
          ],
        },
        {
          'id': 'lp',
          'title': 'Discovery',
          'barcode': '724384960612',
          'date': '2001',
          'artist-credit': [
            {'name': 'Daft Punk'},
          ],
          'media': [
            {'format': '12" Vinyl'},
            {'format': '12" Vinyl'},
          ],
        },
      ],
    };
    final discogs = {
      'results': [
        {
          'title': 'Daft Punk - Discovery',
          'format': ['Vinyl', 'LP'],
          'barcode': '0724384960612',
          'cover_image': 'https://i.discogs.com/x.jpg',
        },
        {
          'title': 'Daft Punk - Discovery Live',
          'format': ['Vinyl', 'LP'],
        },
      ],
    };

    test('MusicBrainz et Discogs réunis : vinyles seulement, pas de double', () async {
      late Uri asked;
      final s = searchWith((u) {
        asked = u;
        return json(musicbrainz);
      }, discogs: (title, artist) async => discogs);
      final hits = await s.search(ItemType.vinyle, title: 'Discovery', creator: 'Daft Punk');
      expect(asked.queryParameters['query'], 'release:discovery AND artist:daft AND artist:punk');
      expect(hits.map((h) => h.result.title), ['Discovery', 'Discovery Live']);
      expect(hits.first.code, '724384960612');
      expect(hits.first.result.format, 'Double album');
    });

    test('caractères spéciaux neutralisés', () async {
      late Uri asked;
      await searchWith((u) {
        asked = u;
        return json({});
      }).search(ItemType.vinyle, title: 'Wish: (live) & more OR');
      expect(asked.queryParameters['query'], r'release:wish\: AND release:\(live\) AND release:more AND release:or');
    });

    test('une base en panne n\'efface pas les résultats de l\'autre', () async {
      final s = searchWith((_) => http.Response('', 503), discogs: (_, _) async => discogs);
      expect(await s.search(ItemType.vinyle, title: 'Discovery'), hasLength(2));
      final nothing = searchWith((_) => http.Response('', 503), discogs: (_, _) async => null);
      expect(() => nothing.search(ItemType.vinyle, title: 'Discovery'), throwsA(isA<LookupException>()));
    });
  });

  group('films', () {
    test('réalisateur, année de sortie, genre et affiche', () async {
      final hits = await searchWith(wikidata).search(ItemType.bluray, title: 'Dune');
      final r = hits.first.result;
      expect((r.type, r.title, r.creator, r.year), (ItemType.bluray, 'Dune', 'Denis Villeneuve', 2021));
      expect((r.genre, r.coverUrl), ('Science-fiction', 'https://upload.wikimedia.org/dune.jpg'));
      expect(hits.last.result.creator, 'David Lynch');
      expect(hits.last.result.coverUrl, isNull);
    });

    test('le réalisateur limite la recherche, même sans titre', () async {
      final queries = <String>[];
      await searchWith((u) {
        if (u.queryParameters['srsearch'] case final String q) queries.add(q);
        return wikidata(u);
      }).search(ItemType.dvd, creator: 'Denis Villeneuve');
      expect(queries.single, startsWith('haswbstatement:P57=Q2 '));
    });

    test('sans affiches ni noms, les films restent proposés', () async {
      final hits = await searchWith(
        (u) => u.host == 'en.wikipedia.org' || u.queryParameters['props'] == 'labels'
            ? http.Response('', 503)
            : wikidata(u),
      ).search(ItemType.dvd, title: 'Dune');
      expect(hits, hasLength(2));
    });
  });

  testWidgets('chercher depuis le formulaire remplit la fiche ; un second choix remplace le premier', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final library = Library(MemoryItemRepository());
    await library.load();
    await tester.pumpWidget(
      LibraryScope(
        library: library,
        child: MaterialApp(
          home: ItemFormScreen(initialType: ItemType.dvd, onlineSearch: searchWith(wikidata)),
        ),
      ),
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Titre *'), 'dune');
    await tester.enterText(find.widgetWithText(TextFormField, 'Notes'), 'offert');

    Future<void> pick(String director) async {
      await tester.ensureVisible(find.text('Chercher en ligne'));
      await tester.tap(find.text('Chercher en ligne'));
      await tester.pumpAndSettle();
      expect(find.byType(OnlineSearchScreen), findsOneWidget); // la recherche est partie avec le titre saisi
      await tester.tap(find.textContaining(director).last);
      await tester.pumpAndSettle();
    }

    await pick('Denis Villeneuve');
    expect(find.text('2021'), findsOneWidget);
    await pick('David Lynch');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();

    final saved = library.items.single;
    expect((saved.type, saved.title, saved.creator, saved.year), (ItemType.dvd, 'Dune', 'David Lynch', 1984));
    expect((saved.genre, saved.notes), ('Science-fiction', 'offert'));
  });

  testWidgets('l\'écran de recherche : aucune saisie, changement de catégorie, aucun résultat', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OnlineSearchScreen(
          type: ItemType.vinyle,
          search: searchWith((u) => u.host == 'musicbrainz.org' ? json({'releases': []}) : wikidata(u)),
        ),
      ),
    );
    await tester.tap(find.text('Rechercher'));
    await tester.pumpAndSettle();
    expect(find.text('Indiquez un titre ou un nom.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Titre'), 'Dune');
    await tester.tap(find.text('Rechercher'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Aucun résultat'), findsOneWidget);

    await tester.tap(find.text('DVD'));
    await tester.pumpAndSettle();
    expect(find.text('Dune'), findsNWidgets(3)); // le champ et deux films
    expect(find.widgetWithText(TextField, 'Réalisateur'), findsOneWidget);
  });
}
