import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart' show rootBundle;

import '../models/item.dart';
import '../state/library.dart' show normalize;
import 'catalog_lookup.dart';

/// Un set du catalogue LEGO embarqué.
/// Données : Rebrickable (https://rebrickable.com), libres d'usage à condition de citer la source.
class LegoSet {
  const LegoSet({required this.number, required this.name, this.year, this.theme = '', this.parts = 0});

  /// Numéro complet de Rebrickable, par exemple « 75257-1 » (le suffixe est la version).
  final String number;
  final String name;
  final int? year;

  /// Thème principal : Star Wars, City, Technic…
  final String theme;
  final int parts;

  /// Le numéro tel qu'imprimé sur la boîte : « 75257 ».
  String get boxNumber => number.endsWith('-1') ? number.substring(0, number.length - 2) : number;

  /// Image du set, servie par Rebrickable (propriété de LEGO : affichée, jamais copiée dans l'application).
  String get imageUrl => 'https://cdn.rebrickable.com/media/sets/$number.jpg';

  /// Fiche prête à remplir le formulaire : numéro du set dans `series`, pièces dans `volume`.
  LookupResult toLookup({String source = 'Rebrickable'}) => LookupResult(
    type: ItemType.lego,
    title: name,
    year: year,
    publisher: 'LEGO',
    series: boxNumber,
    volume: parts > 0 ? '$parts' : '',
    genre: theme,
    coverUrl: imageUrl,
    source: source,
  );
}

class LegoCatalogData {
  const LegoCatalogData(this.sets, this.date);
  final List<LegoSet> sets;

  /// Date de l'instantané Rebrickable, au format AAAA-MM-JJ (vide si inconnue).
  final String date;
}

/// Lit le fichier `lego_sets.tsv` : une ligne `numéro<TAB>nom<TAB>année<TAB>thème<TAB>pièces`.
/// La première ligne, `#rebrickable<TAB>date`, indique la date de l'instantané.
LegoCatalogData parseLegoCatalog(String tsv) {
  final sets = <LegoSet>[];
  var date = '';
  for (final line in tsv.split('\n')) {
    if (line.isEmpty) continue;
    if (line.startsWith('#')) {
      final parts = line.split('\t');
      if (parts.length > 1) date = parts[1].trim();
      continue;
    }
    final f = line.split('\t');
    if (f.length < 5 || f[0].isEmpty) continue;
    sets.add(
      LegoSet(number: f[0], name: f[1], year: int.tryParse(f[2]), theme: f[3], parts: int.tryParse(f[4].trim()) ?? 0),
    );
  }
  return LegoCatalogData(sets, date);
}

/// Recherche par numéro et/ou par mots du nom ou du thème. Tous les mots doivent correspondre.
/// Un numéro exact arrive en premier, puis les sets les plus récents.
List<LegoSet> searchLegoSets(List<LegoSet> all, String query, {int limit = 40}) {
  final words = normalize(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return const [];

  final hits = <(LegoSet, bool)>[];
  for (final s in all) {
    final box = s.boxNumber;
    final haystack = '${normalize(s.number)} ${normalize(s.name)} ${normalize(s.theme)}';
    if (!words.every(haystack.contains)) continue;
    final exact = words.any((w) => w == box || w == s.number);
    hits.add((s, exact));
  }
  hits.sort((a, b) {
    if (a.$2 != b.$2) return a.$2 ? -1 : 1;
    final byYear = (b.$1.year ?? 0).compareTo(a.$1.year ?? 0);
    return byYear != 0 ? byYear : a.$1.name.compareTo(b.$1.name);
  });
  return [for (final h in hits.take(limit)) h.$1];
}

/// Le set portant ce numéro (« 75257 » ou « 75257-1 »), ou null. La version « -1 » est préférée.
LegoSet? findLegoSet(List<LegoSet> all, String number) {
  final n = number.trim();
  if (n.isEmpty) return null;
  for (final s in all) {
    if (s.number == n) return s;
  }
  for (final s in all) {
    if (s.boxNumber == n) return s;
  }
  return null;
}

LegoCatalogData _parseIsolate(String tsv) => parseLegoCatalog(tsv);

/// Charge le catalogue embarqué une seule fois (l'analyse se fait hors du fil principal).
class LegoCatalog {
  LegoCatalog._();

  static Future<LegoCatalogData>? _loading;

  static Future<LegoCatalogData> load() =>
      _loading ??= rootBundle.loadString('assets/lego_sets.tsv').then((tsv) => compute(_parseIsolate, tsv));
}
