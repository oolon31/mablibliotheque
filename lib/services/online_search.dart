import '../models/item.dart';
import '../state/library.dart' show normalize;
import 'barcode.dart';
import 'catalog_lookup.dart';

/// Un résultat de la recherche à la main, à choisir par l'utilisateur.
class SearchHit {
  const SearchHit({required this.result, this.code = '', this.thumbUrl});

  final LookupResult result;

  /// ISBN ou code-barres de cette édition ; vide s'il n'est pas connu.
  final String code;

  /// Petite image pour la liste ; à défaut, la couverture.
  final String? thumbUrl;
}

/// Recherche à la main, par titre et/ou auteur, dans les bases adaptées à chaque catégorie :
/// BnF et Open Library pour les livres et BD, MusicBrainz et Discogs pour les vinyles, Wikidata pour les films.
/// Les Lego ont leur propre recherche, dans le catalogue embarqué (voir lego_catalog.dart).
class OnlineSearch {
  OnlineSearch({CatalogLookup? lookup, this.discogs}) : _lookup = lookup ?? CatalogLookup();

  final CatalogLookup _lookup;

  /// Recherche de vinyles dans Discogs ; null si le service est indisponible.
  final Future<Map<String, dynamic>?> Function(String title, String artist)? discogs;

  /// Les fiches trouvées, les plus proches du titre demandé d'abord.
  /// Une base en panne n'empêche pas les autres de répondre ; l'erreur n'est levée que s'il n'y a aucun résultat.
  Future<List<SearchHit>> search(ItemType type, {String title = '', String creator = ''}) async {
    final t = title.trim(), c = creator.trim();
    if (t.isEmpty && c.isEmpty) return const [];
    final sources = switch (type) {
      ItemType.livre || ItemType.bd => [_bnf(t, c), _openLibrary(t, c)],
      ItemType.vinyle => [_musicBrainz(t, c), _discogs(t, c)],
      ItemType.dvd || ItemType.bluray => [_wikidata(t, c)],
      ItemType.lego => const <Future<List<SearchHit>>>[],
    };
    LookupException? failure;
    final answers = await Future.wait([
      for (final s in sources)
        s.catchError((Object e) {
          failure = e is LookupException ? e : const LookupException('réponse illisible du serveur');
          return const <SearchHit>[];
        }),
    ]);
    final hits = _merge(answers.expand((a) => a));
    if (hits.isEmpty && failure != null) throw failure!;
    // L'utilisateur a choisi la catégorie : elle l'emporte sur celle que la base suppose.
    return [
      for (final h in _sortByTitle(hits, t))
        SearchHit(
          result: h.result.copyWith(type: type),
          code: h.code,
          thumbUrl: h.thumbUrl,
        ),
    ];
  }

  /// Catalogue de la BnF : une notice par édition parue en France.
  Future<List<SearchHit>> _bnf(String title, String author) async {
    final t = _plainWords(title), a = _plainWords(author);
    if (t.isEmpty && a.isEmpty) return const [];
    final query = [
      if (t.isNotEmpty) '(bib.title all "$t")',
      if (a.isNotEmpty) '(bib.author all "$a")',
      '(bib.doctype any "a")', // textes imprimés seulement
    ].join(' and ');
    return [for (final n in await _lookup.fetchBnf(query, limit: 40)) SearchHit(result: n.result, code: n.isbn ?? '')];
  }

  Future<List<SearchHit>> _openLibrary(String title, String author) async {
    final url = Uri.https('openlibrary.org', '/search.json', {
      if (title.isNotEmpty) 'title': title,
      if (author.isNotEmpty) 'author': author,
      'lang': 'fr', // édition française de préférence
      'limit': '25',
      'fields':
          'title,author_name,first_publish_year,cover_i,editions,editions.title,editions.isbn,'
          'editions.publisher,editions.publish_date,editions.cover_i',
    });
    final json = await _lookup.fetchJson('$url');
    return json == null ? const [] : parseOpenLibrarySearch(json);
  }

