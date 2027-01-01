import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ma_bibliotheque/models/item.dart';
import 'package:ma_bibliotheque/services/bnf.dart';
import 'package:ma_bibliotheque/services/catalog_lookup.dart';

String fixture(String name) => File('test/fixtures/$name').readAsStringSync();

void main() {
  group('notices de la BnF', () {
    test('album jeunesse Pat\' Patrouille', () {
      final n = parseBnf(fixture('bnf_9782017005346.xml')).single;
      expect(n.isbn, '9782017005346');
      expect(n.result.type, ItemType.livre);
      expect(n.result.title, 'La tempête de neige');
      expect(n.result.series, 'Paw patrol, la Pat\' patrouille');
      expect(n.result.creator, 'Nickelodeon');
      expect(n.result.publisher, 'Hachette jeunesse');
      expect(n.result.year, 2017);
      expect(n.result.genre, 'Jeunesse');
      expect(n.result.coverUrl, contains('idArk=ark:/12148/cb451853617&'));
    });

    test('ancien livre : ISBN-10 converti, la collection « Folio » n\'est pas une série', () {
      final n = parseBnf(fixture('bnf_9782070360024.xml')).single;
      expect(n.isbn, '9782070360024');
      expect(n.result.creator, 'Albert Camus');
      expect((n.result.series, n.result.volume), ('', ''));
    });

    test('BD : type, tome, scénariste et dessinateur', () {
      final r = parseBnf(fixture('bnf_9782014001334.xml')).single.result;
      expect(r.type, ItemType.bd);
      expect((r.series, r.volume, r.title), ('Une aventure d\'Astérix', '40', 'L\'iris blanc'));
      expect(r.creator, 'Fabcaro, Didier Conrad');
      expect((r.publisher, r.year), ('Hachette', 2023));
    });

    test('volume d\'un ensemble, et caractères invisibles retirés', () {
      final xml = fixture('bnf_9782070360024.xml').replaceFirst(
        "<mxc:subfield code=\"a\">L'Étranger</mxc:subfield>",
        '<mxc:subfield code="a">\u0098Le \u009cCycle</mxc:subfield>'
            '<mxc:subfield code="h">3</mxc:subfield><mxc:subfield code="i">La Fin</mxc:subfield>',
      );
      final r = parseBnf(xml).single.result;
      expect((r.series, r.volume, r.title), ('Le Cycle', '3', 'La Fin'));
    });

    test('aucune notice', () {
      expect(parseBnf('<srw:r xmlns:srw="x"><srw:records/></srw:r>'), isEmpty);
    });
  });

  group('recherche par ISBN', () {
    http.Response xml(String name) => http.Response.bytes(utf8.encode(fixture(name)), 200);

    CatalogLookup lookupWith(http.Response Function(Uri) handler) =>
        CatalogLookup(client: MockClient((req) async => handler(req.url)))..retryDelay = Duration.zero;

    test('livre connu de la seule BnF, Google refusant sans nouvelle tentative', () async {
      var google = 0;
      final l = lookupWith((u) {
        switch (u.host) {
          case 'catalogue.bnf.fr':
            expect(u.queryParameters['query'], 'bib.fuzzyIsbn all "9782017005346"');
            return xml('bnf_9782017005346.xml');
          case 'www.googleapis.com':
            google++;
            return http.Response('{"error": {"code": 429}}', 429);
          default:
            return http.Response('{}', 200);
        }
      });
      final r = (await l.lookup('9782017005346'))!;
      expect((r.title, r.source), ('La tempête de neige', 'BnF'));
      expect(google, 1);
    });

    test('BnF en priorité, complétée par Open Library', () async {
      final l = lookupWith(
        (u) => switch (u.host) {
          'catalogue.bnf.fr' => xml('bnf_9782070360024.xml'),
          'openlibrary.org' => http.Response.bytes(utf8.encode(fixture('openlibrary_9782070360024.json')), 200),
          _ => http.Response('', 404),
        },
      );
      final r = (await l.lookup('9782070360024'))!;
      expect((r.title, r.year), ('L\'Étranger', 1971));
      expect(r.source, 'BnF + Open Library');
    });

    test('réponse illisible ou notice d\'un autre livre : ignorée', () async {
      for (final body in ['<html><br>', fixture('bnf_9782070360024.xml')]) {
        final l = lookupWith(
          (u) => u.host == 'catalogue.bnf.fr' ? http.Response.bytes(utf8.encode(body), 200) : http.Response('{}', 200),
        );
        expect(await l.lookup('9782017005346'), isNull);
      }
    });
  });
}
