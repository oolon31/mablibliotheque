import 'package:xml/xml.dart';

import '../models/item.dart';
import 'barcode.dart';
import 'catalog_lookup.dart';

/// Une notice du catalogue général de la Bibliothèque nationale de France (BnF).
class BnfNotice {
  const BnfNotice({required this.result, this.isbns = const []});

  final LookupResult result;

  /// ISBN-13 de cette édition (une notice peut en porter plusieurs).
  final List<String> isbns;

  String? get isbn => isbns.firstOrNull;
}

/// Adresse de recherche par ISBN. « fuzzyIsbn » trouve aussi les livres d'avant 2007,
/// que la BnF a enregistrés sous leur ISBN à 10 chiffres.
Uri bnfIsbnUrl(String isbn) => bnfSearchUrl('bib.fuzzyIsbn all "$isbn"', limit: 5);

/// Adresse d'une recherche quelconque (critères : https://www.bnf.fr/fr/service-sru-catalogue-general-de-la-bnf).
Uri bnfSearchUrl(String query, {int limit = 20}) => Uri.https('catalogue.bnf.fr', '/api/SRU', {
  'version': '1.2',
  'operation': 'searchRetrieve',
  'query': query,
  'maximumRecords': '$limit',
});

/// Classement de la Bibliographie nationale française → genre.
const _bnfGenres = {'801': 'Poésie', '802': 'Théâtre', '803': 'Roman', '809': 'Jeunesse'};
const _bnfComics = '805';

/// Fonctions retenues pour l'auteur : auteur du texte et illustrateur (pas le traducteur, etc.).
const _creatorRoles = {'070', '440'};

/// Toutes les notices d'une réponse de la BnF (format UNIMARC), dans l'ordre reçu.
/// Lève une [XmlException] si la réponse n'est pas du XML.
List<BnfNotice> parseBnf(String xml) =>
    XmlDocument.parse(xml).descendantElements
        .where((e) => e.localName == 'record' && e.getAttribute('format') == 'UNIMARC')
        .map(_notice)
        .nonNulls
        .toList();

BnfNotice? _notice(XmlElement record) {
  final fields = record.childElements.where((e) => e.localName == 'datafield').toList();
  Iterable<XmlElement> tagged(String tag) => fields.where((f) => f.getAttribute('tag') == tag);
  List<String> values(XmlElement? field, String code) => field == null
      ? const []
      : field.childElements
            .where((s) => s.localName == 'subfield' && s.getAttribute('code') == code)
            .map((s) => _clean(s.innerText))
            .where((v) => v.isNotEmpty)
            .toList();
  String first(String tag, String code) => tagged(tag).expand((f) => values(f, code)).firstOrNull ?? '';

  var title = first('200', 'a');
  if (title.isEmpty) return null;
  // La série est dans la zone 461. La zone 225 seule est une collection d'éditeur (« Folio »).
  var series = first('461', 't').replaceFirst(RegExp(r'\s*\.$'), '');
  var volume = first('461', 'v');
  final partTitle = first('200', 'i');
  final partNumber = first('200', 'h');
  if (partTitle.isNotEmpty || partNumber.isNotEmpty) {
    // Ouvrage en plusieurs volumes : titre de l'ensemble, puis numéro et titre du volume.
    if (series.isEmpty) series = title;
    if (volume.isEmpty) volume = partNumber;
    if (partTitle.isNotEmpty) title = partTitle;
  }

  final people = <String>{
    for (final tag in ['700', '701', '702'])
      for (final f in tagged(tag))
        if (tag == '700' || values(f, '4').any(_creatorRoles.contains))
          [...values(f, 'b').take(1), ...values(f, 'a').take(1)].join(' '),
  }..remove('');
  final creator = people.isNotEmpty ? people.join(', ') : first('710', 'a');

  // Zone 210 (anciennes notices) ou 214 (récentes), où seul l'indicateur 0 désigne l'éditeur.
  final publication = [...tagged('210'), ...tagged('214').where((f) => f.getAttribute('ind2') == '0')].firstOrNull;
  final publisher = values(publication, 'c').firstOrNull ?? '';

  final classes = tagged('686').expand((f) => values(f, 'a')).toSet();
  final isBd = classes.contains(_bnfComics) || (!classes.contains('809') && isBdPublisher(publisher));
  final ark = record.getAttribute('id') ?? '';
  final isbns = [
    ...tagged('010').expand((f) => values(f, 'a')),
    ...tagged('073').expand((f) => values(f, 'a')),
  ].map(normalizeCode).where(isIsbn).toSet().toList();

  return BnfNotice(
    isbns: isbns,
    result: LookupResult(
      type: isBd ? ItemType.bd : ItemType.livre,
      title: title,
      creator: creator,
      year: yearFrom(values(publication, 'd').firstOrNull),
      publisher: publisher,
      series: series,
      volume: volume,
      genre: isBd ? '' : classes.map((c) => _bnfGenres[c]).nonNulls.firstOrNull ?? '',
      // Répond par une erreur si la BnF n'a pas l'image : elle est alors ignorée au téléchargement.
      coverUrl: ark.startsWith('ark:/')
          ? 'https://openapi.bnf.fr/couverture/image/image/recupererImage?idArk=$ark&couverture=1'
                '&taille=originale&largeur=600&hauteur=900'
          : null,
      source: 'BnF',
    ),
  );
}

/// Retire les caractères de contrôle invisibles qui entourent l'article initial (« Le », « La »…).
String _clean(String s) =>
    composeAccents(s.replaceAll(RegExp(r'[\u0080-\u009f]'), '').replaceAll(RegExp(r'\s+'), ' ').trim());
