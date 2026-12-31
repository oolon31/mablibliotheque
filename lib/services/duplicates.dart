import '../models/item.dart';
import '../state/library.dart' show normalize;
import 'barcode.dart';

/// Un objet déjà enregistré qui correspond à celui qu'on ajoute.
class DuplicateMatch {
  const DuplicateMatch(this.item, {required this.exact});

  final Item item;

  /// Vrai si le code (ISBN, code-barres) est identique ; faux si seule la fiche se ressemble.
  final bool exact;
}

/// La collection d'abord : « vous l'avez » compte plus que « vous en avez envie ».
Item? _best(Iterable<Item> matches) => matches.where((i) => !i.wishlist).firstOrNull ?? matches.firstOrNull;

/// L'objet qui porte ce code-barres ou cet ISBN, ou null.
Item? findByCode(Iterable<Item> items, String code) => _best(items.where((i) => _sameIdentifier(i.identifier, code)));

/// Cherche si [draft] existe déjà : même code, sinon même type et fiche équivalente.
DuplicateMatch? findDuplicate(Iterable<Item> items, Item draft) {
  final sameCode = findByCode(items, draft.identifier);
  if (sameCode != null) return DuplicateMatch(sameCode, exact: true);
  final similar = _best(items.where((i) => _sameWork(i, draft)));
  return similar == null ? null : DuplicateMatch(similar, exact: false);
}

/// Un vrai code-barres ne contient que des chiffres ; une référence de disque (« CL 1355 ») a aussi des lettres.
bool _isBarcode(String s) => RegExp(r'^[\d\s-]+[xX]?$').hasMatch(s.trim()) && isPlausibleCode(s);

bool _sameIdentifier(String a, String b) {
  if (_isBarcode(a) && _isBarcode(b)) return sameCode(a, b);
  // Une référence courte et sans lettres (« 1355 ») peut servir à plusieurs labels : elle ne prouve rien.
  final ka = _key(a);
  return ka.length >= 4 && ka.contains(RegExp('[a-z]')) && ka == _key(b);
}

/// Mots sans accents, majuscules ni ponctuation.
List<String> _words(String s) =>
    normalize(s).split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)).where((w) => w.isNotEmpty).toList();

String _key(String s) => _words(s).join();

bool _sameWork(Item a, Item b) {
  if (a.type != b.type) return false;

  if (a.type.usesPieces) {
    // Lego : le numéro du set fait foi (« 75257 » et « 75257-1 » désignent la même boîte).
    String number(Item i) => i.series.trim().replaceFirst(RegExp(r'-1$'), '');
    if (number(a).isNotEmpty && number(b).isNotEmpty) return number(a) == number(b);
    return _sameText(a.title, b.title);
  }

  if (a.type.hasSeries) {
    final va = _volume(a.volume), vb = _volume(b.volume);
    // Deux tomes différents d'une même série ne sont pas des doublons, même s'ils portent le même titre.
    if (va.isNotEmpty && vb.isNotEmpty) {
      if (va != vb) return false;
      if (_sameText(a.series, b.series)) return true;
    }
  }
  return _sameText(a.title, b.title) && _compatibleCreators(a.creator, b.creator);
}

bool _sameText(String a, String b) => _key(a).isNotEmpty && _key(a) == _key(b);

String _volume(String v) => _key(v).replaceFirst(RegExp(r'^0+(?=.)'), '');

/// « Miles Davis » et « Davis, Miles », ou « Goscinny » et « Goscinny / Uderzo ». Un auteur absent ne contredit rien.
bool _compatibleCreators(String a, String b) {
  final wa = _words(a).toSet(), wb = _words(b).toSet();
  return wa.containsAll(wb) || wb.containsAll(wa);
}