  Future<List<SearchHit>> _musicBrainz(String title, String artist) async {
    final query = [..._lucene('release', title), ..._lucene('artist', artist)].join(' AND ');
    if (query.isEmpty) return const [];
    final url = Uri.https('musicbrainz.org', '/ws/2/release/', {'query': query, 'fmt': 'json', 'limit': '100'});
    final json = await _lookup.fetchJson('$url');
    return json == null ? const [] : parseMusicBrainzSearch(json);
  }

  Future<List<SearchHit>> _discogs(String title, String artist) async {
    final json = await discogs?.call(title, artist);
    return json == null ? const [] : parseDiscogsSearch(json);
  }

  Future<Map<String, dynamic>?> _wikidataGet(Map<String, String> params) =>
      _lookup.fetchJson('${Uri.https('www.wikidata.org', '/w/api.php', {...params, 'format': 'json'})}');

  Future<Map<String, dynamic>> _entities(Iterable<String> ids, String props) async {
    if (ids.isEmpty) return const {};
    final json = await _wikidataGet({
      'action': 'wbgetentities',
      'ids': ids.take(50).join('|'),
      'props': props,
      'languages': 'fr|mul|en',
      'sitefilter': 'enwiki',
    });
    final entities = json?['entities'];
    return entities is Map<String, dynamic> ? entities : const {};
  }

  Future<List<SearchHit>> _wikidata(String title, String director) async {
    var people = const <String>[];
    if (director.isNotEmpty) {
      final found = await _wikidataGet({
        'action': 'wbsearchentities',
        'search': director,
        'language': 'fr',
        'uselang': 'fr',
        'limit': '5',
      });
      people = [for (final p in _maps(found?['search'])) '${p['id']}'];
      if (people.isEmpty && title.isEmpty) return const [];
    }
    // Un film ou une série a un réalisateur (P57) ou une chaîne (P449) ; les épisodes (Q21191270) sont écartés.
    final filter = people.isEmpty
        ? 'haswbstatement:P57|P449'
        : 'haswbstatement:${people.map((id) => 'P57=$id').join('|')}';
    final found = await _wikidataGet({
      'action': 'query',
      'list': 'search',
      'srsearch': '${_plainWords(title)} $filter -haswbstatement:P31=Q21191270'.trim(),
      'srlimit': '20',
    });
    final ids = [for (final r in _maps((found?['query'] as Map?)?['search'])) '${r['title']}'];
    final films = await _entities(ids, 'labels|claims|sitelinks');
    final linked = {
      for (final f in films.values.whereType<Map>()) ...[
        ..._claimIds(f, 'P57').take(2),
        ..._claimIds(f, 'P136').take(1),
      ],
    };
    // Les noms et les affiches complètent la fiche : leur absence ne doit pas faire perdre les résultats.
    final extras = await Future.wait([
      _entities(linked, 'labels').catchError((Object _) => const <String, dynamic>{}),
      _posters([for (final f in films.values.whereType<Map>()) ?_enwiki(f)])
          .catchError((Object _) => const <String, dynamic>{}),
    ]);
    return parseWikidataFilms(ids, films, names: extras[0], posters: extras[1]);
  }

  /// Affiches illustrant les articles de Wikipédia en anglais (Wikidata n'en a pas) : titre de l'article → adresse.
  Future<Map<String, dynamic>> _posters(List<String> articles) async {
    if (articles.isEmpty) return const {};
    final url = Uri.https('en.wikipedia.org', '/w/api.php', {
      'action': 'query',
      'prop': 'pageimages',
      'piprop': 'thumbnail',
      'pithumbsize': '500',
      'pilicense': 'any',
      'pilimit': '50',
      'titles': articles.join('|'),
      'format': 'json',
    });
    final json = await _lookup.fetchJson('$url');
    final pages = (json?['query'] as Map?)?['pages'];
    return {
      if (pages is Map)
        for (final p in pages.values.whereType<Map>())
          if ((p['thumbnail'] as Map?)?['source'] case final String source) '${p['title']}': source,
    };
  }
}

