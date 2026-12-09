import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/item.dart';
import '../services/barcode.dart';
import '../services/lego_catalog.dart';

/// Mémoire partagée des codes-barres Lego : code-barres (EAN) -> numéro du set.
///
/// Aucune base gratuite ne relie les deux. L'application l'apprend donc : chaque fois qu'un Lego est
/// enregistré avec son code-barres ET son numéro de set, l'association est mémorisée, et le prochain
/// scan de cette boîte (par n'importe quel utilisateur) est reconnu aussitôt.
class LegoBarcodes {
  LegoBarcodes._();

  static SupabaseClient get _db => Supabase.instance.client;

  /// Clé normalisée d'un code : chiffres seuls, sans zéros de tête (un UPC lu en EAN-13 est le même code).
  static String key(String code) => normalizeCode(code).replaceFirst(RegExp(r'^0+'), '');

  /// Numéro du set déjà associé à ce code-barres, ou null (inconnu, ou serveur injoignable).
  static Future<String?> find(String code) async {
    try {
      final row = await _db.from('lego_barcodes').select('set_number').eq('ean', key(code)).maybeSingle();
      return row?['set_number'] as String?;
    } catch (_) {
      return null;
    }
  }

  /// Fiche du set associé à un code-barres, d'après le catalogue embarqué. Null si rien n'est mémorisé.
  static Future<LegoSet?> resolve(String code) async {
    if (guessTypeFromCode(code) != ItemType.lego) return null;
    final number = await find(code);
    if (number == null) return null;
    return findLegoSet((await LegoCatalog.load()).sets, number);
  }

  /// Mémorise l'association si le code est celui d'une boîte Lego et si le set existe dans le catalogue.
  /// Ne lève jamais d'erreur : apprendre est un bonus, l'enregistrement de l'objet ne doit pas en dépendre.
  static Future<void> remember(String code, String setNumber) async {
    final ean = key(code);
    if (!RegExp(r'^\d{8,14}$').hasMatch(ean) || guessTypeFromCode(code) != ItemType.lego) return;
    try {
      final catalog = await LegoCatalog.load();
      final set = findLegoSet(catalog.sets, setNumber);
      if (set == null) return;
      // « ignoreDuplicates » : si le code est déjà connu, on ne touche à rien (le premier arrivé garde la place).
      await _db
          .from('lego_barcodes')
          .upsert({'ean': ean, 'set_number': set.boxNumber}, onConflict: 'ean', ignoreDuplicates: true);
    } catch (_) {}
  }
}