// ---------------------------------------------------------------------------
// Requêtes et tri.

/// Un critère par mot, pour que tous soient exigés. Les caractères spéciaux de Lucene sont neutralisés.
List<String> _lucene(String field, String text) => [
  for (final w in text.toLowerCase().split(RegExp(r'\s+')))
    if (w.contains(RegExp(r'[\p{L}\p{N}]', unicode: true)))
      '$field:${w.replaceAllMapped(RegExp(r'[+\-&|!(){}\[\]^"~*?:\\/]'), (m) => '\\${m[0]}')}',
];

/// Les mots seuls : « : », « - » ou « " » auraient un sens particulier dans la recherche de Wikidata.
String _plainWords(String s) => s.replaceAll(RegExp(r"[^\p{L}\p{N}'’]+", unicode: true), ' ').trim();

/// Retire les éditions en double (même code). La première base citée gagne, mais l'image de l'autre est
/// préférée : la BnF et MusicBrainz donnent une adresse sans garantir que l'image existe.
List<SearchHit> _merge(Iterable<SearchHit> all) {
  final out = <SearchHit>[];
  final byCode = <String, int>{};
  for (final h in all) {
    final key = h.code.isEmpty ? '' : normalizeCode(h.code).replaceFirst(RegExp(r'^0+'), '');
    final i = key.isEmpty ? null : byCode[key];
    if (i == null) {
      if (key.isNotEmpty) byCode[key] = out.length;
      out.add(h);
    } else if (h.result.coverUrl != null) {
      out[i] = SearchHit(
        result: out[i].result.copyWith(coverUrl: h.result.coverUrl),
        code: out[i].code,
        thumbUrl: h.thumbUrl,
      );
    }
  }
  return out;
}

/// Titre identique, puis qui commence par la demande, puis qui la contient. À égalité, l'ordre des bases est gardé.
List<SearchHit> _sortByTitle(List<SearchHit> hits, String title) {
  String key(String s) => normalize(s).replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ').trim();
  final wanted = key(title);
  if (wanted.isEmpty) return hits;
  int rank(SearchHit h) {
    final t = key(h.result.title);
    if (t == wanted) return 0;
    if (t.startsWith(wanted)) return 1;
    return '$t ${key(h.result.series)}'.contains(wanted) ? 2 : 3;
  }

  final ranked = [for (final (i, h) in hits.indexed) (rank(h), i, h)]
    ..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
  return [for (final r in ranked) r.$3];
}

// ---------------------------------------------------------------------------
// Analyse des réponses (fonctions pures).

Iterable<Map> _maps(Object? v) => v is List ? v.whereType<Map>() : const [];

/// Premier texte d'une valeur donnée seule ou dans une liste.
String _first(Object? v) => composeAccents('${(v is List ? v.firstOrNull : v) ?? ''}'.trim());

/// Open Library : une entrée par œuvre, avec l'édition qui correspond le mieux.
List<SearchHit> parseOpenLibrarySearch(Map<String, dynamic> json) {
  final out = <SearchHit>[];
  for (final work in _maps(json['docs'])) {
    // Éditeurs et ISBN d'une œuvre mélangent toutes ses éditions : on ne les prend que sur l'édition.
    final edition = _maps((work['editions'] as Map?)?['docs']).firstOrNull ?? const {};
    final title = _first(edition['title'] ?? work['title']);
    if (title.isEmpty) continue;
    final authors = work['author_name'];
    final isbns = edition['isbn'];
    final cover = edition['cover_i'] ?? work['cover_i'];
    final hasCover = cover is int && cover > 0;
    var result = LookupResult(
      type: ItemType.livre,
      title: title,
      creator: authors is List ? authors.whereType<String>().map(composeAccents).join(', ') : '',
      year: yearFrom(_first(edition['publish_date'])) ?? work['first_publish_year'] as int?,
      publisher: _first(edition['publisher']),
      coverUrl: hasCover ? 'https://covers.openlibrary.org/b/id/$cover-L.jpg' : null,
      source: 'Open Library',
    );
    final split = splitSeriesTitle(title);
    if (split != null) result = result.copyWith(series: split.series, volume: split.volume, title: split.title);
    out.add(
      SearchHit(
        result: result,
        code: isbns is List ? isbns.whereType<String>().map(normalizeCode).where(isIsbn).firstOrNull ?? '' : '',
        thumbUrl: hasCover ? 'https://covers.openlibrary.org/b/id/$cover-M.jpg' : null,
      ),
    );
  }
  return out;
}

/// MusicBrainz : les éditions vinyle, ou à défaut les autres éditions du disque.
List<SearchHit> parseMusicBrainzSearch(Map<String, dynamic> json) {
  final releases = _maps(json['releases']).toList();
  final vinyls = releases.where(isVinylRelease).toList();
  return [
    for (final r in (vinyls.isEmpty ? releases : vinyls).take(40))
      SearchHit(
        result: musicBrainzRelease(r),
        code: _first(r['barcode']),
        thumbUrl: 'https://coverartarchive.org/release/${r['id']}/front-250',
      ),
  ];
}

List<SearchHit> parseDiscogsSearch(Map<String, dynamic> json) => [
  for (final r in discogsReleases(json))
    SearchHit(
      result: discogsRelease(r),
      code: _first(r['barcode']),
      thumbUrl: _first(r['thumb']).startsWith('http') ? _first(r['thumb']) : null,
    ),
];

String _label(Object? entity) {
  final labels = entity is Map ? entity['labels'] : null;
  if (labels is! Map) return '';
  for (final lang in ['fr', 'mul', 'en']) {
    final value = (labels[lang] as Map?)?['value'];
    if (value is String) return value;
  }
  return '';
}

Iterable<Object?> _claims(Map entity, String property) {
  final claims = entity['claims'];
  return _maps(claims is Map ? claims[property] : null)
      .map((c) => ((c['mainsnak'] as Map?)?['datavalue'] as Map?)?['value']);
}

Iterable<String> _claimIds(Map entity, String property) =>
    _claims(entity, property).whereType<Map>().map((v) => v['id']).whereType<String>();

String? _enwiki(Map entity) {
  if (entity case {'sitelinks': {'enwiki': {'title': final String title}}}) return title;
  return null;
}

/// « film de science-fiction » → « Science-fiction », « film d'action » → « Action ».
String _filmGenre(String label) {
  final g = label.replaceFirst(RegExp(r"^(film|série télévisée|série) (de |d['’])", caseSensitive: false), '');
  return g.isEmpty ? '' : g[0].toUpperCase() + g.substring(1);
}

/// Films et séries de Wikidata, dans l'ordre de [ids]. Wikidata décrit l'œuvre, pas l'édition : ni code-barres ni éditeur.
List<SearchHit> parseWikidataFilms(
  List<String> ids,
  Map<String, dynamic> entities, {
  Map<String, dynamic> names = const {},
  Map<String, dynamic> posters = const {},
}) {
  final out = <SearchHit>[];
  for (final id in ids) {
    final film = entities[id];
    final title = _label(film);
    if (film is! Map || title.isEmpty) continue;
    // P577 : sorties (une par pays) ; P580 : début d'une série. On garde la plus ancienne.
    final years = [
      for (final v in [..._claims(film, 'P577'), ..._claims(film, 'P580')])
        if (v is Map) ?yearFrom('${v['time']}'),
    ]..sort();
    final genre = _claimIds(film, 'P136').firstOrNull;
    out.add(
      SearchHit(
        result: LookupResult(
          type: ItemType.dvd,
          title: title,
          creator: _claimIds(film, 'P57').take(2).map((d) => _label(names[d])).where((n) => n.isNotEmpty).join(', '),
          year: years.firstOrNull,
          genre: genre == null ? '' : _filmGenre(_label(names[genre])),
          coverUrl: posters[_enwiki(film)] as String?,
          source: 'Wikidata',
        ),
      ),
    );
  }
  return out;
}
